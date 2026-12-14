import UIKit
import WebKit

/// Downloads and screenshots, kept in Documents/Downloads and listed by the Files page ("idesk://files"),
/// which is an ordinary web window showing a page iDesk writes, so clicking, scrolling and typing work as in any page.
enum FileStore {
    static let filesURL = URL(string: "idesk://files")!
    private static let pageName = ".iDesk-files.html"

    /// A file in Files saved with an older path: the app's data folder gets a new name when iDesk is reinstalled or
    /// updated (zContainer repackages it too), so a file URL kept with the session points to the same file under the
    /// current Downloads or Linux folder.
    static func current(_ url: URL) -> URL {
        guard url.isFileURL else { return url }
        let path = url.standardizedFileURL.path
        guard !FileManager.default.fileExists(atPath: path) else { return url }
        if let range = path.range(of: "/Documents/Downloads/") {
            return downloads.appendingPathComponent(String(path[range.upperBound...]))
        }
        return url
    }

    static let linuxName = "Linux"
    static var linuxRoot: URL? { nil }

    /// The "iPhone" location: a folder of the iPhone's Files app (On My iPhone, iCloud Drive, a USB drive), picked
    /// once on the iPhone and used in place, so the desktop works on the same files as the iPhone.
    static let phoneName = "iPhone"
    private static let phoneBookmarkKey = "iDesk.phoneFolder"
    private static var phoneURL: URL?
    static var phoneRoot: URL? {
        if phoneURL == nil, let data = UserDefaults.standard.data(forKey: phoneBookmarkKey) {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else { return nil }
            _ = url.startAccessingSecurityScopedResource()
            if stale, let fresh = try? url.bookmarkData() { UserDefaults.standard.set(fresh, forKey: phoneBookmarkKey) }
            phoneURL = url
        }
        return phoneURL.flatMap { isFolder($0) ? $0 : nil }
    }

    /// Asks on the iPhone for the folder to show as "iPhone" in Files (again to pick another one).
    static func linkPhoneFolder() {
        let model = DesktopModel.shared
        model.showToast(String(localized: "Choose a folder on the iPhone, such as On My iPhone or iCloud Drive."))
        DocumentPicker.present(folder: true) { urls in
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            guard let data = try? url.bookmarkData() else {
                if scoped { url.stopAccessingSecurityScopedResource() }
                model.showToast(String(localized: "iDesk could not keep access to that folder."))
                return
            }
            if let old = phoneURL, old != url { old.stopAccessingSecurityScopedResource() }
            UserDefaults.standard.set(data, forKey: phoneBookmarkKey)
            phoneURL = url
            model.refreshFilesPages()
            model.showToast(String(localized: "“\(url.lastPathComponent)” is in Files as iPhone."))
        }
    }

    /// The locations shown beside Files' own folder (Downloads): Linux and the iPhone folder, when there.
    static var mounts: [(name: String, url: URL)] {
        var list: [(name: String, url: URL)] = []
        if let linux = linuxRoot { list.append((linuxName, linux.standardizedFileURL.resolvingSymlinksInPath())) }
        if let phone = phoneRoot { list.append((phoneName, phone.standardizedFileURL.resolvingSymlinksInPath())) }
        return list
    }

    /// The directory a web window may read when showing this file: the root that contains it
    /// (Files' Downloads, Linux or the iPhone folder), nil for anywhere else.
    static func readAccessRoot(for url: URL) -> URL? {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        let dl = downloads.standardizedFileURL.resolvingSymlinksInPath().path
        if path == dl || path.hasPrefix(dl + "/") { return downloads }
        return mounts.first { path == $0.url.path || path.hasPrefix($0.url.path + "/") }?.url
    }

    static var downloads: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// "idesk://files", or the page iDesk writes for it. A file opened from Files (a downloaded web page) is not:
    /// it must not get the Files buttons (delete, share).
    static func isFilesPage(_ url: URL) -> Bool {
        if url.scheme == filesURL.scheme { return url.host == filesURL.host }
        guard url.isFileURL else { return false }
        return url.standardizedFileURL.path == downloads.appendingPathComponent(pageName).standardizedFileURL.path
    }

    /// A name that is not taken yet: "file.pdf", "file 2.pdf", etc.
    static func uniqueURL(in folder: URL, name: String) -> URL {
        let clean = name.replacingOccurrences(of: "/", with: "-")
        let base = (clean as NSString).deletingPathExtension, ext = (clean as NSString).pathExtension
        var url = folder.appendingPathComponent(clean.isEmpty ? "download" : clean)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }

    // MARK: Paths

    /// A path inside Files ("Photos/trip.jpg", "Linux/etc/apk"), as a file URL, inside its root.
    static func resolve(_ relative: String) -> URL? {
        let parts = relative.split(separator: "/").map(String.init)
        guard !parts.contains(where: { $0 == ".." || $0 == "." }) else { return nil }
        if let root = mounts.first(where: { $0.name == parts.first })?.url {
            let url = parts.dropFirst().reduce(root) { $0.appendingPathComponent($1) }.standardizedFileURL.resolvingSymlinksInPath()
            return url.path == root.path || url.path.hasPrefix(root.path + "/") ? url : nil
        }
        let root = downloads.standardizedFileURL.resolvingSymlinksInPath().path
        let url = parts.reduce(downloads) { $0.appendingPathComponent($1) }.standardizedFileURL.resolvingSymlinksInPath()
        return url.path == root || url.path.hasPrefix(root + "/") ? url : nil
    }

    /// The path of a file inside Files ("Photos/trip.jpg", "Linux/etc/apk"), or nil when it is not in Files.
    static func relativePath(of url: URL) -> String? {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        if let m = mounts.first(where: { path == $0.url.path || path.hasPrefix($0.url.path + "/") }) {
            return m.name + String(path.dropFirst(m.url.path.count))
        }
        let root = downloads.standardizedFileURL.resolvingSymlinksInPath().path
        guard path.hasPrefix(root + "/") else { return nil }
        return String(path.dropFirst(root.count + 1))
    }

