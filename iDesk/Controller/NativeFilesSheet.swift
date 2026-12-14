import SwiftUI

/// Native SwiftUI Finder & SFTP browser for iPhone/iPad controller access to iDesk Files,
/// linked iPhone folders, Trash, and Citadel TOFU SFTP servers.
struct NativeFilesSheet: View {
    enum Location: String, CaseIterable, Identifiable {
        case downloads = "Downloads"
        case sftp = "SFTP"
        case trash = "Trash"

        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .downloads: return "folder.fill"
            case .sftp: return "server.rack"
            case .trash: return "trash.fill"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var sftp = SFTPStore.shared
    @State private var location: Location = .downloads
    @State private var currentFolder = ""
    @State private var localItems: [FileStore.Item] = []
    @State private var searchText = ""
    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""

    @State private var sftpHost = SFTPStore.shared.host
    @State private var sftpPort = String(SFTPStore.shared.port)
    @State private var sftpUser = SFTPStore.shared.username
    @State private var sftpPassword = ""

    private var filteredLocal: [FileStore.Item] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return localItems }
        return localItems.filter { $0.url.lastPathComponent.lowercased().contains(q) }
    }

    private var filteredRemote: [SFTPStore.RemoteItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return sftp.items }
        return sftp.items.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Location", selection: $location) {
                    ForEach(Location.allCases) { loc in
                        Label(loc.rawValue, systemImage: loc.symbol).tag(loc)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                switch location {
                case .downloads:
                    localBrowser(inTrash: false)
                case .trash:
                    localBrowser(inTrash: true)
                case .sftp:
                    sftpBrowser
                }
            }
            .background(Color(red: 9.0 / 255, green: 10.0 / 255, blue: 13.0 / 255))
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Search files")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if location == .downloads {
                        Button {
                            newFolderName = ""
                            showNewFolderAlert = true
                        } label: {
                            Image(systemName: "folder.badge.plus")
                        }
                        Button {
                            FileStore.importFromPhone(into: currentFolder)
                        } label: {
                            Image(systemName: "square.and.arrow.down")
                        }
                    } else if location == .trash {
                        Button("Empty", role: .destructive) {
                            Trash.empty()
                            reloadLocal()
                        }
                    } else if location == .sftp && sftp.isConnected {
                        Button {
                            sftp.uploadFromPhone()
                        } label: {
                            Image(systemName: "arrow.up.doc")
                        }
                        Button("Disconnect", role: .destructive) {
                            sftp.disconnect()
                        }
                    }
                }
            }
            .alert("New Folder", isPresented: $showNewFolderAlert) {
                TextField("Folder name", text: $newFolderName)
                Button("Create") { createFolder() }
                Button("Cancel", role: .cancel) {}
            }
            .onAppear { reloadLocal() }
            .onChange(of: location) { _, next in
                currentFolder = (next == .trash) ? ".Trash" : ""
                reloadLocal()
            }
        }
        .preferredColorScheme(.dark)
    }

    private var navigationTitle: String {
        switch location {
        case .downloads:
            return currentFolder.isEmpty ? "Files" : (currentFolder as NSString).lastPathComponent
        case .trash:
            return "Trash"
        case .sftp:
            return sftp.isConnected ? sftp.host : "SFTP Server"
        }
    }

    @ViewBuilder
    private func localBrowser(inTrash: Bool) -> some View {
        List {
            if !inTrash && !currentFolder.isEmpty {
                Button {
                    let parts = currentFolder.split(separator: "/").dropLast()
                    currentFolder = parts.joined(separator: "/")
                    reloadLocal()
                } label: {
                    Label("Back", systemImage: "arrow.turn.up.left")
                        .foregroundStyle(Color.accentColor)
                }
            }
            if filteredLocal.isEmpty {
                ContentUnavailableView(
                    inTrash ? "Trash is Empty" : "No Files Yet",
                    systemImage: inTrash ? "trash" : "folder",
                    description: Text(inTrash
                        ? "Deleted items appear here until emptied."
                        : "Downloads, Continuity Drops, and imported files appear here.")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(filteredLocal, id: \.url) { item in
                    HStack(spacing: 12) {
                        Image(systemName: item.isFolder
                              ? "folder.fill"
                              : FileStore.iconSymbol(for: item.url.pathExtension))
                            .foregroundStyle(item.isFolder ? Color.accentColor : .secondary)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.url.lastPathComponent)
                                .font(.body)
                                .lineLimit(1)
                            if !item.isFolder {
                                Text(FileStore.fileSizeFormatter.string(fromByteCount: Int64(item.size)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if item.isFolder {
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if item.isFolder {
                            if let rel = FileStore.relativePath(of: item.url) {
                                currentFolder = rel
                                reloadLocal()
                            }
                        } else {
                            DesktopModel.shared.quickLook = item.url
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if inTrash {
                            Button("Delete", role: .destructive) {
                                if let rel = FileStore.relativePath(of: item.url) {
                                    Trash.deleteForever([rel])
                                    reloadLocal()
                                }
                            }
                            Button("Restore") {
                                if let rel = FileStore.relativePath(of: item.url) {
                                    _ = Trash.restore([rel])
                                    reloadLocal()
                                }
                            }
                            .tint(.blue)
                        } else {
                            Button("Trash", role: .destructive) {
                                if let rel = FileStore.relativePath(of: item.url) {
                                    _ = Trash.move([rel])
                                    reloadLocal()
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { reloadLocal() }
    }

    @ViewBuilder
    private var sftpBrowser: some View {
        if !sftp.isConnected {
            Form {
                Section("SSH / SFTP Server (Citadel TOFU)") {
                    TextField("Host or IP", text: $sftpHost)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Port", text: $sftpPort)
                        .keyboardType(.numberPad)
                    TextField("Username", text: $sftpUser)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $sftpPassword)
                }
                if let err = sftp.statusError, !err.isEmpty {
                    Section {
                        Text(err).foregroundStyle(.red).font(.footnote)
                    }
                }
                Section {
                    Button {
                        sftp.connect(
                            host: sftpHost,
                            port: Int(sftpPort) ?? 22,
                            username: sftpUser,
                            password: sftpPassword
                        )
                    } label: {
                        HStack {
                            Spacer()
                            if sftp.isConnecting {
                                ProgressView().padding(.trailing, 6)
                                Text("Connecting...")
                            } else {
                                Text("Connect via SFTP").fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .disabled(sftp.isConnecting || sftpHost.isEmpty || sftpUser.isEmpty)
                } footer: {
                    Text("SSH host keys are verified with Trust-On-First-Use (TOFU) and stored locally.")
                }
            }
        } else {
            List {
                if sftp.currentRemotePath != "/" {
                    Button {
                        let parent = (sftp.currentRemotePath as NSString).deletingLastPathComponent
                        sftp.openDirectory(parent.isEmpty ? "/" : parent)
                    } label: {
                        Label("Parent Directory (\(sftp.currentRemotePath))", systemImage: "arrow.turn.up.left")
                            .foregroundStyle(Color.accentColor)
                    }
                }
                ForEach(filteredRemote) { item in
                    HStack(spacing: 12) {
                        Image(systemName: item.isDir ? "folder.fill" : "doc.fill")
                            .foregroundStyle(item.isDir ? Color.accentColor : .secondary)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).lineLimit(1)
                            if !item.isDir {
                                Text(FileStore.fileSizeFormatter.string(fromByteCount: item.size))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if item.isDir {
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        } else {
                            Button("Save") {
                                sftp.downloadFile(remotePath: item.remotePath, name: item.name, preview: false)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if item.isDir {
                            sftp.openDirectory(item.remotePath)
                        } else {
                            sftp.downloadFile(remotePath: item.remotePath, name: item.name, preview: true)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button("Delete", role: .destructive) {
                            sftp.deleteItem(remotePath: item.remotePath, isDir: item.isDir)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    private func reloadLocal() {
        localItems = FileStore.items(in: currentFolder)
    }

    private func createFolder() {
        guard let clean = FileStore.cleanName(newFolderName),
              let dir = FileStore.resolve(currentFolder) else { return }
        let target = dir.appendingPathComponent(clean, isDirectory: true)
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        reloadLocal()
        DesktopModel.shared.refreshFilesPages()
    }
}
