import Foundation

/// Built-in desktop media player (`idesk://media` backed by a hidden file in Downloads so `<video>` and `<audio>`
/// stream local media files directly via `loadFileURL(..., allowingReadAccessTo: FileStore.downloads)`).
enum MediaPlayerApp {
    static let pageName = ".iDesk-media.html"
    static let audioExtensions: Set<String> = ["mp3", "m4a", "wav", "aac", "flac", "ogg", "aiff", "caf"]
    static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "webm"]
    static let allExtensions: Set<String> = audioExtensions.union(videoExtensions)

    private static var requestedPath: String?

    static var pageURL: URL {
        FileStore.downloads.appendingPathComponent(pageName)
    }

    static func isMediaPage(_ url: URL) -> Bool {
        if url.scheme == "idesk", url.host == DesktopPage.media.rawValue { return true }
        guard url.isFileURL else { return false }
        return url.standardizedFileURL.path == pageURL.standardizedFileURL.path
    }

    static func canPlay(_ url: URL) -> Bool {
        allExtensions.contains(url.pathExtension.lowercased())
    }

    static func play(path: String?) {
        requestedPath = path
        let model = DesktopModel.shared
        if let existing = model.windows.first(where: { $0.systemPage == .media }) {
            model.focus(existing)
            DesktopPages.refresh(only: .media)
        } else {
            model.openPage(.media)
        }
    }

    static func writePage() -> URL {
        try? Data(html.utf8).write(to: pageURL, options: .atomic)
        return pageURL
    }

    private struct MediaItem {
        let name: String
        let path: String
        let url: String
        let ext: String
        let kind: String
        let size: String
        let folder: String
        let date: TimeInterval
    }

    private static func scanMedia() -> [MediaItem] {
        FileStore.scanFiles(extensions: allExtensions).map { file in
            MediaItem(
                name: file.name,
                path: file.path,
                url: file.encodedPath,
                ext: file.ext.uppercased(),
                kind: videoExtensions.contains(file.ext) ? "video" : "audio",
                size: file.sizeText,
                folder: file.folder,
                date: file.date
            )
        }
    }

    static func state() -> [String: Any] {
        let items = scanMedia()
        let req = requestedPath
        requestedPath = nil
        return [
            "requestedPath": req as Any,
            "items": items.map { item -> [String: Any] in
                [
                    "name": item.name,
                    "path": item.path,
                    "url": item.url,
                    "ext": item.ext,
                    "kind": item.kind,
                    "size": item.size,
                    "folder": item.folder,
                ]
            },
            "strings": [
                "title": String(localized: "Media Player"),
                "all": String(localized: "All Media"),
                "audio": String(localized: "Audio"),
                "video": String(localized: "Video"),
                "search": String(localized: "Filter media…"),
                "emptyTitle": String(localized: "No audio or video files"),
                "emptySub": String(localized: "Download or save MP3, M4A, MP4, or MOV files into Downloads to play them here."),
                "openFiles": String(localized: "Open Files"),
                "refresh": String(localized: "Refresh"),
                "reveal": String(localized: "Show in Files"),
                "copyPath": String(localized: "Copy Path"),
                "delete": String(localized: "Delete"),
                "confirmDelete": String(localized: "Click again to delete"),
                "prev": String(localized: "Previous"),
                "next": String(localized: "Next"),
                "play": String(localized: "Play"),
                "pause": String(localized: "Pause"),
                "shuffle": String(localized: "Shuffle"),
                "repeatOff": String(localized: "Repeat: Off"),
                "repeatAll": String(localized: "Repeat: All"),
                "repeatOne": String(localized: "Repeat: One"),
                "speed": String(localized: "Speed"),
                "noTrack": String(localized: "Select a file from the library to play"),
                "tracksCount": String(localized: "%d items"),
            ],
        ]
    }

    static func handle(_ body: [String: Any]) {
        let action = body["action"] as? String ?? ""
        let model = DesktopModel.shared
        switch action {
        case "refresh":
            DesktopPages.refresh(only: .media)
        case "openFiles":
            model.openPage(.files)
        case "reveal":
            guard let path = body["path"] as? String, let url = FileStore.resolve(path) else { return }
            let folder = url.deletingLastPathComponent()
            let rel = FileStore.relativePath(of: folder) ?? ""
            model.openPage(.files)
            if let w = model.windows.last(where: { $0.systemPage == .files }) { w.showFolder(rel) }
        case "copyPath":
            guard let path = body["path"] as? String else { return }
            ClipboardHistory.shared.copy(path)
            model.showToast(String(localized: "Copied path"))
        case "delete":
            guard let path = body["path"] as? String, let url = FileStore.resolve(path) else { return }
            do {
                try FileManager.default.removeItem(at: url)
                model.refreshFilesPages()
                DesktopPages.refresh(only: .media)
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
    <title>Media Player</title>
    <style>
      :root {
        --bg: #1e1e1e; --side: #252527; --card: #2c2c2f; --line: rgba(255,255,255,0.10);
        --text: rgba(255,255,255,0.92); --muted: rgba(255,255,255,0.58); --accent: #0a84ff; --danger: #ff453a;
      }
      * { box-sizing: border-box; }
      html, body { height: 100%; margin: 0; background: var(--bg); color: var(--text);
        font: 13px/1.45 -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; overflow: hidden;
        user-select: none; -webkit-user-select: none; }
      input { user-select: text; -webkit-user-select: text; }
      .shell { display: grid; grid-template-columns: 270px 1fr; height: 100vh; }
      .side { background: var(--side); border-right: 1px solid var(--line); display: flex; flex-direction: column; min-height: 0; }
      .sideHead { padding: 12px; border-bottom: 1px solid var(--line); display: flex; flex-direction: column; gap: 8px; }
      .row { display: flex; gap: 6px; align-items: center; }
      .tabs { display: grid; grid-template-columns: repeat(3, 1fr); gap: 4px; background: rgba(0,0,0,0.22); padding: 3px; border-radius: 9px; }
      .tab { border: 0; background: transparent; color: var(--muted); padding: 6px 6px; border-radius: 7px; font: 500 12px/1.2 inherit; cursor: pointer; }
      .tab.on { background: rgba(255,255,255,0.12); color: var(--text); }
      .search { width: 100%; border: 1px solid var(--line); background: rgba(0,0,0,0.25); color: var(--text);
        padding: 7px 10px; border-radius: 8px; font: inherit; outline: none; }
      .search:focus { border-color: var(--accent); }
      .list { flex: 1; overflow-y: auto; padding: 8px; display: flex; flex-direction: column; gap: 3px; }
      .item { width: 100%; border: 0; background: transparent; color: var(--text); text-align: left;
        padding: 8px 10px; border-radius: 8px; cursor: pointer; display: flex; align-items: center; gap: 9px; }
      .item:hover { background: rgba(255,255,255,0.06); }
      .item.on { background: rgba(10,132,255,0.22); box-shadow: inset 0 0 0 1px rgba(10,132,255,0.45); }
      .badge { flex: 0 0 auto; font: 600 10px/1 inherit; padding: 4px 6px; border-radius: 6px;
        background: rgba(255,255,255,0.09); color: #e5e5ea; letter-spacing: 0.03em; }
      .badge.video { background: rgba(191,90,242,0.22); color: #e5b8ff; }
      .badge.audio { background: rgba(10,132,255,0.22); color: #82c0ff; }
      .meta { min-width: 0; flex: 1; }
      .name { font-weight: 500; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
      .sub { font-size: 11px; color: var(--muted); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
      .sideFoot { padding: 8px 12px; border-top: 1px solid var(--line); display: flex; justify-content: space-between; align-items: center; font-size: 11px; color: var(--muted); }
      .main { display: flex; flex-direction: column; min-width: 0; min-height: 0; }
      .top { padding: 10px 16px; border-bottom: 1px solid var(--line); display: flex; justify-content: space-between; align-items: center; gap: 10px; }
      .now { min-width: 0; }
      .nowTitle { font: 600 14px/1.3 inherit; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
      .nowSub { font-size: 11.5px; color: var(--muted); }
      .actions { display: flex; gap: 6px; flex-wrap: wrap; }
      .btn { border: 1px solid var(--line); background: rgba(255,255,255,0.06); color: var(--text);
        padding: 6px 10px; border-radius: 7px; font: 500 12px/1.2 inherit; cursor: pointer; }
      .btn:hover { background: rgba(255,255,255,0.12); }
      .btn.on { background: rgba(10,132,255,0.28); border-color: rgba(10,132,255,0.55); color: #fff; }
      .btn.danger:hover, .btn.danger.armed { background: rgba(255,69,58,0.24); border-color: rgba(255,69,58,0.55); color: #ffd4d1; }
      .stage { flex: 1; min-height: 0; display: flex; align-items: center; justify-content: center; padding: 16px; position: relative; background: #141416; }
      video { max-width: 100%; max-height: 100%; border-radius: 10px; background: #000; box-shadow: 0 18px 48px rgba(0,0,0,0.55); display: none; }
      .audioStage { display: none; flex-direction: column; align-items: center; gap: 16px; max-width: 440px; width: 100%; text-align: center; }
      .disc { width: 152px; height: 152px; border-radius: 32px; background: linear-gradient(135deg, #0a84ff, #5e5ce6);
        display: flex; align-items: center; justify-content: center; box-shadow: 0 20px 50px rgba(10,132,255,0.25); }
      .disc svg { width: 64px; height: 64px; fill: rgba(255,255,255,0.92); }
      .eq { display: flex; gap: 5px; height: 22px; align-items: flex-end; }
      .eq span { width: 5px; height: 6px; border-radius: 3px; background: #0a84ff; opacity: 0.45; transition: height 0.2s; }
      .eq.playing span { animation: eqbar 0.9s ease-in-out infinite alternate; opacity: 1; }
      .eq.playing span:nth-child(2) { animation-delay: 0.18s; }
      .eq.playing span:nth-child(3) { animation-delay: 0.36s; }
      .eq.playing span:nth-child(4) { animation-delay: 0.12s; }
      .eq.playing span:nth-child(5) { animation-delay: 0.28s; }
      @keyframes eqbar { from { height: 5px; } to { height: 22px; } }
      .empty { text-align: center; max-width: 360px; color: var(--muted); display: flex; flex-direction: column; align-items: center; gap: 10px; }
      .empty h2 { margin: 0; color: var(--text); font: 600 15px/1.3 inherit; }
      .empty p { margin: 0; font-size: 12.5px; }
      .controls { padding: 12px 16px 14px; border-top: 1px solid var(--line); background: var(--side); display: flex; flex-direction: column; gap: 10px; }
      .seekRow { display: flex; align-items: center; gap: 10px; font: 500 11px/1 ui-monospace, SFMono-Regular, Menlo, monospace; color: var(--muted); }
      .seek { flex: 1; accent-color: var(--accent); cursor: pointer; }
      .bar { display: flex; align-items: center; justify-content: space-between; gap: 12px; flex-wrap: wrap; }
      .transport { display: flex; align-items: center; gap: 6px; }
      .playBtn { background: var(--accent); border-color: transparent; color: #fff; padding: 7px 16px; font-weight: 600; }
      .playBtn:hover { background: #0071e3; }
      .volBox { display: flex; align-items: center; gap: 8px; }
      .vol { width: 84px; accent-color: var(--accent); cursor: pointer; }
      .mpick { position: relative; }
      .mpickMenu { position: absolute; right: 0; bottom: calc(100% + 6px); min-width: 90px; background: #2c2c2e;
        border: 1px solid rgba(255,255,255,0.14); border-radius: 9px; padding: 4px; display: none;
        box-shadow: 0 12px 30px rgba(0,0,0,0.45); z-index: 30; }
      .mpickMenu.open { display: block; }
      .mpickOpt { width: 100%; border: 0; background: transparent; color: var(--text); padding: 6px 10px; border-radius: 6px;
        text-align: left; font: inherit; cursor: pointer; display: block; }
      .mpickOpt:hover { background: rgba(255,255,255,0.08); }
      .mpickOpt.on { background: rgba(10,132,255,0.28); color: #fff; }
    </style>
    </head>
    <body>
    <div class="shell">
      <aside class="side">
        <div class="sideHead">
          <div class="tabs">
            <button class="tab on" data-filter="all" id="tabAll"></button>
            <button class="tab" data-filter="audio" id="tabAudio"></button>
            <button class="tab" data-filter="video" id="tabVideo"></button>
          </div>
          <input class="search" id="search" type="search" autocomplete="off">
        </div>
        <div class="list" id="list"></div>
        <div class="sideFoot">
          <span id="countLabel"></span>
          <div class="row">
            <button class="btn" id="btnFiles"></button>
            <button class="btn" id="btnRefresh"></button>
          </div>
        </div>
      </aside>
      <main class="main">
        <header class="top">
          <div class="now">
            <div class="nowTitle" id="nowTitle"></div>
            <div class="nowSub" id="nowSub"></div>
          </div>
          <div class="actions" id="trackActions" style="display:none">
            <button class="btn" id="btnReveal"></button>
            <button class="btn" id="btnCopyPath"></button>
            <button class="btn danger" id="btnDelete"></button>
          </div>
        </header>
        <section class="stage">
          <video id="vid" controls playsinline></video>
          <audio id="aud" preload="metadata"></audio>
          <div class="audioStage" id="audioStage">
            <div class="disc">
              <svg viewBox="0 0 24 24"><path d="M12 3v10.55A4 4 0 1 0 14 17V7h4V3h-6z"/></svg>
            </div>
            <div class="eq" id="eq"><span></span><span></span><span></span><span></span><span></span></div>
            <div style="font:600 16px/1.3 inherit" id="audioName"></div>
            <div style="font-size:12px;color:var(--muted)" id="audioMeta"></div>
          </div>
          <div class="empty" id="empty">
            <h2 id="emptyTitle"></h2>
            <p id="emptySub"></p>
            <button class="btn" id="btnEmptyFiles"></button>
          </div>
        </section>
        <footer class="controls">
          <div class="seekRow">
            <span id="tCur">0:00</span>
            <input class="seek" id="seek" type="range" min="0" max="1000" value="0">
            <span id="tDur">0:00</span>
          </div>
          <div class="bar">
            <div class="transport">
              <button class="btn" id="btnPrev"></button>
              <button class="btn" id="btnBack10">-10s</button>
              <button class="btn playBtn" id="btnPlay"></button>
              <button class="btn" id="btnFwd10">+10s</button>
              <button class="btn" id="btnNext"></button>
            </div>
            <div class="volBox">
              <button class="btn" id="btnShuffle"></button>
              <button class="btn" id="btnRepeat"></button>
              <div class="mpick" id="speedPick">
                <button class="btn" id="btnSpeed">1.0x</button>
                <div class="mpickMenu" id="speedMenu">
                  <button class="mpickOpt" data-rate="0.5">0.5x</button>
                  <button class="mpickOpt" data-rate="0.75">0.75x</button>
                  <button class="mpickOpt on" data-rate="1">1.0x</button>
                  <button class="mpickOpt" data-rate="1.25">1.25x</button>
                  <button class="mpickOpt" data-rate="1.5">1.5x</button>
                  <button class="mpickOpt" data-rate="2">2.0x</button>
                </div>
              </div>
              <input class="vol" id="vol" type="range" min="0" max="1" step="0.02" value="1">
            </div>
          </div>
        </footer>
      </main>
    </div>
    <script>
      const send = (payload) => window.webkit?.messageHandlers?.ideskPage?.postMessage({ page: 'media', ...payload });
      let S = { items: [], strings: {} };
      let filter = 'all';
      let query = '';
      let currentPath = null;
      let lastReq = null;
      let shuffle = false;
      let repeatMode = 'all'; // off | all | one
      let rate = 1;
      let seeking = false;
      let armedDelete = false;
      let deleteTimer = null;

      function disarmDelete() {
        armedDelete = false;
        if (deleteTimer) { clearTimeout(deleteTimer); deleteTimer = null; }
        const b = document.getElementById('btnDelete');
        b.classList.remove('armed');
        b.textContent = (S.strings && S.strings.delete) || 'Delete';
      }

      const vid = document.getElementById('vid');
      const aud = document.getElementById('aud');
      const audioStage = document.getElementById('audioStage');
      const empty = document.getElementById('empty');
      const seek = document.getElementById('seek');
      const eq = document.getElementById('eq');

      const fmt = (sec) => {
        if (!Number.isFinite(sec) || sec < 0) return '0:00';
        const s = Math.floor(sec);
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        const r = String(s % 60).padStart(2, '0');
        return h > 0 ? `${h}:${String(m).padStart(2, '0')}:${r}` : `${m}:${r}`;
      };

      const activePlayer = () => {
        const cur = S.items.find(x => x.path === currentPath);
        return cur && cur.kind === 'video' ? vid : aud;
      };

      const filteredItems = () => S.items.filter(x => {
        if (filter !== 'all' && x.kind !== filter) return false;
        if (query) {
          const q = query.toLowerCase();
          return x.name.toLowerCase().includes(q) || x.folder.toLowerCase().includes(q);
        }
        return true;
      });

      function updatePlayUI() {
        const cur = S.items.find(x => x.path === currentPath);
        const p = activePlayer();
        const playing = cur && !p.paused && !p.ended;
        const st = S.strings || {};
        document.getElementById('btnPlay').textContent = playing ? (st.pause || 'Pause') : (st.play || 'Play');
        eq.classList.toggle('playing', !!playing);
        const d = p.duration || 0;
        const c = p.currentTime || 0;
        document.getElementById('tCur').textContent = fmt(c);
        document.getElementById('tDur').textContent = fmt(d);
        if (!seeking) seek.value = d > 0 ? Math.round((c / d) * 1000) : 0;
      }

      function loadTrack(item, autoplay) {
        disarmDelete();
        if (!item) {
          currentPath = null;
          vid.pause(); aud.pause();
          vid.style.display = 'none';
          audioStage.style.display = 'none';
          empty.style.display = S.items.length ? 'none' : 'flex';
          document.getElementById('trackActions').style.display = 'none';
          document.getElementById('nowTitle').textContent = S.strings.noTrack || '';
          document.getElementById('nowSub').textContent = '';
          renderList();
          updatePlayUI();
          return;
        }
        empty.style.display = 'none';
        currentPath = item.path;
        document.getElementById('trackActions').style.display = 'flex';
        document.getElementById('nowTitle').textContent = item.name;
        document.getElementById('nowSub').textContent = `${item.ext} - ${item.size} - ${item.folder}`;
        const vol = parseFloat(document.getElementById('vol').value) || 1;
        if (item.kind === 'video') {
          aud.pause(); aud.removeAttribute('src'); aud.load();
          audioStage.style.display = 'none';
          vid.style.display = 'block';
          if (vid.getAttribute('data-path') !== item.path) {
            vid.setAttribute('data-path', item.path);
            vid.src = item.url;
          }
          vid.volume = vol;
          vid.playbackRate = rate;
          if (autoplay) vid.play().catch(() => {});
        } else {
          vid.pause(); vid.removeAttribute('src'); vid.load();
          vid.style.display = 'none';
          audioStage.style.display = 'flex';
          document.getElementById('audioName').textContent = item.name;
          document.getElementById('audioMeta').textContent = `${item.ext} - ${item.size} - ${item.folder}`;
          if (aud.getAttribute('data-path') !== item.path) {
            aud.setAttribute('data-path', item.path);
            aud.src = item.url;
          }
          aud.volume = vol;
          aud.playbackRate = rate;
          if (autoplay) aud.play().catch(() => {});
        }
        renderList();
        updatePlayUI();
      }

      function nextTrack(fromAuto) {
        const list = filteredItems();
        if (!list.length) return;
        const cur = list.find(x => x.path === currentPath);
        if (fromAuto && repeatMode === 'one' && cur) {
          const p = activePlayer();
          p.currentTime = 0;
          p.play().catch(() => {});
          return;
        }
        let idx = list.findIndex(x => x.path === currentPath);
        if (shuffle && list.length > 1) {
          let r = idx;
          while (r === idx) r = Math.floor(Math.random() * list.length);
          idx = r;
        } else {
          idx += 1;
          if (idx >= list.length) {
            if (fromAuto && repeatMode === 'off') return;
            idx = 0;
          }
        }
        loadTrack(list[idx], true);
      }

      function prevTrack() {
        const list = filteredItems();
        if (!list.length) return;
        const p = activePlayer();
        if (p.currentTime > 3) { p.currentTime = 0; return; }
        let idx = list.findIndex(x => x.path === currentPath);
        idx = idx <= 0 ? list.length - 1 : idx - 1;
        loadTrack(list[idx], true);
      }

      function renderList() {
        const listEl = document.getElementById('list');
        const list = filteredItems();
        listEl.innerHTML = '';
        list.forEach(item => {
          const btn = document.createElement('button');
          btn.className = 'item' + (item.path === currentPath ? ' on' : '');
          const badge = document.createElement('span');
          badge.className = 'badge ' + item.kind;
          badge.textContent = item.ext;
          const meta = document.createElement('div');
          meta.className = 'meta';
          const name = document.createElement('div');
          name.className = 'name';
          name.textContent = item.name;
          const sub = document.createElement('div');
          sub.className = 'sub';
          sub.textContent = `${item.size} - ${item.folder}`;
          meta.appendChild(name);
          meta.appendChild(sub);
          btn.appendChild(badge);
          btn.appendChild(meta);
          btn.onclick = () => loadTrack(item, true);
          listEl.appendChild(btn);
        });
        const tpl = S.strings.tracksCount || '%d items';
        document.getElementById('countLabel').textContent = tpl.replace('%d', String(list.length));
        empty.style.display = S.items.length === 0 ? 'flex' : 'none';
      }

      function renderStrings() {
        const st = S.strings || {};
        document.title = st.title || 'Media Player';
        document.getElementById('tabAll').textContent = st.all || 'All Media';
        document.getElementById('tabAudio').textContent = st.audio || 'Audio';
        document.getElementById('tabVideo').textContent = st.video || 'Video';
        document.getElementById('search').placeholder = st.search || 'Filter media...';
        document.getElementById('btnFiles').textContent = st.openFiles || 'Open Files';
        document.getElementById('btnRefresh').textContent = st.refresh || 'Refresh';
        document.getElementById('btnReveal').textContent = st.reveal || 'Show in Files';
        document.getElementById('btnCopyPath').textContent = st.copyPath || 'Copy Path';
        if (!armedDelete) document.getElementById('btnDelete').textContent = st.delete || 'Delete';
        document.getElementById('emptyTitle').textContent = st.emptyTitle || 'No audio or video files';
        document.getElementById('emptySub').textContent = st.emptySub || '';
        document.getElementById('btnEmptyFiles').textContent = st.openFiles || 'Open Files';
        document.getElementById('btnPrev').textContent = st.prev || 'Previous';
        document.getElementById('btnNext').textContent = st.next || 'Next';
        document.getElementById('btnShuffle').textContent = st.shuffle || 'Shuffle';
        document.getElementById('btnShuffle').classList.toggle('on', shuffle);
        const repKey = repeatMode === 'one' ? 'repeatOne' : repeatMode === 'all' ? 'repeatAll' : 'repeatOff';
        document.getElementById('btnRepeat').textContent = st[repKey] || repeatMode;
        document.getElementById('btnRepeat').classList.toggle('on', repeatMode !== 'off');
        if (!currentPath) document.getElementById('nowTitle').textContent = st.noTrack || '';
      }

      window.__ideskState = (state) => {
        S = state || { items: [], strings: {} };
        renderStrings();
        const req = S.requestedPath;
        if (req && req !== lastReq) {
          lastReq = req;
          const target = S.items.find(x => x.path === req);
          if (target) { loadTrack(target, true); return; }
        }
        if (currentPath && !S.items.some(x => x.path === currentPath)) {
          loadTrack(S.items[0] || null, false);
          return;
        }
        if (!currentPath && S.items.length) {
          loadTrack(S.items[0], false);
          return;
        }
        renderList();
        updatePlayUI();
      };

      window.__ideskMediaNext = () => { nextTrack(false); return true; };

      [vid, aud].forEach(el => {
        el.addEventListener('timeupdate', updatePlayUI);
        el.addEventListener('play', updatePlayUI);
        el.addEventListener('pause', updatePlayUI);
        el.addEventListener('loadedmetadata', updatePlayUI);
        el.addEventListener('ended', () => nextTrack(true));
      });

      document.querySelectorAll('.tab').forEach(btn => {
        btn.onclick = () => {
          filter = btn.dataset.filter;
          document.querySelectorAll('.tab').forEach(b => b.classList.toggle('on', b === btn));
          renderList();
        };
      });
      document.getElementById('search').oninput = (e) => { query = e.target.value; renderList(); };
      document.getElementById('btnFiles').onclick = () => send({ action: 'openFiles' });
      document.getElementById('btnEmptyFiles').onclick = () => send({ action: 'openFiles' });
      document.getElementById('btnRefresh').onclick = () => send({ action: 'refresh' });
      document.getElementById('btnReveal').onclick = () => currentPath && send({ action: 'reveal', path: currentPath });
      document.getElementById('btnCopyPath').onclick = () => currentPath && send({ action: 'copyPath', path: currentPath });
      document.getElementById('btnDelete').onclick = () => {
        const cur = S.items.find(x => x.path === currentPath);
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
      document.getElementById('btnPlay').onclick = () => {
        const cur = S.items.find(x => x.path === currentPath) || filteredItems()[0];
        if (!cur) return;
        if (cur.path !== currentPath) { loadTrack(cur, true); return; }
        const p = activePlayer();
        if (p.paused) p.play().catch(() => {}); else p.pause();
      };
      document.getElementById('btnPrev').onclick = prevTrack;
      document.getElementById('btnNext').onclick = () => nextTrack(false);
      document.getElementById('btnBack10').onclick = () => { const p = activePlayer(); p.currentTime = Math.max(0, (p.currentTime || 0) - 10); };
      document.getElementById('btnFwd10').onclick = () => { const p = activePlayer(); p.currentTime = Math.min(p.duration || 0, (p.currentTime || 0) + 10); };
      document.getElementById('btnShuffle').onclick = () => { shuffle = !shuffle; renderStrings(); };
      document.getElementById('btnRepeat').onclick = () => {
        repeatMode = repeatMode === 'off' ? 'all' : repeatMode === 'all' ? 'one' : 'off';
        renderStrings();
      };
      document.getElementById('vol').oninput = (e) => {
        const v = parseFloat(e.target.value);
        vid.volume = v; aud.volume = v;
      };
      seek.oninput = () => {
        seeking = true;
        const p = activePlayer();
        if (p.duration) p.currentTime = (parseFloat(seek.value) / 1000) * p.duration;
      };
      seek.onchange = () => { seeking = false; };

      const speedMenu = document.getElementById('speedMenu');
      document.getElementById('btnSpeed').onclick = (e) => { e.stopPropagation(); speedMenu.classList.toggle('open'); };
      document.querySelectorAll('#speedMenu .mpickOpt').forEach(opt => {
        opt.onclick = () => {
          rate = parseFloat(opt.dataset.rate) || 1;
          vid.playbackRate = rate; aud.playbackRate = rate;
          document.getElementById('btnSpeed').textContent = opt.textContent;
          document.querySelectorAll('#speedMenu .mpickOpt').forEach(o => o.classList.toggle('on', o === opt));
          speedMenu.classList.remove('open');
        };
      });
      document.addEventListener('click', () => speedMenu.classList.remove('open'));
      document.addEventListener('keydown', (e) => {
        if (e.target && (e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA')) return;
        if (e.key === ' ') {
          e.preventDefault();
          document.getElementById('btnPlay').click();
        } else if (e.key === 'ArrowLeft') {
          e.preventDefault();
          const p = activePlayer();
          p.currentTime = Math.max(0, (p.currentTime || 0) - 5);
        } else if (e.key === 'ArrowRight') {
          e.preventDefault();
          const p = activePlayer();
          if (Number.isFinite(p.duration)) p.currentTime = Math.min(p.duration, (p.currentTime || 0) + 5);
        }
      });
    </script>
    </body>
    </html>
    """
}
