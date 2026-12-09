import Foundation
import WebKit

/// Built-in Code & Text Editor (`idesk://editor/<path in Files>`): file tree sidebar, line numbers,
/// lightweight syntax highlighting, find & replace, word wrap toggle, auto-indent, and script runner.
enum TextEditor {
    /// Bigger files open as a page instead (a text area this big is slow to type in).
    static let maxSize = 1_000_000

    static func url(for path: String) -> URL { DesktopPage.editor.url(forFile: path) }

    /// The path in Files of the file an editor window shows.
    static func path(of url: URL) -> String? { DesktopPage.editor.filePath(of: url) }

    /// A text or source-code file small enough to edit.
    static func canEdit(_ file: URL) -> Bool {
        guard QuickLook.kind(of: file) == .text else { return false }
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return size <= maxSize
    }

    static func save(_ text: String, to url: URL) {
        guard let path = path(of: url), let file = FileStore.resolve(path) else { return }
        do {
            try Data(text.utf8).write(to: file, options: .atomic)
        } catch {
            DesktopModel.shared.showToast(String(localized: "Could not save \(file.lastPathComponent)."))
        }
    }

    /// Save as: a copy under a new name in the same folder; the window then edits the copy.
    static func saveAs(_ text: String, name: String, from url: URL, in webView: WKWebView) {
        let m = DesktopModel.shared
        guard var name = FileStore.cleanName(name) else { return }
        if (name as NSString).pathExtension.isEmpty { name += ".txt" }
        let folder = path(of: url).flatMap(FileStore.resolve)?.deletingLastPathComponent() ?? FileStore.downloads
        let file = folder.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: file.path) else {
            m.showToast(String(localized: "“\(name)” already exists here.")); return
        }
        guard (try? Data(text.utf8).write(to: file, options: .atomic)) != nil, let newPath = FileStore.relativePath(of: file) else {
            m.showToast(String(localized: "Could not save \(name).")); return
        }
        DesktopPage.editor.load(in: webView, address: Self.url(for: newPath))
        m.refreshFilesPages()
        m.showToast(String(localized: "Saved as \(name)."))
    }

    /// Create a new text/code file in the same folder as `url` and open it in `webView`.
    static func newFile(named rawName: String, beside url: URL, in webView: WKWebView) {
        let m = DesktopModel.shared
        guard let name = FileStore.cleanName(rawName) else { return }
        let folder = path(of: url).flatMap(FileStore.resolve)?.deletingLastPathComponent() ?? FileStore.downloads
        let file = folder.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: file.path) else {
            m.showToast(String(localized: "“\(name)” already exists here.")); return
        }
        guard (try? Data().write(to: file, options: .atomic)) != nil,
              let newPath = FileStore.relativePath(of: file) else {
            m.showToast(String(localized: "Could not save \(name).")); return
        }
        DesktopPage.editor.load(in: webView, address: Self.url(for: newPath))
        m.refreshFilesPages()
    }

    /// Preview `.html` in Browser or run `.sh`/`.py`/`.js` scripts stored inside `Linux/...` in Terminal.
    static func runOrPreview(url: URL) {
        let m = DesktopModel.shared
        guard let rel = path(of: url), let file = FileStore.resolve(rel) else { return }
        let ext = file.pathExtension.lowercased()
        if ext == "html" || ext == "htm" {
            m.openWindow(file)
            return
        }
        let interpreter: String? = switch ext {
        case "sh": "sh"
        case "py": "python3"
        case "js", "mjs": "node"
        default: nil
        }
        guard let cmd = interpreter else { return }
        let linuxPrefix = FileStore.linuxName + "/"
        guard rel.hasPrefix(linuxPrefix) else {
            m.showToast(String(localized: "Move script into Linux folder to run in Terminal"))
            return
        }
        let linuxPath = "/" + String(rel.dropFirst(linuxPrefix.count))
        let escaped = linuxPath.replacingOccurrences(of: "'", with: "'\\''")
        m.openTerminal()
        let fullCmd = "\(cmd) '\(escaped)'\n"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard let term = m.windows.last(where: { $0.kind == .terminal }) ?? m.focused,
                  let session = term.terminal else { return }
            TerminalMods.send(fullCmd, to: session)
        }
    }

    private static func siblingTree(for file: URL?) -> [[String: Any]] {
        let folder = file?.deletingLastPathComponent() ?? FileStore.downloads
        let folderRel = FileStore.relativePath(of: folder) ?? ""
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var list: [[String: Any]] = []
        let sorted = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        for item in sorted {
            let isDir = FileStore.isFolder(item)
            if !isDir && !canEdit(item) { continue }
            guard let rel = FileStore.relativePath(of: item) else { continue }
            var children: [[String: Any]] = []
            if isDir, let sub = try? fm.contentsOfDirectory(
                at: item,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) {
                for s in sub.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }).prefix(60) {
                    if !FileStore.isFolder(s), canEdit(s), let sRel = FileStore.relativePath(of: s) {
                        children.append([
                            "name": s.lastPathComponent,
                            "path": sRel,
                            "isFolder": false,
                        ])
                    }
                }
            }
            list.append([
                "name": item.lastPathComponent,
                "path": rel,
                "folder": folderRel,
                "isFolder": isDir,
                "children": children,
            ])
        }
        return list
    }

    private static func language(for ext: String) -> String {
        switch ext.lowercased() {
        case "swift": return "swift"
        case "py": return "python"
        case "js", "mjs", "jsx": return "js"
        case "ts", "tsx": return "ts"
        case "html", "htm", "xml", "svg": return "html"
        case "css": return "css"
        case "json": return "json"
        case "sh", "bash", "zsh": return "sh"
        case "md": return "md"
        case "c", "h", "cpp", "hpp", "m": return "c"
        case "yml", "yaml": return "yaml"
        default: return "plain"
        }
    }

    static func html(for url: URL) -> String {
        let relPath = path(of: url) ?? ""
        let file = path(of: url).flatMap(FileStore.resolve)
        let text = file.flatMap { try? Data(contentsOf: $0) }.map { String(decoding: $0, as: UTF8.self) }
        let ext = file?.pathExtension.lowercased() ?? "txt"
        let lang = language(for: ext)
        let canPreview = ext == "html" || ext == "htm"
        let canRun = ["sh", "py", "js", "mjs"].contains(ext)

        let strings: [String: Any] = [
            "text": text ?? "",
            "path": relPath,
            "ext": ext,
            "lang": lang,
            "canPreview": canPreview,
            "canRun": canRun,
            "tree": siblingTree(for: file),
            "missing": text == nil,
            "name": file?.lastPathComponent ?? "",
            "saved": String(localized: "Saved"), "editing": String(localized: "Editing…"),
            "save": String(localized: "Save"), "gone": String(localized: "This file is no longer in Files."),
            "words": String(localized: "words"), "lines": String(localized: "lines"),
            "find": String(localized: "Find"), "replaceWith": String(localized: "Replace with"),
            "replace": String(localized: "Replace"), "replaceAll": String(localized: "Replace all"),
            "notFound": String(localized: "Not found"), "of": String(localized: "of"),
            "saveAs": String(localized: "Save as…"), "newName": String(localized: "New file name"),
            "cancel": String(localized: "Cancel"), "replaced": String(localized: "replaced"),
            "files": String(localized: "Files"),
            "newFile": String(localized: "New File"),
            "wrapOn": String(localized: "Wrap: On"),
            "wrapOff": String(localized: "Wrap: Off"),
            "run": String(localized: "Run"),
            "preview": String(localized: "Preview"),
            "explorer": String(localized: "Explorer"),
        ]
        let data = (try? JSONSerialization.data(withJSONObject: strings)) ?? Data("{}".utf8)
        let title = (file?.lastPathComponent ?? "")
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <title>\(title)</title>
        <style>\(css)</style><script>const T = \(String(decoding: data, as: UTF8.self)); const BRIDGE = '\(DesktopPages.messageName)';</script>
        </head><body>
        <div class="bar">
          <button id="bTree"></button>
          <span id="name"></span>
          <span class="langBadge" id="langBadge"></span>
          <span class="grow"></span>
          <span id="count"></span>
          <span id="status"></span>
          <button id="bWrap"></button>
          <button id="bRun" hidden></button>
          <button id="bFind" onclick="ideskFind()"></button>
          <button id="bSaveAs" onclick="openSaveAs()"></button>
          <button id="bSave" class="primary" onclick="save()"></button>
        </div>
        <div class="bar sub" id="findbar" hidden>
          <input id="fq"><input id="fr"><span id="fc"></span>
          <button onclick="ideskFindNext(-1)">↑</button><button onclick="ideskFindNext(1)">↓</button>
          <button id="bRep" onclick="replaceOne()"></button><button id="bRepAll" onclick="replaceAll()"></button>
          <span class="grow"></span><button onclick="closeFind()">×</button>
        </div>
        <div class="bar sub" id="saveas" hidden>
          <input id="sn" style="width:280px"><button id="bSaveAs2" class="primary" onclick="commitSaveAs()"></button>
          <button id="bCancel" onclick="closeSaveAs()"></button>
        </div>
        <div class="main">
          <aside class="tree" id="tree">
            <div class="treeHead">
              <span id="treeTitle"></span>
              <button id="bNewFile">+</button>
            </div>
            <div class="treeNewRow" id="newFileRow" hidden>
              <input id="newFileInput" autocapitalize="off" autocorrect="off" autocomplete="off">
            </div>
            <div class="treeList" id="treeList"></div>
          </aside>
          <div class="editorArea">
            <div class="gutter" id="gutter"></div>
            <div class="wrap" id="wrap">
              <div id="hl"></div>
              <textarea id="t" spellcheck="false" autocapitalize="off" autocomplete="off" autocorrect="off"></textarea>
            </div>
          </div>
        </div>
        <script>\(script)</script>
        </body></html>
        """
    }

    private static let css = #"""
    :root { color-scheme: dark; }
    /* No text autosizing: hl and textarea must match glyphs line-for-line. */
    html { -webkit-text-size-adjust: 100%; text-size-adjust: 100%; }
    html, body { margin: 0; height: 100%; background: #1e1e1e; color: rgba(255,255,255,0.92); font: 13.5px -apple-system, sans-serif; }
    body { display: flex; flex-direction: column; overflow: hidden; }
    .bar { display: flex; align-items: center; gap: 8px; padding: 8px 12px; background: #252527; border-bottom: 1px solid rgba(255,255,255,0.10); flex-wrap: wrap; user-select: none; -webkit-user-select: none; }
    .bar.sub { background: #1a1a1c; padding: 6px 12px; }
    .bar[hidden], button[hidden], .treeNewRow[hidden] { display: none; }
    .grow { flex: 1; }
    #name { font-weight: 600; }
    .langBadge { font: 600 10.5px/1 ui-monospace, Menlo, monospace; padding: 3px 6px; border-radius: 5px;
      background: rgba(10,132,255,0.18); color: #82c0ff; text-transform: uppercase; }
    #count, #status, #fc { color: rgba(255,255,255,0.58); font-size: 12px; }
    #fc { min-width: 70px; }
    button { background: #343438; color: rgba(255,255,255,0.92); border: 1px solid rgba(255,255,255,0.10); border-radius: 7px; padding: 5px 10px; font: inherit; font-size: 12.5px; white-space: nowrap; cursor: pointer; }
    button:hover { background: #424246; }
    button.on { background: rgba(10,132,255,0.28); border-color: rgba(10,132,255,0.55); color: #fff; }
    button.primary { background: #0a84ff; border-color: transparent; color: #fff; }
    button.primary:hover { background: #0071e3; }
    input { background: #1a1a1c; color: rgba(255,255,255,0.92); border: 1px solid rgba(255,255,255,0.12); border-radius: 7px; padding: 5px 9px; font: inherit; font-size: 12.5px; width: 150px; outline: none; user-select: text; -webkit-user-select: text; }
    input:focus { border-color: #0a84ff; }
    .main { flex: 1; min-height: 0; display: flex; }
    .tree { width: 215px; background: #252527; border-right: 1px solid rgba(255,255,255,0.10); display: flex; flex-direction: column; min-height: 0; user-select: none; -webkit-user-select: none; }
    .tree.closed { display: none; }
    .treeHead { padding: 8px 10px; border-bottom: 1px solid rgba(255,255,255,0.10); display: flex; justify-content: space-between; align-items: center;
      font: 600 11px/1.2 inherit; text-transform: uppercase; letter-spacing: 0.04em; color: rgba(255,255,255,0.58); }
    .treeNewRow { padding: 6px; border-bottom: 1px solid rgba(255,255,255,0.10); }
    .treeNewRow input { width: 100%; }
    .treeList { flex: 1; overflow-y: auto; padding: 6px; display: flex; flex-direction: column; gap: 2px; }
    .tItem { width: 100%; border: 0; background: transparent; color: rgba(255,255,255,0.85); text-align: left; padding: 5px 8px;
      border-radius: 6px; font-size: 12px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .tItem:hover { background: rgba(255,255,255,0.06); }
    .tItem.on { background: rgba(10,132,255,0.24); color: #fff; }
    .tDir { font-size: 11px; color: rgba(255,255,255,0.58); padding: 5px 8px 2px; font-weight: 600; }
    .editorArea { flex: 1; min-width: 0; display: flex; position: relative; background: #1e1e1e; }
    .gutter { width: 48px; padding: 14px 8px 14px 4px; background: #1a1a1c; border-right: 1px solid rgba(255,255,255,0.08);
      color: rgba(255,255,255,0.40); text-align: right; font: 14px/1.55 ui-monospace, Menlo, monospace; overflow: hidden; user-select: none; white-space: pre; }
    .wrap { flex: 1; min-width: 0; position: relative; }
    #hl, textarea { position: absolute; inset: 0; margin: 0; box-sizing: border-box; padding: 14px 16px; overflow: auto;
      font: 14px/1.55 ui-monospace, Menlo, monospace; tab-size: 4; white-space: pre; overflow-wrap: normal; word-break: normal; }
    .wrap.soft #hl, .wrap.soft textarea { white-space: pre-wrap; overflow-wrap: break-word; }
    #hl { color: #e2e8f0; pointer-events: none; }
    #hl .tok-kw { color: #c084fc; }
    #hl .tok-str { color: #86efac; }
    #hl .tok-com { color: #64748b; }
    #hl .tok-num { color: #fbbf24; }
    #hl .tok-tag { color: #60a5fa; }
    #hl mark { color: inherit; background: rgba(255, 214, 10, 0.34); border-radius: 2px; }
    #hl mark.now { background: rgba(255, 159, 10, 0.72); }
    textarea { width: 100%; height: 100%; resize: none; border: 0; outline: none; background: transparent;
      color: transparent; -webkit-text-fill-color: transparent; caret-color: #f8fafc; }
    """#

    private static let script = #"""
    const $ = id => document.getElementById(id);
    const t = $('t'), hl = $('hl'), gutter = $('gutter'), wrap = $('wrap'), status = $('status'), fq = $('fq'), fr = $('fr');
    $('name').textContent = T.name;
    $('langBadge').textContent = T.ext || 'txt';
    $('bTree').textContent = T.explorer || 'Explorer';
    $('treeTitle').textContent = T.files || 'Files';
    $('bSave').textContent = T.save; $('bSaveAs').textContent = T.saveAs; $('bFind').textContent = T.find;
    $('bRep').textContent = T.replace; $('bRepAll').textContent = T.replaceAll;
    $('bSaveAs2').textContent = T.save; $('bCancel').textContent = T.cancel;
    fq.placeholder = T.find; fr.placeholder = T.replaceWith; $('sn').placeholder = T.newName;

    let softWrap = (T.lang === 'plain' || T.lang === 'md');
    function updateWrapUI() {
      wrap.classList.toggle('soft', softWrap);
      $('bWrap').textContent = softWrap ? (T.wrapOn || 'Wrap: On') : (T.wrapOff || 'Wrap: Off');
      $('bWrap').classList.toggle('on', softWrap);
    }
    updateWrapUI();
    $('bWrap').onclick = () => { softWrap = !softWrap; updateWrapUI(); };

    let treeOpen = (T.tree && T.tree.length > 1);
    $('tree').classList.toggle('closed', !treeOpen);
    $('bTree').classList.toggle('on', treeOpen);
    $('bTree').onclick = () => {
      treeOpen = !treeOpen;
      $('tree').classList.toggle('closed', !treeOpen);
      $('bTree').classList.toggle('on', treeOpen);
    };

    if (T.canPreview || T.canRun) {
      $('bRun').hidden = false;
      $('bRun').textContent = T.canPreview ? (T.preview || 'Preview') : (T.run || 'Run');
      $('bRun').onclick = () => {
        if (t.value !== last) save();
        window.webkit.messageHandlers[BRIDGE].postMessage({ action: 'runScript' });
      };
    }

    function renderTree() {
      const box = $('treeList');
      box.innerHTML = '';
      (T.tree || []).forEach(entry => {
        if (entry.isFolder) {
          const d = document.createElement('div');
          d.className = 'tDir';
          d.textContent = entry.name + '/';
          box.appendChild(d);
          (entry.children || []).forEach(ch => {
            const b = document.createElement('button');
            b.className = 'tItem' + (ch.path === T.path ? ' on' : '');
            b.style.paddingLeft = '16px';
            b.textContent = ch.name;
            b.onclick = () => {
              if (t.value !== last) save();
              window.webkit.messageHandlers[BRIDGE].postMessage({ action: 'openFile', path: ch.path });
            };
            box.appendChild(b);
          });
        } else {
          const b = document.createElement('button');
          b.className = 'tItem' + (entry.path === T.path ? ' on' : '');
          b.textContent = entry.name;
          b.onclick = () => {
            if (t.value !== last) save();
            window.webkit.messageHandlers[BRIDGE].postMessage({ action: 'openFile', path: entry.path });
          };
          box.appendChild(b);
        }
      });
    }
    renderTree();

    const newFileRow = $('newFileRow'), newFileInput = $('newFileInput');
    newFileInput.placeholder = T.newName || 'New file name';
    function hideNewFileRow() { newFileRow.hidden = true; newFileInput.value = ''; }
    $('bNewFile').onclick = () => {
      if (!newFileRow.hidden) { hideNewFileRow(); return; }
      newFileRow.hidden = false;
      newFileInput.value = 'untitled.txt';
      newFileInput.focus();
      newFileInput.select();
    };
    newFileInput.onkeydown = (e) => {
      if (e.key === 'Enter') {
        e.preventDefault();
        const name = newFileInput.value.trim();
        hideNewFileRow();
        if (name) {
          if (t.value !== last) save();
          window.webkit.messageHandlers[BRIDGE].postMessage({ action: 'newFile', name });
        }
      } else if (e.key === 'Escape') {
        e.preventDefault();
        hideNewFileRow();
      }
    };
    newFileInput.onblur = () => hideNewFileRow();

    t.value = T.text;
    if (T.missing) { t.value = ''; t.disabled = true; status.textContent = T.gone; }
    let timer = null, last = t.value;
    let matches = [], current = -1;

    function esc(s) { return s.replace(/[&<>]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c])); }

    const KW = {
      swift: new Set(['import','struct','class','enum','protocol','extension','func','var','let','if','else','guard','return','switch','case','default','for','while','in','try','catch','throw','async','await','private','public','static','final','override','true','false','nil','self']),
      python: new Set(['import','from','as','def','class','return','if','elif','else','for','while','in','try','except','finally','with','lambda','yield','async','await','pass','break','continue','True','False','None','and','or','not','is']),
      js: new Set(['import','export','from','default','function','const','let','var','class','return','if','else','switch','case','for','while','of','in','try','catch','throw','async','await','new','true','false','null','undefined','this']),
      ts: new Set(['import','export','from','default','interface','type','enum','function','const','let','var','class','return','if','else','switch','case','for','while','of','in','try','catch','throw','async','await','new','true','false','null','undefined','this']),
      sh: new Set(['if','then','elif','else','fi','for','in','do','done','while','case','esac','function','return','exit','export','local','echo','cd','set','true','false']),
      c: new Set(['include','define','if','else','for','while','switch','case','default','return','struct','typedef','enum','void','int','char','float','double','bool','const','static','NULL','true','false']),
    };

    function syntaxSegment(chunk) {
      const lang = T.lang || 'plain';
      if (lang === 'plain' || chunk.length > 40000) return esc(chunk);
      let s = esc(chunk);
      if (lang === 'html') {
        return s.replace(/(&lt;!--[\s\S]*?--&gt;|&lt;\/?[a-zA-Z0-9-]+|\/?&gt;)/g, (m) =>
          m.startsWith('&lt;!--') ? `<span class="tok-com">${m}</span>` : `<span class="tok-tag">${m}</span>`
        );
      }
      if (lang === 'json') {
        return s.replace(/("(?:\\.|[^"\\])*")(\s*:)?|\b(-?\d+(?:\.\d+)?|true|false|null)\b/g, (m, str, colon, lit) => {
          if (str) return colon ? `<span class="tok-tag">${str}</span>${colon}` : `<span class="tok-str">${str}</span>`;
          if (lit) return `<span class="tok-num">${lit}</span>`;
          return m;
        });
      }
      if (lang === 'md') {
        return s.replace(/^(#{1,6}\s+.*)$/gm, '<span class="tok-tag">$1</span>');
      }
      const kw = KW[lang];
      const master = /("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\/\/[^\n]*|#[^\n]*|\b\d+(?:\.\d+)?\b|\b[A-Za-z_]\w*\b)/g;
      return s.replace(master, (m) => {
        if (m.startsWith('//') || (m.startsWith('#') && (lang === 'python' || lang === 'sh' || lang === 'yaml'))) {
          return `<span class="tok-com">${m}</span>`;
        }
        if (m.startsWith('"') || m.startsWith("'")) return `<span class="tok-str">${m}</span>`;
        if (/^\d/.test(m)) return `<span class="tok-num">${m}</span>`;
        if (kw && kw.has(m)) return `<span class="tok-kw">${m}</span>`;
        return m;
      });
    }

    function renderGutter() {
      const lines = t.value ? t.value.split('\n').length : 1;
      let out = '';
      for (let i = 1; i <= lines; i++) out += i + '\n';
      gutter.textContent = out;
      gutter.scrollTop = t.scrollTop;
    }

    function renderHighlight() {
      const text = t.value;
      const findOpen = !$('findbar').hidden;
      const q = findOpen ? fq.value : '';
      matches = [];
      if (q) {
        const lower = text.toLowerCase(), lq = q.toLowerCase();
        for (let i = lower.indexOf(lq); i >= 0 && matches.length < 5000; i = lower.indexOf(lq, i + Math.max(1, lq.length))) matches.push(i);
      }
      if (current >= matches.length) current = matches.length - 1;
      if (current < 0 && matches.length) current = 0;

      if (!q || !matches.length) {
        hl.innerHTML = syntaxSegment(text) + '\n ';
      } else {
        let h = '', at = 0;
        matches.forEach((m, k) => {
          h += syntaxSegment(text.slice(at, m)) + `<mark class="${k === current ? 'now' : ''}">${esc(text.slice(m, m + q.length))}</mark>`;
          at = m + q.length;
        });
        hl.innerHTML = h + syntaxSegment(text.slice(at)) + '\n ';
      }
      hl.scrollTop = t.scrollTop;
      hl.scrollLeft = t.scrollLeft;
      if (findOpen) $('fc').textContent = !q ? '' : matches.length ? `${current + 1} ${T.of} ${matches.length}` : T.notFound;
    }

    function count() {
      const words = (t.value.match(/\S+/g) || []).length, lines = t.value ? t.value.split('\n').length : 0;
      $('count').textContent = `${lines} ${T.lines} - ${words} ${T.words}`;
    }

    function save() {
      clearTimeout(timer); timer = null;
      if (T.missing) return;
      last = t.value;
      window.webkit.messageHandlers[BRIDGE].postMessage({ action: 'save', value: t.value });
      status.textContent = T.saved;
    }

    function changed() {
      count();
      renderGutter();
      renderHighlight();
      if (t.value === last) return;
      status.textContent = T.editing;
      clearTimeout(timer);
      timer = setTimeout(save, 800);
    }

    t.addEventListener('input', changed);
    t.addEventListener('scroll', () => {
      hl.scrollTop = t.scrollTop;
      hl.scrollLeft = t.scrollLeft;
      gutter.scrollTop = t.scrollTop;
    });

    t.addEventListener('keydown', e => {
      if (e.key === 'Tab') {
        e.preventDefault();
        t.setRangeText('    ', t.selectionStart, t.selectionEnd, 'end');
        t.dispatchEvent(new Event('input'));
        return;
      }
      if (e.key === 'Enter' && !e.metaKey && !e.ctrlKey) {
        const pos = t.selectionStart;
        const lineStart = t.value.lastIndexOf('\n', pos - 1) + 1;
        const line = t.value.slice(lineStart, pos);
        const indentMatch = line.match(/^[ \t]*/);
        const indent = indentMatch ? indentMatch[0] : '';
        const extra = /[{\[:]\s*$/.test(line) ? '    ' : '';
        if (indent || extra) {
          e.preventDefault();
          t.setRangeText('\n' + indent + extra, t.selectionStart, t.selectionEnd, 'end');
          t.dispatchEvent(new Event('input'));
        }
      }
    });

    function show() {
      const m = hl.querySelector('mark.now');
      if (!m) return;
      t.scrollTop = Math.max(0, m.offsetTop - t.clientHeight / 3);
      hl.scrollTop = t.scrollTop;
      gutter.scrollTop = t.scrollTop;
    }
    window.ideskFind = () => {
      $('saveas').hidden = true;
      $('findbar').hidden = false;
      const sel = t.value.slice(t.selectionStart, t.selectionEnd);
      if (sel && !sel.includes('\n')) fq.value = sel;
      fq.focus(); fq.select();
      current = -1; renderHighlight(); show();
    };
    window.ideskFindNext = d => {
      if ($('findbar').hidden) { ideskFind(); return; }
      if (!matches.length) return;
      current = (current + d + matches.length) % matches.length;
      renderHighlight(); show();
    };
    function closeFind() {
      const at = current >= 0 ? matches[current] : -1, n = fq.value.length;
      $('findbar').hidden = true; matches = []; renderHighlight(); t.focus();
      if (at >= 0) t.setSelectionRange(at, at + n);
    }
    function replaceOne() {
      if (!matches.length || current < 0) return;
      const at = matches[current];
      t.setRangeText(fr.value, at, at + fq.value.length, 'end');
      changed(); show();
    }
    function replaceAll() {
      if (!matches.length) return;
      const n = matches.length, q = fq.value;
      const re = new RegExp(q.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'gi');
      t.value = t.value.replace(re, () => fr.value);
      current = -1; changed();
      $('fc').textContent = `${n} ${T.replaced}`;
    }
    fq.addEventListener('input', () => { current = -1; renderHighlight(); show(); });
    fq.addEventListener('keydown', e => {
      if (e.key === 'Enter') { e.preventDefault(); ideskFindNext(e.shiftKey ? -1 : 1); }
      if (e.key === 'Escape') closeFind();
    });
    fr.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); replaceOne(); } });

    function openSaveAs() {
      if (T.missing) return;
      $('findbar').hidden = true;
      $('saveas').hidden = false;
      const sn = $('sn'); sn.value = T.name; sn.focus();
      const dot = sn.value.lastIndexOf('.'); sn.setSelectionRange(0, dot > 0 ? dot : sn.value.length);
    }
    function closeSaveAs() { $('saveas').hidden = true; t.focus(); }
    function commitSaveAs() {
      const name = $('sn').value.trim();
      if (!name) return;
      clearTimeout(timer); timer = null;
      if (t.value !== last) save();
      window.webkit.messageHandlers[BRIDGE].postMessage({ action: 'saveAs', value: t.value, name: name });
    }
    $('sn').addEventListener('keydown', e => {
      if (e.key === 'Enter') { e.preventDefault(); commitSaveAs(); }
      if (e.key === 'Escape') closeSaveAs();
    });

    window.addEventListener('pagehide', () => { if (timer) save(); });
    count();
    renderGutter();
    renderHighlight();
    if (!T.missing) { status.textContent = T.saved; t.focus(); t.setSelectionRange(0, 0); }
    """#
}
