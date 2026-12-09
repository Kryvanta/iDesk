import Foundation

/// Built-in Notes app (`idesk://notes`): stores Markdown notes in `Documents/Downloads/Notes`.
enum NotesApp {
    private static let pinnedKey = "iDesk.notes.pinned"
    private static let selectedKey = "iDesk.notes.selected"

    static var folder: URL {
        let dir = FileStore.downloads.appendingPathComponent("Notes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var pinnedSet: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: pinnedKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue).sorted(), forKey: pinnedKey) }
    }

    private static var selectedName: String {
        get { UserDefaults.standard.string(forKey: selectedKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: selectedKey) }
    }

    private static func seedIfNeeded() {
        let existing = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?
            .filter { $0.hasSuffix(".md") || $0.hasSuffix(".txt") } ?? []
        guard existing.isEmpty else { return }
        let welcome = String(localized: "# Welcome to Notes\n\nWrite Markdown notes, checklists, and ideas synced directly inside Files > Notes.\n\n- [ ] Try creating a new note\n- [ ] Toggle preview mode to check items interactively\n- [ ] Pin important notes to the top\n")
        let target = folder.appendingPathComponent("Welcome.md")
        try? Data(welcome.utf8).write(to: target, options: .atomic)
        selectedName = "Welcome.md"
    }

    private static func noteFiles() -> [URL] {
        seedIfNeeded()
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
        let pinned = pinnedSet
        return urls
            .filter { ["md", "txt"].contains($0.pathExtension.lowercased()) }
            .sorted { a, b in
                let pa = pinned.contains(a.lastPathComponent), pb = pinned.contains(b.lastPathComponent)
                if pa != pb { return pa }
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
    }

    private static func safeURL(for name: String) -> URL? {
        let clean = (name as NSString).lastPathComponent
        guard !clean.isEmpty, clean == name, clean != ".", clean != ".." else { return nil }
        return folder.appendingPathComponent(clean)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    private static var metaCache: [String: (mod: Date, size: Int, title: String, preview: String, dateText: String)] = [:]

    static func state() -> [String: Any] {
        let files = noteFiles()
        let pinned = pinnedSet
        var active = selectedName
        if !files.contains(where: { $0.lastPathComponent == active }) {
            active = files.first?.lastPathComponent ?? ""
            selectedName = active
        }
        var items: [[String: Any]] = []
        var activeBody = ""
        var presentNames: Set<String> = []
        for url in files {
            let name = url.lastPathComponent
            presentNames.insert(name)
            let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let mod = vals?.contentModificationDate ?? .distantPast
            let fileSize = vals?.fileSize ?? 0
            let meta: (mod: Date, size: Int, title: String, preview: String, dateText: String)
            if let cached = metaCache[name], cached.mod == mod, cached.size == fileSize {
                meta = cached
                if name == active {
                    activeBody = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                }
            } else {
                let body = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                if name == active { activeBody = body }
                let lines = body.split(separator: "\n", omittingEmptySubsequences: true).map {
                    String($0).replacingOccurrences(of: #"^#+\s*"#, with: "", options: .regularExpression)
                }
                let title = lines.first?.isEmpty == false ? lines[0] : (name as NSString).deletingPathExtension
                let preview = lines.dropFirst().first ?? ""
                meta = (mod, fileSize, title, preview, dateFormatter.string(from: mod))
                metaCache[name] = meta
            }
            items.append([
                "name": name,
                "title": meta.title,
                "preview": meta.preview,
                "date": meta.dateText,
                "pinned": pinned.contains(name),
            ])
        }
        metaCache = metaCache.filter { presentNames.contains($0.key) }
        return [
            "notes": items,
            "active": active,
            "body": activeBody,
            "pinned": pinned.contains(active),
        ]
    }

    static func handle(action: String, value: String) {
        switch action {
        case "select":
            if safeURL(for: value) != nil { selectedName = value }
            DesktopPages.refresh()
        case "create":
            let base = String(localized: "Untitled Note")
            let url = FileStore.uniqueURL(in: folder, name: "\(base).md")
            let initial = "# \(url.deletingPathExtension().lastPathComponent)\n\n"
            do {
                try Data(initial.utf8).write(to: url, options: .atomic)
                selectedName = url.lastPathComponent
                DesktopPages.refresh(only: .notes)
                DesktopModel.shared.refreshFilesPages()
            } catch {
                DesktopModel.shared.showToast(error.localizedDescription)
            }
        case "save":
            guard let data = value.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: String],
                  let name = obj["name"], let body = obj["body"],
                  let url = safeURL(for: name) else { return }
            do {
                try Data(body.utf8).write(to: url, options: .atomic)
            } catch {
                DesktopModel.shared.showToast(error.localizedDescription)
            }
        case "togglePin":
            guard !value.isEmpty else { return }
            var set = pinnedSet
            if set.contains(value) { set.remove(value) } else { set.insert(value) }
            pinnedSet = set
            DesktopPages.refresh(only: .notes)
        case "delete":
            guard let url = safeURL(for: value) else { return }
            do {
                try FileManager.default.removeItem(at: url)
                metaCache.removeValue(forKey: value)
                var set = pinnedSet
                set.remove(value)
                pinnedSet = set
                if selectedName == value { selectedName = "" }
                DesktopPages.refresh(only: .notes)
                DesktopModel.shared.refreshFilesPages()
            } catch {
                DesktopModel.shared.showToast(error.localizedDescription)
            }
        default:
            break
        }
    }

    static func html() -> String {
        let strings: [String: String] = [
            "title": String(localized: "Notes"),
            "search": String(localized: "Search notes"),
            "newNote": String(localized: "New Note"),
            "all": String(localized: "All"),
            "pinned": String(localized: "Pinned"),
            "pin": String(localized: "Pin"),
            "unpin": String(localized: "Unpin"),
            "delete": String(localized: "Delete"),
            "confirm": String(localized: "Click again"),
            "preview": String(localized: "Preview"),
            "edit": String(localized: "Edit"),
            "saved": String(localized: "Saved"),
            "editing": String(localized: "Saving…"),
            "empty": String(localized: "No notes yet."),
            "placeholder": String(localized: "Start writing your note…"),
            "checklist": String(localized: "Checklist"),
            "code": String(localized: "Code"),
        ]
        let tData = (try? JSONSerialization.data(withJSONObject: strings)) ?? Data("{}".utf8)
        let initialData = (try? JSONSerialization.data(withJSONObject: state())) ?? Data("{}".utf8)
        let t = String(decoding: tData, as: UTF8.self)
        let initial = String(decoding: initialData, as: UTF8.self)
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <title>\(strings["title"] ?? "Notes")</title>
        <style>
        :root { color-scheme: dark; }
        * { box-sizing: border-box; }
        html, body { margin: 0; height: 100%; background: #1e1e20; color: #f5f5f7; font: 13px -apple-system, BlinkMacSystemFont, sans-serif; }
        .shell { display: flex; height: 100vh; overflow: hidden; }
        .side { width: 250px; flex: none; background: #262629; border-right: 1px solid #101012; display: flex; flex-direction: column; padding: 12px 10px; }
        .side-head { display: flex; align-items: center; gap: 6px; margin-bottom: 10px; }
        .search { flex: 1; height: 28px; background: #353539; border: 0.5px solid rgba(255,255,255,.1); border-radius: 7px; padding: 0 10px;
                  color: #f5f5f7; font: inherit; outline: none; min-width: 0; }
        .search:focus { border-color: #ffd60a; }
        .tabs { display: flex; gap: 4px; background: rgba(255,255,255,.06); padding: 2px; border-radius: 7px; margin-bottom: 10px; }
        .tab { flex: 1; height: 22px; border: 0; border-radius: 5px; background: transparent; color: rgba(255,255,255,.7); font: inherit; font-size: 12px; cursor: pointer; }
        .tab.on { background: #55555a; color: #fff; font-weight: 500; }
        .list { flex: 1; overflow-y: auto; display: flex; flex-direction: column; gap: 4px; }
        .item { width: 100%; text-align: left; background: transparent; border: 0; border-radius: 8px; padding: 9px 10px; cursor: pointer; color: inherit; }
        .item:hover { background: rgba(255,255,255,.06); }
        .item.on { background: rgba(255, 214, 10, .18); }
        .item-t { font-size: 13px; font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; display: flex; align-items: center; gap: 5px; }
        .item-s { font-size: 11.5px; color: rgba(255,255,255,.55); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; margin-top: 2px; }
        .item-d { font-size: 10.5px; color: rgba(255,255,255,.38); margin-top: 3px; }
        .main { flex: 1; min-width: 0; display: flex; flex-direction: column; background: #1c1c1e; }
        .bar { height: 44px; flex: none; display: flex; align-items: center; gap: 6px; padding: 0 14px; border-bottom: 1px solid rgba(255,255,255,.07); flex-wrap: nowrap; overflow-x: auto; }
        .grow { flex: 1; }
        button.btn { background: #343438; color: #f5f5f7; border: 0; border-radius: 6px; height: 26px; padding: 0 10px; font: inherit; font-size: 12px; cursor: pointer; white-space: nowrap; }
        button.btn:hover { background: #44444a; }
        button.btn.accent { background: #ffd60a; color: #111; font-weight: 600; }
        button.btn.on { background: #0a84ff; color: #fff; }
        button.btn.danger { color: #ff6961; }
        #status { font-size: 11.5px; color: rgba(255,255,255,.45); margin-right: 4px; white-space: nowrap; }
        textarea { flex: 1; width: 100%; background: transparent; color: #f5f5f7; border: 0; outline: none; resize: none;
                   padding: 20px 26px; font: 15px/1.6 -apple-system, BlinkMacSystemFont, sans-serif; }
        .md { flex: 1; overflow-y: auto; padding: 20px 26px; font-size: 15px; line-height: 1.65; }
        .md h1 { font-size: 24px; margin: 0 0 12px; } .md h2 { font-size: 19px; margin: 18px 0 8px; } .md h3 { font-size: 16px; margin: 14px 0 6px; }
        .md code { background: #2c2c30; padding: 2px 6px; border-radius: 4px; font-family: ui-monospace, Menlo, monospace; font-size: 13px; }
        .md pre { background: #262629; padding: 12px 14px; border-radius: 8px; overflow-x: auto; }
        .md pre code { background: transparent; padding: 0; }
        .chk { display: flex; align-items: center; gap: 8px; margin: 4px 0; cursor: pointer; }
        .chk input { accent-color: #ffd60a; width: 15px; height: 15px; }
        .pin-dot { width: 6px; height: 6px; border-radius: 3px; background: #ffd60a; flex: none; }
        </style></head><body>
        <div class="shell">
          <aside class="side">
            <div class="side-head">
              <input class="search" id="q" oninput="drawList()">
              <button class="btn accent" id="bNew" onclick="send('create')"></button>
            </div>
            <div class="tabs">
              <button class="tab on" id="tAll" onclick="setFilter('all')"></button>
              <button class="tab" id="tPin" onclick="setFilter('pinned')"></button>
            </div>
            <div class="list" id="list"></div>
          </aside>
          <section class="main">
            <div class="bar">
              <button class="btn" onclick="fmt('# ', '')">H1</button>
              <button class="btn" onclick="fmt('## ', '')">H2</button>
              <button class="btn" onclick="fmt('**', '**')"><b>B</b></button>
              <button class="btn" onclick="fmt('*', '*')"><i>I</i></button>
              <button class="btn" id="bCheck" onclick="fmt('- [ ] ', '')"></button>
              <button class="btn" id="bCode" onclick="fmt('`', '`')"></button>
              <span class="grow"></span>
              <span id="status"></span>
              <button class="btn" id="bPreview" onclick="togglePreview()"></button>
              <button class="btn" id="bPin" onclick="if (S.active) send('togglePin', S.active)"></button>
              <button class="btn danger" id="bDel" onclick="twiceDel(this)"></button>
            </div>
            <textarea id="ed"></textarea>
            <div class="md" id="md" hidden></div>
          </section>
        </div>
        <script>
        const T = \(t);
        const BRIDGE = '\(DesktopPages.messageName)';
        let S = \(initial);
        let filter = 'all', preview = false, saveTimer = null, dirty = false;
        const $ = id => document.getElementById(id);
        $('q').placeholder = T.search; $('bNew').textContent = '+ ' + T.newNote;
        $('tAll').textContent = T.all; $('tPin').textContent = T.pinned;
        $('bCheck').textContent = T.checklist || 'Checklist'; $('bCode').textContent = T.code || 'Code';
        $('ed').placeholder = T.placeholder;
        function send(action, value) {
          window.webkit.messageHandlers[BRIDGE].postMessage({ action, value: value === undefined ? '' : String(value) });
        }
        function esc(s) { return String(s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])); }
        function setFilter(f) { filter = f; $('tAll').classList.toggle('on', f === 'all'); $('tPin').classList.toggle('on', f === 'pinned'); drawList(); }
        function drawList() {
          const q = ($('q').value || '').trim().toLowerCase();
          const rows = (S.notes || []).filter(n => (filter === 'all' || n.pinned) && (!q || n.title.toLowerCase().includes(q) || n.preview.toLowerCase().includes(q)));
          if (!rows.length) { $('list').innerHTML = `<div style="padding:14px;color:rgba(255,255,255,.45)">${esc(T.empty)}</div>`; return; }
          $('list').innerHTML = rows.map(n => {
            const on = n.name === S.active ? 'on' : '';
            const arg = JSON.stringify(n.name).replace(/"/g, '&quot;');
            return `<button class="item ${on}" onclick="pick(${arg})">`
              + `<div class="item-t">${n.pinned ? '<span class="pin-dot"></span>' : ''}<span>${esc(n.title)}</span></div>`
              + (n.preview ? `<div class="item-s">${esc(n.preview)}</div>` : '')
              + `<div class="item-d">${esc(n.date)}</div></button>`;
          }).join('');
        }
        function pick(name) {
          if (dirty) flushSave();
          send('select', name);
        }
        function flushSave() {
          clearTimeout(saveTimer); saveTimer = null; dirty = false;
          if (!S.active) return;
          send('save', JSON.stringify({ name: S.active, body: $('ed').value }));
          $('status').textContent = T.saved;
        }
        $('ed').addEventListener('input', () => {
          dirty = true;
          $('status').textContent = T.editing;
          clearTimeout(saveTimer);
          saveTimer = setTimeout(flushSave, 650);
        });
        function fmt(prefix, suffix) {
          if (preview) togglePreview();
          const ed = $('ed'), st = ed.selectionStart, en = ed.selectionEnd, v = ed.value;
          const sel = v.slice(st, en);
          ed.setRangeText(prefix + sel + suffix, st, en, 'end');
          ed.focus();
          ed.dispatchEvent(new Event('input'));
        }
        function togglePreview() {
          preview = !preview;
          $('ed').hidden = preview;
          $('md').hidden = !preview;
          $('bPreview').textContent = preview ? T.edit : T.preview;
          $('bPreview').classList.toggle('on', preview);
          if (preview) renderMarkdown();
        }
        function renderMarkdown() {
          const lines = $('ed').value.split('\\n');
          let out = '', inCode = false;
          lines.forEach((line, idx) => {
            if (line.startsWith('```')) { out += inCode ? '</code></pre>' : '<pre><code>'; inCode = !inCode; return; }
            if (inCode) { out += esc(line) + '\\n'; return; }
            const inline = s => esc(s).replace(/`([^`]+)`/g, '<code>$1</code>').replace(/\\*\\*([^*]+)\\*\\*/g, '<b>$1</b>').replace(/\\*([^*]+)\\*/g, '<i>$1</i>');
            let m;
            if ((m = line.match(/^- \\[( |x|X)\\] (.*)$/))) {
              const chk = m[1].toLowerCase() === 'x';
              out += `<label class="chk"><input type="checkbox" ${chk ? 'checked' : ''} onchange="toggleChk(${idx}, this.checked)"><span>${inline(m[2])}</span></label>`;
            } else if ((m = line.match(/^### (.*)$/))) out += `<h3>${inline(m[1])}</h3>`;
            else if ((m = line.match(/^## (.*)$/))) out += `<h2>${inline(m[1])}</h2>`;
            else if ((m = line.match(/^# (.*)$/))) out += `<h1>${inline(m[1])}</h1>`;
            else if ((m = line.match(/^- (.*)$/))) out += `<div style="padding-left:14px">• ${inline(m[1])}</div>`;
            else if (line.trim() === '') out += '<div style="height:8px"></div>';
            else out += `<div>${inline(line)}</div>`;
          });
          if (inCode) out += '</code></pre>';
          $('md').innerHTML = out;
        }
        function toggleChk(lineIdx, checked) {
          const lines = $('ed').value.split('\\n');
          if (!lines[lineIdx]) return;
          lines[lineIdx] = lines[lineIdx].replace(/^- \\[( |x|X)\\] /, checked ? '- [x] ' : '- [ ] ');
          $('ed').value = lines.join('\\n');
          flushSave();
          renderMarkdown();
        }
        function twiceDel(btn) {
          if (!S.active) return;
          if (!btn.dataset.armed) {
            btn.dataset.armed = '1'; btn.textContent = T.confirm;
            setTimeout(() => { delete btn.dataset.armed; btn.textContent = T.delete; }, 2500);
            return;
          }
          delete btn.dataset.armed; btn.textContent = T.delete;
          dirty = false;
          send('delete', S.active);
        }
        function render(next) {
          const sameActive = S && S.active === next.active;
          S = next;
          if (!sameActive || (!dirty && document.activeElement !== $('ed') && $('ed').value !== (S.body || ''))) {
            $('ed').value = S.body || '';
          }
          $('bPin').textContent = S.pinned ? T.unpin : T.pin;
          $('bDel').textContent = T.delete;
          $('bPreview').textContent = preview ? T.edit : T.preview;
          $('status').textContent = T.saved;
          drawList();
          if (preview) renderMarkdown();
        }
        window.addEventListener('pagehide', () => { if (dirty) flushSave(); });
        render(S);
        </script></body></html>
        """
    }
}
