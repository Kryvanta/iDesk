import PDFKit
import UIKit
import WebKit

/// Native PDF reader (`idesk://pdf/<path in Files>`): renders crisp pages and thumbnails via PDFKit,
/// provides document outline, full-text search, highlight annotations, and saving an annotated copy.
enum PDFReader {
    static func url(for path: String) -> URL { DesktopPage.pdf.url(forFile: path) }
    static func path(of url: URL) -> String? { DesktopPage.pdf.filePath(of: url) }

    static func canShow(_ file: URL) -> Bool {
        file.pathExtension.lowercased() == "pdf"
    }

    private static var loadedDocs: [ObjectIdentifier: PDFDocument] = [:]
    private static var pendingDoc: (url: URL, doc: PDFDocument)?

    static func forget(_ webView: WKWebView) {
        loadedDocs.removeValue(forKey: ObjectIdentifier(webView))
    }

    private static func document(for webView: WKWebView) -> (doc: PDFDocument, file: URL)? {
        guard let url = webView.url,
              let rel = path(of: url),
              let file = FileStore.resolve(rel) else { return nil }
        let std = file.standardizedFileURL
        let key = ObjectIdentifier(webView)
        if let cached = loadedDocs[key], cached.documentURL?.standardizedFileURL == std {
            return (cached, file)
        }
        if let pending = pendingDoc, pending.url == std {
            pendingDoc = nil
            loadedDocs[key] = pending.doc
            return (pending.doc, file)
        }
        guard let doc = PDFDocument(url: file) else { return nil }
        loadedDocs[key] = doc
        return (doc, file)
    }