    static func isFolder(_ url: URL) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &dir) && dir.boolValue
    }

    struct Item {
        let url: URL
        let size: Int
        let date: Date
        let isFolder: Bool
    }

    /// What is in a folder of Files (not the hidden page file), newest first. The Files root
    /// also lists "Linux": the whole Alpine filesystem, when the local shell has booted once.
    static func items(in folder: String = "") -> [Item] {
        guard let dir = resolve(folder) else { return [] }
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys,
                                                                 options: [.skipsHiddenFiles])) ?? []
        var list = urls.map { url in
            let v = try? url.resourceValues(forKeys: Set(keys))
            return Item(url: url, size: v?.fileSize ?? 0, date: v?.contentModificationDate ?? .distantPast,
                        isFolder: v?.isDirectory == true)
        }
        .sorted { $0.date > $1.date }
        if folder.isEmpty {
            for m in mounts {
                let v = try? m.url.resourceValues(forKeys: [.contentModificationDateKey])
                list.append(Item(url: m.url, size: 0, date: v?.contentModificationDate ?? .now, isFolder: true))
            }
        }
        return list
    }

    // MARK: Changes

    /// Files from the iPhone's Files app, a USB drive or iCloud Drive: picked on the iPhone (iOS only shows its file
    /// picker there), then copied into the folder shown.
    static func importFromPhone(into folder: String = "") {
        let model = DesktopModel.shared
        let target = resolve(folder) ?? downloads
        model.showToast(String(localized: "Choose the files on the iPhone."))
        DocumentPicker.present { urls in
            var count = 0
            for source in urls {
                let scoped = source.startAccessingSecurityScopedResource()
                defer { if scoped { source.stopAccessingSecurityScopedResource() } }
                let url = uniqueURL(in: target, name: source.lastPathComponent)
                if (try? FileManager.default.moveItem(at: source, to: url)) != nil
                    || (try? FileManager.default.copyItem(at: source, to: url)) != nil { count += 1 }
            }
            model.refreshFilesPages()
            model.showToast(count == urls.count
                            ? String(localized: "Imported \(count) files into Files.")
                            : String(localized: "Imported \(count) of \(urls.count) files; the others could not be read."))
        }
    }

    /// A name a user typed for a file or folder: no slashes, not empty, not hidden.
    static func cleanName(_ name: String) -> String? {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
        guard !t.isEmpty, !t.hasPrefix("."), t.count <= 200 else { return nil }
        return t
    }

    /// Paths cut with "Cut", moved by "Paste here".
    static var clipboard: [String] = []

    // MARK: The page

    /// Writes the Files page (the same for every folder: iDesk sends what to show) and returns its address.
    static func writeFilesPage() -> URL {
        let page = downloads.appendingPathComponent(pageName)
        try? html().write(to: page, atomically: true, encoding: .utf8)
        return page
    }

    struct ScannedFile {
        let url: URL
        let name: String
        let path: String
        let encodedPath: String
        let ext: String
        let folder: String
        let bytes: Int64
        let sizeText: String
        let date: TimeInterval
    }

    static let sizeFormatter = ByteCountFormatter()
    static let fileSizeFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()

    static func scanFiles(extensions: Set<String>, limit: Int = 400) -> [ScannedFile] {
        let fm = FileManager.default
        let root = downloads.standardizedFileURL
        guard let en = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var found: [ScannedFile] = []
        for case let url as URL in en {
            let std = url.standardizedFileURL
            if std.lastPathComponent == linuxName {
                en.skipDescendants()
                continue
            }
            guard let vals = try? std.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]),
                  vals.isDirectory != true else { continue }
            let ext = std.pathExtension.lowercased()
            guard extensions.contains(ext),
                  let rel = relativePath(of: std),
                  !rel.hasPrefix(linuxName + "/") else { continue }
            let encoded = rel.split(separator: "/").map {
                String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0)
            }.joined(separator: "/")
            let folder = (rel as NSString).deletingLastPathComponent
            let bytes = Int64(vals.fileSize ?? 0)
            found.append(ScannedFile(
                url: std,
                name: std.lastPathComponent,
                path: rel,
                encodedPath: encoded,
                ext: ext,
                folder: folder.isEmpty ? String(localized: "Downloads") : folder,
                bytes: bytes,
                sizeText: fileSizeFormatter.string(fromByteCount: bytes),
                date: (vals.contentModificationDate ?? .distantPast).timeIntervalSince1970
            ))
            if found.count >= limit { break }
        }
        return found.sorted { $0.date > $1.date }
    }
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    /// What a Files window shows: its folder's items, what was cut, downloads in progress (JSON for render()).
    static func state(folder: String) -> String {
        let sftp = SFTPStore.shared
        let isSftp = SFTPStore.isSftpFolder(folder)
        let sftpMeta: [String: Any] = [
            "connected": sftp.isConnected,
            "connecting": sftp.isConnecting,
            "host": sftp.host,
            "port": sftp.port,
            "user": sftp.username,
            "path": sftp.currentRemotePath,
            "error": sftp.statusError ?? "",
        ]
        let items: [[String: Any]]
        if isSftp {
            items = sftp.isConnected ? sftp.items.map { item in
                [
                    "name": item.name,
                    "path": SFTPStore.mountPrefix + item.remotePath,
                    "remotePath": item.remotePath,
                    "dir": item.isDir,
                    "bytes": item.size,
                    "date": item.modified.timeIntervalSince1970 * 1000,
                    "meta": item.isDir
                        ? dateFormatter.string(from: item.modified)
                        : sizeFormatter.string(fromByteCount: item.size) + " · " + dateFormatter.string(from: item.modified),
                    "ext": (item.name as NSString).pathExtension.lowercased(),
                    "sftp": true,
                ]
            } : []
        } else {
            let roots = folder.isEmpty ? mounts : []
            items = Self.items(in: folder).map { item in
                let mount = roots.first { $0.url.path == item.url.standardizedFileURL.resolvingSymlinksInPath().path }?.name
                let isRoot = mount != nil
                let name = mount ?? item.url.lastPathComponent
                let path = folder.isEmpty ? name : folder + "/" + name
                return [
                    "name": name, "path": path, "dir": item.isFolder,
                    "bytes": item.size, "date": item.date.timeIntervalSince1970 * 1000,
                    "meta": item.isFolder ? dateFormatter.string(from: item.date)
                        : sizeFormatter.string(fromByteCount: Int64(item.size)) + " · " + dateFormatter.string(from: item.date),
                    "ext": item.url.pathExtension.lowercased(),
                    "linux": mount == linuxName,
                    "phone": mount == phoneName,
                    "ipa": !isRoot && item.url.pathExtension.lowercased() == "ipa",
                    "zip": !isRoot && item.url.pathExtension.lowercased() == "zip",
                    "origin": Trash.isInside(folder) ? (Trash.origin(of: item.url.lastPathComponent) ?? "") : "",
                ]
            }
        }
        let state: [String: Any] = [
            "folder": folder, "items": items, "cut": clipboard.count,
            "trash": !isSftp && Trash.isInside(folder), "trashCount": Trash.count,
            "hasLinux": linuxRoot != nil,
            "hasPhone": phoneRoot != nil,
            "isSftp": isSftp,
            "sftp": sftpMeta,
            "downloads": Downloads.shared.active.map { ["name": $0.name, "percent": $0.percent] },
        ]
        let data = (try? JSONSerialization.data(withJSONObject: state)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// The SF Symbol of a file's desktop shortcut.
    static func iconSymbol(for ext: String) -> String {
        switch QuickLook.kind(of: URL(fileURLWithPath: "f." + ext)) {
        case .image: return "photo.fill"
        case .pdf: return "doc.richtext.fill"
        case .media: return ["mp3", "m4a", "wav", "aac", "aiff", "caf"].contains(ext.lowercased()) ? "music.note" : "film.fill"
        case .text: return "doc.text.fill"
        case .other: return ext.lowercased() == "ipa" ? "shippingbox.fill" : ext.lowercased() == "zip" ? "doc.zipper" : "doc.fill"
        }
    }

    private static func html() -> String {
        let strings: [String: String] = [
            "title": String(localized: "Files"),
            "sub": String(localized: "Double-click to open. Select a file and press Space for a quick look, or drag it to the desktop."),
            "import": String(localized: "Import…"),
            "phone": Device.words(String(localized: "iPhone")),
            "linkPhone": Device.words(String(localized: "Show an iPhone folder…")), "newFolder": String(localized: "New folder"),
            "newFile": String(localized: "New text file"), "fileName": String(localized: "File name"),
            "untitled": String(localized: "Untitled.txt"), "extract": String(localized: "Extract"),
            "search": String(localized: "Search in this folder"),
            "sortName": String(localized: "Name"), "sortDate": String(localized: "Date"), "sortSize": String(localized: "Size"),
            "install": String(localized: "Install"), "share": String(localized: "Save to iPhone…"),
            "rename": String(localized: "Rename"), "delete": String(localized: "Delete"),
            "confirm": String(localized: "Click again to delete"),
            "cut": String(localized: "Cut"), "paste": String(localized: "Paste here"),
            "selected": String(localized: "selected"),
            "clear": String(localized: "Clear"),
            "empty": String(localized: "Nothing here yet. Files you download and screenshots appear here; Import… adds files from the iPhone."),
            "noMatch": String(localized: "No files match."),
            "folderName": String(localized: "Folder name"), "downloading": String(localized: "Downloading"),
            "sftp": String(localized: "SFTP Server"),
            "sftpConnect": String(localized: "Connect"),
            "sftpConnecting": String(localized: "Connecting…"),
            "sftpDisconnect": String(localized: "Disconnect"),
            "sftpUpload": String(localized: "Upload…"),
            "sftpDownload": String(localized: "Download"),
            "sftpTofuNote": String(localized: "SSH host keys are verified using Trust-On-First-Use (TOFU)."),
            "trash": String(localized: "Trash"), "emptyTrash": String(localized: "Empty Trash"),
            "restore": String(localized: "Put back"), "deleteForever": String(localized: "Delete for good"),
            "trashEmpty": String(localized: "The Trash is empty."), "from": String(localized: "From"),
            "compress": String(localized: "Compress"), "inContents": String(localized: "Found inside files"),
            "trashSub": String(localized: "Deleted files stay here until you empty the Trash. Put back returns them where they were."),
            "favorites": String(localized: "Favorites"), "locations": String(localized: "Locations"),
            "itemsWord": String(localized: "items"),
        ]
        let t = String(decoding: (try? JSONSerialization.data(withJSONObject: strings)) ?? Data("{}".utf8), as: UTF8.self)
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <title>\((strings["title"] ?? "").htmlEscaped)</title>
        <style>\(css)</style>
        <script>const T = \(t); const BRIDGE = '\(FilesBridge.messageName)';</script>
        <script>\(script)</script>
        </head><body><div id="root"></div></body></html>
        """
    }

    private static let css = #"""
    :root { color-scheme: dark; }
    * { box-sizing: border-box; }
    html, body { height: 100%; }
    body { margin: 0; display: flex; background: #1e1e1e; color: #f5f5f7; font: 13px -apple-system, BlinkMacSystemFont, sans-serif;
           overflow: hidden; user-select: none; -webkit-user-select: none; }
    #root { display: flex; flex: 1; min-width: 0; }
    #side { width: 184px; flex: 0 0 184px; background: #272729; border-right: 1px solid #000000;
            padding: 50px 10px 12px; overflow-y: auto; }
    #side .cap { font-size: 11px; font-weight: 600; color: #7c7c80; margin: 12px 8px 4px; }
    #side .cap:first-child { margin-top: 2px; }
    #side .loc { display: flex; align-items: center; gap: 8px; height: 28px; padding: 0 8px; border-radius: 6px;
                 color: #e5e5ea; font-size: 13px; cursor: pointer; margin-bottom: 1px; }
    #side .loc:hover { background: rgba(255,255,255,.06); }
    #side .loc.on { background: rgba(255,255,255,.10); color: #fff; font-weight: 500; }
    #side .loc .ic { width: 16px; height: 16px; flex: none; display: inline-flex; align-items: center; justify-content: center; color: #38a3ff; }
    #side .loc .ic svg { width: 15px; height: 15px; stroke: currentColor; fill: none; stroke-width: 1.8; stroke-linecap: round; stroke-linejoin: round; }
    #side .loc .n { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    #side .loc .cnt { color: rgba(255,255,255,.55); font-size: 11px; background: rgba(255,255,255,.1); padding: 1px 6px; border-radius: 9px; }
    #right { flex: 1; min-width: 0; display: flex; flex-direction: column; background: #1e1e1e; }
    #toolbar { height: 52px; flex: none; display: flex; align-items: center; gap: 4px; padding: 0 14px 0 12px;
               background: #1e1e1e; }
    .navbtn, .tbtn { width: 30px; height: 28px; padding: 0; border-radius: 6px; background: transparent; color: #d1d1d6;
                     display: inline-flex; align-items: center; justify-content: center; border: 0; cursor: pointer; box-shadow: none; gap: 2px; }
    .navbtn:hover:not(:disabled), .tbtn:hover:not(:disabled) { background: rgba(255,255,255,.09); color: #fff; }
    .tbtn.on { background: rgba(255,255,255,.12); color: #fff; }
    .navbtn:disabled { opacity: .28; cursor: default; }
    .navbtn svg, .tbtn svg { width: 15px; height: 15px; stroke: currentColor; fill: none; stroke-width: 1.75; stroke-linecap: round; stroke-linejoin: round; }
    .sort-tag { font-size: 9.5px; font-weight: 600; color: rgba(255,255,255,.65); text-transform: uppercase; letter-spacing: .02em; }
    .ftitle { font-size: 15px; font-weight: 700; color: #f5f5f7; white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
              max-width: 220px; margin-left: 4px; }
    .grow { flex: 1; min-width: 0; }
    .searchwrap { position: relative; width: 154px; flex: none; }
    .searchwrap svg { position: absolute; left: 8px; top: 50%; transform: translateY(-50%); width: 12px; height: 12px;
                      stroke: rgba(255,255,255,.5); fill: none; stroke-width: 2; pointer-events: none; }
    #q { width: 100%; height: 26px; background: #2c2c2e; color: #f5f5f7; border: 0.5px solid rgba(255,255,255,.14);
         border-radius: 7px; padding: 0 22px 0 25px; font: inherit; font-size: 12.5px; outline: none; }
    #q:focus { border-color: #1668dc; }
    .sclear { position: absolute; right: 4px; top: 50%; transform: translateY(-50%); width: 16px; height: 16px; padding: 0;
              border-radius: 8px; background: rgba(255,255,255,.14); color: rgba(255,255,255,.8); font-size: 11px;
              line-height: 1; box-shadow: none; display: inline-flex; align-items: center; justify-content: center; }
    button { background: #555559; color: #f5f5f7; border: 0; border-radius: 5px; height: 24px; padding: 0 10px;
             font: inherit; font-size: 12px; font-weight: 450; white-space: nowrap; cursor: pointer;
             box-shadow: inset 0 .5px 0 rgba(255,255,255,.15); }
    button:hover { background: #626266; }
    button.primary { background: #1668dc; color: #fff; box-shadow: inset 0 .5px 0 rgba(255,255,255,.22); }
    button.primary:hover { background: #2277ef; }
    .danger { color: #ff6961; }
    .seg { display: inline-flex; gap: 1px; background: rgba(255,255,255,.07); border: .5px solid rgba(255,255,255,.09);
           border-radius: 6px; padding: 2px; flex: none; }
    .seg button { background: transparent; color: rgba(255,255,255,.72); height: 20px; padding: 0 7px; border-radius: 4.5px;
                  box-shadow: none; display: inline-flex; align-items: center; justify-content: center; }
    .seg button svg { width: 13px; height: 13px; stroke: currentColor; fill: none; stroke-width: 1.8; }
    .seg button:hover { background: rgba(255,255,255,.07); color: #fff; }
    .seg button.on { background: #5b5b60; color: #fff; font-weight: 500;
                     box-shadow: inset 0 .5px 0 rgba(255,255,255,.24), 0 1px 2px rgba(0,0,0,.45); }
    #content { flex: 1; min-height: 0; overflow-y: auto; display: flex; flex-direction: column; }
    .subbar { padding: 8px 14px 0; }
    .selbar { display: flex; align-items: center; gap: 8px; background: rgba(10,132,255,.15);
              border: 1px solid rgba(10,132,255,.28); border-radius: 7px; padding: 6px 10px; margin-bottom: 8px; font-size: 12.5px; }
    .dl { background: rgba(255,255,255,.05); border: 1px solid rgba(255,255,255,.08); border-radius: 7px;
          padding: 7px 10px; margin-bottom: 8px; font-size: 12.5px; }
    .dl .track { height: 4px; background: rgba(255,255,255,.12); border-radius: 2px; margin-top: 5px; overflow: hidden; }
    .dl .fill { height: 100%; background: #0a84ff; }
    .trashnote { padding: 8px 14px; font-size: 12px; color: rgba(255,255,255,.55); background: rgba(255,255,255,.03);
                 border-bottom: 1px solid rgba(255,255,255,.06); display: flex; align-items: center; gap: 10px; }
    /* Finder List View */
    table { width: 100%; border-collapse: collapse; }
    thead th { position: sticky; top: 0; background: #222224; border-bottom: 1px solid rgba(255,255,255,.09);
               color: rgba(255,255,255,.55); font-size: 11px; font-weight: 600; text-align: left; height: 24px;
               padding: 0 8px; z-index: 2; }
    tbody tr { height: 32px; }
    tbody tr:nth-child(even) td { background: rgba(255,255,255,.024); }
    tbody tr:hover td { background: rgba(255,255,255,.055); }
    tbody tr.sel td { background: #0058d0 !important; color: #fff; }
    tbody tr.sel .meta { color: rgba(255,255,255,.78); }
    td { padding: 3px 8px; vertical-align: middle; border: 0; }
    .check { width: 28px; text-align: center; }
    .box { display: inline-block; width: 15px; height: 15px; border: 1.5px solid rgba(255,255,255,.32); border-radius: 4px;
           vertical-align: middle; opacity: 0; transition: opacity .1s; }
    tr:hover .box, .gitem:hover .box, .box.on { opacity: 1; }
    .box.on { background: #0a84ff; border-color: #0a84ff; position: relative; }
    .box.on::after { content: ''; position: absolute; left: 4px; top: 1px; width: 4px; height: 8px; border: solid #fff;
                     border-width: 0 1.8px 1.8px 0; transform: rotate(45deg); }
    .icon { width: 26px; text-align: center; }
    .name { color: #f5f5f7; font-weight: 450; font-size: 13px; overflow-wrap: anywhere; }
    .name.dir { font-weight: 500; }
    .meta { color: rgba(255,255,255,.48); font-size: 12px; white-space: nowrap; }
    .actions { text-align: right; white-space: nowrap; width: 1%; }
    .actions button { height: 21px; padding: 0 8px; font-size: 11.5px; margin-left: 4px; opacity: 0; }
    tr:hover .actions button, tr.sel .actions button { opacity: 1; }
    tr.sel .actions button { background: rgba(255,255,255,.18); color: #fff; box-shadow: none; }
    tr.sel .actions button.danger { color: #ffd0cc; }
    /* Finder Icon Grid View (macOS Sequoia) */
    .fgrid { display: grid; grid-template-columns: repeat(auto-fill, minmax(112px, 1fr)); gap: 14px 12px; padding: 12px 22px; }
    .gitem { position: relative; display: flex; flex-direction: column; align-items: center; padding: 6px; border-radius: 8px; cursor: default; }
    .gitem:hover { background: rgba(255,255,255,.04); }
    .gitem .gcheck { position: absolute; top: 6px; left: 6px; }
    .gitem .gic { width: 72px; height: 64px; display: flex; align-items: center; justify-content: center; border-radius: 6px; margin-bottom: 5px; }
    .gitem.sel .gic { background: rgba(255,255,255,.11); box-shadow: none; }
    .gitem .gname { font-size: 12px; font-weight: 500; text-align: center; line-height: 1.25; padding: 2px 6px; border-radius: 4px;
                    color: #f5f5f7; overflow-wrap: anywhere; max-width: 100%; }
    .gitem.sel .gname { background: #1668dc; color: #fff; }
    .empty { color: rgba(255,255,255,.5); margin-top: 56px; text-align: center; padding: 0 24px; }
    .empty .big { margin-bottom: 12px; opacity: .75; }
    .empty .sub { margin: 6px auto 0; max-width: 420px; font-size: 12.5px; color: rgba(255,255,255,.42); }
    h3.found { font-size: 12px; color: rgba(255,255,255,.55); margin: 16px 12px 6px; font-weight: 600; }
    /* Finder Path & Status Bar */
    #statusbar { height: 24px; flex: none; display: flex; align-items: center; justify-content: space-between; gap: 12px;
                 padding: 0 12px; background: #1b1b1d; border-top: 1px solid rgba(255,255,255,.08); font-size: 11.5px; color: rgba(255,255,255,.62); }
    .crumbs { display: flex; align-items: center; gap: 4px; min-width: 0; overflow: hidden; }
    .crumbs a { display: inline-flex; align-items: center; gap: 4px; color: rgba(255,255,255,.82); cursor: pointer;
                text-decoration: none; padding: 1px 4px; border-radius: 4px; white-space: nowrap; }
    .crumbs a:hover { background: rgba(255,255,255,.08); color: #fff; }
    .crumbs span.sep { color: rgba(255,255,255,.35); }
    input#edit { background: #1a1a1c; color: #f5f5f7; border: 1.5px solid #0a84ff; border-radius: 5px; padding: 3px 7px;
                 font: inherit; font-size: 12.5px; width: 100%; max-width: 280px; outline: none; }
    .sftp-card { max-width: 420px; margin: 36px auto; padding: 20px; background: rgba(255,255,255,.04);
                 border: 1px solid rgba(255,255,255,.1); border-radius: 12px; }
    .sftp-card h2 { margin: 0 0 12px; font-size: 16px; color: #fff; }
    .sftp-row { display: flex; gap: 8px; margin-bottom: 10px; }
    .sftp-card input { width: 100%; height: 32px; background: #1b1b1e; color: #f5f5f7; border: 1px solid rgba(255,255,255,.14);
                       border-radius: 7px; padding: 0 10px; font: inherit; font-size: 13px; outline: none; }
    .sftp-card input:focus { border-color: #1668dc; }
    .sftp-err { color: #ff6961; font-size: 12px; margin: 8px 0 0; }
    .sftp-note { color: rgba(255,255,255,.45); font-size: 11.5px; margin: 10px 0 0; }
    @media (max-width: 680px) {
      #side { width: 146px; flex-basis: 146px; }
      .searchwrap { width: 118px; }
      .ftitle { display: none; }
    }
    """#

    private static let script = #"""
    let S = { folder: '', items: [], cut: 0, downloads: [] };
    let sort = 'date', viewMode = 'grid', query = '', searchOpen = false, checked = new Set(), selected = null, editing = null, armed = null;
    let navHist = [''], navIdx = 0;
    try { sort = localStorage.getItem('sort') || 'date'; } catch (_) {}
    try { viewMode = localStorage.getItem('view') || 'grid'; } catch (_) {}
    function post(action, extra) { window.webkit.messageHandlers[BRIDGE].postMessage(Object.assign({ action: action }, extra || {})); }
    function esc(s) { return String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])); }
    function folderSvg(size) {
      return `<svg width="${size}" height="${size}" viewBox="0 0 32 32"><defs><linearGradient id="fg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#6bd1ff"/><stop offset="0.55" stop-color="#44b9fa"/><stop offset="1" stop-color="#2d9ff0"/></linearGradient></defs><path d="M3 7.8A2.3 2.3 0 0 1 5.3 5.5h5.8c.7 0 1.3.3 1.7.8l1.6 1.8c.3.3.8.5 1.3.5h11A2.3 2.3 0 0 1 29 10.9V24.2a2.3 2.3 0 0 1-2.3 2.3H5.3A2.3 2.3 0 0 1 3 24.2V7.8z" fill="#2b8cd8"/><path d="M3 10.8A1.8 1.8 0 0 1 4.8 9h22.4a1.8 1.8 0 0 1 1.8 1.8v13.4a2.3 2.3 0 0 1-2.3 2.3H5.3A2.3 2.3 0 0 1 3 24.2V10.8z" fill="url(#fg)"/><path d="M4 9.5h24" stroke="rgba(255,255,255,0.45)" stroke-width="0.8"/></svg>`;
    }
    function fileSvg(item, size) {
      if (item.linux) {
        return `<svg width="${size}" height="${size}" viewBox="0 0 32 32"><rect x="4" y="5" width="24" height="22" rx="4" fill="#2c2c31" stroke="#48484f" stroke-width="1.2"/><path d="M10 12l4 4-4 4M15.5 20h6" stroke="#32d74b" stroke-width="2" fill="none" stroke-linecap="round" stroke-linejoin="round"/></svg>`;
      }
      if (item.phone) {
        return `<svg width="${size}" height="${size}" viewBox="0 0 32 32"><rect x="8.5" y="3" width="15" height="26" rx="3" fill="#2c2c31" stroke="#63636a" stroke-width="1.2"/><line x1="13.5" y1="6" x2="18.5" y2="6" stroke="#8e8e93" stroke-width="1.4" stroke-linecap="round"/><circle cx="16" cy="25.5" r="1.2" fill="#8e8e93"/></svg>`;
      }
      if (item.dir) return folderSvg(size);
      const ext = (item.ext || '').toLowerCase();
      let badge = ext ? ext.slice(0, 4).toUpperCase() : '';
      let col = '#636366';
      if (ext === 'ipa') col = '#1668dc';
      else if (['zip', 'rar', '7z', 'gz'].includes(ext)) col = '#e88300';
      else if (ext === 'pdf') col = '#d93829';
      else if (['png', 'jpg', 'jpeg', 'gif', 'heic', 'webp'].includes(ext)) col = '#8b49cc';
      else if (['mp4', 'mov', 'm4v', 'webm', 'mp3', 'm4a', 'wav', 'aac', 'flac'].includes(ext)) col = '#cf2b5c';
      else if (['txt', 'md', 'csv', 'json', 'swift', 'js', 'html', 'py'].includes(ext)) col = '#55555a';
      return `<svg width="${size}" height="${size}" viewBox="0 0 32 32"><path d="M6.5 3.5h12l7 7v16a1.5 1.5 0 0 1-1.5 1.5h-16A1.5 1.5 0 0 1 6.5 26.5v-23z" fill="#f2f2f5"/><path d="M18.5 3.5v5.5a1.5 1.5 0 0 0 1.5 1.5h5.5z" fill="#c7c7cf"/><path d="M9.5 10h6M9.5 13h12M9.5 16h12" stroke="rgba(0,0,0,0.22)" stroke-width="1" stroke-linecap="round"/>${badge ? `<text x="16" y="24.2" text-anchor="middle" font-size="5.8" font-weight="700" font-family="-apple-system,sans-serif" fill="${col}">${esc(badge)}</text>` : ''}</svg>`;
    }
    const sideIcons = {
      files: '<path d="M3 7a2 2 0 0 1 2-2h5l2 2h7a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7z"/>',
      linux: '<rect x="3" y="4" width="18" height="16" rx="2.5"/><path d="M7 9l3 3-3 3M12 15h5"/>',
      phone: '<rect x="6" y="2" width="12" height="20" rx="2.2"/><path d="M10 5.5h4"/>',
      sftp: '<rect x="3" y="4" width="18" height="6.5" rx="1.5"/><rect x="3" y="13.5" width="18" height="6.5" rx="1.5"/><circle cx="7" cy="7.25" r="0.8"/><circle cx="7" cy="16.75" r="0.8"/>',
      link: '<path d="M12 5v14M5 12h14"/>',
      trash: '<path d="M4 7h16M9 7V5a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2M6 7l1 13a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2l1-13"/>'
    };
    function render(state) {
      if (state.folder !== S.folder) {
        checked.clear(); selected = null; query = '';
        if (navHist[navIdx] !== state.folder) {
          navHist = navHist.slice(0, navIdx + 1);
          navHist.push(state.folder);
          navIdx = navHist.length - 1;
        }
      }
      S = state;
      for (const p of Array.from(checked)) if (!S.items.some(i => i.path === p)) checked.delete(p);
      draw();
    }
    function navGo(delta) {
      const next = navIdx + delta;
      if (next < 0 || next >= navHist.length) return;
      navIdx = next;
      go(navHist[navIdx]);
    }
    function visible() {
      const q = query.trim().toLowerCase();
      let list = S.items.filter(i => !q || i.name.toLowerCase().includes(q));
      const cmp = { name: (a, b) => a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: 'base' }),
                    date: (a, b) => b.date - a.date, size: (a, b) => b.bytes - a.bytes }[sort];
      list.sort((a, b) => (a.dir !== b.dir) ? (a.dir ? -1 : 1) : cmp(a, b));
      return list;
    }
    function draw() {
      const root = document.getElementById('root');
      const keepQ = document.activeElement && document.activeElement.id === 'q';
      const parts = S.folder && !S.trash ? S.folder.split('/') : [];
      const inMount = n => S.folder === n || S.folder.startsWith(n + '/');
      const inLinux = inMount('Linux'), inPhone = inMount('iPhone'), inSftp = !!S.isSftp;
      const sftp = S.sftp || {};
      const title = S.trash ? T.trash : (inSftp ? (sftp.connected ? (sftp.host || T.sftp) : T.sftp) : (parts.length ? parts[parts.length - 1] : T.title));
      const backTarget = parts.length ? parts.slice(0, -1).join('/') : '';
      const sortLabel = sort === 'name' ? T.sortName : sort === 'size' ? T.sortSize : T.sortDate;
      const canBack = navIdx > 0 || parts.length > 0;
      const canFwd = navIdx < navHist.length - 1;
      let h = `<div id="side"><div class="cap">${esc(T.favorites)}</div>`
        + loc('', 'files', T.title, !S.trash && !inLinux && !inPhone && !inSftp, 0);
      if (S.hasPhone) h += loc('iPhone', 'phone', T.phone, !S.trash && inPhone, 0);
      if (S.hasLinux) h += loc('Linux', 'linux', 'Linux', !S.trash && inLinux, 0);
      h += `<div class="loc" onclick="post('linkPhone')"><span class="ic"><svg viewBox="0 0 24 24">${sideIcons.link}</svg></span><span class="n">${esc(T.linkPhone)}</span></div>`;
      h += `<div class="cap">${esc(T.locations)}</div>`
        + loc('SFTP', 'sftp', sftp.connected ? sftp.host : T.sftp, inSftp, 0)
        + loc('.Trash', 'trash', T.trash, S.trash, S.trashCount)
        + `</div><div id="right"><div id="toolbar">`
        + `<button class="navbtn" ${canBack ? '' : 'disabled'} onclick="${navIdx > 0 ? 'navGo(-1)' : `go('${jsq(backTarget)}')`}"><svg viewBox="0 0 24 24"><path d="M15 5l-7 7 7 7"/></svg></button>`
        + `<button class="navbtn" ${canFwd ? '' : 'disabled'} onclick="navGo(1)"><svg viewBox="0 0 24 24"><path d="M9 5l7 7-7 7"/></svg></button>`
        + `<div class="ftitle">${esc(title)}</div><div class="grow"></div>`
        + `<button class="tbtn ${viewMode === 'grid' ? 'on' : ''}" onclick="setView('${viewMode === 'grid' ? 'list' : 'grid'}')" title="${viewMode === 'grid' ? 'List view' : 'Icon view'}">`
        + (viewMode === 'grid'
            ? `<svg viewBox="0 0 24 24"><rect x="4" y="4" width="6.5" height="6.5" rx="1.2"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="1.2"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="1.2"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.2"/></svg>`
            : `<svg viewBox="0 0 24 24"><path d="M4 7h16M4 12h16M4 17h16"/></svg>`)
        + `</button>`
        + `<button class="tbtn" onclick="cycleSort()" title="${esc(sortLabel)}">`
        + `<svg viewBox="0 0 24 24"><path d="M4 7h10M4 12h7M4 17h5M17 6v12M14 15l3 3 3-3"/></svg></button>`;
      if (inSftp) {
        if (sftp.connected) {
          h += `<button class="tbtn" onclick="startNew('folder')" title="${esc(T.newFolder)}"><svg viewBox="0 0 24 24"><path d="M3 7a2 2 0 0 1 2-2h5l2 2h7a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7z"/><path d="M12 10v6M9 13h6"/></svg></button>`
            + `<button class="tbtn" onclick="post('sftpUpload')" title="${esc(T.sftpUpload)}"><svg viewBox="0 0 24 24"><path d="M12 3v12M8 7l4-4 4 4"/><path d="M4 15v4a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-4"/></svg></button>`
            + `<button class="danger" onclick="post('sftpDisconnect')">${esc(T.sftpDisconnect)}</button>`;
        }
      } else if (S.trash) {
        h += `<button class="danger" onclick="del(this, null)">${esc(T.emptyTrash)}</button>`;
      } else {
        h += `<button class="tbtn" onclick="startNew('folder')" title="${esc(T.newFolder)}"><svg viewBox="0 0 24 24"><path d="M3 7a2 2 0 0 1 2-2h5l2 2h7a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7z"/><path d="M12 10v6M9 13h6"/></svg></button>`
          + `<button class="tbtn" onclick="startNew('file')" title="${esc(T.newFile)}"><svg viewBox="0 0 24 24"><path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z"/><path d="M14 3v5h5M12 12v6M9 15h6"/></svg></button>`
          + `<button class="tbtn" onclick="post('import')" title="${esc(T.import)}"><svg viewBox="0 0 24 24"><path d="M12 3v12M8 7l4-4 4 4"/><path d="M4 15v4a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-4"/></svg></button>`;
      }
      if (searchOpen || query) {
        h += `<div class="searchwrap"><svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="6.5"/><path d="M16 16l5 5"/></svg>`
          + `<input id="q" placeholder="${esc(T.search)}" value="${esc(query)}" oninput="query = this.value; drawList(); askContents()" onblur="if(!query){searchOpen=false;draw();}">`
          + (query ? `<button class="sclear" onclick="query='';searchOpen=false;draw();">×</button>` : '')
          + `</div>`;
      } else {
        h += `<button class="tbtn" onclick="toggleSearch()" title="${esc(T.search)}"><svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="6.5"/><path d="M16 16l5 5"/></svg></button>`;
      }
      h += `</div><div id="content">`;
      if (S.trash) h += `<div class="trashnote">${esc(T.trashSub)}</div>`;
      if (S.downloads.length) {
        h += `<div class="subbar">` + S.downloads.map(d =>
          `<div class="dl">${esc(T.downloading)} ${esc(d.name)} - ${d.percent}%<div class="track"><div class="fill" style="width:${d.percent}%"></div></div></div>`).join('') + `</div>`;
      }
      h += `<div id="selbar"></div><div id="list" style="flex:1"></div></div>`
        + `<div id="statusbar"><div class="crumbs"><a onclick="go('')">${folderSvg(13)}${esc(T.title)}</a>`
        + parts.map((p, i) => `<span class="sep">›</span><a onclick="go('${jsq(parts.slice(0, i + 1).join('/'))}')">${folderSvg(13)}${esc(p)}</a>`).join('')
        + `</div><div id="statuscount"></div></div></div>`;
      root.innerHTML = h;
      drawList();
      if (keepQ || searchOpen) { const q = document.getElementById('q'); if (q) { q.focus(); q.setSelectionRange(q.value.length, q.value.length); } }
    }
    function connectSftp() {
      const h = (document.getElementById('sf-host')?.value || '').trim();
      const p = parseInt(document.getElementById('sf-port')?.value || '22', 10) || 22;
      const u = (document.getElementById('sf-user')?.value || '').trim();
      const pw = document.getElementById('sf-pass')?.value || '';
      post('sftpConnect', { host: h, port: p, user: u, password: pw });
    }
    function drawList() {
      if (S.isSftp && !(S.sftp && S.sftp.connected)) {
        const s = S.sftp || {};
        document.getElementById('selbar').innerHTML = '';
        const sc = document.getElementById('statuscount'); if (sc) sc.textContent = '';
        document.getElementById('list').innerHTML = `<div class="sftp-card"><h2>${esc(T.sftp)}</h2>`
          + `<div class="sftp-row"><input id="sf-host" placeholder="Host / IP" value="${esc(s.host || '')}" style="flex:1">`
          + `<input id="sf-port" placeholder="22" value="${esc(s.port || 22)}" style="width:74px"></div>`
          + `<div class="sftp-row"><input id="sf-user" placeholder="Username" value="${esc(s.user || '')}"></div>`
          + `<div class="sftp-row"><input id="sf-pass" type="password" placeholder="Password" onkeydown="if(event.key==='Enter')connectSftp()"></div>`
          + `<button class="primary" ${s.connecting ? 'disabled' : ''} onclick="connectSftp()">${esc(s.connecting ? T.sftpConnecting : T.sftpConnect)}</button>`
          + (s.error ? `<div class="sftp-err">${esc(s.error)}</div>` : '')
          + `<div class="sftp-note">${esc(T.sftpTofuNote)}</div></div>`;
        return;
      }
      const list = visible();
      let b = '';
      if (checked.size || S.cut) {
        b = `<div class="subbar"><div class="selbar">`;
        if (checked.size) {
          b += `<span class="grow">${checked.size} ${esc(T.selected)}</span>` + (S.trash
            ? `<button onclick="post('restore', { paths: [...checked] }); checked.clear()">${esc(T.restore)}</button>
               <button class="danger" onclick="del(this, [...checked])">${esc(T.deleteForever)}</button>`
            : `<button onclick="post('cut', { paths: [...checked] }); checked.clear()">${esc(T.cut)}</button>
               <button onclick="post('zip', { paths: [...checked], folder: S.folder }); checked.clear()">${esc(T.compress)}</button>
               <button onclick="post('share', { paths: [...checked] })">${esc(T.share)}</button>
               <button class="danger" onclick="del(this, [...checked])">${esc(T.delete)}</button>`)
            + `<button onclick="checked.clear(); drawList()">${esc(T.clear)}</button>`;
        } else {
          b += `<span class="grow"></span>`;
        }
        if (S.cut) b += `<button class="primary" onclick="post('paste', { folder: S.folder })">${esc(T.paste)} (${S.cut})</button>`;
        b += `</div></div>`;
      }
      document.getElementById('selbar').innerHTML = b;
      const sc = document.getElementById('statuscount');
      if (sc) sc.textContent = `${list.length} ${T.itemsWord}` + (checked.size ? ` · ${checked.size} ${T.selected}` : '');
      let out = '';
      if (viewMode === 'grid' && !(editing && editing.kind === 'new')) {
        if (list.length) {
          out = `<div class="fgrid">` + list.map(i => {
            const on = checked.has(i.path), sel = selected === i.path;
            const label = editing && editing.kind === 'rename' && editing.path === i.path
              ? `<input id="edit" value="${esc(i.name)}">`
              : `<div class="gname">${esc(i.name)}</div>`;
            return `<div data-path="${esc(i.path)}" class="gitem ${sel ? 'sel' : ''}">`
              + `<span class="check gcheck" onclick="toggle(event, '${jsq(i.path)}')"><span class="box ${on ? 'on' : ''}"></span></span>`
              + `<div class="gic">${fileSvg(i, 56)}</div>${label}</div>`;
          }).join('') + `</div>`;
        }
      } else {
        let r = '';
        if (editing && editing.kind === 'new') {
          r += editing.type === 'file'
            ? `<tr><td class="check"></td><td class="icon">${fileSvg({ ext: 'txt' }, 18)}</td><td colspan="2"><input id="edit" placeholder="${esc(T.fileName)}" value="${esc(T.untitled)}"></td><td></td></tr>`
            : `<tr><td class="check"></td><td class="icon">${folderSvg(18)}</td><td colspan="2"><input id="edit" placeholder="${esc(T.folderName)}"></td><td></td></tr>`;
        }
        list.forEach(i => {
          const on = checked.has(i.path), sel = selected === i.path;
          const nameCell = editing && editing.kind === 'rename' && editing.path === i.path
            ? `<input id="edit" value="${esc(i.name)}">`
            : `<div class="name ${i.dir ? 'dir' : ''}">${esc(i.name)}</div>`;
          const metaCell = `<div class="meta">${esc(i.meta)}${i.origin ? ' · ' + esc(T.from) + ' ' + esc(i.origin) : ''}</div>`;
          if (S.isSftp) {
            r += `<tr data-path="${esc(i.path)}" class="${sel ? 'sel' : ''}">
              <td class="check"></td>
              <td class="icon">${fileSvg(i, 18)}</td><td>${nameCell}</td><td>${metaCell}</td><td class="actions">` +
              (i.dir ? '' : `<button onclick="post('sftpDownload', { path: '${jsq(i.remotePath)}', name: '${jsq(i.name)}' })">${esc(T.sftpDownload)}</button>`) +
              `<button class="danger" onclick="del(this, ['${jsq(i.path)}'])">${esc(T.delete)}</button></td></tr>`;
            return;
          }
          if (S.trash) {
            r += `<tr data-path="${esc(i.path)}" class="${sel ? 'sel' : ''}">
              <td class="check" onclick="toggle(event, '${jsq(i.path)}')"><span class="box ${on ? 'on' : ''}"></span></td>
              <td class="icon">${fileSvg(i, 18)}</td><td>${nameCell}</td><td>${metaCell}</td><td class="actions">
              <button onclick="post('restore', { paths: ['${jsq(i.path)}'] })">${esc(T.restore)}</button>
              <button class="danger" onclick="del(this, ['${jsq(i.path)}'])">${esc(T.deleteForever)}</button></td></tr>`;
            return;
          }
          r += `<tr data-path="${esc(i.path)}" class="${sel ? 'sel' : ''}">
            <td class="check" onclick="toggle(event, '${jsq(i.path)}')"><span class="box ${on ? 'on' : ''}"></span></td>
            <td class="icon">${fileSvg(i, 18)}</td><td>${nameCell}</td><td>${metaCell}</td><td class="actions">` +
            (i.ipa ? `<button onclick="post('install', { path: '${jsq(i.path)}' })">${esc(T.install)}</button>` : '') +
            (i.zip ? `<button onclick="post('unzip', { path: '${jsq(i.path)}' })">${esc(T.extract)}</button>` : '') +
            `<button onclick="startRename('${jsq(i.path)}')">${esc(T.rename)}</button>` +
            (i.dir ? '' : `<button onclick="post('share', { paths: ['${jsq(i.path)}'] })">${esc(T.share)}</button>`) +
            `<button class="danger" onclick="del(this, ['${jsq(i.path)}'])">${esc(T.delete)}</button></td></tr>`;
        });
        if (r) out = `<table><thead><tr><th></th><th></th><th>${esc(T.sortName)}</th><th>${esc(T.sortDate)} / ${esc(T.sortSize)}</th><th></th></tr></thead><tbody>${r}</tbody></table>`;
      }
      if (!list.length && !(editing && editing.kind === 'new')) {
        const first = S.items.length ? '' : `<p class="sub">${esc(S.trash ? T.trashSub : T.sub)}</p>`;
        const emptyIc = S.trash
          ? `<svg width="48" height="48" viewBox="0 0 24 24" stroke="currentColor" fill="none" stroke-width="1.3"><path d="M4 7h16M9 7V5a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2M6 7l1 13a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2l1-13"/></svg>`
          : folderSvg(52);
        out = `<div class="empty"><div class="big">${emptyIc}</div><p>${esc(S.items.length ? T.noMatch : S.trash ? T.trashEmpty : T.empty)}</p>${first}</div>`;
      }
      if (contents.length && query.trim()) {
        out += `<h3 class="found">${esc(T.inContents)}</h3><table><tbody>` + contents.map(c =>
          `<tr data-path="${esc(c.path)}"><td class="check"></td><td class="icon">${fileSvg({ ext: 'txt' }, 18)}</td><td><div class="name">${esc(c.path)}</div></td>
           <td><div class="meta">${esc(c.line)}</div></td><td></td></tr>`).join('') + `</tbody></table>`;
      }
      document.getElementById('list').innerHTML = out;
      const edit = document.getElementById('edit');
      if (edit) {
        edit.focus();
        const dot = edit.value.lastIndexOf('.');
        edit.setSelectionRange(0, dot > 0 ? dot : edit.value.length);
      }
    }
    function loc(folder, iconKey, name, on, cnt) {
      return `<div class="loc ${on ? 'on' : ''}" onclick="go('${jsq(folder)}')"><span class="ic"><svg viewBox="0 0 24 24">${sideIcons[iconKey] || ''}</svg></span><span class="n">${esc(name)}</span>${cnt ? `<span class="cnt">${cnt}</span>` : ''}</div>`;
    }
    function jsq(s) { return esc(String(s).replace(/\\/g, '\\\\').replace(/'/g, "\\'")); }
    function go(folder) { editing = null; contents = []; post('go', { folder: folder }); }
    // Searching also looks inside text files everywhere in Files (asked for a moment after typing stops).
    let contents = [], contentsTimer = null;
    function askContents() {
      clearTimeout(contentsTimer);
      contentsTimer = setTimeout(() => { if (query.trim().length >= 2) post('searchContents', { q: query.trim() }); else { contents = []; drawList(); } }, 350);
    }
    window.ideskContents = (q, found) => { if (q === query.trim()) { contents = found; drawList(); } };
    function setSort(k) { sort = k; try { localStorage.setItem('sort', k); } catch (_) {} draw(); }
    function cycleSort() { const order = ['name', 'date', 'size']; setSort(order[(order.indexOf(sort) + 1) % order.length]); }
    function toggleSearch() { searchOpen = true; draw(); }
    function setView(v) { viewMode = v; try { localStorage.setItem('view', v); } catch (_) {} draw(); }
    function toggle(e, path) { e.stopPropagation(); checked.has(path) ? checked.delete(path) : checked.add(path); drawList(); }
    function del(button, paths) {
      if (armed !== button) {
        armed = button; const text = button.textContent; button.textContent = T.confirm;
        setTimeout(() => { if (armed === button) { armed = null; button.textContent = text; } }, 3000);
        return;
      }
      armed = null;
      if (paths === null) { post('emptyTrash'); return; }
      paths.forEach(p => checked.delete(p)); post('delete', { paths: paths });
    }
    function startNew(type) { editing = { kind: 'new', type: type }; drawList(); }
    function startRename(path) { editing = { kind: 'rename', path: path }; drawList(); }
    function commitEdit() {
      const edit = document.getElementById('edit'); if (!edit || !editing) return;
      const name = edit.value.trim(), e = editing; editing = null;
      if (name) {
        if (e.kind === 'new') post(e.type === 'file' ? 'newFile' : 'newFolder', { folder: S.folder, name: name });
        else post('rename', { path: e.path, name: name });
      }
      drawList();
    }
    function select(path, tell) {
      selected = path;
      document.querySelectorAll('.sel').forEach(r => r.classList.remove('sel'));
      const row = Array.from(document.querySelectorAll('[data-path]')).find(r => r.dataset.path === path);
      if (row) { row.classList.add('sel'); row.scrollIntoView({ block: 'nearest' }); }
      if (tell && path) post('select', { path: path });
    }
    window.ideskSelect = p => select(p, false);
    window.ideskStep = d => {
      const files = visible().filter(i => !i.dir);
      if (!files.length) return;
      let i = files.findIndex(f => f.path === selected);
      i = Math.max(0, Math.min(files.length - 1, (i < 0 ? 0 : i + d)));
      select(files[i].path, true);
    };
    document.addEventListener('click', e => {
      if (e.target.closest('button, input, .check, .crumbs')) return;
      const row = e.target.closest('[data-path]');
      if (editing && !e.target.closest('#edit')) commitEdit();
      select(row ? row.dataset.path : null, !!row);
    });
    document.addEventListener('dblclick', e => {
      const row = e.target.closest('[data-path]');
      if (row && !e.target.closest('button, input, .check')) post('open', { path: row.dataset.path });
    });
    document.addEventListener('keydown', e => {
      if (e.target.id === 'edit') {
        if (e.key === 'Enter') { e.preventDefault(); commitEdit(); }
        if (e.key === 'Escape') { editing = null; drawList(); }
        return;
      }
      if (e.target.tagName === 'INPUT') return;
      if (e.key !== 'ArrowDown' && e.key !== 'ArrowUp' && e.key !== 'ArrowRight' && e.key !== 'ArrowLeft') return;
      const rows = Array.from(document.querySelectorAll('[data-path]'));
      if (!rows.length) return;
      let i = rows.findIndex(r => r.dataset.path === selected);
      i = (e.key === 'ArrowDown' || e.key === 'ArrowRight') ? Math.min(rows.length - 1, i + 1) : Math.max(0, i - 1);
      select(rows[i].dataset.path, true);
      e.preventDefault();
    });
    // While a text field has focus, Space types a space instead of opening Quick Look.
    document.addEventListener('focusin', e => { if (e.target.tagName === 'INPUT') post('editing', { on: true }); });
    document.addEventListener('focusout', e => { if (e.target.tagName === 'INPUT') post('editing', { on: false }); });
    """#
}

/// The Files page's buttons and selection. Only the Files page itself may use it: any other page asking is ignored.
final class FilesBridge: NSObject, WKScriptMessageHandler {
    static let messageName = "ideskFiles"
    weak var window: DeskWindow?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let url = message.webView?.url, url.isFileURL, FileStore.isFilesPage(url), let window,
              let body = message.body as? [String: Any], let action = body["action"] as? String else { return }
        let model = DesktopModel.shared
        let paths = (body["paths"] as? [String]) ?? []
        let path = body["path"] as? String
        switch action {
        case "import":
            FileStore.importFromPhone(into: window.filesFolder)
        case "linkPhone":
            FileStore.linkPhoneFolder()
        case "sftpConnect":
            SFTPStore.shared.connect(
                host: body["host"] as? String ?? "",
                port: body["port"] as? Int ?? 22,
                username: body["user"] as? String ?? "",
                password: body["password"] as? String ?? ""
            )
        case "sftpDisconnect":
            SFTPStore.shared.disconnect()
        case "sftpUpload":
            SFTPStore.shared.uploadFromPhone()
        case "sftpDownload":
            if let remotePath = body["path"] as? String, let name = body["name"] as? String {
                SFTPStore.shared.downloadFile(remotePath: remotePath, name: name, preview: false)
            }
        case "go":
            if let folder = body["folder"] as? String {
                if SFTPStore.isSftpFolder(folder) {
                    window.showFolder(folder)
                    if SFTPStore.shared.isConnected {
                        SFTPStore.shared.openDirectory(SFTPStore.remotePath(fromFilesFolder: folder))
                    }
                } else {
                    if folder == Trash.folder { _ = Trash.url }          // made on first use
                    if let dir = FileStore.resolve(folder), FileStore.isFolder(dir) { window.showFolder(folder) }
                }
            }
        case "editing":
            window.filesEditing = body["on"] as? Bool ?? false
        case "select":
            guard let path, FileStore.resolve(path) != nil else { return }
            window.selectedFile = path
            model.quickLookFollowSelection(in: window)
        case "open":
            guard let path else { return }
            if SFTPStore.isSftpFolder(path) {
                let remotePath = String(path.dropFirst(SFTPStore.mountPrefix.count))
                if let item = SFTPStore.shared.items.first(where: { $0.remotePath == remotePath }) {
                    if item.isDir {
                        SFTPStore.shared.openDirectory(item.remotePath)
                    } else {
                        SFTPStore.shared.downloadFile(remotePath: item.remotePath, name: item.name, preview: true)
                    }
                }
                return
            }
            guard let file = FileStore.resolve(path) else { return }
            if FileStore.isFolder(file) { window.showFolder(path) } else { model.openFile(path) }
        case "share":
            let files = paths.compactMap(FileStore.resolve).filter { !FileStore.isFolder($0) }
            if !files.isEmpty { model.shareOnPhone(files) }
        case "delete":
            if SFTPStore.isSftpFolder(window.filesFolder) {
                for p in paths where SFTPStore.isSftpFolder(p) {
                    let remotePath = String(p.dropFirst(SFTPStore.mountPrefix.count))
                    if let item = SFTPStore.shared.items.first(where: { $0.remotePath == remotePath }) {
                        SFTPStore.shared.deleteItem(remotePath: item.remotePath, isDir: item.isDir)
                    }
                }
                return
            }
            // From Files: to the Trash. From the Trash: gone for good. The Linux and iPhone roots themselves stay.
            let paths = paths.filter { p in !FileStore.mounts.contains { $0.name == p } }
            if Trash.isInside(window.filesFolder) {
                Trash.deleteForever(paths)
            } else {
                let n = Trash.move(paths)
                if n > 0 { model.showToast(String(localized: "Moved \(n) items to the Trash.")) }
            }
            model.refreshFilesPages()
        case "restore":
            let n = Trash.restore(paths)
            if n > 0 { model.showToast(String(localized: "Put back \(n) items.")) }
            model.refreshFilesPages()
        case "emptyTrash":
            Trash.empty()
            model.refreshFilesPages()
        case "zip":
            model.showToast(String(localized: "Compressing…"))
            Compressor.zip(paths, in: body["folder"] as? String ?? "") { result in
                switch result {
                case .success(let url): model.showToast(String(localized: "Made \(url.lastPathComponent)."))
                case .failure(let e): model.showToast(String(localized: "Could not compress: \(e.localizedDescription)"))
                }
                model.refreshFilesPages()
            }
        case "searchContents":
            guard let q = body["q"] as? String else { return }
            DispatchQueue.global(qos: .userInitiated).async { [weak window] in
                let found = ContentSearch.search(q).map { ["path": $0.path, "line": $0.line] }
                let json = String(decoding: (try? JSONSerialization.data(withJSONObject: ["q": q, "found": found])) ?? Data("{}".utf8), as: UTF8.self)
                DispatchQueue.main.async {
                    message.webView?.evaluateJavaScript("(d => window.ideskContents && ideskContents(d.q, d.found))(\(json))")
                    _ = window
                }
            }
        case "install":
            guard let path, let file = FileStore.resolve(path) else { return }
            model.showToast(String(localized: "Installing \(file.lastPathComponent)…"))
            GuestStore.shared.install(ipas: [file]) { results in model.showToast(GuestStore.summary(of: results)) }
        case "newFolder":
            let folderArg = body["folder"] as? String ?? ""
            if SFTPStore.isSftpFolder(folderArg), let name = body["name"] as? String {
                SFTPStore.shared.createFolder(name: name)
                return
            }
            guard let name = (body["name"] as? String).flatMap(FileStore.cleanName),
                  let parent = FileStore.resolve(folderArg) else { return }
            let dir = FileStore.uniqueURL(in: parent, name: name)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
            model.refreshFilesPages()
        case "newFile":
            guard var name = (body["name"] as? String).flatMap(FileStore.cleanName),
                  let parent = FileStore.resolve(body["folder"] as? String ?? "") else { return }
            if (name as NSString).pathExtension.isEmpty { name += ".txt" }
            let file = FileStore.uniqueURL(in: parent, name: name)
            guard FileManager.default.createFile(atPath: file.path, contents: Data()),
                  let path = FileStore.relativePath(of: file) else {
                model.showToast(String(localized: "Could not create \(name).")); return
            }
            model.refreshFilesPages()
            model.openFile(path)          // a text file opens in the text editor
        case "unzip":
            guard let path, let file = FileStore.resolve(path) else { return }
            let parent = file.deletingLastPathComponent()
            // Into a hidden folder first; then, when everything is inside one folder already, that folder moves out
            // (no "Name/Name"), otherwise the hidden folder becomes one named after the archive.
            let temp = parent.appendingPathComponent(".iDesk-unzip-\(UUID().uuidString)")
            model.showToast(String(localized: "Extracting \(file.lastPathComponent)…"))
            DispatchQueue.global(qos: .userInitiated).async {
                let fm = FileManager.default
                let result = Result { () -> URL in
                    try Unzip.extract(file, to: temp)
                    let items = try fm.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil)
                        .filter { !$0.lastPathComponent.hasPrefix(".") }
                    if items.count == 1, FileStore.isFolder(items[0]) {
                        let target = FileStore.uniqueURL(in: parent, name: items[0].lastPathComponent)
                        try fm.moveItem(at: items[0], to: target)
                        try? fm.removeItem(at: temp)
                        return target
                    }
                    let target = FileStore.uniqueURL(in: parent, name: file.deletingPathExtension().lastPathComponent)
                    try fm.moveItem(at: temp, to: target)
                    return target
                }
                DispatchQueue.main.async {
                    switch result {
                    case .success(let target):
                        model.showToast(String(localized: "Extracted to the folder “\(target.lastPathComponent)”."))
                    case .failure(let error):
                        try? fm.removeItem(at: temp)
                        model.showToast(String(localized: "Could not extract \(file.lastPathComponent): \(error.localizedDescription)"))
                    }
                    model.refreshFilesPages()
                }
            }
        case "rename":
            guard let path, let file = FileStore.resolve(path), file != FileStore.downloads.standardizedFileURL,
                  !FileStore.mounts.contains(where: { $0.name == path }),
                  let name = (body["name"] as? String).flatMap(FileStore.cleanName), name != file.lastPathComponent else { return }
            let target = file.deletingLastPathComponent().appendingPathComponent(name)
            guard !FileManager.default.fileExists(atPath: target.path) else {
                model.showToast(String(localized: "“\(name)” already exists here.")); return
            }
            if (try? FileManager.default.moveItem(at: file, to: target)) != nil {
                model.fileMoved(from: path, to: FileStore.relativePath(of: target) ?? name)
            }
            model.refreshFilesPages()
        case "cut":
            FileStore.clipboard = paths.filter { p in
                FileStore.resolve(p) != nil && !FileStore.mounts.contains { $0.name == p }
            }
            model.refreshFilesPages()
        case "paste":
            guard let folder = FileStore.resolve(body["folder"] as? String ?? "") else { return }
            var moved = 0
            for old in FileStore.clipboard {
                guard let file = FileStore.resolve(old), FileManager.default.fileExists(atPath: file.path),
                      file.deletingLastPathComponent() != folder,
                      !(folder.path + "/").hasPrefix(file.path + "/") else { continue }     // not into itself
                let target = FileStore.uniqueURL(in: folder, name: file.lastPathComponent)
                if (try? FileManager.default.moveItem(at: file, to: target)) != nil {
                    moved += 1
                    model.fileMoved(from: old, to: FileStore.relativePath(of: target) ?? target.lastPathComponent)
                }
            }
            FileStore.clipboard = []
            if moved > 0 { model.showToast(String(localized: "Moved \(moved) items.")) }
            model.refreshFilesPages()
        default:
            break
        }
    }
}
