import Photos
import UIKit

/// Built-in Photos app (`idesk://photos`, backed by a hidden HTML page in Downloads so images render directly via
/// `loadFileURL(..., allowingReadAccessTo: FileStore.downloads)` without base64 overhead).
enum PhotosApp {
    static let pageName = ".iDesk-photos.html"
    static let cacheFolderName = ".iDesk-photos-cache"
    static let extensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "bmp", "tif", "tiff"]

    private static var requestedPath: String?
    private static var libraryItems: [[String: Any]] = []
    private static var libraryRequested = false
    private static var isLoadingLibrary = false

    static var pageURL: URL {
        FileStore.downloads.appendingPathComponent(pageName)
    }

    static var cacheDir: URL {
        let dir = FileStore.downloads.appendingPathComponent(cacheFolderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func isPhotosPage(_ url: URL) -> Bool {
        if url.scheme == "idesk", url.host == DesktopPage.photos.rawValue { return true }
        guard url.isFileURL else { return false }
        return url.standardizedFileURL.path == pageURL.standardizedFileURL.path
    }

    static func canShow(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }

    static func show(path: String?) {
        requestedPath = path
        let model = DesktopModel.shared
        if let existing = model.windows.first(where: { $0.systemPage == .photos }) {
            model.focus(existing)
            DesktopPages.refresh(only: .photos)
        } else {
            model.openPage(.photos)
        }
    }

    static func writePage() -> URL {
        try? Data(html.utf8).write(to: pageURL, options: .atomic)
        return pageURL
    }

    private static func scanFilesImages() -> [[String: Any]] {
        FileStore.scanFiles(extensions: extensions).map { file in
            [
                "id": "file:" + file.path,
                "source": "files",
                "name": file.name,
                "path": file.path,
                "thumb": file.encodedPath,
                "full": file.encodedPath,
                "ext": file.ext.uppercased(),
                "size": file.sizeText,
                "folder": file.folder,
            ]
        }
    }

    private static func photoAuthString(_ status: PHAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "authorized"
        case .limited: return "limited"
        case .denied, .restricted: return "denied"
        case .notDetermined: return "notDetermined"
        @unknown default: return "denied"
        }
    }

    private static func loadPhotoLibrary(force: Bool = false) {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined && force {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { newStatus in
                if newStatus == .authorized || newStatus == .limited {
                    DispatchQueue.main.async { Self.loadPhotoLibrary(force: false) }
                } else {
                    DispatchQueue.main.async { DesktopPages.refresh(only: .photos) }
                }
            }
            return
        }
        guard status == .authorized || status == .limited, !isLoadingLibrary else {
            DispatchQueue.main.async { DesktopPages.refresh(only: .photos) }
            return
        }
        isLoadingLibrary = true
        libraryRequested = true
        DispatchQueue.global(qos: .userInitiated).async {
            let fetchOptions = PHFetchOptions()
            fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            fetchOptions.fetchLimit = 60
            let assets = PHAsset.fetchAssets(with: .image, options: fetchOptions)
            let mgr = PHImageManager.default()
            let opts = PHImageRequestOptions()
            opts.isSynchronous = true
            opts.deliveryMode = .highQualityFormat
            opts.resizeMode = .fast
            opts.isNetworkAccessAllowed = false

            let cache = Self.cacheDir
            var loaded: [[String: Any]] = []
            var activeFiles: Set<String> = []
            assets.enumerateObjects { asset, _, _ in
                let safeID = asset.localIdentifier.replacingOccurrences(of: "/", with: "_")
                let fileName = safeID + ".jpg"
                activeFiles.insert(fileName)
                let outURL = cache.appendingPathComponent(fileName)
                if !FileManager.default.fileExists(atPath: outURL.path) {
                    mgr.requestImage(
                        for: asset,
                        targetSize: CGSize(width: 900, height: 900),
                        contentMode: .aspectFit,
                        options: opts
                    ) { img, _ in
                        if let data = img?.jpegData(compressionQuality: 0.82) {
                            try? data.write(to: outURL, options: .atomic)
                        }
                    }
                }
                guard FileManager.default.fileExists(atPath: outURL.path) else { return }
                let rel = cacheFolderName + "/" + fileName
                let encoded = rel.split(separator: "/").map {
                    String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0)
                }.joined(separator: "/")
                let dateText = asset.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? ""
                loaded.append([
                    "id": "ph:" + asset.localIdentifier,
                    "localIdentifier": asset.localIdentifier,
                    "source": "library",
                    "name": "\(asset.pixelWidth)x\(asset.pixelHeight)",
                    "path": rel,
                    "thumb": encoded,
                    "full": encoded,
                    "ext": "PHOTO",
                    "size": "\(asset.pixelWidth)x\(asset.pixelHeight)",
                    "folder": dateText,
                ])
            }
            if let existing = try? FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil) {
                for stale in existing where !activeFiles.contains(stale.lastPathComponent) {
                    try? FileManager.default.removeItem(at: stale)
                }
            }
            DispatchQueue.main.async {
                Self.libraryItems = loaded
                Self.isLoadingLibrary = false
                DesktopPages.refresh(only: .photos)
            }
        }
    }

    static func state() -> [String: Any] {
        let auth = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if (auth == .authorized || auth == .limited) && !libraryRequested && !isLoadingLibrary {
            loadPhotoLibrary(force: false)
        }
        let req = requestedPath
        requestedPath = nil
        return [
            "requestedPath": req as Any,
            "files": scanFilesImages(),
            "library": libraryItems,
            "libraryAuth": photoAuthString(auth),
            "libraryLoading": isLoadingLibrary,
            "strings": [
                "title": String(localized: "Photos"),
                "filesTab": String(localized: "Files"),
                "libraryTab": String(localized: "iPhone Photos"),
                "search": String(localized: "Filter photos…"),
                "refresh": String(localized: "Refresh"),
                "openFiles": String(localized: "Open Files"),
                "loadLibrary": String(localized: "Allow Photo Library Access"),
                "loadingLibrary": String(localized: "Loading iPhone Photos…"),
                "deniedLibrary": String(localized: "Photo Library access is denied in iOS Settings."),
                "emptyFiles": String(localized: "No images in Files"),
                "emptyFilesSub": String(localized: "Save PNG, JPG, HEIC, or WEBP images into Downloads to browse and inspect them here."),
                "copy": String(localized: "Copy Image"),
                "saveToFiles": String(localized: "Save Copy to Files"),
                "saveToLibrary": String(localized: "Save to Photo Library"),
                "rotateLeft": String(localized: "Rotate Left"),
                "rotateRight": String(localized: "Rotate Right"),
                "fit": String(localized: "Fit"),
                "delete": String(localized: "Delete"),
                "confirmDelete": String(localized: "Click again to delete"),
                "prev": String(localized: "Previous"),
                "next": String(localized: "Next"),
                "close": String(localized: "Back to Grid"),
                "itemsCount": String(localized: "%d photos"),
            ],
        ]
    }

    static func handle(_ body: [String: Any]) {
        let action = body["action"] as? String ?? ""
        let model = DesktopModel.shared
        switch action {
        case "refresh":
            if (body["library"] as? Bool) == true {
                libraryRequested = false
                loadPhotoLibrary(force: false)
            } else {
                DesktopPages.refresh(only: .photos)
            }
        case "requestLibrary":
            loadPhotoLibrary(force: true)
        case "openFiles":
            model.openPage(.files)
        case "copy":
            guard let path = body["path"] as? String,
                  let url = FileStore.resolve(path) else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                guard let img = UIImage(contentsOfFile: url.path) else { return }
                DispatchQueue.main.async {
                    ClipboardHistory.shared.copy(img)
                    model.showToast(String(localized: "Copied image"))
                }
            }
        case "saveToFiles":
            guard let path = body["path"] as? String,
                  let url = FileStore.resolve(path) else { return }
            let base = (body["name"] as? String ?? "Photo").replacingOccurrences(of: ":", with: "-") + ".jpg"
            let dest = FileStore.uniqueURL(in: FileStore.downloads, name: base)
            do {
                try FileManager.default.copyItem(at: url, to: dest)
                model.refreshFilesPages()
                DesktopPages.refresh(only: .photos)
                model.showToast(String(localized: "Saved %@ to Files").replacingOccurrences(of: "%@", with: dest.lastPathComponent))
            } catch {
                model.showToast(error.localizedDescription)
            }
        case "saveToLibrary":
            guard let path = body["path"] as? String,
                  let url = FileStore.resolve(path) else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                guard let img = UIImage(contentsOfFile: url.path) else {
                    DispatchQueue.main.async { model.showToast(String(localized: "Failed to save photo")) }
                    return
                }
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                    guard status == .authorized || status == .limited else {
                        DispatchQueue.main.async { model.showToast(String(localized: "Photo Library permission required")) }
                        return
                    }
                    PHPhotoLibrary.shared().performChanges({
                        PHAssetChangeRequest.creationRequestForAsset(from: img)
                    }) { ok, _ in
                        DispatchQueue.main.async {
                            model.showToast(ok ? String(localized: "Saved to Photo Library") : String(localized: "Failed to save photo"))
                        }
                    }
                }
            }
        case "delete":
            guard let path = body["path"] as? String,
                  !path.hasPrefix(cacheFolderName + "/"),
                  let url = FileStore.resolve(path) else { return }
            do {
                try FileManager.default.removeItem(at: url)
                model.refreshFilesPages()
                DesktopPages.refresh(only: .photos)
            } catch {
                model.showToast(error.localizedDescription)
            }
        default:
            break
        }
    }

    static let html = """
    <!doctype html>
    <html>
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Photos</title>
    <style>
      :root {
        --bg: #1e1e1e; --bar: #252527; --card: #2c2c2f; --line: rgba(255,255,255,0.10);
        --text: rgba(255,255,255,0.92); --muted: rgba(255,255,255,0.58); --accent: #0a84ff; --danger: #ff453a;
      }
      * { box-sizing: border-box; }
      html, body { height: 100%; margin: 0; background: var(--bg); color: var(--text);
        font: 13px/1.45 -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; overflow: hidden;
        user-select: none; -webkit-user-select: none; }
      input { user-select: text; -webkit-user-select: text; }
      .shell { display: flex; flex-direction: column; height: 100vh; }
      .top { padding: 10px 16px; background: var(--bar); border-bottom: 1px solid var(--line);
        display: flex; align-items: center; justify-content: space-between; gap: 10px; flex-wrap: wrap; }
      .left { display: flex; align-items: center; gap: 10px; }
      .tabs { display: flex; gap: 4px; background: rgba(0,0,0,0.24); padding: 3px; border-radius: 9px; }
      .tab { border: 0; background: transparent; color: var(--muted); padding: 6px 12px; border-radius: 7px; font: 500 12px/1.2 inherit; cursor: pointer; }
      .tab.on { background: rgba(255,255,255,0.13); color: var(--text); }
      .search { border: 1px solid var(--line); background: rgba(0,0,0,0.25); color: var(--text);
        padding: 6px 10px; border-radius: 8px; font: inherit; width: 200px; outline: none; }
      .search:focus { border-color: var(--accent); }
      .right { display: flex; align-items: center; gap: 8px; }
      .count { color: var(--muted); font-size: 12px; }
      .btn { border: 1px solid var(--line); background: rgba(255,255,255,0.06); color: var(--text);
        padding: 6px 10px; border-radius: 7px; font: 500 12px/1.2 inherit; cursor: pointer; }
      .btn:hover { background: rgba(255,255,255,0.12); }
      .btn.primary { background: var(--accent); border-color: transparent; color: #fff; }
      .btn.primary:hover { background: #0071e3; }
      .btn.danger:hover, .btn.danger.armed { background: rgba(255,69,58,0.24); border-color: rgba(255,69,58,0.55); color: #ffd4d1; }
      .body { flex: 1; min-height: 0; position: relative; overflow: hidden; }
      .gridWrap { height: 100%; overflow-y: auto; padding: 16px; }
      .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(154px, 1fr)); gap: 12px; }
      .card { background: var(--card); border: 1px solid var(--line); border-radius: 10px; overflow: hidden;
        cursor: pointer; transition: transform 0.12s, border-color 0.12s; display: flex; flex-direction: column; }
      .card:hover { transform: translateY(-2px); border-color: rgba(10,132,255,0.6); }
      .thumb { aspect-ratio: 4/3; background: #141416; display: flex; align-items: center; justify-content: center; overflow: hidden; }
      .thumb img { width: 100%; height: 100%; object-fit: cover; display: block; }
      .cap { padding: 7px 9px; }
      .capName { font-size: 12px; font-weight: 500; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
      .capMeta { font-size: 11px; color: var(--muted); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
      .empty { height: 100%; display: flex; flex-direction: column; align-items: center; justify-content: center;
        gap: 10px; text-align: center; color: var(--muted); padding: 24px; }
      .empty h2 { margin: 0; color: var(--text); font: 600 15px/1.3 inherit; }
      .empty p { margin: 0; max-width: 380px; }
      .viewer { position: absolute; inset: 0; background: #141416; display: none; flex-direction: column; z-index: 20; }
      .viewer.open { display: flex; }
      .vBar { padding: 10px 16px; background: var(--bar); border-bottom: 1px solid var(--line);
        display: flex; align-items: center; justify-content: space-between; gap: 10px; flex-wrap: wrap; }
      .vTitle { font: 600 13.5px/1.3 inherit; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; max-width: 280px; }
      .vTools { display: flex; gap: 6px; flex-wrap: wrap; align-items: center; }
      .vStage { flex: 1; min-height: 0; overflow: auto; display: flex; padding: 20px; }
      .vStage img { margin: auto; display: block; border-radius: 6px; transition: width 0.12s ease, height 0.12s ease, transform 0.14s ease;
        box-shadow: 0 18px 50px rgba(0,0,0,0.6); }
    </style>
    </head>
    <body>
    <div class="shell">
      <header class="top">
        <div class="left">
          <div class="tabs">
            <button class="tab on" data-tab="files" id="tabFiles"></button>
            <button class="tab" data-tab="library" id="tabLibrary"></button>
          </div>
          <input class="search" id="search" type="search" autocomplete="off">
        </div>
        <div class="right">
          <span class="count" id="count"></span>
          <button class="btn" id="btnFiles"></button>
          <button class="btn" id="btnRefresh"></button>
        </div>
      </header>
      <div class="body">
        <div class="gridWrap" id="gridWrap">
          <div class="grid" id="grid"></div>
          <div class="empty" id="empty" style="display:none">
            <h2 id="emptyTitle"></h2>
            <p id="emptySub"></p>
            <button class="btn primary" id="emptyBtn" style="display:none"></button>
          </div>
        </div>
        <div class="viewer" id="viewer">
          <div class="vBar">
            <div style="display:flex;align-items:center;gap:10px">
              <button class="btn" id="btnClose"></button>
              <div class="vTitle" id="vTitle"></div>
            </div>
            <div class="vTools">
              <button class="btn" id="btnPrev"></button>
              <button class="btn" id="btnNext"></button>
              <button class="btn" id="btnZoomOut">-</button>
              <button class="btn" id="btnFit"></button>
              <button class="btn" id="btnZoomIn">+</button>
              <button class="btn" id="btnRotL"></button>
              <button class="btn" id="btnRotR"></button>
              <button class="btn" id="btnCopy"></button>
              <button class="btn" id="btnSaveAlt"></button>
              <button class="btn danger" id="btnDelete"></button>
            </div>
          </div>
          <div class="vStage">
            <img id="vImg" alt="">
          </div>
        </div>
      </div>
    </div>
    <script>
      const send = (payload) => window.webkit?.messageHandlers?.ideskPage?.postMessage({ page: 'photos', ...payload });
      let S = { files: [], library: [], libraryAuth: 'notDetermined', libraryLoading: false, strings: {} };
      let activeTab = 'files';
      let query = '';
      let currentID = null;
      let lastReq = null;
      let zoom = 1;
      let rot = 0;
      let armedDelete = false;
      let deleteTimer = null;

      function disarmDelete() {
        armedDelete = false;
        if (deleteTimer) { clearTimeout(deleteTimer); deleteTimer = null; }
        const b = document.getElementById('btnDelete');
        b.classList.remove('armed');
        b.textContent = (S.strings && S.strings.delete) || 'Delete';
      }

      function currentList() {
        const src = activeTab === 'library' ? (S.library || []) : (S.files || []);
        if (!query) return src;
        const q = query.toLowerCase();
        return src.filter(x => x.name.toLowerCase().includes(q) || x.folder.toLowerCase().includes(q));
      }

      function applyTransform() {
        const img = document.getElementById('vImg');
        const stage = document.querySelector('.vStage');
        const nw = img.naturalWidth, nh = img.naturalHeight;
        if (nw > 0 && nh > 0 && stage.clientWidth > 40 && stage.clientHeight > 40) {
          const aw = stage.clientWidth - 40, ah = stage.clientHeight - 40;
          const swapped = Math.abs(rot) % 180 === 90;
          const fit = Math.min(aw / (swapped ? nh : nw), ah / (swapped ? nw : nh), 1);
          img.style.width = Math.max(1, Math.round(nw * fit * zoom)) + 'px';
          img.style.height = Math.max(1, Math.round(nh * fit * zoom)) + 'px';
          img.style.maxWidth = 'none';
          img.style.maxHeight = 'none';
        } else {
          img.style.width = '';
          img.style.height = '';
          img.style.maxWidth = '100%';
          img.style.maxHeight = '100%';
        }
        img.style.transform = rot ? `rotate(${rot}deg)` : '';
      }

      function openViewer(item) {
        disarmDelete();
        if (!item) {
          currentID = null;
          document.getElementById('viewer').classList.remove('open');
          return;
        }
        currentID = item.id;
        zoom = 1; rot = 0;
        const img = document.getElementById('vImg');
        img.onload = applyTransform;
        img.src = item.full;
        applyTransform();
        document.getElementById('vTitle').textContent = `${item.name} (${item.size})`;
        const isFiles = item.source === 'files';
        document.getElementById('btnSaveAlt').textContent = isFiles
          ? (S.strings.saveToLibrary || 'Save to Photo Library')
          : (S.strings.saveToFiles || 'Save Copy to Files');
        document.getElementById('btnDelete').style.display = isFiles ? 'inline-block' : 'none';
        document.getElementById('viewer').classList.add('open');
      }

      function render() {
        const st = S.strings || {};
        document.title = st.title || 'Photos';
        document.getElementById('tabFiles').textContent = st.filesTab || 'Files';
        document.getElementById('tabLibrary').textContent = st.libraryTab || 'iPhone Photos';
        document.getElementById('search').placeholder = st.search || 'Filter photos...';
        document.getElementById('btnFiles').textContent = st.openFiles || 'Open Files';
        document.getElementById('btnRefresh').textContent = st.refresh || 'Refresh';
        document.getElementById('btnClose').textContent = st.close || 'Back';
        document.getElementById('btnPrev').textContent = st.prev || 'Previous';
        document.getElementById('btnNext').textContent = st.next || 'Next';
        document.getElementById('btnFit').textContent = st.fit || 'Fit';
        document.getElementById('btnRotL').textContent = st.rotateLeft || 'Rotate Left';
        document.getElementById('btnRotR').textContent = st.rotateRight || 'Rotate Right';
        document.getElementById('btnCopy').textContent = st.copy || 'Copy';
        if (!armedDelete) document.getElementById('btnDelete').textContent = st.delete || 'Delete';

        const list = currentList();
        const grid = document.getElementById('grid');
        const empty = document.getElementById('empty');
        const emptyBtn = document.getElementById('emptyBtn');
        grid.innerHTML = '';

        document.getElementById('count').textContent = (st.itemsCount || '%d photos').replace('%d', String(list.length));

        if (!list.length) {
          grid.style.display = 'none';
          empty.style.display = 'flex';
          emptyBtn.style.display = 'none';
          if (activeTab === 'library') {
            if (S.libraryLoading) {
              document.getElementById('emptyTitle').textContent = st.loadingLibrary || 'Loading...';
              document.getElementById('emptySub').textContent = '';
            } else if (S.libraryAuth === 'denied') {
              document.getElementById('emptyTitle').textContent = st.libraryTab || 'iPhone Photos';
              document.getElementById('emptySub').textContent = st.deniedLibrary || '';
            } else if (S.libraryAuth === 'notDetermined') {
              document.getElementById('emptyTitle').textContent = st.libraryTab || 'iPhone Photos';
              document.getElementById('emptySub').textContent = '';
              emptyBtn.textContent = st.loadLibrary || 'Allow Photo Library Access';
              emptyBtn.style.display = 'inline-block';
              emptyBtn.onclick = () => send({ action: 'requestLibrary' });
            } else {
              document.getElementById('emptyTitle').textContent = st.libraryTab || 'iPhone Photos';
              document.getElementById('emptySub').textContent = '';
            }
          } else {
            document.getElementById('emptyTitle').textContent = st.emptyFiles || 'No images';
            document.getElementById('emptySub').textContent = st.emptyFilesSub || '';
            emptyBtn.textContent = st.openFiles || 'Open Files';
            emptyBtn.style.display = 'inline-block';
            emptyBtn.onclick = () => send({ action: 'openFiles' });
          }
          return;
        }

        grid.style.display = 'grid';
        empty.style.display = 'none';
        list.forEach(item => {
          const card = document.createElement('div');
          card.className = 'card';
          card.onclick = () => openViewer(item);
          const th = document.createElement('div');
          th.className = 'thumb';
          const img = document.createElement('img');
          img.loading = 'lazy';
          img.src = item.thumb;
          th.appendChild(img);
          const cap = document.createElement('div');
          cap.className = 'cap';
          const cn = document.createElement('div');
          cn.className = 'capName';
          cn.textContent = item.name;
          const cm = document.createElement('div');
          cm.className = 'capMeta';
          cm.textContent = `${item.ext} - ${item.size}`;
          cap.appendChild(cn);
          cap.appendChild(cm);
          card.appendChild(th);
          card.appendChild(cap);
          grid.appendChild(card);
        });
      }

      window.__ideskState = (state) => {
        S = state || {};
        const req = S.requestedPath;
        if (req && req !== lastReq) {
          lastReq = req;
          const match = (S.files || []).find(x => x.path === req);
          if (match) {
            activeTab = 'files';
            document.querySelectorAll('.tab').forEach(b => b.classList.toggle('on', b.dataset.tab === activeTab));
            render();
            openViewer(match);
            return;
          }
        }
        render();
        if (currentID) {
          const all = [...(S.files || []), ...(S.library || [])];
          const cur = all.find(x => x.id === currentID);
          if (!cur) openViewer(null);
        }
      };

      document.querySelectorAll('.tab').forEach(b => {
        b.onclick = () => {
          activeTab = b.dataset.tab;
          document.querySelectorAll('.tab').forEach(x => x.classList.toggle('on', x === b));
          openViewer(null);
          render();
        };
      });
      document.getElementById('search').oninput = (e) => { query = e.target.value; render(); };
      document.getElementById('btnFiles').onclick = () => send({ action: 'openFiles' });
      document.getElementById('btnRefresh').onclick = () => send({ action: 'refresh', library: activeTab === 'library' });
      document.getElementById('btnClose').onclick = () => openViewer(null);
      document.getElementById('btnZoomIn').onclick = () => { zoom = Math.min(5, zoom * 1.25); applyTransform(); };
      document.getElementById('btnZoomOut').onclick = () => { zoom = Math.max(0.25, zoom / 1.25); applyTransform(); };
      document.getElementById('btnFit').onclick = () => { zoom = 1; rot = 0; applyTransform(); };
      document.getElementById('btnRotL').onclick = () => { rot -= 90; applyTransform(); };
      document.getElementById('btnRotR').onclick = () => { rot += 90; applyTransform(); };
      document.getElementById('btnPrev').onclick = () => {
        const list = currentList();
        const idx = list.findIndex(x => x.id === currentID);
        if (list.length) openViewer(list[idx <= 0 ? list.length - 1 : idx - 1]);
      };
      document.getElementById('btnNext').onclick = () => {
        const list = currentList();
        const idx = list.findIndex(x => x.id === currentID);
        if (list.length) openViewer(list[(idx + 1) % list.length]);
      };
      document.getElementById('btnCopy').onclick = () => {
        const cur = [...(S.files || []), ...(S.library || [])].find(x => x.id === currentID);
        if (cur) send({ action: 'copy', path: cur.path });
      };
      document.getElementById('btnSaveAlt').onclick = () => {
        const cur = [...(S.files || []), ...(S.library || [])].find(x => x.id === currentID);
        if (!cur) return;
        send({ action: cur.source === 'files' ? 'saveToLibrary' : 'saveToFiles', path: cur.path, name: cur.name });
      };
      document.getElementById('btnDelete').onclick = () => {
        const cur = (S.files || []).find(x => x.id === currentID);
        if (!cur) return;
        if (!armedDelete) {
          armedDelete = true;
          const b = document.getElementById('btnDelete');
          b.classList.add('armed');
          b.textContent = (S.strings && S.strings.confirmDelete) || 'Click again to delete';
          deleteTimer = setTimeout(disarmDelete, 3000);
          return;
        }
        disarmDelete();
        send({ action: 'delete', path: cur.path });
      };
      window.addEventListener('resize', () => {
        if (document.getElementById('viewer').classList.contains('open')) applyTransform();
      });
      document.addEventListener('keydown', (e) => {
        if (e.target && (e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA')) return;
        if (!document.getElementById('viewer').classList.contains('open')) return;
        if (e.key === 'Escape') { openViewer(null); }
        else if (e.key === 'ArrowLeft') { e.preventDefault(); document.getElementById('btnPrev').click(); }
        else if (e.key === 'ArrowRight') { e.preventDefault(); document.getElementById('btnNext').click(); }
        else if (e.key === '+' || e.key === '=') { zoom = Math.min(5, zoom * 1.25); applyTransform(); }
        else if (e.key === '-') { zoom = Math.max(0.25, zoom / 1.25); applyTransform(); }
        else if (e.key === '0') { zoom = 1; rot = 0; applyTransform(); }
      });
    </script>
    </body>
    </html>
    """
}