    static func handle(_ body: [String: Any], in webView: WKWebView) {
        let action = body["action"] as? String ?? ""
        guard let (doc, file) = document(for: webView) else { return }
        switch action {
        case "renderPage":
            let index = body["index"] as? Int ?? 0
            let scale = min(3.0, max(0.75, body["scale"] as? Double ?? 1.5))
            renderPage(doc: doc, index: index, scale: scale, into: webView)
        case "renderThumb":
            let index = body["index"] as? Int ?? 0
            renderThumbnail(doc: doc, index: index, into: webView)
        case "search":
            let query = (body["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            search(doc: doc, query: query, into: webView)
        case "highlightMatch":
            let query = (body["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let pageIndex = body["page"] as? Int ?? 0
            let scale = min(3.0, max(0.75, body["scale"] as? Double ?? 1.5))
            highlightMatch(doc: doc, query: query, pageIndex: pageIndex, scale: scale, into: webView)
        case "addNote":
            let text = (body["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let pageIndex = body["page"] as? Int ?? 0
            let scale = min(3.0, max(0.75, body["scale"] as? Double ?? 1.5))
            addNote(doc: doc, text: text, pageIndex: pageIndex, scale: scale, into: webView)
        case "saveCopy":
            saveCopy(doc: doc, originalFile: file)
        case "copyText":
            let pageIndex = body["page"] as? Int ?? 0
            if let page = doc.page(at: pageIndex), let txt = page.string {
                ClipboardHistory.shared.copy(txt)
                DesktopModel.shared.showToast(String(localized: "Copied page text"))
            }
        default:
            break
        }
    }

    private static func renderPage(doc: PDFDocument, index: Int, scale: Double, into webView: WKWebView) {
        guard let page = doc.page(at: index) else { return }
        let pageText = page.string ?? ""
        let rawBox = page.bounds(for: .cropBox)
        let maxSide: CGFloat = 1800
        let baseScale = CGFloat(scale) * 1.4
        let clamp = min(baseScale, maxSide / max(1, max(rawBox.width, rawBox.height)))
        let size = CGSize(width: max(20, rawBox.width * clamp), height: max(20, rawBox.height * clamp))

        let renderer = UIGraphicsImageRenderer(size: size)
        let img = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.cgContext.translateBy(x: 0, y: size.height)
            ctx.cgContext.scaleBy(x: size.width / max(1, rawBox.width), y: -size.height / max(1, rawBox.height))
            ctx.cgContext.translateBy(x: -rawBox.origin.x, y: -rawBox.origin.y)
            page.draw(with: .cropBox, to: ctx.cgContext)
        }
        guard let data = img.jpegData(compressionQuality: 0.88) else { return }
        let b64 = data.base64EncodedString()
        let payload: [String: Any] = [
            "index": index,
            "dataURL": "data:image/jpeg;base64,\(b64)",
            "text": pageText,
            "width": Int(rawBox.width),
            "height": Int(rawBox.height),
        ]
        sendCallback("__ideskPDFPage", payload: payload, to: webView)
    }

    private static func renderThumbnail(doc: PDFDocument, index: Int, into webView: WKWebView) {
        guard let page = doc.page(at: index) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let thumb = page.thumbnail(of: CGSize(width: 140, height: 190), for: .cropBox)
            guard let data = thumb.jpegData(compressionQuality: 0.72) else { return }
            let payload: [String: Any] = [
                "index": index,
                "dataURL": "data:image/jpeg;base64,\(data.base64EncodedString())",
            ]
            DispatchQueue.main.async {
                sendCallback("__ideskPDFThumb", payload: payload, to: webView)
            }
        }
    }

    private static func search(doc: PDFDocument, query: String, into webView: WKWebView) {
        guard !query.isEmpty else {
            sendCallback("__ideskPDFSearch", payload: ["query": "", "results": []], to: webView)
            return
        }
        let selections = doc.findString(query, withOptions: .caseInsensitive)
        var results: [[String: Any]] = []
        for sel in selections.prefix(80) {
            guard let page = sel.pages.first else { continue }
            let idx = doc.index(for: page)
            let full = (page.string ?? "") as NSString
            let rng = sel.range(at: 0, on: page)
            var snippet = sel.string ?? query
            if rng.location != NSNotFound && rng.location < full.length {
                let start = max(0, rng.location - 28)
                let end = min(full.length, rng.location + rng.length + 36)
                snippet = full.substring(with: NSRange(location: start, length: end - start))
                    .replacingOccurrences(of: "\n", with: " ")
            }
            results.append([
                "page": idx,
                "snippet": snippet,
            ])
        }
        sendCallback("__ideskPDFSearch", payload: ["query": query, "results": results], to: webView)
    }

    private static func highlightMatch(doc: PDFDocument, query: String, pageIndex: Int, scale: Double = 1.5, into webView: WKWebView) {
        guard !query.isEmpty, let targetPage = doc.page(at: pageIndex) else { return }
        let selections = doc.findString(query, withOptions: .caseInsensitive)
        var added = 0
        for sel in selections {
            guard sel.pages.contains(targetPage) else { continue }
            for line in sel.selectionsByLine() {
                let bounds = line.bounds(for: targetPage)
                guard !bounds.isEmpty else { continue }
                let ann = PDFAnnotation(bounds: bounds, forType: .highlight, withProperties: nil)
                ann.color = UIColor.systemYellow.withAlphaComponent(0.45)
                targetPage.addAnnotation(ann)
                added += 1
            }
        }
        if added > 0 {
            DesktopModel.shared.showToast(String(localized: "Highlighted matches on page"))
            renderPage(doc: doc, index: pageIndex, scale: scale, into: webView)
        } else {
            DesktopModel.shared.showToast(String(localized: "Not found on this page"))
        }
    }

    private static func addNote(doc: PDFDocument, text: String, pageIndex: Int, scale: Double = 1.5, into webView: WKWebView) {
        guard !text.isEmpty, let page = doc.page(at: pageIndex) else { return }
        let box = page.bounds(for: .cropBox)
        let noteBounds = CGRect(x: box.minX + 28, y: box.maxY - 64, width: 28, height: 28)
        let ann = PDFAnnotation(bounds: noteBounds, forType: .text, withProperties: nil)
        ann.contents = text
        ann.color = UIColor.systemYellow
        page.addAnnotation(ann)
        DesktopModel.shared.showToast(String(localized: "Added note to page"))
        renderPage(doc: doc, index: pageIndex, scale: scale, into: webView)
    }

    private static func saveCopy(doc: PDFDocument, originalFile: URL) {
        let folder = originalFile.deletingLastPathComponent()
        let base = originalFile.deletingPathExtension().lastPathComponent + " Annotated.pdf"
        let dest = FileStore.uniqueURL(in: folder, name: base)
        if doc.write(to: dest) {
            DesktopModel.shared.refreshFilesPages()
            DesktopModel.shared.showToast(String(localized: "Saved %@").replacingOccurrences(of: "%@", with: dest.lastPathComponent))
        } else {
            DesktopModel.shared.showToast(String(localized: "Could not save PDF copy"))
        }
    }

    private static func sendCallback(_ name: String, payload: [String: Any], to webView: WKWebView) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.\(name) && window.\(name)(\(json))") { _, _ in }
    }

    private static func collectOutline(item: PDFOutline?, doc: PDFDocument, depth: Int = 0) -> [[String: Any]] {
        guard let item, depth < 6 else { return [] }
        var out: [[String: Any]] = []
        for i in 0..<item.numberOfChildren {
            guard let child = item.child(at: i) else { continue }
            let pageIndex = child.destination?.page.map { doc.index(for: $0) } ?? -1
            if let label = child.label, !label.isEmpty {
                out.append([
                    "title": label,
                    "page": pageIndex,
                    "depth": depth,
                ])
            }
            out += collectOutline(item: child, doc: doc, depth: depth + 1)
        }
        return out
    }

    static func html(for url: URL) -> String {
        let rel = path(of: url) ?? ""
        let file = FileStore.resolve(rel)
        let doc = file.flatMap { PDFDocument(url: $0) }
        if let file, let doc { pendingDoc = (file.standardizedFileURL, doc) }
        let pageCount = doc?.pageCount ?? 0
        let outline = doc.map { collectOutline(item: $0.outlineRoot, doc: $0) } ?? []
        let name = file?.lastPathComponent ?? String(localized: "PDF Reader")

        let initState: [String: Any] = [
            "name": name,
            "missing": doc == nil,
            "pageCount": pageCount,
            "outline": outline,
            "strings": [
                "gone": String(localized: "This PDF file could not be opened."),
                "pages": String(localized: "Pages"),
                "contents": String(localized: "Contents"),
                "search": String(localized: "Search PDF…"),
                "prev": String(localized: "Prev"),
                "next": String(localized: "Next"),
                "fit": String(localized: "Fit"),
                "text": String(localized: "Text"),
                "copyText": String(localized: "Copy Text"),
                "highlight": String(localized: "Highlight Match"),
                "note": String(localized: "Add Note"),
                "sidebar": String(localized: "Sidebar"),
                "add": String(localized: "Add"),
                "cancel": String(localized: "Cancel"),
                "notePlaceholder": String(localized: "Add a note for this page…"),
                "saveCopy": String(localized: "Save Copy"),
                "pageOf": String(localized: "Page %d of %d"),
                "noOutline": String(localized: "No table of contents"),
                "noMatches": String(localized: "No matches found"),
                "results": String(localized: "%d matches"),
            ],
        ]
        let jsonData = (try? JSONSerialization.data(withJSONObject: initState)) ?? Data("{}".utf8)
        let safeTitle = name.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(safeTitle)</title>
        <style>
          :root {
            --bg: #1e1e1e; --side: #252527; --bar: #262629; --line: rgba(255,255,255,0.10);
            --text: rgba(255,255,255,0.92); --muted: rgba(255,255,255,0.58); --accent: #0a84ff;
          }
          * { box-sizing: border-box; }
          html, body { height: 100%; margin: 0; background: var(--bg); color: var(--text);
            font: 13px/1.45 -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; overflow: hidden;
            user-select: none; -webkit-user-select: none; }
          input, .textBody { user-select: text; -webkit-user-select: text; }
          .shell { display: flex; flex-direction: column; height: 100vh; }
          .bar { padding: 8px 14px; background: var(--bar); border-bottom: 1px solid var(--line);
            display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
          .title { font: 600 13px/1.2 inherit; max-width: 190px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
          .grow { flex: 1; }
          .btn { border: 1px solid var(--line); background: rgba(255,255,255,0.07); color: var(--text);
            padding: 5px 10px; border-radius: 7px; font: 500 12px/1.2 inherit; cursor: pointer; white-space: nowrap; }
          .btn:hover { background: rgba(255,255,255,0.14); }
          .btn.on { background: rgba(10,132,255,0.28); border-color: rgba(10,132,255,0.55); color: #fff; }
          .btn.primary { background: var(--accent); border-color: transparent; color: #fff; }
          .search { border: 1px solid var(--line); background: rgba(0,0,0,0.26); color: var(--text);
            padding: 5px 9px; border-radius: 7px; font: inherit; width: 150px; outline: none; }
          .search:focus { border-color: var(--accent); }
          .pageInfo { font: 500 12px/1 ui-monospace, SFMono-Regular, Menlo, monospace; color: var(--muted); }
          .work { flex: 1; min-height: 0; display: flex; }
          .side { width: 220px; background: var(--side); border-right: 1px solid var(--line); display: flex; flex-direction: column; min-height: 0; }
          .side.hidden { display: none; }
          .sideTabs { display: grid; grid-template-columns: 1fr 1fr; gap: 4px; padding: 8px; border-bottom: 1px solid var(--line); }
          .sTab { border: 0; background: transparent; color: var(--muted); padding: 6px; border-radius: 7px; font: 500 12px/1.2 inherit; cursor: pointer; }
          .sTab.on { background: rgba(255,255,255,0.12); color: var(--text); }
          .sideBody { flex: 1; overflow-y: auto; padding: 8px; display: flex; flex-direction: column; gap: 8px; }
          .thumbCard { border: 1px solid var(--line); background: rgba(0,0,0,0.24); border-radius: 8px; padding: 6px;
            display: flex; flex-direction: column; align-items: center; gap: 4px; cursor: pointer; }
          .thumbCard.on { border-color: var(--accent); background: rgba(10,132,255,0.18); }
          .thumbCard img { width: 100%; border-radius: 4px; background: #fff; min-height: 60px; object-fit: contain; }
          .thumbNum { font-size: 11px; color: var(--muted); }
          .tocRow { width: 100%; border: 0; background: transparent; color: var(--text); text-align: left;
            padding: 6px 8px; border-radius: 6px; cursor: pointer; font: inherit; font-size: 12px; }
          .tocRow:hover { background: rgba(255,255,255,0.08); }
          .stage { flex: 1; min-width: 0; min-height: 0; overflow: auto; display: flex; justify-content: center;
            align-items: flex-start; padding: 20px; background: #141416; }
          .canvasWrap { position: relative; display: inline-block; }
          #pageImg { display: block; background: #fff; border-radius: 4px; box-shadow: 0 18px 46px rgba(0,0,0,0.6); max-width: 100%; }
          .textPane { width: 290px; background: var(--side); border-left: 1px solid var(--line); display: none; flex-direction: column; min-height: 0; }
          .textPane.open { display: flex; }
          .textHead { padding: 10px 12px; border-bottom: 1px solid var(--line); display: flex; justify-content: space-between; align-items: center; font-weight: 600; font-size: 12px; }
          .textBody { flex: 1; overflow-y: auto; padding: 12px; font-size: 12.5px; line-height: 1.55; white-space: pre-wrap; color: rgba(255,255,255,0.88); }
          .searchPop, .notePop { padding: 8px 14px; background: #242426; border-bottom: 1px solid var(--line); display: none; gap: 6px; flex-wrap: wrap; align-items: center; max-height: 120px; overflow-y: auto; }
          .searchPop.open, .notePop.open { display: flex; }
          .noteInput { flex: 1; min-width: 180px; border: 1px solid var(--line); background: rgba(0,0,0,0.28); color: var(--text);
            padding: 5px 9px; border-radius: 7px; font: inherit; outline: none; }
          .noteInput:focus { border-color: var(--accent); }
          .hitBtn { border: 1px solid var(--line); background: rgba(255,255,255,0.06); color: var(--text);
            padding: 4px 8px; border-radius: 6px; font-size: 11.5px; cursor: pointer; max-width: 240px;
            white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
          .hitBtn:hover { border-color: var(--accent); }
        </style>
        <script>
          const P = \(String(decoding: jsonData, as: UTF8.self));
          const BRIDGE = '\(DesktopPages.messageName)';
        </script>
        </head>
        <body>
        <div class="shell">
          <div class="bar">
            <button class="btn on" id="btnSide"></button>
            <span class="title" id="docTitle"></span>
            <button class="btn" id="btnPrev"></button>
            <span class="pageInfo" id="pageInfo"></span>
            <button class="btn" id="btnNext"></button>
            <button class="btn" id="btnZOut">-</button>
            <button class="btn" id="btnFit"></button>
            <button class="btn" id="btnZIn">+</button>
            <span class="grow"></span>
            <input class="search" id="searchInput" type="search" autocomplete="off">
            <button class="btn" id="btnHighlight"></button>
            <button class="btn" id="btnNote"></button>
            <button class="btn" id="btnText"></button>
            <button class="btn primary" id="btnSaveCopy"></button>
          </div>
          <div class="searchPop" id="searchPop"></div>
          <div class="notePop" id="notePop">
            <input class="noteInput" id="noteInput" type="text" autocomplete="off">
            <button class="btn primary" id="btnNoteAdd"></button>
            <button class="btn" id="btnNoteCancel"></button>
          </div>
          <div class="work">
            <aside class="side" id="side">
              <div class="sideTabs">
                <button class="sTab on" data-mode="pages" id="tabPages"></button>
                <button class="sTab" data-mode="outline" id="tabContents"></button>
              </div>
              <div class="sideBody" id="sideBody"></div>
            </aside>
            <main class="stage" id="stage">
              <div class="canvasWrap">
                <img id="pageImg" alt="">
              </div>
            </main>
            <aside class="textPane" id="textPane">
              <div class="textHead">
                <span id="textTitle"></span>
                <button class="btn" id="btnCopyText"></button>
              </div>
              <div class="textBody" id="textBody"></div>
            </aside>
          </div>
        </div>
        <script>
          const send = (payload) => window.webkit?.messageHandlers?.[BRIDGE]?.postMessage({ page: 'pdf', ...payload });
          const st = P.strings || {};
          let page = 0;
          let zoom = 1.0;
          let sideMode = 'pages';
          let thumbs = {};
          let requestedThumbs = new Set();
          let thumbObserver = null;
          let searchResults = [];

          document.getElementById('btnSide').textContent = st.sidebar || 'Sidebar';
          document.getElementById('noteInput').placeholder = st.notePlaceholder || 'Add a note for this page...';
          document.getElementById('btnNoteAdd').textContent = st.add || 'Add';
          document.getElementById('btnNoteCancel').textContent = st.cancel || 'Cancel';

          document.getElementById('docTitle').textContent = P.name || '';
          document.getElementById('btnPrev').textContent = st.prev || 'Prev';
          document.getElementById('btnNext').textContent = st.next || 'Next';
          document.getElementById('btnFit').textContent = st.fit || 'Fit';
          document.getElementById('searchInput').placeholder = st.search || 'Search PDF...';
          document.getElementById('btnHighlight').textContent = st.highlight || 'Highlight Match';
          document.getElementById('btnNote').textContent = st.note || 'Add Note';
          document.getElementById('btnText').textContent = st.text || 'Text';
          document.getElementById('btnSaveCopy').textContent = st.saveCopy || 'Save Copy';
          document.getElementById('tabPages').textContent = st.pages || 'Pages';
          document.getElementById('tabContents').textContent = st.contents || 'Contents';
          document.getElementById('textTitle').textContent = st.text || 'Text';
          document.getElementById('btnCopyText').textContent = st.copyText || 'Copy Text';

          function updateHeader() {
            const tpl = st.pageOf || 'Page %d of %d';
            document.getElementById('pageInfo').textContent = P.pageCount ? tpl.replace('%d', String(page + 1)).replace('%d', String(P.pageCount)) : '0 / 0';
          }

          function updateSideSelection() {
            document.querySelectorAll('#sideBody .thumbCard').forEach((c, idx) => {
              c.classList.toggle('on', idx === page);
            });
          }

          function goToPage(idx) {
            if (!P.pageCount) return;
            page = Math.max(0, Math.min(P.pageCount - 1, idx));
            updateHeader();
            updateSideSelection();
            send({ action: 'renderPage', index: page, scale: Math.max(1.25, zoom * 1.35) });
          }

          function renderSide() {
            const body = document.getElementById('sideBody');
            if (thumbObserver) { thumbObserver.disconnect(); thumbObserver = null; }
            body.innerHTML = '';
            if (sideMode === 'outline') {
              const items = P.outline || [];
              if (!items.length) {
                const m = document.createElement('div');
                m.style.color = 'var(--muted)'; m.style.fontSize = '12px'; m.style.padding = '8px';
                m.textContent = st.noOutline || 'No table of contents';
                body.appendChild(m);
                return;
              }
              items.forEach(it => {
                const b = document.createElement('button');
                b.className = 'tocRow';
                b.style.paddingLeft = `${8 + (it.depth || 0) * 12}px`;
                b.textContent = it.title;
                b.onclick = () => { if (it.page >= 0) goToPage(it.page); };
                body.appendChild(b);
              });
              return;
            }
            const requestThumb = (idx) => {
              if (thumbs[idx] || requestedThumbs.has(idx)) return;
              requestedThumbs.add(idx);
              send({ action: 'renderThumb', index: idx });
            };
            if ('IntersectionObserver' in window) {
              thumbObserver = new IntersectionObserver((entries) => {
                entries.forEach(entry => {
                  if (!entry.isIntersecting) return;
                  const idx = Number(entry.target.dataset.page);
                  if (!Number.isNaN(idx)) requestThumb(idx);
                  thumbObserver.unobserve(entry.target);
                });
              }, { root: body, rootMargin: '200px' });
            }
            for (let i = 0; i < P.pageCount; i++) {
              const card = document.createElement('div');
              card.className = 'thumbCard' + (i === page ? ' on' : '');
              card.dataset.page = String(i);
              card.onclick = () => goToPage(i);
              const img = document.createElement('img');
              if (thumbs[i]) img.src = thumbs[i];
              else if (thumbObserver) thumbObserver.observe(card);
              else if (i < 12) requestThumb(i);
              const num = document.createElement('div');
              num.className = 'thumbNum';
              num.textContent = String(i + 1);
              card.appendChild(img);
              card.appendChild(num);
              body.appendChild(card);
            }
          }

          window.__ideskPDFPage = (data) => {
            if (!data || data.index !== page) return;
            const img = document.getElementById('pageImg');
            img.src = data.dataURL;
            img.style.width = `${Math.round((data.width || 620) * zoom)}px`;
            img.style.maxWidth = zoom <= 1.05 ? '100%' : 'none';
            document.getElementById('textBody').textContent = data.text || '';
          };

          window.__ideskPDFThumb = (data) => {
            if (!data) return;
            thumbs[data.index] = data.dataURL;
            const cards = document.querySelectorAll('#sideBody .thumbCard img');
            if (cards[data.index]) cards[data.index].src = data.dataURL;
          };

          window.__ideskPDFSearch = (data) => {
            const pop = document.getElementById('searchPop');
            searchResults = data?.results || [];
            if (!data?.query) { pop.classList.remove('open'); pop.innerHTML = ''; return; }
            pop.classList.add('open');
            pop.innerHTML = '';
            const count = document.createElement('span');
            count.style.fontSize = '12px'; count.style.color = 'var(--muted)';
            count.textContent = searchResults.length
              ? (st.results || '%d matches').replace('%d', String(searchResults.length))
              : (st.noMatches || 'No matches');
            pop.appendChild(count);
            searchResults.slice(0, 18).forEach(r => {
              const b = document.createElement('button');
              b.className = 'hitBtn';
              b.textContent = `p.${r.page + 1}: ${r.snippet}`;
              b.onclick = () => goToPage(r.page);
              pop.appendChild(b);
            });
          };

          document.getElementById('btnSide').onclick = () => {
            const side = document.getElementById('side');
            side.classList.toggle('hidden');
            document.getElementById('btnSide').classList.toggle('on', !side.classList.contains('hidden'));
          };
          document.querySelectorAll('.sTab').forEach(b => {
            b.onclick = () => {
              sideMode = b.dataset.mode;
              document.querySelectorAll('.sTab').forEach(x => x.classList.toggle('on', x === b));
              renderSide();
            };
          });
          document.getElementById('btnPrev').onclick = () => goToPage(page - 1);
          document.getElementById('btnNext').onclick = () => goToPage(page + 1);
          document.getElementById('btnZIn').onclick = () => { zoom = Math.min(2.8, zoom * 1.2); goToPage(page); };
          document.getElementById('btnZOut').onclick = () => { zoom = Math.max(0.5, zoom / 1.2); goToPage(page); };
          document.getElementById('btnFit').onclick = () => { zoom = 1.0; goToPage(page); };
          document.getElementById('btnText').onclick = () => {
            const p = document.getElementById('textPane');
            p.classList.toggle('open');
            document.getElementById('btnText').classList.toggle('on', p.classList.contains('open'));
          };
          document.getElementById('btnCopyText').onclick = () => send({ action: 'copyText', page });
          let sTimer = null;
          document.getElementById('searchInput').oninput = (e) => {
            clearTimeout(sTimer);
            const q = e.target.value;
            sTimer = setTimeout(() => send({ action: 'search', query: q }), 220);
          };
          document.getElementById('btnHighlight').onclick = () => {
            const q = document.getElementById('searchInput').value.trim();
            if (q) send({ action: 'highlightMatch', query: q, page, scale: Math.max(1.25, zoom * 1.35) });
            else document.getElementById('searchInput').focus();
          };
          const notePop = document.getElementById('notePop');
          const noteInput = document.getElementById('noteInput');
          function submitNote() {
            const txt = noteInput.value.trim();
            notePop.classList.remove('open');
            noteInput.value = '';
            if (txt) send({ action: 'addNote', text: txt, page, scale: Math.max(1.25, zoom * 1.35) });
          }
          document.getElementById('btnNote').onclick = () => {
            if (notePop.classList.contains('open')) { notePop.classList.remove('open'); return; }
            notePop.classList.add('open');
            noteInput.value = '';
            noteInput.focus();
          };
          document.getElementById('btnNoteAdd').onclick = submitNote;
          document.getElementById('btnNoteCancel').onclick = () => { notePop.classList.remove('open'); noteInput.value = ''; };
          noteInput.onkeydown = (e) => {
            if (e.key === 'Enter') { e.preventDefault(); submitNote(); }
            else if (e.key === 'Escape') { e.preventDefault(); notePop.classList.remove('open'); noteInput.value = ''; }
          };
          document.getElementById('btnSaveCopy').onclick = () => send({ action: 'saveCopy' });

          if (P.missing) {
            document.getElementById('stage').innerHTML = `<div style="color:var(--muted);padding:40px">${st.gone || 'Missing PDF'}</div>`;
          } else {
            updateHeader();
            renderSide();
            goToPage(0);
          }
        </script>
        </body>
        </html>
        """
    }
}
