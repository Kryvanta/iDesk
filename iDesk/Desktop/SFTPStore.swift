import Foundation
import Combine
import Citadel
import NIOCore

/// Native SFTP remote mount integrated directly into the Files window, reusing Citadel SSH
/// and the shared TOFU host-key validator from TerminalApp.swift.
final class SFTPStore: ObservableObject {
    static let shared = SFTPStore()
    static let mountPrefix = "SFTP"
    private static let maxPreviewBytes: UInt64 = 64 * 1024 * 1024
    private static let maxTransferBytes: UInt64 = 256 * 1024 * 1024

    struct RemoteItem: Identifiable {
        var id: String { remotePath }
        let name: String
        let remotePath: String
        let isDir: Bool
        let size: Int64
        let modified: Date
    }

    private enum PrefKey {
        static let host = "iDesk.sftp.lastHost"
        static let port = "iDesk.sftp.lastPort"
        static let user = "iDesk.sftp.lastUser"
    }

    private var sshClient: SSHClient?
    private var sftpClient: SFTPClient?
    private var activeTask: Task<Void, Never>?

    @Published private(set) var isConnected = false
    @Published private(set) var isConnecting = false
    @Published private(set) var host = UserDefaults.standard.string(forKey: PrefKey.host) ?? ""
    @Published private(set) var port = {
        let p = UserDefaults.standard.integer(forKey: PrefKey.port)
        return (1...65535).contains(p) ? p : 22
    }()
    @Published private(set) var username = UserDefaults.standard.string(forKey: PrefKey.user) ?? ""
    @Published private(set) var currentRemotePath = "/"
    @Published private(set) var items: [RemoteItem] = []
    @Published private(set) var statusError: String?

