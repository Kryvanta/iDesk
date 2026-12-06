import Foundation
import Citadel
import NIOCore
import NIOSSH

/// Remote SFTP file manager powered by Citadel, integrated as `idesk://sftp`.
/// Reuses saved SSH host profiles (passwords are never stored) and transfers files
/// directly to and from iDesk's `FileStore.downloads`.
final class SFTPManager: @unchecked Sendable {
    static let shared = SFTPManager()

    struct Entry: Sendable {
        let name: String
        let path: String
        let size: UInt64
        let isDir: Bool
        let modified: String
    }

    private var ssh: SSHClient?
    private var sftp: SFTPClient?
    private(set) var connectedLabel: String?
    private(set) var currentPath: String = "."
    private(set) var entries: [Entry] = []
    private(set) var busyMessage: String?
    private(set) var errorMessage: String?

    private var lastHost: String = UserDefaults.standard.string(forKey: "iDesk.terminal.host") ?? ""
    private var lastPort: Int = 22
    private var lastUser: String = UserDefaults.standard.string(forKey: "iDesk.terminal.user") ?? ""

    private init() {}

    var isConnected: Bool { sftp?.isActive == true }

    // MARK: Actions from DesktopPages

    func handle(action: String, value: String) {
        switch action {
        case "connect":
            guard let data = value.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
            let rawHost = (obj["host"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let user = (obj["user"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let password = obj["password"] as? String ?? ""
            var port = Int((obj["port"] as? String ?? "").trimmingCharacters(in: .whitespaces)) ?? (obj["port"] as? Int ?? 22)
            var host = rawHost
            if let colon = host.lastIndex(of: ":"), colon != host.startIndex,
               let parsedPort = Int(host[host.index(after: colon)...]), (1...65535).contains(parsedPort) {
                port = parsedPort
                host = String(host[..<colon])
            }
            guard !host.isEmpty, !user.isEmpty else {
                errorMessage = String(localized: "Enter host and username.")
                DesktopPages.refresh()
                return
            }
            connect(host: host, port: (1...65535).contains(port) ? port : 22, user: user, password: password)
        case "disconnect":
            disconnect()
        case "open":
            guard !value.isEmpty else { return }
            openDirectory(value)
        case "up":
            guard isConnected else { return }
            let parent = Self.parentPath(of: currentPath)
            openDirectory(parent)
        case "refresh":
            guard isConnected else {
                DesktopPages.refresh()
                return
            }
            openDirectory(currentPath)
        case "download":
            guard isConnected, !value.isEmpty else { return }
            let name = (value as NSString).lastPathComponent
            download(remotePath: value, name: name)
        case "upload":
            guard isConnected, !value.isEmpty else { return }
            upload(localRelativePath: value)
        case "mkdir":
            let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isConnected, !name.isEmpty, !name.contains("/"), name != ".", name != ".." else {
                errorMessage = String(localized: "Invalid folder name.")
                DesktopPages.refresh()
                return
            }
            createFolder(name: name)
        case "delete":
            guard isConnected,
                  let data = value.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let path = obj["path"] as? String, !path.isEmpty else { return }
            let isDir = obj["isDir"] as? Bool ?? false
            delete(remotePath: path, isDir: isDir)
        default:
            break
        }
    }

    // MARK: SFTP operations

    func connect(host: String, port: Int, user: String, password: String) {
        disconnect(silent: true)
        lastHost = host
        lastPort = port
        lastUser = user
        errorMessage = nil
        busyMessage = String(localized: "Connecting to \(user)@\(host)...")
        DesktopPages.refresh()

        Task { [weak self] in
            guard let self else { return }
            do {
                let settings = SSHClientSettings(
                    host: host,
                    port: port,
                    authenticationMethod: { .passwordBased(username: user, password: password) },
                    hostKeyValidator: .acceptAnything()
                )
                let sshClient = try await SSHClient.connect(to: settings)
                let sftpClient = try await sshClient.openSFTP()
                let home = try await sftpClient.getRealPath(atPath: ".")
                let list = try await Self.fetchDirectory(sftpClient, at: home)

                await MainActor.run {
                    self.ssh = sshClient
                    self.sftp = sftpClient
                    self.connectedLabel = port == 22 ? "\(user)@\(host)" : "\(user)@\(host):\(port)"
                    self.currentPath = home
                    self.entries = list
                    self.busyMessage = nil
                    self.errorMessage = nil
                    TerminalSession.rememberProfile(.init(host: host, port: port, user: user))
                    UserDefaults.standard.set(host, forKey: "iDesk.terminal.host")
                    UserDefaults.standard.set(user, forKey: "iDesk.terminal.user")
                    DesktopModel.shared.showToast(String(localized: "SFTP connected: \(user)@\(host)"))
                    DesktopPages.refresh()
                }
            } catch {
                await MainActor.run {
                    self.disconnect(silent: true)
                    self.errorMessage = error.localizedDescription
                    DesktopPages.refresh()
                }
            }
        }
    }

    func disconnect(silent: Bool = false) {
        let oldSFTP = sftp
        let oldSSH = ssh
        sftp = nil
        ssh = nil
        connectedLabel = nil
        entries = []
        currentPath = "."
        busyMessage = nil
        if !silent { errorMessage = nil }
        Task.detached {
            try? await oldSFTP?.close()
            try? await oldSSH?.close()
        }
        if !silent { DesktopPages.refresh() }
    }

    private func openDirectory(_ path: String) {
        guard let sftp else { return }
        errorMessage = nil
        busyMessage = String(localized: "Loading folder...")
        DesktopPages.refresh()

        Task { [weak self] in
            guard let self else { return }
            do {
                let resolved = try await sftp.getRealPath(atPath: path)
                let list = try await Self.fetchDirectory(sftp, at: resolved)
                await MainActor.run {
                    self.currentPath = resolved
                    self.entries = list
                    self.busyMessage = nil
                    DesktopPages.refresh()
                }
            } catch {
                await MainActor.run {
                    self.busyMessage = nil
                    self.errorMessage = error.localizedDescription
                    DesktopPages.refresh()
                }
            }
        }
    }

    private func download(remotePath: String, name: String) {
        guard let sftp else { return }
        let clean = FileStore.cleanName(name) ?? "download.bin"
        let tempURL = FileStore.downloads.appendingPathComponent(".idesk-sftp-\(UUID().uuidString).part")
        errorMessage = nil
        busyMessage = String(localized: "Downloading \(clean)...")
        DesktopPages.refresh()

        Task { [weak self] in
            guard let self else { return }
            do {
                let fm = FileManager.default
                fm.createFile(atPath: tempURL.path, contents: nil)
                try await sftp.withFile(filePath: remotePath, flags: .read) { file in
                    let handle = try FileHandle(forWritingTo: tempURL)
                    defer { try? handle.close() }
                    var offset: UInt64 = 0
                    while true {
                        let buffer = try await file.read(from: offset, length: 32_768)
                        if buffer.readableBytes == 0 { break }
                        let chunk = Data(buffer.readableBytesView)
                        try handle.write(contentsOf: chunk)
                        offset += UInt64(chunk.count)
                    }
                }
                let dest = FileStore.uniqueURL(in: FileStore.downloads, name: clean)
                try fm.moveItem(at: tempURL, to: dest)
                await MainActor.run {
                    self.busyMessage = nil
                    DesktopModel.shared.refreshFilesPages()
                    DesktopModel.shared.showToast(String(localized: "Downloaded \(dest.lastPathComponent)"))
                    DesktopPages.refresh()
                }
            } catch {
                try? FileManager.default.removeItem(at: tempURL)
                await MainActor.run {
                    self.busyMessage = nil
                    self.errorMessage = error.localizedDescription
                    DesktopPages.refresh()
                }
            }
        }
    }

    private func upload(localRelativePath: String) {
        guard let sftp,
              let localURL = FileStore.resolve(localRelativePath),
              !FileStore.isFolder(localURL),
              FileManager.default.fileExists(atPath: localURL.path) else {
            errorMessage = String(localized: "Local file not found.")
            DesktopPages.refresh()
            return
        }
        let fileName = localURL.lastPathComponent
        let remoteDest = Self.joinPath(currentPath, child: fileName)
        errorMessage = nil
        busyMessage = String(localized: "Uploading \(fileName)...")
        DesktopPages.refresh()

        let pathNow = currentPath
        Task { [weak self] in
            guard let self else { return }
            do {
                try await sftp.withFile(filePath: remoteDest, flags: [.write, .create, .truncate]) { file in
                    let handle = try FileHandle(forReadingFrom: localURL)
                    defer { try? handle.close() }
                    var offset: UInt64 = 0
                    while true {
                        let chunk = (try? handle.read(upToCount: 65_536)) ?? Data()
                        if chunk.isEmpty { break }
                        try await file.write(ByteBuffer(bytes: chunk), at: offset)
                        offset += UInt64(chunk.count)
                    }
                }
                let list = try await Self.fetchDirectory(sftp, at: pathNow)
                await MainActor.run {
                    self.entries = list
                    self.busyMessage = nil
                    DesktopModel.shared.showToast(String(localized: "Uploaded \(fileName)"))
                    DesktopPages.refresh()
                }
            } catch {
                await MainActor.run {
                    self.busyMessage = nil
                    self.errorMessage = error.localizedDescription
                    DesktopPages.refresh()
                }
            }
        }
    }

    private func createFolder(name: String) {
        guard let sftp else { return }
        let pathNow = currentPath
        let remoteDest = Self.joinPath(pathNow, child: name)
        errorMessage = nil
        busyMessage = String(localized: "Creating folder...")
        DesktopPages.refresh()

        Task { [weak self] in
            guard let self else { return }
            do {
                try await sftp.createDirectory(atPath: remoteDest)
                let list = try await Self.fetchDirectory(sftp, at: pathNow)
                await MainActor.run {
                    self.entries = list
                    self.busyMessage = nil
                    DesktopPages.refresh()
                }
            } catch {
                await MainActor.run {
                    self.busyMessage = nil
                    self.errorMessage = error.localizedDescription
                    DesktopPages.refresh()
                }
            }
        }
    }

    private func delete(remotePath: String, isDir: Bool) {
        guard let sftp else { return }
        let pathNow = currentPath
        errorMessage = nil
        busyMessage = String(localized: "Removing item...")
        DesktopPages.refresh()

        Task { [weak self] in
            guard let self else { return }
            do {
                if isDir {
                    try await sftp.rmdir(at: remotePath)
                } else {
                    try await sftp.remove(at: remotePath)
                }
                let list = try await Self.fetchDirectory(sftp, at: pathNow)
                await MainActor.run {
                    self.entries = list
                    self.busyMessage = nil
                    DesktopPages.refresh()
                }
            } catch {
                await MainActor.run {
                    self.busyMessage = nil
                    self.errorMessage = error.localizedDescription
                    DesktopPages.refresh()
                }
            }
        }
    }

    // MARK: Helpers

    private nonisolated static func fetchDirectory(_ sftp: SFTPClient, at path: String) async throws -> [Entry] {
        let names = try await sftp.listDirectory(atPath: path)
        let fmt = DateFormatter()
        fmt.dateStyle = .short
        fmt.timeStyle = .short
        var items: [Entry] = []
        for batch in names {
            for comp in batch.components {
                let name = comp.filename
                if name == "." || name == ".." { continue }
                let mode = comp.attributes.permissions ?? 0
                let isDir = ((mode & 0o170000) == 0o040000) || comp.longname.hasPrefix("d")
                let mod = comp.attributes.accessModificationTime.map { fmt.string(from: $0.modificationTime) } ?? ""
                items.append(Entry(
                    name: name,
                    path: joinPath(path, child: name),
                    size: comp.attributes.size ?? 0,
                    isDir: isDir,
                    modified: mod
                ))
            }
        }
        return items.sorted {
            if $0.isDir != $1.isDir { return $0.isDir && !$1.isDir }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private nonisolated static func joinPath(_ base: String, child: String) -> String {
        if base == "/" { return "/" + child }
        return base.hasSuffix("/") ? base + child : base + "/" + child
    }

    private nonisolated static func parentPath(of path: String) -> String {
        if path.isEmpty || path == "/" { return "/" }
        let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
        let parent = (trimmed as NSString).deletingLastPathComponent
        return parent.isEmpty ? "/" : parent
    }

    // MARK: UI State & HTML

    func state() -> [String: Any] {
        let profiles = TerminalSession.loadProfiles().map {
            ["host": $0.host, "port": $0.port, "user": $0.user, "label": $0.label]
        }
        let remoteList: [[String: Any]] = entries.map {
            ["name": $0.name, "path": $0.path, "size": $0.size, "isDir": $0.isDir, "modified": $0.modified]
        }
        let localList: [[String: Any]] = FileStore.items(in: "")
            .filter { !$0.isFolder }
            .prefix(40)
            .compactMap { item -> [String: Any]? in
                guard let rel = FileStore.relativePath(of: item.url) else { return nil }
                return ["name": item.url.lastPathComponent, "rel": rel, "size": item.size]
            }

        return [
            "connected": isConnected,
            "label": connectedLabel ?? "",
            "currentPath": currentPath,
            "lastHost": lastHost,
            "lastPort": lastPort,
            "lastUser": lastUser,
            "profiles": profiles,
            "entries": remoteList,
            "localFiles": localList,
            "busy": busyMessage ?? "",
            "error": errorMessage ?? "",
            "t": [
                "title": String(localized: "SFTP File Manager"),
                "subtitle": String(localized: "Transfer files securely over SSH with your computer or server."),
                "saved": String(localized: "Saved hosts"),
                "host": String(localized: "Host"),
                "port": String(localized: "Port"),
                "user": String(localized: "Username"),
                "pass": String(localized: "Password"),
                "connect": String(localized: "Connect"),
                "disconnect": String(localized: "Disconnect"),
                "up": String(localized: "Up"),
                "refresh": String(localized: "Refresh"),
                "newFolder": String(localized: "New folder"),
                "folderPh": String(localized: "Folder name..."),
                "create": String(localized: "Create"),
                "remoteEmpty": String(localized: "This remote folder is empty."),
                "open": String(localized: "Open"),
                "download": String(localized: "Download"),
                "delete": String(localized: "Delete"),
                "localTitle": String(localized: "Upload from iDesk Files"),
                "localEmpty": String(localized: "No files in iDesk Downloads to upload."),
                "upload": String(localized: "Upload"),
            ],
        ]
    }

    func html(bridgeName: String) -> String {
        let stateData = (try? JSONSerialization.data(withJSONObject: state())) ?? Data("{}".utf8)
        let s0 = String(decoding: stateData, as: UTF8.self)
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
        <title>SFTP</title>
        <style>
        :root { color-scheme: dark; }
        html { -webkit-text-size-adjust: 100%; text-size-adjust: 100%; }
        html, body { margin: 0; height: 100%; background: #1b1b1e; color: #eee; font: 13.5px -apple-system, sans-serif; }
        body { display: flex; flex-direction: column; }
        .bar { display: flex; align-items: center; gap: 8px; padding: 10px 14px; background: #232327; border-bottom: 1px solid #2f2f34; flex-wrap: wrap; }
        .badge { background: rgba(48,209,88,.18); color: #30d158; border: 1px solid rgba(48,209,88,.35); border-radius: 999px; padding: 3px 10px; font-size: 12px; font-weight: 600; }
        .path { flex: 1; min-width: 140px; font-family: ui-monospace, monospace; font-size: 12.5px; color: #bbb; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
        button { background: #2c2c31; color: #eee; border: 1px solid #3a3a40; border-radius: 7px; padding: 6px 11px; font: inherit; cursor: pointer; }
        button:hover { background: #36363c; }
        button.primary { background: #0a84ff; border-color: #0a84ff; color: #fff; font-weight: 600; }
        button.danger { color: #ff6961; }
        input { background: #2c2c31; color: #eee; border: 1px solid #3a3a40; border-radius: 7px; padding: 7px 10px; font: inherit; box-sizing: border-box; }
        .wrap { flex: 1; overflow-y: auto; padding: 16px; display: flex; flex-direction: column; gap: 12px; min-height: 0; }
        .card { max-width: 540px; width: 100%; margin: 20px auto; background: #232327; border: 1px solid #2f2f34; border-radius: 12px; padding: 18px; }
        .title { font-size: 17px; font-weight: 600; margin-bottom: 4px; }
        .sub { color: #999; font-size: 12.5px; margin-bottom: 14px; }
        .chips { display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 12px; }
        .chip { font-size: 12px; padding: 4px 10px; border-radius: 999px; }
        .grid2 { display: grid; grid-template-columns: 1fr 90px; gap: 8px; margin-bottom: 8px; }
        .stack { display: flex; flex-direction: column; gap: 8px; }
        .cols { flex: 1; display: grid; grid-template-columns: 1.5fr 1fr; gap: 12px; min-height: 0; }
        .pane { background: #232327; border: 1px solid #2f2f34; border-radius: 10px; display: flex; flex-direction: column; min-height: 0; overflow: hidden; }
        .pane-head { padding: 10px 12px; font-weight: 600; border-bottom: 1px solid #2f2f34; display: flex; align-items: center; justify-content: space-between; gap: 8px; }
        .list { flex: 1; overflow-y: auto; padding: 6px; display: flex; flex-direction: column; gap: 4px; }
        .row { display: flex; align-items: center; gap: 8px; padding: 7px 9px; border-radius: 7px; background: rgba(255,255,255,.03); }
        .row:hover { background: rgba(255,255,255,.07); }
        .name { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
        .meta { color: #8e8e93; font-size: 11.5px; font-variant-numeric: tabular-nums; }
        .notice { padding: 8px 12px; border-radius: 8px; font-size: 12.5px; }
        .notice.busy { background: rgba(10,132,255,.15); color: #7cc0ff; border: 1px solid rgba(10,132,255,.3); }
        .notice.err { background: rgba(255,69,58,.15); color: #ff9f9a; border: 1px solid rgba(255,69,58,.35); }
        .dim { color: #8e8e93; padding: 14px 10px; text-align: center; }
        @media (max-width: 680px) { .cols { grid-template-columns: 1fr; } }
        </style>
        <script>const S0 = \(s0), BRIDGE = '\(bridgeName)';</script>
        </head><body>
        <div id="top" class="bar" style="display:none">
          <span id="badge" class="badge"></span>
          <span id="path" class="path"></span>
          <button id="bUp" onclick="send('up','')"></button>
          <button id="bRef" onclick="send('refresh','')"></button>
          <button id="bMk" onclick="toggleMk()"></button>
          <button class="danger" id="bDisc" onclick="send('disconnect','')"></button>
        </div>
        <div id="mkBar" class="bar" style="display:none">
          <input id="mkName" style="flex:1" placeholder="">
          <button id="mkGo" class="primary" onclick="doMkdir()"></button>
        </div>
        <div class="wrap">
          <div id="busyBox" class="notice busy" style="display:none"></div>
          <div id="errBox" class="notice err" style="display:none"></div>
          <div id="loginView" class="card" style="display:none">
            <div id="lTitle" class="title"></div>
            <div id="lSub" class="sub"></div>
            <div id="savedWrap" style="display:none">
              <div id="savedLbl" style="font-size:12px;color:#999;margin-bottom:6px"></div>
              <div id="chips" class="chips"></div>
            </div>
            <div class="stack">
              <div class="grid2">
                <input id="fHost" type="text">
                <input id="fPort" type="number" value="22">
              </div>
              <input id="fUser" type="text">
              <input id="fPass" type="password">
              <button id="bConn" class="primary" onclick="doConnect()"></button>
            </div>
          </div>
          <div id="browserView" class="cols" style="display:none">
            <div class="pane">
              <div class="pane-head"><span id="rHead"></span></div>
              <div id="remoteList" class="list"></div>
            </div>
            <div class="pane">
              <div class="pane-head"><span id="lHead"></span></div>
              <div id="localList" class="list"></div>
            </div>
          </div>
        </div>
        <script>\(Self.script)</script>
        </body></html>
        """
    }

    private static let script = #"""
    let S = S0, initFilled = false;
    function send(a, v) { window.webkit.messageHandlers[BRIDGE].postMessage({ action: a, value: v === undefined ? '' : String(v) }); }
    function esc(s) { const d = document.createElement('div'); d.textContent = s == null ? '' : String(s); return d.innerHTML; }
    function fmtSize(n) {
      if (n < 1024) return n + ' B';
      if (n < 1048576) return (n / 1024).toFixed(1) + ' KB';
      return (n / 1048576).toFixed(1) + ' MB';
    }
    function pickProfile(i) {
      const p = (S.profiles || [])[i]; if (!p) return;
      document.getElementById('fHost').value = p.host || '';
      document.getElementById('fPort').value = p.port || 22;
      document.getElementById('fUser').value = p.user || '';
      document.getElementById('fPass').focus();
    }
    function doConnect() {
      send('connect', JSON.stringify({
        host: document.getElementById('fHost').value,
        port: document.getElementById('fPort').value || '22',
        user: document.getElementById('fUser').value,
        password: document.getElementById('fPass').value
      }));
      document.getElementById('fPass').value = '';
    }
    function toggleMk() {
      const bar = document.getElementById('mkBar');
      const show = bar.style.display === 'none';
      bar.style.display = show ? 'flex' : 'none';
      if (show) document.getElementById('mkName').focus();
    }
    function doMkdir() {
      const inp = document.getElementById('mkName');
      const name = inp.value.trim(); if (!name) return;
      inp.value = '';
      document.getElementById('mkBar').style.display = 'none';
      send('mkdir', name);
    }
    function openRemote(i) { const e = (S.entries || [])[i]; if (e) send(e.isDir ? 'open' : 'download', e.path); }
    function delRemote(i) { const e = (S.entries || [])[i]; if (e) send('delete', JSON.stringify({ path: e.path, isDir: e.isDir })); }
    function ulLocal(i) { const f = (S.localFiles || [])[i]; if (f) send('upload', f.rel); }
    function render(next) {
      S = next;
      const t = S.t || {};
      const busy = document.getElementById('busyBox'), err = document.getElementById('errBox');
      busy.style.display = S.busy ? 'block' : 'none'; busy.textContent = S.busy || '';
      err.style.display = S.error ? 'block' : 'none'; err.textContent = S.error || '';
      const top = document.getElementById('top'), login = document.getElementById('loginView'), browser = document.getElementById('browserView');
      if (!S.connected) {
        top.style.display = 'none'; browser.style.display = 'none'; login.style.display = 'block';
        document.getElementById('mkBar').style.display = 'none';
        document.getElementById('lTitle').textContent = t.title || 'SFTP';
        document.getElementById('lSub').textContent = t.subtitle || '';
        document.getElementById('savedLbl').textContent = t.saved || '';
        document.getElementById('fHost').placeholder = t.host || 'Host';
        document.getElementById('fPort').placeholder = t.port || 'Port';
        document.getElementById('fUser').placeholder = t.user || 'Username';
        document.getElementById('fPass').placeholder = t.pass || 'Password';
        document.getElementById('bConn').textContent = t.connect || 'Connect';
        if (!initFilled) {
          initFilled = true;
          document.getElementById('fHost').value = S.lastHost || '';
          document.getElementById('fPort').value = S.lastPort || 22;
          document.getElementById('fUser').value = S.lastUser || '';
        }
        const ps = S.profiles || [];
        document.getElementById('savedWrap').style.display = ps.length ? 'block' : 'none';
        document.getElementById('chips').innerHTML = ps.map((p, i) => `<button class="chip" onclick="pickProfile(${i})">${esc(p.label)}</button>`).join('');
        return;
      }
      login.style.display = 'none'; top.style.display = 'flex'; browser.style.display = 'grid';
      document.getElementById('badge').textContent = S.label || 'SFTP';
      document.getElementById('path').textContent = S.currentPath || '/';
      document.getElementById('bUp').textContent = t.up || 'Up';
      document.getElementById('bRef').textContent = t.refresh || 'Refresh';
      document.getElementById('bMk').textContent = t.newFolder || 'New folder';
      document.getElementById('bDisc').textContent = t.disconnect || 'Disconnect';
      document.getElementById('mkName').placeholder = t.folderPh || '';
      document.getElementById('mkGo').textContent = t.create || 'Create';
      document.getElementById('rHead').textContent = S.currentPath || '/';
      document.getElementById('lHead').textContent = t.localTitle || 'iDesk Files';
      const es = S.entries || [];
      document.getElementById('remoteList').innerHTML = es.length ? es.map((e, i) =>
        `<div class="row">`
        + `<span class="name">${e.isDir ? '[D] ' : ''}${esc(e.name)}</span>`
        + `<span class="meta">${e.isDir ? '' : fmtSize(e.size || 0)}</span>`
        + `<button onclick="openRemote(${i})">${esc(e.isDir ? (t.open || 'Open') : (t.download || 'Download'))}</button>`
        + `<button class="danger" onclick="delRemote(${i})">${esc(t.delete || 'Delete')}</button>`
        + `</div>`).join('') : `<div class="dim">${esc(t.remoteEmpty || '')}</div>`;
      const ls = S.localFiles || [];
      document.getElementById('localList').innerHTML = ls.length ? ls.map((f, i) =>
        `<div class="row">`
        + `<span class="name">${esc(f.name)}</span>`
        + `<span class="meta">${fmtSize(f.size || 0)}</span>`
        + `<button class="primary" onclick="ulLocal(${i})">${esc(t.upload || 'Upload')}</button>`
        + `</div>`).join('') : `<div class="dim">${esc(t.localEmpty || '')}</div>`;
    }
    render(S0);
    """#
}