    private static var previewCacheDir: URL {
        let dir = FileStore.downloads.appendingPathComponent(".iDesk-sftp-preview", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func isSftpFolder(_ folder: String) -> Bool {
        folder == mountPrefix || folder.hasPrefix(mountPrefix + "/")
    }

    static func remotePath(fromFilesFolder folder: String) -> String {
        if folder == mountPrefix { return SFTPStore.shared.currentRemotePath }
        let suffix = String(folder.dropFirst(mountPrefix.count))
        return suffix.isEmpty ? "/" : suffix
    }

    static func filesFolder(forRemotePath remote: String) -> String {
        let normalized = remote.hasPrefix("/") ? remote : "/" + remote
        return normalized == "/" ? mountPrefix : mountPrefix + normalized
    }

    func connect(host rawHost: String, port rawPort: Int, username rawUser: String, password: String) {
        let cleanHost = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUser = rawUser.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPort = (1...65535).contains(rawPort) ? rawPort : 22
        guard !cleanHost.isEmpty, !cleanUser.isEmpty else {
            statusError = String(localized: "Enter a host and username.")
            refreshUI()
            return
        }
        disconnect(keepError: false)
        self.host = cleanHost
        self.port = cleanPort
        self.username = cleanUser
        UserDefaults.standard.set(cleanHost, forKey: PrefKey.host)
        UserDefaults.standard.set(cleanPort, forKey: PrefKey.port)
        UserDefaults.standard.set(cleanUser, forKey: PrefKey.user)

        isConnecting = true
        statusError = nil
        refreshUI()

        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let validator = TOFUHostKeyValidator(host: cleanHost, port: cleanPort) { notice in
                    DispatchQueue.main.async {
                        DesktopModel.shared.showToast(notice.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
                let ssh = try await SSHClient.connect(
                    host: cleanHost,
                    port: cleanPort,
                    authenticationMethod: .passwordBased(username: cleanUser, password: password),
                    hostKeyValidator: .custom(validator),
                    reconnect: .never
                )
                let sftp = try await ssh.openSFTP()
                let homePath = (try? await sftp.getRealPath(atPath: ".")) ?? "/"
                let entries = try await Self.fetchEntries(sftp: sftp, path: homePath)
                await MainActor.run {
                    self.sshClient = ssh
                    self.sftpClient = sftp
                    self.isConnecting = false
                    self.isConnected = true
                    self.currentRemotePath = homePath
                    self.items = entries
                    self.statusError = nil
                    DesktopModel.shared.showToast(String(localized: "Connected to \(cleanHost) via SFTP."))
                    self.refreshUI(navigateTo: Self.filesFolder(forRemotePath: homePath))
                }
            } catch {
                await MainActor.run {
                    self.isConnecting = false
                    self.isConnected = false
                    self.statusError = error.localizedDescription
                    self.refreshUI()
                }
            }
        }
    }

    func disconnect(keepError: Bool = false) {
        activeTask?.cancel()
        activeTask = nil
        let oldSftp = sftpClient
        let oldSsh = sshClient
        sftpClient = nil
        sshClient = nil
        isConnected = false
        isConnecting = false
        items = []
        if !keepError { statusError = nil }
        if oldSftp != nil || oldSsh != nil {
            Task.detached {
                try? await oldSftp?.close()
                try? await oldSsh?.close()
            }
        }
        refreshUI()
    }

    func openDirectory(_ remotePath: String) {
        guard isConnected, let sftp = sftpClient else { return }
        let target = remotePath.isEmpty ? "/" : remotePath
        statusError = nil
        Task { [weak self] in
            guard let self else { return }
            do {
                let resolved = (try? await sftp.getRealPath(atPath: target)) ?? target
                let entries = try await Self.fetchEntries(sftp: sftp, path: resolved)
                await MainActor.run {
                    self.currentRemotePath = resolved
                    self.items = entries
                    self.statusError = nil
                    self.refreshUI(navigateTo: Self.filesFolder(forRemotePath: resolved))
                }
            } catch {
                await MainActor.run {
                    self.statusError = error.localizedDescription
                    DesktopModel.shared.showToast(error.localizedDescription)
                    self.refreshUI()
                }
            }
        }
    }

    func downloadFile(remotePath: String, name: String, preview: Bool) {
        guard isConnected, let sftp = sftpClient else { return }
        let safeName = FileStore.cleanName(name) ?? "remote-file"
        let limit = preview ? Self.maxPreviewBytes : Self.maxTransferBytes
        DesktopModel.shared.showToast(preview
            ? String(localized: "Loading preview for \(safeName)…")
            : String(localized: "Downloading \(safeName)…"))

        Task { [weak self] in
            guard let self else { return }
            do {
                let attrs = try await sftp.getAttributes(at: remotePath)
                if let sz = attrs.size, sz > limit {
                    throw NSError(domain: "SFTPStore", code: 1, userInfo: [
                        NSLocalizedDescriptionKey: String(localized: "\(safeName) is too large for this action.")
                    ])
                }
                let buffer: ByteBuffer = try await sftp.withFile(filePath: remotePath, flags: .read) { file in
                    try await file.readAll()
                }
                let data = Data(buffer.readableBytesView)
                let dest: URL
                if preview {
                    dest = Self.previewCacheDir.appendingPathComponent(safeName)
                    try data.write(to: dest, options: .atomic)
                } else {
                    dest = FileStore.uniqueURL(in: FileStore.downloads, name: safeName)
                    try data.write(to: dest, options: .atomic)
                }
                await MainActor.run {
                    if preview {
                        DesktopModel.shared.quickLook = dest
                    } else {
                        DesktopModel.shared.showToast(String(localized: "Saved \(dest.lastPathComponent) to Files."))
                        self.refreshUI()
                    }
                }
            } catch {
                await MainActor.run {
                    DesktopModel.shared.showToast(String(localized: "SFTP error: \(error.localizedDescription)"))
                }
            }
        }
    }

    func uploadFromPhone() {
        guard isConnected, let sftp = sftpClient else { return }
        let remoteDir = currentRemotePath
        DesktopModel.shared.showToast(String(localized: "Choose files on the iPhone to upload via SFTP."))
        DocumentPicker.present { [weak self] urls in
            guard let self, !urls.isEmpty else { return }
            Task {
                var uploaded = 0
                for source in urls {
                    let scoped = source.startAccessingSecurityScopedResource()
                    defer { if scoped { source.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: source),
                          UInt64(data.count) <= Self.maxTransferBytes else { continue }
                    let name = FileStore.cleanName(source.lastPathComponent) ?? "upload"
                    let destPath = remoteDir == "/" ? "/\(name)" : "\(remoteDir)/\(name)"
                    do {
                        try await sftp.withFile(filePath: destPath, flags: [.write, .create, .truncate]) { file in
                            try await file.write(ByteBuffer(data: data), at: 0)
                        }
                        uploaded += 1
                    } catch {
                        await MainActor.run {
                            DesktopModel.shared.showToast(String(localized: "Upload failed for \(name): \(error.localizedDescription)"))
                        }
                    }
                }
                let entries = (try? await Self.fetchEntries(sftp: sftp, path: remoteDir))
                await MainActor.run {
                    if let entries { self.items = entries }
                    if uploaded > 0 {
                        DesktopModel.shared.showToast(String(localized: "Uploaded \(uploaded) files via SFTP."))
                    }
                    self.refreshUI()
                }
            }
        }
    }

    func createFolder(name rawName: String) {
        guard isConnected, let sftp = sftpClient, let name = FileStore.cleanName(rawName) else { return }
        let remoteDir = currentRemotePath
        let target = remoteDir == "/" ? "/\(name)" : "\(remoteDir)/\(name)"
        Task { [weak self] in
            guard let self else { return }
            do {
                try await sftp.createDirectory(atPath: target)
                let entries = try await Self.fetchEntries(sftp: sftp, path: remoteDir)
                await MainActor.run {
                    self.items = entries
                    self.refreshUI()
                }
            } catch {
                await MainActor.run {
                    DesktopModel.shared.showToast(String(localized: "Could not create folder: \(error.localizedDescription)"))
                }
            }
        }
    }

    func deleteItem(remotePath: String, isDir: Bool) {
        guard isConnected, let sftp = sftpClient else { return }
        let remoteDir = currentRemotePath
        Task { [weak self] in
            guard let self else { return }
            do {
                if isDir {
                    try await sftp.rmdir(at: remotePath)
                } else {
                    try await sftp.remove(at: remotePath)
                }
                let entries = try await Self.fetchEntries(sftp: sftp, path: remoteDir)
                await MainActor.run {
                    self.items = entries
                    self.refreshUI()
                }
            } catch {
                await MainActor.run {
                    DesktopModel.shared.showToast(String(localized: "Delete failed: \(error.localizedDescription)"))
                }
            }
        }
    }

    private static func fetchEntries(sftp: SFTPClient, path: String) async throws -> [RemoteItem] {
        let listings = try await sftp.listDirectory(atPath: path)
        let prefix = path.hasSuffix("/") ? path : path + "/"
        var out: [RemoteItem] = []
        for batch in listings {
            for comp in batch.components {
                let name = comp.filename
                if name == "." || name == ".." { continue }
                let mode = comp.attributes.permissions ?? 0
                let isDir = (mode & 0o170000) == 0o040000 || comp.longname.hasPrefix("d")
                let size = Int64(comp.attributes.size ?? 0)
                let mtime = comp.attributes.accessModificationTime?.modificationTime ?? .distantPast
                out.append(RemoteItem(name: name, remotePath: prefix + name, isDir: isDir, size: size, modified: mtime))
            }
        }
        return out.sorted { lhs, rhs in
            if lhs.isDir != rhs.isDir { return lhs.isDir }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func refreshUI(navigateTo folder: String? = nil) {
        let model = DesktopModel.shared
        if let folder {
            for w in model.windows where w.systemPage == .files && SFTPStore.isSftpFolder(w.filesFolder) {
                w.showFolder(folder)
            }
        }
        model.refreshFilesPages()
    }
}
