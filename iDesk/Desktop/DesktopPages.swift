import UIKit
import SwiftUI
import WebKit

/// iDesk's own pages, shown in ordinary desktop windows so they work with the pointer and keyboard like any page:
/// Files (idesk://files), Settings (idesk://settings), Apps (idesk://apps), Bookmarks and history (idesk://history).
enum DesktopPage: String {
    case files, settings, apps, history, editor, reader, office, calendar, sftp
    case notes, calculator, media, photos, monitor, pdf
    /// The browser's own settings (ads, dark pages, bookmarks bar): from ... in a browser window.
    case browser

    var opensInBrowserTab: Bool { self == .history || self == .browser }

    var url: URL { URL(string: "idesk://\(rawValue)")! }

    func url(forFile path: String) -> URL {
        var c = URLComponents()
        c.scheme = "idesk"
        c.host = rawValue
        c.path = "/" + path
        return c.url ?? url
    }

    func filePath(of url: URL) -> String? {
        guard url.scheme == "idesk", url.host == rawValue else { return nil }
        let p = String(url.path.dropFirst())
        return p.isEmpty ? nil : p
    }

    /// The app's name in its window's title bar and on the taskbar.
    var title: String {
        switch self {
        case .files: return String(localized: "Files")
        case .settings: return String(localized: "Settings")
        case .apps: return String(localized: "Apps")
        case .history: return String(localized: "Bookmarks and history")
        case .editor: return String(localized: "Text editor")
        case .reader: return String(localized: "Reader")
        case .office: return String(localized: "Document viewer")
        case .calendar: return String(localized: "Calendar")
        case .sftp: return String(localized: "SFTP")
        case .notes: return String(localized: "Notes")
        case .calculator: return String(localized: "Calculator")
        case .media: return String(localized: "Media Player")
        case .photos: return String(localized: "Photos")
        case .monitor: return String(localized: "Activity Monitor")
        case .pdf: return String(localized: "PDF Reader")
        case .browser: return String(localized: "Browser settings")
        }
    }

    var symbol: String {
        switch self {
        case .files: return "folder.fill"
        case .settings: return "gearshape.fill"
        case .apps: return "shippingbox.fill"
        case .history: return "book.fill"
        case .editor: return "doc.text.fill"
        case .reader: return "book.closed.fill"
        case .office: return "doc.richtext.fill"
        case .calendar: return "calendar"
        case .sftp: return "externaldrive.connected.to.line.below"
        case .notes: return "note.text"
        case .calculator: return "plus.forwardslash.minus"
        case .media: return "play.rectangle.fill"
        case .photos: return "photo.on.rectangle.angled"
        case .monitor: return "waveform.path.ecg"
        case .pdf: return "doc.richtext.fill"
        case .browser: return "globe"
        }
    }

    init?(_ url: URL?) {
        guard let url else { return nil }
        if url.scheme == "idesk", let page = DesktopPage(rawValue: url.host ?? "") { self = page; return }
        if url.isFileURL, FileStore.isFilesPage(url) { self = .files; return }
        if MediaPlayerApp.isMediaPage(url) { self = .media; return }
        if PhotosApp.isPhotosPage(url) { self = .photos; return }
        return nil
    }

    /// Default window size for the page.
    var windowSize: CGSize {
        switch self {
        case .files: return CGSize(width: 900, height: 580)
        case .settings: return CGSize(width: 860, height: 660)
        case .apps: return CGSize(width: 740, height: 660)
        case .history: return CGSize(width: 780, height: 680)
        case .editor: return CGSize(width: 880, height: 680)
        case .reader: return CGSize(width: 780, height: 720)
        case .office: return CGSize(width: 820, height: 720)
        case .calendar: return CGSize(width: 820, height: 640)
        case .sftp: return CGSize(width: 820, height: 640)
        case .notes: return CGSize(width: 860, height: 640)
        case .calculator: return CGSize(width: 360, height: 580)
        case .media: return CGSize(width: 900, height: 600)
        case .photos: return CGSize(width: 920, height: 640)
        case .monitor: return CGSize(width: 860, height: 620)
        case .pdf: return CGSize(width: 920, height: 720)
        case .browser: return CGSize(width: 620, height: 680)
        }
    }

    /// Loads the page into a tab. Settings and Apps are drawn from a state iDesk sends (see DesktopPages.state).
    /// `address`: the page's full address (the editor's names the file).
    func load(in webView: WKWebView, address: URL? = nil) {
        DesktopPages.clearCachedState(for: webView)
        switch self {
        case .files: webView.loadFileURL(FileStore.writeFilesPage(), allowingReadAccessTo: FileStore.downloads)
        case .settings, .apps, .history, .browser: webView.loadHTMLString(DesktopPages.html(self), baseURL: url)
        case .editor:
            let address = address ?? url
            webView.loadHTMLString(TextEditor.html(for: address), baseURL: address)
        case .reader:
            let address = address ?? url
            let rendered = EpubReader.page(for: address)
            webView.loadHTMLString(rendered.html, baseURL: rendered.baseURL)
        case .office:
            let address = address ?? url
            webView.loadHTMLString(OfficeViewer.html(for: address), baseURL: address)
        case .calendar:
            webView.loadHTMLString(DesktopPages.calendarHTML(), baseURL: url)
        case .sftp:
            webView.loadHTMLString(SFTPManager.shared.html(bridgeName: DesktopPages.messageName), baseURL: url)
        case .notes:
            webView.loadHTMLString(NotesApp.html(), baseURL: url)
        case .calculator:
            webView.loadHTMLString(CalculatorApp.html(), baseURL: url)
        case .media:
            webView.loadFileURL(MediaPlayerApp.writePage(), allowingReadAccessTo: FileStore.downloads)
        case .photos:
            webView.loadFileURL(PhotosApp.writePage(), allowingReadAccessTo: FileStore.downloads)
        case .monitor:
            webView.loadHTMLString(ActivityMonitorApp.html, baseURL: url)
        case .pdf:
            let address = address ?? url
            webView.loadHTMLString(PDFReader.html(for: address), baseURL: address)
        }
    }

    /// The window's title: the app's name, or the file an editor/reader/viewer shows.
    func windowTitle(for address: URL?) -> String {
        if self == .editor, let path = address.flatMap(TextEditor.path(of:)) { return (path as NSString).lastPathComponent }
        if self == .reader, let path = address.flatMap(EpubReader.path(of:)) { return (path as NSString).lastPathComponent }
        if self == .office, let path = address.flatMap(OfficeViewer.path(of:)) { return (path as NSString).lastPathComponent }
        if self == .pdf, let path = address.flatMap(PDFReader.path(of:)) { return (path as NSString).lastPathComponent }
        return title
    }
}

/// Builds the Settings and Apps pages and handles their buttons (on the main thread).
enum DesktopPages {
    static let messageName = "ideskPage"

    // MARK: State sent to the pages

    static func state(_ page: DesktopPage) -> [String: Any] {
        switch page {
        case .apps: return appsState()
        case .history: return historyState()
        case .calendar: return calendarState()
        case .sftp: return SFTPManager.shared.state()
        case .notes: return NotesApp.state()
        case .media: return MediaPlayerApp.state()
        case .photos: return PhotosApp.state()
        case .monitor: return ActivityMonitorApp.state()
        case .calculator, .pdf: return [:]
        case .settings, .files, .editor, .reader, .office, .browser: return settingsState()
        }
    }

    // MARK: Calendar page

    /// A transient message from the last add (a date that did not work, etc.), shown until the next action.
    private static var calError: String?

    private static func calendarState() -> [String: Any] {
        let cal = Calendar.current
        let (year, month, items) = CalendarApp.month()
        let first = cal.date(from: DateComponents(year: year, month: month)) ?? Date()
        let daysInMonth = cal.range(of: .day, in: .month, for: first)?.count ?? 30
        let offset = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        let today = cal.dateComponents([.year, .month, .day], from: Date())
        let sel = cal.dateComponents([.year, .month, .day], from: CalendarApp.selected)
        var byDay: [Int: [CalendarApp.Item]] = [:]
        for it in items { byDay[it.day, default: []].append(it) }
        let iso = calIsoFormatter
        iso.timeZone = .current
        var cells: [[String: Any]] = []
        for i in 0..<42 {
            let day = i - offset + 1
            let inMonth = day >= 1 && day <= daysInMonth
            var cell: [String: Any] = [
                "day": inMonth ? day : 0,
                "iso": inMonth ? String(format: "%04d-%02d-%02d", year, month, day) : "",
                "today": inMonth && day == today.day && month == today.month && year == today.year,
                "selected": inMonth && day == sel.day && month == sel.month && year == sel.year,
            ]
            if inMonth, let list = byDay[day], !list.isEmpty {
                cell["events"] = list.prefix(3).map { ["title": $0.title, "color": $0.color] }
                cell["more"] = max(0, list.count - 3)
            }
            cells.append(cell)
        }
        let df = calSymbolsFormatter
        var weekdays = df.veryShortWeekdaySymbols ?? []
        let rot = cal.firstWeekday - 1
        if weekdays.count == 7, rot > 0 { weekdays = Array(weekdays[rot...]) + Array(weekdays[..<rot]) }
        let monthName = month >= 1 && month <= 12 ? (df.monthSymbols?[month - 1] ?? "") : ""
        let selFmt = calSelectedFormatter
        selFmt.timeZone = .current
        let timeFmt = calTimeFormatter
        timeFmt.timeZone = .current
        let dayEvents: [[String: Any]] = CalendarApp.day().map { e in
            ["id": e.id, "title": e.title, "color": e.color, "allDay": e.allDay,
             "time": e.allDay ? "" : timeFmt.string(from: e.start) + " - " + timeFmt.string(from: e.end)]
        }
        return [
            "year": year, "monthName": monthName, "weekdays": weekdays, "cells": cells,
            "note": CalendarApp.note, "error": calError ?? "",
            "selectedLabel": selFmt.string(from: CalendarApp.selected),
            "selectedDay": iso.string(from: CalendarApp.selected),
            "events": dayEvents,
            "today": String(localized: "Today"), "add": String(localized: "Add"),
            "newEvent": String(localized: "New event"), "name": String(localized: "Name"),
            "start": String(localized: "Start"), "end": String(localized: "End"),
            "allDayHint": String(localized: "No times: all day"), "noEvents": String(localized: "No events this day."),
            "allow": String(localized: "Allow calendars"), "delete": String(localized: "Delete"),
        ]
    }

    static func calendarHTML() -> String {
        """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <title>Calendar</title>
        <style>\(calendarCSS)</style>
        <script>const S0 = \(json(calendarState())), BRIDGE = '\(messageName)';</script>
        </head><body>
        <div class="bar">
          <div class="label" id="label"></div>
          <span class="grow"></span>
          <div class="cal-seg">
            <button onclick="send('prev')">‹</button>
            <button class="todaybtn" id="today" onclick="send('today')"></button>
            <button onclick="send('next')">›</button>
          </div>
        </div>
        <div id="note" class="note" hidden></div>
        <div class="cols">
          <div class="gridwrap"><div id="wd" class="grid wd"></div><div id="grid" class="grid"></div></div>
          <div class="side">
            <div id="sellabel" class="sellabel"></div>
            <div id="events"></div>
            <div class="addbox">
              <div id="newevent" class="addtitle"></div>
              <input id="f-title" type="text">
              <div class="row"><input id="f-date" type="date"></div>
              <div class="row"><input id="f-start" type="time"><input id="f-end" type="time"></div>
              <div id="allday" class="hint"></div>
              <div id="error" class="error"></div>
              <button id="b-add" class="primary" onclick="addEvent()"></button>
            </div>
          </div>
        </div>
        <script>\(calendarScript)</script>
        </body></html>
        """
    }

    private static let calendarCSS = #"""
    :root { color-scheme: dark; }
    html { -webkit-text-size-adjust: 100%; text-size-adjust: 100%; }
    html, body { margin: 0; height: 100%; background: #1f1f21; color: #f5f5f7; font: 13px -apple-system, BlinkMacSystemFont, sans-serif;
                 user-select: none; -webkit-user-select: none; }
    body { display: flex; flex-direction: column; }
    .bar { height: 50px; flex: none; display: flex; align-items: center; gap: 10px; padding: 0 16px 0 84px;
           background: #1f1f21; border-bottom: 1px solid rgba(255,255,255,.08); }
    .bar .label { font-size: 17px; letter-spacing: -.01em; }
    .bar .label .mname { font-weight: 700; color: #f5f5f7; }
    .bar .label .myear { font-weight: 400; color: rgba(255,255,255,.55); margin-left: 5px; }
    .grow { flex: 1; }
    .cal-seg { display: inline-flex; align-items: center; background: rgba(255,255,255,.07);
               border: 0.5px solid rgba(255,255,255,.1); border-radius: 6px; padding: 2px; gap: 1px; }
    .cal-seg button { background: transparent; color: #f5f5f7; border: 0; border-radius: 4px; height: 22px;
                      padding: 0 9px; font: inherit; font-size: 12.5px; font-weight: 500; cursor: pointer; }
    .cal-seg button:hover { background: rgba(255,255,255,.1); }
    .cal-seg button.todaybtn { background: #46464a; box-shadow: inset 0 .5px 0 rgba(255,255,255,.2), 0 .5px 1px rgba(0,0,0,.4); }
    .cal-seg button.todaybtn:hover { background: #545458; }
    .note { padding: 9px 16px; background: #33301d; color: #e8e0a0; border-bottom: 1px solid rgba(255,255,255,.08); font-size: 12.5px; }
    .note button { margin-left: 10px; background: #46464a; color: #f5f5f7; border: 0; border-radius: 5px; padding: 3px 10px; font: inherit; }
    .note[hidden] { display: none; }
    .cols { flex: 1; display: flex; min-height: 0; }
    .gridwrap { flex: 1; display: flex; flex-direction: column; min-width: 0; overflow-y: auto; background: #1d1d1f; }
    .grid { display: grid; grid-template-columns: repeat(7, 1fr); }
    .grid.wd { flex: none; border-bottom: 1px solid rgba(255,255,255,.1); background: #212123; }
    .grid.wd div { text-align: right; color: rgba(255,255,255,.55); font-size: 11px; font-weight: 600; padding: 6px 10px; }
    #grid { flex: 1; grid-auto-rows: minmax(76px, 1fr); }
    .cell { border-right: 1px solid rgba(255,255,255,.07); border-bottom: 1px solid rgba(255,255,255,.07);
            padding: 5px 6px; cursor: pointer; overflow: hidden; display: flex; flex-direction: column; }
    .cell:nth-child(7n) { border-right: 0; }
    .cell.wknd { background: rgba(255,255,255,.022); }
    .cell.empty { background: rgba(0,0,0,.12); cursor: default; }
    .cell.selected { background: rgba(22,104,220,.18); box-shadow: inset 0 0 0 1.5px #1668dc; }
    .cell .dwrap { display: flex; justify-content: flex-end; margin-bottom: 3px; }
    .cell .d { min-width: 22px; height: 22px; padding: 0 5px; border-radius: 11px; display: inline-flex;
               align-items: center; justify-content: center; font-size: 12px; font-weight: 500;
               font-variant-numeric: tabular-nums; color: rgba(255,255,255,.88); }
    .cell.today .d { background: #ff453a; color: #fff; font-weight: 700; }
    .cell .ev { font-size: 11px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; border-radius: 3px;
                background: rgba(255,255,255,.07); border-left: 3px solid; padding: 1px 5px; margin-bottom: 2px; }
    .cell .more { font-size: 10px; color: rgba(255,255,255,.55); padding-left: 4px; }
    .side { width: 268px; flex: none; background: #232325; border-left: 1px solid rgba(0,0,0,.55); padding: 14px; overflow-y: auto; }
    .sellabel { font-size: 13.5px; font-weight: 600; margin-bottom: 10px; color: #f5f5f7; }
    .event { display: flex; align-items: center; gap: 8px; background: rgba(255,255,255,.05);
             border: 1px solid rgba(255,255,255,.08); border-radius: 8px; padding: 8px 10px; margin-bottom: 6px; }
    .event .dot { width: 8px; height: 8px; border-radius: 4px; flex: none; }
    .event .t { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; font-size: 12.5px; }
    .event .time { color: rgba(255,255,255,.5); font-size: 11.5px; font-variant-numeric: tabular-nums; }
    .event button { background: none; border: none; color: rgba(255,255,255,.45); font: inherit; cursor: pointer; padding: 0 4px; }
    .event button:hover { color: #ff453a; }
    .dim { color: rgba(255,255,255,.45); font-size: 12.5px; }
    .addbox { margin-top: 14px; border-top: 1px solid rgba(255,255,255,.08); padding-top: 12px; }
    .addtitle { font-weight: 600; font-size: 12.5px; margin-bottom: 8px; color: rgba(255,255,255,.85); }
    .addbox input { width: 100%; box-sizing: border-box; background: #1a1a1c; color: #f5f5f7;
                    border: 1px solid rgba(255,255,255,.1); border-radius: 6px; padding: 6px 8px; font: inherit;
                    font-size: 12.5px; margin-bottom: 6px; outline: none; }
    .addbox input:focus { border-color: #0a84ff; }
    .addbox .row { display: flex; gap: 6px; }
    .hint { color: rgba(255,255,255,.45); font-size: 11.5px; margin-bottom: 6px; }
    .error { color: #ff6961; font-size: 12px; min-height: 16px; margin-bottom: 4px; }
    button.primary { background: #0a84ff; color: #fff; border: none; border-radius: 6px; padding: 6px 14px;
                     font: inherit; font-size: 12.5px; font-weight: 500; cursor: pointer; }
    button.primary:hover { background: #409cff; }
    """#

    private static let calendarScript = #"""
    function send(a, v) { window.webkit.messageHandlers[BRIDGE].postMessage({ action: a, value: v === undefined ? '' : String(v) }); }
    function esc(s) { const d = document.createElement('div'); d.textContent = s; return d.innerHTML; }
    function render(S) {
      document.getElementById('label').innerHTML = `<span class="mname">${esc(S.monthName)}</span><span class="myear">${esc(S.year)}</span>`;
      document.getElementById('today').textContent = S.today;
      document.getElementById('newevent').textContent = S.newEvent;
      document.getElementById('b-add').textContent = S.add;
      document.getElementById('f-title').placeholder = S.name;
      document.getElementById('allday').textContent = S.allDayHint;
      document.getElementById('error').textContent = S.error || '';
      const note = document.getElementById('note');
      if (S.note) { note.hidden = false; note.innerHTML = esc(S.note) + (S.allow ? `<button onclick="send('access')">${esc(S.allow)}</button>` : ''); }
      else { note.hidden = true; }
      document.getElementById('wd').innerHTML = (S.weekdays || []).map(w => `<div>${esc(w)}</div>`).join('');
      const safeColor = c => /^#[0-9a-f]{3,8}$/i.test(String(c || '')) ? String(c) : '#0a84ff';
      document.getElementById('grid').innerHTML = (S.cells || []).map((c, idx) => {
        const col = idx % 7;
        const wk = (col === 5 || col === 6) ? ' wknd' : '';
        if (!c.day) return `<div class="cell empty${wk}"></div>`;
        const evs = (c.events || []).map(e => `<div class="ev" style="border-color:${safeColor(e.color)}">${esc(e.title)}</div>`).join('');
        const more = c.more ? `<div class="more">+${c.more}</div>` : '';
        return `<div class="cell${wk}${c.today ? ' today' : ''}${c.selected ? ' selected' : ''}" data-iso="${esc(c.iso)}" onclick="send('day', this.dataset.iso)">`
          + `<div class="dwrap"><span class="d">${c.day}</span></div>${evs}${more}</div>`;
      }).join('');
      document.getElementById('sellabel').textContent = S.selectedLabel;
      const ev = S.events || [];
      document.getElementById('events').innerHTML = ev.length ? ev.map(e =>
        `<div class="event"><span class="dot" style="background:${safeColor(e.color)}"></span>`
        + `<span class="t">${esc(e.title)}</span><span class="time">${esc(e.allDay ? '' : e.time)}</span>`
        + `<button data-id="${esc(e.id)}" onclick="send('delete', this.dataset.id)" title="${esc(S.delete)}">×</button></div>`).join('')
        : `<p class="dim">${esc(S.noEvents)}</p>`;
      const fd = document.getElementById('f-date');
      if (!fd.value) fd.value = S.selectedDay;
    }
    function addEvent() {
      const o = { title: document.getElementById('f-title').value,
                  day: document.getElementById('f-date').value,
                  start: document.getElementById('f-start').value,
                  end: document.getElementById('f-end').value };
      document.getElementById('f-title').value = '';
      send('add', JSON.stringify(o));
    }
    render(S0);
    """#

    private static let calIsoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private static let calSymbolsFormatter = DateFormatter()

    private static let calSelectedFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .full
        return f
    }()

    private static let calTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        return f
    }()

    private static let historyTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        return f
    }()

    private static let historyDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .full
        f.doesRelativeDateFormatting = true          // "Today", "Yesterday", then the date
        return f
    }()

    private static func historyState() -> [String: Any] {
        let b = Browsing.shared
        let time = historyTimeFormatter, day = historyDayFormatter
        let bookmarks: [[String: Any]] = b.bookmarks.map {
            ["url": $0.url, "title": $0.title, "host": URL(string: $0.url)?.host ?? "", "desktop": b.isOnDesktop($0.url)]
        }
        let history: [[String: Any]] = b.history.prefix(500).map {
            ["url": $0.url, "title": $0.title, "host": URL(string: $0.url)?.host ?? "",
             "time": time.string(from: $0.date), "day": day.string(from: $0.date), "id": $0.date.timeIntervalSince1970 * 1000]
        }
        return ["bookmarks": bookmarks, "history": history]
    }

    private static func settingsState() -> [String: Any] {
        let m = DesktopModel.shared
        let wallpapers = Wallpapers.all.map { colors in colors.map(\.cssRGB) }
        let fallbackResolutions = ["2560x1440", "1920x1080", "1600x900", "1440x900", "1280x720"]
        let rawResolutions = ExternalDisplay.resolutions.map(ExternalDisplay.name)
        let resolutions = rawResolutions.isEmpty ? fallbackResolutions : rawResolutions
        return [
            "connected": m.isExternalConnected,
            "brightness": Int((m.externalBrightness * 100).rounded()),
            "resolutions": resolutions,
            "resolution": ExternalDisplay.resolution.map(ExternalDisplay.name) ?? "",
            "current": ExternalDisplay.currentResolution.map { "\(Int($0.width)) × \(Int($0.height))" } ?? "",
            "refreshRate": ExternalDisplay.preferredRefreshRate,
            "refreshRates": ExternalDisplay.refreshRates,
            "overscan": ExternalDisplay.fitsOverscan,
            "scale": Int((ExternalDisplay.uiScale * 100).rounded()),
            "scales": ExternalDisplay.scales.map { Int(($0 * 100).rounded()) },
            "wallpaper": m.wallpaper,
            "dynamic": DynamicWallpaper.cssColors(at: Date()),
            "night": NightFilter.mode.rawValue,
            "wallpapers": wallpapers,
            "wallImages": Wallpapers.assetNames.map { wallpaperThumbnail($0) ?? "" },
            "wallGradients": [
                "radial-gradient(ellipse at 70% 35%, rgba(255,190,120,.45), transparent 52%), radial-gradient(ellipse at 32% 62%, rgba(244,114,142,.48), transparent 56%), linear-gradient(122deg, #1b429c 0%, #3d6ed8 28%, #8f6dd9 54%, #e87a82 78%, #f2b47c 100%)",
                "linear-gradient(168deg, transparent 54%, rgba(24,148,108,.85) 55%, rgba(56,196,120,.65) 78%, rgba(16,84,118,.9) 100%), radial-gradient(circle at 22% 28%, rgba(248,128,96,.68), transparent 48%), linear-gradient(135deg, #273475 0%, #48468f 42%, #124a61 100%)",
                "radial-gradient(circle at 60% 42%, rgba(255,172,62,.82), transparent 52%), radial-gradient(circle at 38% 64%, rgba(220,66,78,.72), transparent 54%), linear-gradient(135deg, #223b8f 0%, #583590 48%, #d64e36 100%)",
                "radial-gradient(circle at 34% 34%, rgba(208,92,235,.68), transparent 52%), radial-gradient(circle at 74% 62%, rgba(88,128,242,.46), transparent 58%), linear-gradient(135deg, #22124d 0%, #682894 52%, #121238 100%)",
                "radial-gradient(circle at 35% 25%, rgba(255,255,255,.12), transparent 58%), linear-gradient(135deg, #202025, #34343c, #151519)",
            ],
            "wallNames": ["Sequoia", "Sonoma", "Ventura", "Monterey", "Graphite"],
            "custom": customWallpaperThumbnail() ?? NSNull(),
            "video": videoWallpaperThumbnail() ?? NSNull(),
            "autoHide": m.autoHideTaskbar,
            "widgets": m.showWidgets,
            "iconSize": m.iconSize,
            "workspaces": m.workspacesEnabled,
            "presets": m.workspacePresets.map { ["id": $0.id.uuidString, "name": $0.name, "count": $0.windows.count] },
            "hotCorners": m.hotCorners,
            "lock": LockSettings.lockEnabled, "saver": LockSettings.saverMinutes, "biometry": LockSettings.biometryName,
            "replacements": TextReplacements.all.map { [$0.short, $0.phrase] },
            "zoom": Int((PageZoom.standard * 100).rounded()),
            "zooms": PageZoom.levels.map { Int(($0 * 100).rounded()) },
            "blockAds": ContentBlocker.isEnabled, "bookmarksBar": Browsing.shared.showsBookmarksBar,
            "builtInList": ContentBlocker.usesBuiltInList, "builtInCount": ContentBlocker.builtInCount,
            "blockedSites": ContentBlocker.blocked, "allowedSites": ContentBlocker.allowed,
            "darkPages": DarkPages.isEnabled,
            "dnd": m.doNotDisturb,
            "maxWindows": m.maxWindows,
            "reopenApps": m.reopenApps,
            "pointer": String(format: "%.1f×", Double(InputSettings.pointerSpeed)),
            "pointerNum": Double(InputSettings.pointerSpeed),
            "scroll": String(format: "%.1f×", Double(InputSettings.scrollSpeed)),
            "scrollNum": Double(InputSettings.scrollSpeed),
            "natural": InputSettings.naturalScrolling,
            "mouseModeButton": InputSettings.alwaysShowMouseMode,
            "autoKeyboard": InputSettings.autoKeyboard,
            "version": Bundle.iDesk.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            "autoUpdate": UpdateChecker.shared.automatic,
            "update": UpdateChecker.shared.available?.version ?? "",
            "updateResult": UpdateChecker.shared.stepText ?? (UpdateChecker.shared.checking ? String(localized: "Checking…") : (UpdateChecker.shared.lastResult ?? "")),
        ]
    }

    private static func appsState() -> [String: Any] {
        let store = GuestStore.shared, m = DesktopModel.shared
        let compat = Compatibility.shared
        compat.refresh()
        let apps: [[String: Any]] = store.apps.map { app in
            var (status, tone) = app.status
            if app.name == m.problemApp {
                status = String(localized: "In use when iDesk quit last time") + " · " + status
                tone = .bad
            }
            let open = m.windows.contains { $0.guestApp == app }
            return [
                "id": app.id, "name": app.name, "icon": icon(of: app) ?? NSNull(),
                "status": status, "tone": tone.rawValue, "open": open,
                "pinned": m.isPinned(Shortcut(name: app.name, symbol: "", url: "", hue: 0, app: app)),
                // A bundled app can only leave iDesk with the next reinstall: "remove" marks it, "keep" unmarks it.
                "removal": !app.isBundled || app.hasPendingUpdate ? "delete" : (app.pendingRemoval ? "keep" : "remove"),
                "compat": compat.entry(for: app.id)?.note ?? "",
                "compatTone": compat.entry(for: app.id).map { $0.status == "works" ? "good" : $0.status == "broken" ? "bad" : "warn" } ?? "",
            ]
        }
        var adding: Any = NSNull()
        if let p = store.installProgress, p.total > 1 {
            adding = String(localized: "Adding \(p.done + 1) of \(p.total)…")
        } else if store.isInstalling {
            adding = String(localized: "Adding…")
        }
        #if targetEnvironment(simulator)
        let canExport = false
        #else
        let canExport = store.hasPendingExport
        #endif
        return [
            "apps": apps,
            "webApps": WebAppCatalog.stateList(),
            "needsInstall": store.apps.contains { !store.opensRightAway($0) },
            "needsCertificate": GuestStore.canLoadOutsideBundle &&
                (SigningStore.shared.identity == nil || SigningStore.shared.matchesOwnTeam == false),
            "total": store.totalSize > 0 ? ByteCountFormatter.string(fromByteCount: Int64(store.totalSize), countStyle: .file) : "",
            "adding": adding,
            "export": exportProgress.map { Int($0 * 100) } ?? NSNull(),
            "canExport": canExport && exportProgress == nil,
            "known": compat.entries.filter { e in !store.apps.contains { $0.id == e.id } }.map {
                ["name": $0.name, "note": $0.note, "tone": $0.status == "works" ? "good" : $0.status == "broken" ? "bad" : "warn"]
            },
            "caches": store.cachesSize.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? "",
            "cleanPending": store.clearCachesOnLaunch,
            "reinstallOnly": store.apps.contains(where: \.pendingRemoval)
                && !store.apps.contains(where: { !$0.isBundled || $0.hasPendingUpdate }),
        ]
    }

    private static var icons: [String: String] = [:]
    private static func icon(of app: GuestApp) -> String? {
        if let cached = icons[app.bundleURL.path] { return cached }
        guard let data = app.icon?.pngData() else { return nil }
        let url = "data:image/png;base64," + data.base64EncodedString()
        icons[app.bundleURL.path] = url
        return url
    }

    private static var cachedWallThumbs: [String: String] = [:]
    private static func wallpaperThumbnail(_ name: String) -> String? {
        if let hit = cachedWallThumbs[name] { return hit }
        guard let image = UIImage(named: name) else { return nil }
        let size = CGSize(width: 320, height: 180)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = small.jpegData(compressionQuality: 0.78) else { return nil }
        let url = "data:image/jpeg;base64," + data.base64EncodedString()
        cachedWallThumbs[name] = url
        return url
    }

    private static var customThumbnail: (image: UIImage, url: String)?
    private static func customWallpaperThumbnail() -> String? {
        jpegThumbnail(for: DesktopModel.shared.customWallpaper, cache: &customThumbnail)
    }

    private static var videoThumbnail: (image: UIImage, url: String)?
    private static func videoWallpaperThumbnail() -> String? {
        jpegThumbnail(for: DesktopModel.shared.videoWallpaperThumbnail, cache: &videoThumbnail)
    }

    private static func jpegThumbnail(for image: UIImage?, cache: inout (image: UIImage, url: String)?) -> String? {
        guard let image else { return nil }
        if let c = cache, c.image === image { return c.url }
        let size = CGSize(width: 192, height: 192 * image.size.height / max(1, image.size.width))
        let small = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = small.jpegData(compressionQuality: 0.7) else { return nil }
        let url = "data:image/jpeg;base64," + data.base64EncodedString()
        cache = (image, url)
        return url
    }

    // MARK: Updating open pages

    private static var lastSentByTab: [ObjectIdentifier: String] = [:]

    static func clearCachedState(for webView: WKWebView) {
        lastSentByTab.removeValue(forKey: ObjectIdentifier(webView))
    }

    /// Sends the current state to every open tab matching `only` (or all non-filesystem live-state pages when `only` is nil).
    static func refresh(only target: DesktopPage? = nil, includeFiles: Bool = false) {
        var activeKeys = Set<ObjectIdentifier>()
        for w in DesktopModel.shared.windows {
            for tab in w.tabs {
                guard let page = DesktopPage(tab.url),
                      page != .files, page != .editor, page != .reader, page != .office,
                      page != .calculator, page != .pdf else { continue }
                let key = ObjectIdentifier(tab)
                activeKeys.insert(key)
                guard !tab.isLoading else { continue }
                if let target {
                    if page != target { continue }
                } else if !includeFiles && (page == .media || page == .photos || page == .notes) {
                    continue
                }
                let payload = json(state(page))
                if lastSentByTab[key] == payload { continue }
                lastSentByTab[key] = payload
                tab.evaluateJavaScript("if (window.__ideskState) window.__ideskState(\(payload)); else if (window.render) render(\(payload));")
            }
        }
        if target == nil && lastSentByTab.count > activeKeys.count {
            lastSentByTab = lastSentByTab.filter { activeKeys.contains($0.key) }
        }
    }

    private static func json(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Buttons

    private static var exportProgress: Double?

    static func handle(_ page: DesktopPage, action: String, value: String) {
        let m = DesktopModel.shared
        switch (page == .browser ? .settings : page, action) {
        case (.settings, "brightness"):
            m.externalBrightness = min(1, max(0.2, m.externalBrightness + (Double(value) ?? 0)))
        case (.settings, "brightnessSet"):
            if let v = Double(value) { m.externalBrightness = min(1, max(0.2, v)) }
        case (.settings, "resolution"):
            ExternalDisplay.resolution = ExternalDisplay.parseResolution(value)
        case (.settings, "refreshRate"):
            if let hz = Int(value) { ExternalDisplay.preferredRefreshRate = hz }
        case (.settings, "scale"):
            if let percent = Int(value),
               let scale = ExternalDisplay.scales.first(where: { Int(($0 * 100).rounded()) == percent }) {
                ExternalDisplay.uiScale = scale
            }
        case (.settings, "overscan"):
            ExternalDisplay.fitsOverscan.toggle()
        case (.settings, "wallpaper"):
            if let i = Int(value) { m.wallpaper = i }
        case (.settings, "night"):
            if let n = Int(value), let mode = NightFilter.Mode(rawValue: n) { NightFilter.mode = mode }
        case (.settings, "photo"):
            PhotoPicker.present { data in m.setCustomWallpaper(data) }
            m.showToast(String(localized: "Choose a photo on the iPhone."))
        case (.settings, "video"):
            VideoPicker.present { url in m.setVideoWallpaper(from: url) }
            m.showToast(String(localized: "Choose a video on the iPhone."))
        case (.settings, "autoHide"): m.autoHideTaskbar.toggle()
        case (.settings, "widgets"): m.showWidgets.toggle()
        case (.settings, "iconSize"): if let n = Int(value) { m.iconSize = min(max(n, 0), 2) }
        case (.settings, "dnd"): m.doNotDisturb.toggle()
        case (.settings, "workspaces"): m.workspacesEnabled.toggle()
        case (.settings, "savePreset"): m.saveWorkspacePreset(name: value)
        case (.settings, "applyPreset"): if let id = UUID(uuidString: value) { m.applyWorkspacePreset(id) }
        case (.settings, "deletePreset"): if let id = UUID(uuidString: value) { m.deleteWorkspacePreset(id) }
        case (.settings, "reopenApps"): m.reopenApps.toggle()
        case (.settings, "hotCorners"): m.hotCorners.toggle()
        case (.settings, "lock"): LockSettings.lockEnabled.toggle()
        case (.settings, "saver"): if let n = Int(value) { LockSettings.saverMinutes = n; m.lastInput = Date() }
        case (.settings, "lockNow"): m.lockDesktop(force: true)
        case (.settings, "addReplacement"):
            let parts = value.components(separatedBy: "\u{1}")
            if parts.count == 2 { TextReplacements.add(parts[0], parts[1]) }
        case (.settings, "removeReplacement"): TextReplacements.remove(value)
        case (.settings, "zoom"): if let n = Double(value) { PageZoom.set(n / 100) }
        case (.settings, "blockAds"): ContentBlocker.isEnabled.toggle()
        case (.settings, "builtInList"): ContentBlocker.usesBuiltInList.toggle()
        case (.settings, "bookmarksBar"): Browsing.shared.showsBookmarksBar.toggle()
        case (.settings, "browserSettings"): m.openPage(.browser)
        case (.settings, "historyPage"): m.openPage(.history)
        case (.settings, "blockSite"), (.settings, "allowSite"):
            if !ContentBlocker.add(value, block: action == "blockSite") {
                m.showToast(String(localized: "Type a site such as example.com."))
            }
        case (.settings, "unlistSite"): ContentBlocker.remove(value)
        case (.settings, "darkPages"): DarkPages.isEnabled.toggle()
        case (.settings, "autoUpdate"): UpdateChecker.shared.automatic.toggle()
        case (.settings, "checkUpdate"): UpdateChecker.shared.check(userAsked: true)
        case (.settings, "downloadUpdate"): UpdateChecker.shared.download()
        case (.settings, "guide"):
            m.phoneSheet = .welcome
            m.showToast(String(localized: "The guide is open on the iPhone."))
        case (.settings, "maxWindows"):
            if let n = Int(value) { m.maxWindows = n }
        case (.settings, "pointer"):
            change(InputSettings.pointerKey, by: Double(value) ?? 0, default: InputSettings.defaultPointer, in: 0.6...4)
        case (.settings, "pointerSet"):
            if let v = Double(value) { UserDefaults.standard.set(min(4, max(0.6, v)), forKey: InputSettings.pointerKey) }
        case (.settings, "scroll"):
            change(InputSettings.scrollKey, by: Double(value) ?? 0, default: InputSettings.defaultScroll, in: 0.8...6)
        case (.settings, "scrollSet"):
            if let v = Double(value) { UserDefaults.standard.set(min(6, max(0.8, v)), forKey: InputSettings.scrollKey) }
        case (.settings, "natural"):
            InputSettings.naturalScrolling = value == "1"
        case (.settings, "mouseModeButton"):
            InputSettings.alwaysShowMouseMode.toggle()
        case (.settings, "autoKeyboard"):
            InputSettings.autoKeyboard.toggle()
        case (.settings, "resetSpeeds"):
            UserDefaults.standard.removeObject(forKey: InputSettings.pointerKey)
            UserDefaults.standard.removeObject(forKey: InputSettings.scrollKey)
        case (.history, "unbookmark"):
            Browsing.shared.removeBookmark(value)
        case (.history, "desktop"):
            if let url = URL(string: value) {
                if Browsing.shared.isOnDesktop(value) { Browsing.shared.removeFromDesktop(value) }
                else { Browsing.shared.addToDesktop(url, title: Browsing.shared.bookmarks.first { $0.url == value }?.title ?? "") }
            }
        case (.history, "forget"):
            // "<milliseconds> <url>"
            let parts = value.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2, let ms = Double(parts[0]) { Browsing.shared.removeHistory(at: ms, url: parts[1]) }
        case (.history, "clear"):
            Browsing.shared.clearHistory()
        case (.apps, "open"):
            if let app = GuestStore.shared.apps.first(where: { $0.id == value }) { m.openApp(app) }
        case (.apps, "pin"):
            if let app = GuestStore.shared.apps.first(where: { $0.id == value }) {
                m.togglePin(Shortcut(name: app.name, symbol: "app.fill", url: "", hue: 0.5, app: app))
            }
        case (.apps, "delete"):
            if let app = GuestStore.shared.apps.first(where: { $0.id == value }) {
                if let w = m.windows.first(where: { $0.guestApp == app }) { m.close(w) }
                GuestStore.shared.remove(app)
            }
        case (.apps, "remove"), (.apps, "keep"):
            if let app = GuestStore.shared.apps.first(where: { $0.id == value }) { GuestStore.shared.toggleRemoval(app) }
        case (.apps, "add"):
            DocumentPicker.present(completion: addPicked)
            m.showToast(String(localized: "Choose the IPA files on the iPhone."))
        case (.apps, "export"):
            export()
        case (.apps, "report"):
            if let app = GuestStore.shared.apps.first(where: { $0.id == value }), let url = Compatibility.reportURL(for: app) {
                m.openWindow(url)
            }
        case (.calendar, "prev"):
            calError = nil
            CalendarApp.show(month: -1)
        case (.calendar, "next"):
            calError = nil
            CalendarApp.show(month: 1)
        case (.calendar, "today"):
            calError = nil
            CalendarApp.showToday()
        case (.calendar, "day"):
            calError = nil
            let df = calIsoFormatter
            df.timeZone = .current
            if let d = df.date(from: value) { CalendarApp.select(day: d) }
        case (.calendar, "add"):
            calError = nil
            if let data = value.data(using: .utf8),
               let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: String] {
                calError = CalendarApp.add(title: o["title"] ?? "", day: o["day"] ?? "",
                                           start: o["start"] ?? "", end: o["end"] ?? "")
            }
        case (.calendar, "delete"):
            calError = nil
            CalendarApp.delete(id: value)
        case (.calendar, "access"):
            CalendarApp.requestAccess { DesktopPages.refresh() }
        case (.sftp, _):
            SFTPManager.shared.handle(action: action, value: value)
            return
        case (.apps, "clearCaches"):
            GuestStore.shared.clearCachesOnLaunch.toggle()
            if GuestStore.shared.clearCachesOnLaunch {
                m.showToast(String(localized: "The apps' caches are cleared the next time iDesk opens."))
            }
        case (.apps, "advanced"):
            m.phoneSheet = .apps
            m.showToast(String(localized: "Certificates are on the iPhone screen."))
        case (.apps, "webInstall"):
            WebAppCatalog.install(value, openAfter: false)
        case (.apps, "webOpen"):
            WebAppCatalog.install(value, openAfter: true)
        case (.apps, "webRemove"):
            WebAppCatalog.remove(value)
        case (.apps, "webPin"):
            WebAppCatalog.togglePin(value)
        case (.notes, _):
            NotesApp.handle(action: action, value: value)
        case (.calculator, _):
            CalculatorApp.handle(action: action, value: value)
        default:
            break
        }
        refresh()
    }

    private static func change(_ key: String, by step: Double, default value: Double, in range: ClosedRange<Double>) {
        let current = UserDefaults.standard.object(forKey: key) as? Double ?? value
        UserDefaults.standard.set(min(range.upperBound, max(range.lowerBound, current + step)), forKey: key)
    }

    private static func addPicked(_ urls: [URL]) {
        let m = DesktopModel.shared
        let files = CertificateFiles.collect(urls)
        guard !files.ipas.isEmpty else {
            m.showToast(String(localized: "No IPA file chosen. Certificates are imported in Apps on the iPhone."))
            return
        }
        GuestStore.shared.install(ipas: files.ipas) { results in
            let added = results.filter { (try? $0.result.get()) != nil }.count
            #if targetEnvironment(simulator)
            m.showToast(GuestStore.summary(of: results))
            #else
            if GuestStore.canLoadOutsideBundle || added < results.count {
                m.showToast(GuestStore.summary(of: results))
            } else {
                export()      // as on the iPhone: package everything at once for the signing app
            }
            #endif
            refresh()
        }
        refresh()
    }

    /// Packages iDesk with the new apps, then opens the share sheet on the iPhone to pick the signing app.
    private static func export() {
        guard exportProgress == nil else { return }
        exportProgress = 0
        refresh()
        GuestStore.shared.exportForSigning(progress: { value in
            DispatchQueue.main.async { if exportProgress != nil { exportProgress = value; refresh() } }
        }, completion: { result in
            exportProgress = nil
            refresh()
            switch result {
            case .success(let file):
                ShareSheet.present(file)
                DesktopModel.shared.showToast(String(localized: "Pick your signing app on the iPhone."))
            case .failure(let error):
                DesktopModel.shared.showToast(String(localized: "Could not create the file: \(error.localizedDescription)"))
            }
        })
    }

    // MARK: HTML

    static func html(_ page: DesktopPage) -> String {
        let strings: [String: String] = page == .history ? [
            "title": String(localized: "Bookmarks and history"),
            "bookmarks": String(localized: "Bookmarks"), "history": String(localized: "History"),
            "noBookmarks": String(localized: "No bookmarks yet. Click ☆ in a window's address bar to add the page."),
            "noHistory": String(localized: "No history."), "search": String(localized: "Search history"),
            "clear": String(localized: "Clear history"), "confirm": String(localized: "Click again"),
            "toDesktop": String(localized: "Add to desktop"), "onDesktop": String(localized: "On the desktop"),
            "remove": String(localized: "Remove"),
            "browserTitle": String(localized: "Browser settings"),
        ] : page == .apps ? [
            "title": String(localized: "Apps"),
            "stageTitle": String(localized: "Get an app ready"),
            "stageAdd": String(localized: "Add a decrypted IPA"),
            "stageInstall": String(localized: "Sign and reinstall iDesk"),
            "stageCertificate": String(localized: "Import the certificate used to install iDesk"),
            "stageOpen": String(localized: "Open the app on the desktop"),
            "add": String(localized: "Add IPA files…"),
            "empty": String(localized: "No apps yet. Add a decrypted IPA file, or download one and install it from Files."),
            "howTo": String(localized: "How to add an iOS app"),
            "step1": String(localized: "Get a decrypted IPA file of the app. Copies from the App Store are encrypted and can't run."),
            "step2": String(localized: "Click “Add IPA files…” above and choose it on the iPhone (or download it and click Install in Files)."),
            "step3": String(localized: "Click “Install new apps into iDesk” and pick your signing app on the iPhone: it signs iDesk again with the apps inside and installs it."),
            "step4": String(localized: "Open iDesk again: the apps are in the app menu. Not every app works inside iDesk."),
            "webNote": String(localized: "App Store apps can't open here: use their websites."),
            "open": String(localized: "Open"), "focus": String(localized: "Show"),
            "pin": String(localized: "Pin"), "unpin": String(localized: "Unpin"),
            "delete": String(localized: "Delete"), "remove": String(localized: "Remove from iDesk"),
            "export": String(localized: "Install new apps into iDesk"),
            "reinstall": String(localized: "Reinstall iDesk (remove selected apps)"),
            "preparing": String(localized: "Preparing the install file…"),
            "advanced": String(localized: "Certificate (advanced)…"),
            "caches": String(localized: "Apps' caches"),
            "report": String(localized: "Report"),
            "known": String(localized: "Apps others have tried"),
            "clearCaches": String(localized: "Clear when iDesk reopens"), "cancelClear": String(localized: "Don't clear"),
            "webStoreTab": String(localized: "Web App Store"),
            "iosAppsTab": String(localized: "iOS Apps (IPA)"),
            "webStoreSubtitle": String(localized: "One-click desktop web apps - no IPA sideloading or certificates required."),
            "catAll": String(localized: "All"),
            "catProductivity": String(localized: "Productivity"),
            "catMedia": String(localized: "Media"),
            "catDev": String(localized: "Developer"),
            "webSearch": String(localized: "Search web apps…"),
            "install": String(localized: "Install"),
            "installed": String(localized: "Installed"),
        ] : [
            "title": String(localized: page == .browser ? "Browser settings" : "Settings"),
            "search": String(localized: "Search"),
            "general": String(localized: "General"),
            "desktopDock": String(localized: "Desktop & Dock"),
            "desktopMode": String(localized: "Desktop Mode"),
            "softwareUpdate": String(localized: "Software Update"),
            "subGeneral": String(localized: "Manage updates, welcome guide, and information about iDesk."),
            "subDisplay": String(localized: "Adjust external display resolution, refresh rate, brightness, and scaling."),
            "subDesktop": String(localized: "Configure the Dock, desktop icons, widgets, and hot corners."),
            "subWallpaper": String(localized: "Choose a wallpaper background, custom photo, and Night filter schedule."),
            "subWindows": String(localized: "Set open window limits and automatic app reopening behavior."),
            "subBrowser": String(localized: "Configure the bookmarks bar, content blocker, and dark pages."),
            "subLock": String(localized: "Protect the desktop with auto-lock, screen saver timer, and quick lock."),
            "subTyping": String(localized: "Manage text replacement shortcuts for faster typing."),
            "subTrackpad": String(localized: "Adjust pointer speed, scrolling speed, and scroll direction."),
            "subAccess": String(localized: "Customize assistive mouse mode controls on the phone screen."),
            "display": String(localized: "Displays"), "brightness": String(localized: "Brightness"),
            "resolution": String(localized: "Resolution"), "refreshRate": String(localized: "Refresh rate"),
            "auto": String(localized: "Automatic"),
            "overscan": String(localized: "Fit the picture inside a TV's edges (overscan)"),
            "scale": String(localized: "Scaling"),
            "largerText": String(localized: "Larger Text"),
            "moreSpace": String(localized: "More Space"),
            "defaultScale": String(localized: "Default"),
            "wallpaper": String(localized: "Wallpaper"), "wallpapersHeading": String(localized: "Wallpapers"),
            "photo": String(localized: "Choose a photo on the iPhone…"),
            "video": String(localized: "Choose a video…"),
            "videoWall": String(localized: "Video"),
            "noMatchingSettings": String(localized: "No matching settings"),
            "dynamic": String(localized: "Dynamic"),
            "custom": String(localized: "Custom"),
            "nightFilter": String(localized: "Night filter"), "off": String(localized: "Off"),
            "schedule": String(localized: "21:00-7:00"), "always": String(localized: "Always"),
            "desktop": String(localized: "Desktop"),
            "autoHide": String(localized: "Auto-hide the Dock"),
            "iconSize": String(localized: "Icon size"), "small": String(localized: "Small"),
            "medium": String(localized: "Medium"), "large": String(localized: "Large"), "widgets": String(localized: "Clock and calendar widgets"),
            "dnd": String(localized: "Do not disturb (no notification pop-ups)"),
            "workspaces": String(localized: "Workspaces (4 desktops)"),
            "presets": String(localized: "Saved workspace layouts"),
            "presetPlaceholder": String(localized: "Layout name"),
            "savePreset": String(localized: "Save current"),
            "applyPreset": String(localized: "Apply"),
            "noPresets": String(localized: "No saved layouts yet."),
            "windowsCount": String(localized: "windows"),
            "zoom": String(localized: "Text size of pages"),
            "browser": String(localized: "Browser"), "browserTitle": String(localized: "Browser settings"),
            "historyTitle": String(localized: "Bookmarks and history"),
            "bookmarksBar": String(localized: "Show the bookmarks bar"), "adsHeader": String(localized: "Ads and trackers"),
            "browserLink": String(localized: "Ads and trackers, dark pages, bookmarks bar"),
            "historyLink": String(localized: "Manage saved bookmarks and browsing history inside Browser"),
            "openBrowser": String(localized: "Open"),
            "blockAds": String(localized: "Block ads and trackers"),
            "darkPages": String(localized: "Dark pages"),
            "builtInList": String(localized: "iDesk's list of ad and tracking servers"),
            "blockedSites": String(localized: "Always block"), "allowedSites": String(localized: "Never block on"),
            "sitePlaceholder": String(localized: "example.com"),
            "guide": String(localized: "Show the guide on the iPhone"),
            "autoUpdateLabel": String(localized: "Check for new versions on GitHub"), "checkNow": String(localized: "Check now"),
            "downloadUpdate": String(localized: "Update to"),
            "guideNote": String(localized: "Apps, trackpad and keyboard."),
            "windows": String(localized: "Windows"), "maxWindows": String(localized: "Open at most"),
            "noLimit": String(localized: "No limit"),
            "reopenApps": String(localized: "Reopen iOS apps from last time"),
            "hotCorners": String(localized: "Hot corners"),
            "security": String(localized: "Lock and screen saver"), "lockToggle": String(localized: "Lock the desktop when I come back"),
            "saverLabel": String(localized: "Screen saver after"), "never": String(localized: "Never"), "min": String(localized: "min"),
            "lockNow": String(localized: "Lock now"),
            "typing": String(localized: "Typing"), "replacements": String(localized: "Text replacement"),
            "short": String(localized: "Type"), "phrase": String(localized: "To get"), "add": String(localized: "Add"),
            "direction": String(localized: "Scroll direction"), "natural": String(localized: "Natural (Mac)"),
            "traditional": String(localized: "Traditional"),
            "trackpad": String(localized: "Trackpad"), "pointer": String(localized: "Pointer speed"),
            "scroll": String(localized: "Scrolling speed"), "reset": String(localized: "Reset to defaults"),
            "accessibility": String(localized: "Accessibility"),
            "mouseModeButton": String(localized: "Always show the mouse mode button"),
            "autoKeyboard": String(localized: "Auto-open keyboard on text fields"),
        ]
        let initial = json(state(page)), t = json(strings)
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <title>\(strings["title"] ?? "")</title>
        <style>
        :root { color-scheme: dark; }
        * { box-sizing: border-box; }
        body { margin: 0; padding: 0; background: #1f1f21; color: #f5f5f7; font: 13px -apple-system, BlinkMacSystemFont, sans-serif;
               user-select: none; -webkit-user-select: none; }
        h1 { font-size: 18px; font-weight: 700; letter-spacing: -.015em; margin: 0 0 10px; }
        .split { display: flex; height: 100vh; overflow: hidden; }
        .side { flex: none; width: 224px; padding: 0; background: #2c2c2e; border-right: 1px solid #0e0e10;
                overflow: hidden; display: flex; flex-direction: column; min-height: 0; }
        .sideCap { height: 48px; flex: none; background: #2c2c2e; border-bottom: 0.5px solid rgba(255,255,255,.05); }
        .sideBody { flex: 1; min-height: 0; overflow-y: auto; padding: 8px 10px 16px; display: flex; flex-direction: column; }
        .searchwrap { position: relative; margin-bottom: 12px; }
        .searchwrap svg { position: absolute; left: 9px; top: 50%; transform: translateY(-50%); width: 13px; height: 13px;
                          stroke: rgba(255,255,255,.5); fill: none; stroke-width: 2; pointer-events: none; }
        .searchwrap input { width: 100%; height: 28px; padding: 0 10px 0 28px; background: #3a3a3c; color: #f5f5f7;
                            border: 0.5px solid rgba(255,255,255,.08); border-radius: 7px; font-size: 13px; outline: none; }
        .searchwrap input:focus { border-color: #1668dc; }
        .searchwrap input::placeholder { color: rgba(255,255,255,.46); }
        .identity { display: flex; align-items: center; gap: 10px; padding: 4px 6px 12px; margin-bottom: 4px; }
        .identity .avatar { width: 34px; height: 34px; border-radius: 17px; flex: none; display: inline-flex; align-items: center;
                            justify-content: center; background: linear-gradient(180deg, #3264b8, #1a3164);
                            border: 1px solid rgba(255,255,255,.22); color: #fff; }
        .identity .avatar svg { width: 17px; height: 17px; stroke: #fff; fill: none; stroke-width: 1.8; }
        .identity .meta { min-width: 0; }
        .identity .idname { font-size: 13px; font-weight: 600; color: #f5f5f7; line-height: 1.2; }
        .identity .idsub { font-size: 11px; color: rgba(255,255,255,.5); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
        .navsep { height: 12px; background: transparent; margin: 0; }
        .nav { display: flex; align-items: center; gap: 9px; width: 100%; height: 28px; background: transparent; color: #e5e5ea; text-align: left;
               padding: 0 8px; margin-bottom: 1px; border-radius: 6px; font-size: 13px; font-weight: 450; border: 0; cursor: pointer;
               box-shadow: none; }
        .nav:hover { background: rgba(255,255,255,.06); }
        .nav.on { background: #1668dc; color: #fff; font-weight: 500; }
        .nav .ic { width: 20px; height: 20px; flex: none; display: inline-flex; align-items: center; justify-content: center;
                   border-radius: 5px; color: #fff; box-shadow: inset 0 1px 0 rgba(255,255,255,.22); pointer-events: none; }
        .nav .ic.darkic { border: 1px solid rgba(255,255,255,.16); }
        .nav .ic svg { width: 12px; height: 12px; stroke: currentColor; fill: none; stroke-width: 1.9; stroke-linecap: round; stroke-linejoin: round; pointer-events: none; }
        .nav .lbl { flex: 1; min-width: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; pointer-events: none; }
        .paneWrap { flex: 1; min-width: 0; min-height: 0; height: 100%; display: flex; flex-direction: column; overflow: hidden; background: #1f1f21; }
        .topbar { height: 48px; flex: none; display: flex; align-items: center; gap: 6px; padding: 0 20px 0 14px;
                  background: #1f1f21; border-bottom: 0.5px solid rgba(255,255,255,.06); }
        .topTitle { font-size: 15px; font-weight: 700; color: #f5f5f7; margin-left: 6px; flex: 1; min-width: 0;
                    white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
        .navbtn { width: 26px; height: 26px; padding: 0; border-radius: 6px; background: transparent; color: rgba(255,255,255,.78);
                  display: inline-flex; align-items: center; justify-content: center; border: 0; cursor: pointer; box-shadow: none; }
        .navbtn:hover:not(:disabled) { background: rgba(255,255,255,.08); }
        .navbtn:disabled { opacity: .28; cursor: default; }
        .navbtn svg { width: 14px; height: 14px; stroke: currentColor; fill: none; stroke-width: 2; stroke-linecap: round; stroke-linejoin: round; pointer-events: none; }
        .pane { flex: 1; min-width: 0; min-height: 0; overflow-y: auto; padding: 8px 22px 96px; }
        .paneInner, .app-body { max-width: 780px; margin: 0 auto; }
        .app-shell { display: flex; flex-direction: column; height: 100vh; background: #1f1f21; }
        .app-body-wrap { flex: 1; overflow-y: auto; padding: 16px 22px 28px; }
        .action-bar { display: flex; align-items: center; gap: 10px; margin-bottom: 14px; }
        .action-bar .grow { flex: 1; }
        h2 { font-size: 12px; font-weight: 600; color: rgba(255,255,255,.88); margin: 18px 0 8px 2px; }
        .sub, .note { color: rgba(255,255,255,.55); font-size: 12.5px; }
        .card { position: relative; overflow: visible; background: #28282a; border: 0.5px solid rgba(255,255,255,.075); border-radius: 10px;
                padding: 0 14px; margin-bottom: 14px; }
        .row { display: flex; align-items: center; flex-wrap: wrap; gap: 8px 12px; min-height: 36px; padding: 6px 0;
               border-top: 1px solid rgba(255,255,255,.065); }
        .row:first-child { border-top: 0; }
        .row.clickable { cursor: pointer; }
        .row .label { flex: 1 1 130px; min-width: 0; font-size: 13px; color: #f5f5f7; overflow-wrap: break-word; }
        .row .chev { color: rgba(255,255,255,.36); font-size: 15px; line-height: 1; margin-left: 2px; }
        button { background: #555559; color: #f5f5f7; border: 0; border-radius: 5px; height: 24px; padding: 0 12px;
                 font: inherit; font-size: 12.5px; font-weight: 450; white-space: nowrap; flex: none; cursor: pointer;
                 box-shadow: inset 0 .5px 0 rgba(255,255,255,.15); max-width: 100%; }
        button:hover { background: #626266; }
        button.primary { background: #1668dc; color: #fff; box-shadow: inset 0 .5px 0 rgba(255,255,255,.22); }
        button.primary:hover { background: #2277ef; }
        button.danger { color: #ff6961; }
        button:disabled { opacity: .42; cursor: default; }
        .round { width: 24px; height: 24px; padding: 0; border-radius: 12px; font-size: 14px; }
        .value { min-width: 44px; text-align: right; font-variant-numeric: tabular-nums; color: rgba(255,255,255,.72); font-size: 12.5px; }
        /* macOS Sequoia popup dropdown */
        .mdrop { position: relative; max-width: 100%; flex: none; }
        .mdrop.open { z-index: 250; }
        .mdrop-btn { display: inline-flex; align-items: center; gap: 8px; height: 24px; padding: 0 4px 0 10px;
                     background: #3a3a3e; color: #f5f5f7; border-radius: 6px; font-size: 12.5px; font-weight: 450;
                     border: 0.5px solid rgba(255,255,255,.12); box-shadow: 0 1px 2px rgba(0,0,0,.28); max-width: 100%; }
        .mdrop-btn:hover { background: #45454a; }
        .mdrop-lbl { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; max-width: 220px; pointer-events: none; }
        .mdrop-chev { width: 16px; height: 16px; border-radius: 4px; background: #1668dc; display: inline-flex;
                      align-items: center; justify-content: center; flex: none; pointer-events: none; }
        .mdrop-chev svg { width: 10px; height: 10px; stroke: #fff; fill: none; stroke-width: 2.2; stroke-linecap: round; stroke-linejoin: round; pointer-events: none; }
        .mdrop-menu { position: absolute; right: 0; top: calc(100% + 4px); min-width: 170px; max-height: 220px; overflow-y: auto;
                      background: #2b2b2f; border: 0.5px solid rgba(255,255,255,.20); border-radius: 8px; padding: 4px;
                      box-shadow: 0 10px 28px rgba(0,0,0,.62); z-index: 99; display: none; }
        .mdrop.up .mdrop-menu { top: auto; bottom: calc(100% + 4px); }
        .mdrop.open .mdrop-menu { display: block; }
        .mdrop-item { display: flex; align-items: center; gap: 7px; width: 100%; height: 24px; padding: 0 8px; border-radius: 5px;
                      background: transparent; color: #f5f5f7; font-size: 12.5px; text-align: left; box-shadow: none; }
        .mdrop-item:hover { background: #1668dc; color: #fff; }
        .mdrop-chk { width: 12px; font-size: 11px; flex: none; text-align: center; opacity: .9; }
        .btabs { display: inline-flex; gap: 2px; background: rgba(255,255,255,.07); border: 0.5px solid rgba(255,255,255,.10);
                 padding: 3px; border-radius: 8px; margin-bottom: 16px; max-width: 100%; flex-wrap: wrap; }
        .btab { background: transparent; color: rgba(255,255,255,.72); border-radius: 6px; height: 26px; padding: 0 12px;
                font-size: 12.5px; font-weight: 500; box-shadow: none; }
        .btab:hover { background: rgba(255,255,255,.07); color: #fff; }
        .btab.on { background: #5b5b60; color: #fff; box-shadow: inset 0 .5px 0 rgba(255,255,255,.24), 0 1px 2px rgba(0,0,0,.45); }
        /* macOS Sequoia toggle switch */
        .switch { width: 30px; height: 17px; border-radius: 8.5px; background: #48484c; position: relative; flex: none; cursor: pointer;
                  transition: background .15s; box-shadow: inset 0 .5px 1px rgba(0,0,0,.35); }
        .switch::after { content: ''; position: absolute; top: 2px; left: 2px; width: 13px; height: 13px; border-radius: 6.5px;
                         background: #fff; box-shadow: 0 1px 2px rgba(0,0,0,.45); transition: left .15s; }
        .switch.on { background: #0a84ff; }
        .switch.on::after { left: 15px; }
        /* macOS recessed segmented control with slate-gray active thumb */
        .seg { display: inline-flex; gap: 2px; flex-wrap: wrap; background: rgba(255,255,255,.07); max-width: 100%;
               border: 0.5px solid rgba(255,255,255,.09); padding: 2px; border-radius: 6px; }
        .seg button { background: transparent; color: rgba(255,255,255,.75); border-radius: 4.5px; height: 20px; padding: 0 9px;
                      font-size: 12px; box-shadow: none; }
        .seg button:hover { background: rgba(255,255,255,.07); color: #fff; }
        .seg button.on { background: #5b5b60; color: #fff; font-weight: 500;
                         box-shadow: inset 0 .5px 0 rgba(255,255,255,.24), 0 1px 2px rgba(0,0,0,.45); }
        /* Custom macOS slider with tick marks */
        .mslider { position: relative; flex: 1 1 120px; max-width: 176px; min-width: 84px; height: 22px; display: flex; align-items: center; cursor: pointer; }
        .mslider .mtrack { position: relative; width: 100%; height: 4px; border-radius: 2px; background: rgba(255,255,255,.16); }
        .mslider .mfill { height: 100%; border-radius: 2px; background: #0a84ff; pointer-events: none; }
        .mslider .mknob { position: absolute; top: 50%; width: 15px; height: 15px; border-radius: 8px; background: #fff;
                          transform: translate(-50%, -50%); box-shadow: 0 1px 3px rgba(0,0,0,.55), 0 0 0 .5px rgba(0,0,0,.25); pointer-events: none; }
        .mslider .mticks { position: absolute; left: 0; right: 0; top: 16px; display: flex; justify-content: space-between; padding: 0 1px; pointer-events: none; }
        .mslider .mticks i { width: 1px; height: 3px; background: rgba(255,255,255,.22); display: block; }
        /* General About banner */
        .about-hero { display: flex; align-items: center; gap: 14px; padding: 14px 16px; }
        .about-emblem { width: 46px; height: 46px; border-radius: 11px; flex: none; display: inline-flex; align-items: center;
                        justify-content: center; background: linear-gradient(180deg, #3264b8, #1a3164);
                        border: 1px solid rgba(255,255,255,.2); box-shadow: 0 4px 12px rgba(0,0,0,.35); }
        .about-emblem svg { width: 24px; height: 24px; stroke: #fff; fill: none; stroke-width: 1.7; }
        /* Display monitor bezel & scaling mini-windows */
        .disp-preview { display: flex; align-items: center; flex-wrap: wrap; gap: 14px; padding: 14px 12px; }
        .disp-bezel { width: 116px; height: 70px; border-radius: 7px; border: 3px solid #3c3c42; background-size: cover;
                      position: relative; box-shadow: 0 4px 12px rgba(0,0,0,.45); flex: none; overflow: hidden; }
        .disp-bezel .mbar { height: 5px; background: rgba(20,20,24,.78); }
        .disp-bezel .mdock { position: absolute; bottom: 4px; left: 50%; transform: translateX(-50%); width: 48px; height: 7px;
                             border-radius: 3px; background: rgba(24,24,28,.8); border: .5px solid rgba(255,255,255,.2); }
        .scale-grid { display: grid; grid-template-columns: repeat(6, minmax(0, 1fr)); gap: 6px; padding: 10px 0 6px; }
        .scale-card { background: transparent; border: 0; height: auto; padding: 5px 2px; box-shadow: none; display: flex;
                      flex-direction: column; align-items: center; gap: 4px; border-radius: 8px; min-width: 0; white-space: normal; text-align: center; }
        .scale-card:hover { background: rgba(255,255,255,.05); }
        .scale-thumb { width: 100%; height: 46px; border-radius: 7px; background: #2d2d32; border: 2px solid rgba(255,255,255,.12);
                       position: relative; overflow: hidden; display: flex; align-items: center; justify-content: center; }
        .scale-card.on .scale-thumb { border-color: #0a84ff; background: #2c384a; }
        .scale-miniwin { border-radius: 3px; background: #3f3f46; border: .5px solid rgba(255,255,255,.28);
                         box-shadow: 0 2px 5px rgba(0,0,0,.4); }
        .scale-cap { font-size: 11.5px; font-weight: 500; color: rgba(255,255,255,.82); }
        .scale-sub { font-size: 10px; line-height: 1.25; color: rgba(255,255,255,.5); white-space: normal; overflow-wrap: break-word; max-width: 100%; }
        /* Wallpaper preview hero + thumbnails (macOS 15 System Settings style) */
        .wall-hero { display: flex; align-items: stretch; flex-wrap: wrap; gap: 14px; margin-bottom: 18px; }
        .wall-mini { width: 136px; height: 84px; border-radius: 8px; border: 0.5px solid rgba(255,255,255,.16);
                     box-shadow: 0 3px 10px rgba(0,0,0,.4); flex: none; background-size: cover; background-position: center; }
        .wall-sep { height: 1px; background: rgba(255,255,255,.08); margin: 4px 0 14px; }
        .walls { display: grid; grid-template-columns: repeat(auto-fill, minmax(104px, 1fr)); gap: 14px; padding: 4px 0 12px; }
        .wall-item { display: flex; flex-direction: column; align-items: center; gap: 6px; cursor: pointer; }
        .wall { width: 100%; aspect-ratio: 16 / 10; border-radius: 7px; border: 0.5px solid rgba(255,255,255,.14);
                background-size: cover; background-position: center; }
        .wall-item.on .wall { outline: 2px solid #1668dc; outline-offset: 2px; }
        .wall-item:hover .wall { border-color: rgba(255,255,255,.4); }
        .wall-lbl { font-size: 11.5px; color: rgba(255,255,255,.85); text-align: center; }
        .app { display: flex; align-items: center; gap: 14px; padding: 10px 0; border-top: 1px solid rgba(255,255,255,.065); }
        .app:first-child { border-top: 0; }
        .app img, .app .noicon { width: 42px; height: 42px; border-radius: 10px; flex: none; background: #2a8; }
        .app .info { flex: 1; min-width: 0; }
        .app .name { font-weight: 600; }
        .app .status { font-size: 12px; margin-top: 2px; }
        .good { color: #30d158; } .warn { color: #ff9f0a; } .bad { color: #ff453a; } .muted { color: #8e8e8e; }
        .actions { display: flex; gap: 6px; flex-wrap: wrap; justify-content: flex-end; }
        .head { display: flex; align-items: center; gap: 12px; }
        .head .grow { flex: 1; }
        .bar { height: 6px; border-radius: 3px; background: #3a3a40; overflow: hidden; margin-top: 8px; }
        .bar div { height: 100%; background: #0a84ff; }
        a { color: #409cff; text-decoration: none; } a:hover { text-decoration: underline; }
        input { background: #1a1a1c; color: #f5f5f7; border: 1px solid rgba(255,255,255,.1); border-radius: 6px;
                padding: 5px 10px; font: inherit; font-size: 13px; width: 220px; max-width: 100%; min-width: 0; -webkit-user-select: text; user-select: text; outline: none; }
        input:focus { border-color: #0a84ff; }
        .app { flex-wrap: wrap; }
        @media (max-width: 640px) {
          .side { width: 184px; }
          .pane { padding: 6px 14px 80px; }
          .topbar { padding: 0 12px 0 8px; height: 46px; }
          .sideCap { height: 46px; }
          .card { padding: 0 11px; }
          .scale-grid { grid-template-columns: repeat(3, minmax(0, 1fr)); }
        }
        @media (max-width: 480px) {
          .split { flex-direction: column; }
          .side { width: 100%; max-height: 92px; border-right: 0; border-bottom: 1px solid #0e0e10; flex-direction: column; }
          .sideCap { height: 34px; }
          .sideBody { flex-direction: row; flex-wrap: nowrap; align-items: center; gap: 4px; overflow-x: auto; overflow-y: hidden; padding: 4px 10px 6px; }
          .side .searchwrap, .side .identity, .side .navsep { display: none; }
          .side .nav { width: auto; flex: none; margin-bottom: 0; padding: 0 8px; }
          .pane { padding: 6px 10px 64px; }
        }
        .day { color: #8e8e93; font-size: 11.5px; font-weight: 600; text-transform: uppercase; padding: 12px 0 4px; }
        .entry { display: flex; align-items: center; gap: 12px; min-height: 36px; border-top: 1px solid rgba(255,255,255,.065); }
        .entry a { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
        .entry .time { color: #8e8e93; font-size: 12px; width: 64px; flex: none; font-variant-numeric: tabular-nums; }
        .entry .muted { font-size: 12px; max-width: 180px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
        .entry .x { padding: 0 7px; height: 22px; background: transparent; color: #8e8e93; font-size: 15px; box-shadow: none; }
        .entry .x:hover { background: #3a3a40; color: #eee; }
        </style></head><body><div id="root"></div>
        <script>
        const T = \(t);
        function send(action, value) {
          window.webkit.messageHandlers.\(messageName).postMessage({ action: action, value: value === undefined ? '' : String(value) });
        }
        function esc(s) { return String(s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])); }
        // Destructive buttons ask for a second click (a page cannot show a dialog on the desktop).
        function twice(button, action, value) {
          if (!button.dataset.armed) {
            button.dataset.armed = '1'; const text = button.textContent; button.textContent = T.confirm;
            setTimeout(() => { delete button.dataset.armed; button.textContent = text; }, 3000);
            return;
          }
          send(action, value);
        }
        const PAGE = '\(page.rawValue)';
        \(page == .apps ? appsScript : page == .history ? historyScript : settingsScript)
        render(\(initial));
        </script></body></html>
        """
    }

    private static let settingsScript = #"""
    function toggle(key, on, label) {
      return `<div class="row clickable" onclick="send('${key}')"><div class="label">${esc(label)}</div><div class="switch ${on ? 'on' : ''}"></div></div>`;
    }
    function slider(key, label, value, min, max, step, display) {
      const pct = Math.max(0, Math.min(100, ((value - min) / Math.max(0.0001, max - min)) * 100));
      return `<div class="row"><div class="label">${esc(label)}</div>`
        + `<div class="mslider" onmousedown="slideStart(this, event, '${key}', ${min}, ${max}, ${step})">`
        + `<div class="mtrack"><div class="mfill" style="width:${pct}%"></div></div>`
        + `<div class="mknob" style="left:${pct}%"></div>`
        + `<div class="mticks"><i></i><i></i><i></i><i></i><i></i></div>`
        + `</div><div class="value">${esc(display)}</div></div>`;
    }
    function slideStart(el, ev, key, min, max, step) {
      ev.preventDefault();
      let latest = null;
      const update = clientX => {
        const rect = el.getBoundingClientRect();
        const frac = Math.max(0, Math.min(1, (clientX - rect.left) / Math.max(1, rect.width)));
        const raw = min + frac * (max - min);
        const snapped = Math.max(min, Math.min(max, Math.round(raw / step) * step));
        latest = Number(snapped.toFixed(3));
        const pct = ((latest - min) / Math.max(0.0001, max - min)) * 100;
        const fill = el.querySelector('.mfill'), knob = el.querySelector('.mknob');
        if (fill) fill.style.width = pct + '%';
        if (knob) knob.style.left = pct + '%';
      };
      update(ev.clientX);
      const onMove = e => update(e.clientX);
      const onUp = e => {
        update(e.clientX);
        window.removeEventListener('mousemove', onMove);
        window.removeEventListener('mouseup', onUp);
        if (latest !== null) send(key, latest);
      };
      window.addEventListener('mousemove', onMove);
      window.addEventListener('mouseup', onUp);
    }
    function wallpaperStyle(s, idx) {
      if (idx === -3 && s.video) return `url(${s.video})`;
      if (idx === -2) return `linear-gradient(135deg, ${s.dynamic.join(',')})`;
      if (idx === -1 && s.custom) return `url(${s.custom})`;
      const i = Math.max(0, idx);
      if (s.wallImages && s.wallImages[i % s.wallImages.length]) return `url(${s.wallImages[i % s.wallImages.length]})`;
      if (s.wallGradients && s.wallGradients[i % s.wallGradients.length]) return s.wallGradients[i % s.wallGradients.length];
      const colors = s.wallpapers[i % s.wallpapers.length];
      return `linear-gradient(135deg, ${colors.join(',')})`;
    }
    function wallpaperName(s, idx) {
      if (idx === -3) return T.videoWall;
      if (idx === -2) return T.dynamic;
      if (idx === -1) return T.custom;
      return (s.wallNames && s.wallNames[idx]) || (T.wallpaper + ' ' + (idx + 1));
    }
    function dropdown(id, key, current, options) {
      const active = options.find(o => String(o.v) === String(current)) || options[0];
      return `<div class="mdrop" id="drop-${id}">`
        + `<button class="mdrop-btn" onclick="event.stopPropagation(); toggleDrop('${id}')">`
        + `<span class="mdrop-lbl">${esc(active ? active.l : '')}</span>`
        + `<span class="mdrop-chev"><svg viewBox="0 0 12 12"><path d="M3 4.5l3-3 3 3M3 7.5l3 3 3-3"/></svg></span></button>`
        + `<div class="mdrop-menu">`
        + options.map(o => {
            const on = String(o.v) === String(current);
            const arg = JSON.stringify(String(o.v)).replace(/"/g, '&quot;');
            return `<button class="mdrop-item" onclick="event.stopPropagation(); pickDrop('${id}', '${key}', ${arg})">`
              + `<span class="mdrop-chk">${on ? '✓' : ''}</span><span>${esc(o.l)}</span></button>`;
          }).join('')
        + `</div></div>`;
    }
    function toggleDrop(id) {
      const el = document.getElementById('drop-' + id);
      const was = el && el.classList.contains('open');
      document.querySelectorAll('.mdrop.open').forEach(x => x.classList.remove('open'));
      if (el && !was) {
        const rect = el.getBoundingClientRect();
        const pane = el.closest('.pane');
        const bottomBound = pane ? pane.getBoundingClientRect().bottom : window.innerHeight;
        el.classList.toggle('up', bottomBound - rect.bottom < 190 && rect.top > 180);
        el.classList.add('open');
      }
    }
    function pickDrop(id, key, val) {
      document.querySelectorAll('.mdrop.open').forEach(x => x.classList.remove('open'));
      send(key, val);
    }
    if (!window.__dropBound) {
      window.__dropBound = true;
      document.addEventListener('click', () => {
        document.querySelectorAll('.mdrop.open').forEach(x => x.classList.remove('open'));
      });
    }
    function browserPage(s) {
      const siteList = (id, key, sites, label) => `<div class="card"><div class="row"><div class="label"><b>${esc(label)}</b></div></div>`
        + sites.map(x => `<div class="row"><div class="label">${esc(x)}</div><button onclick="send('unlistSite', ${JSON.stringify(x).replace(/"/g, '&quot;')})">×</button></div>`).join('')
        + `<div class="row"><input id="${id}" placeholder="${esc(T.sitePlaceholder)}" autocapitalize="off" autocorrect="off" style="flex:1;min-width:120px">`
        + `<button onclick="const v = document.getElementById('${id}').value; if (v) send('${key}', v)">${esc(T.add)}</button></div></div>`;
      return `<div class="app-shell">`
        + `<div class="app-body-wrap"><div class="app-body">`
        + `<div class="btabs"><button class="btab" onclick="send('tabPage', 'history')">${esc(T.historyTitle)}</button>`
        + `<button class="btab on">${esc(T.browserTitle)}</button></div>`
        + `<div class="card">` + toggle('bookmarksBar', s.bookmarksBar, T.bookmarksBar) + `</div>`
        + `<h2>${esc(T.adsHeader)}</h2><div class="card">` + toggle('blockAds', s.blockAds, T.blockAds)
        + `<div style="${s.blockAds ? '' : 'opacity:.45;pointer-events:none'}">` + toggle('builtInList', s.builtInList, T.builtInList + ' (' + s.builtInCount + ')') + `</div>`
        + `</div>`
        + `<div style="${s.blockAds ? '' : 'opacity:.45;pointer-events:none'}">`
        + siteList('bs', 'blockSite', s.blockedSites, T.blockedSites) + siteList('as', 'allowSite', s.allowedSites, T.allowedSites)
        + `</div>`
        + `<div class="card">` + toggle('darkPages', s.darkPages, T.darkPages) + `</div>`
        + `</div></div></div>`;
    }
    window.__hist = window.__hist || [];
    window.__histIdx = window.__histIdx === undefined ? -1 : window.__histIdx;
    window.__query = window.__query || '';
    function render(s) {
      window.__state = s;
      const key = JSON.stringify(s); if (key === window.__shown && document.getElementById('settings-search')) return; window.__shown = key;
      if (PAGE === 'browser') { document.getElementById('root').innerHTML = browserPage(s); return; }
      let h = '@@general@@' + `<div class="card"><div class="about-hero"><div class="about-emblem"><svg viewBox="0 0 24 24"><rect x="3" y="4" width="18" height="12" rx="2"/><path d="M8 20h8M12 16v4"/></svg></div>`
        + `<div><div style="font-size:15px;font-weight:700">iDesk</div><div class="sub">${esc(T.desktopMode)} · ${esc(s.version)}</div></div></div></div>`;
      h += `<div class="card">` + toggle('autoUpdate', s.autoUpdate, T.autoUpdateLabel)
        + `<div class="row"><div class="label">${esc(s.updateResult || T.softwareUpdate)}</div>`
        + (s.update ? `<button class="primary" onclick="send('downloadUpdate')">${esc(T.downloadUpdate)} ${esc(s.update)}</button>`
                    : `<button onclick="send('checkUpdate')">${esc(T.checkNow)}</button>`)
        + `</div></div>`;
      h += `<div class="card"><div class="row"><div class="label">${esc(T.guideNote)}</div>`
        + `<button onclick="send('guide')">${esc(T.guide)}</button><span class="chev">›</span></div></div>`;

      h += '@@access@@' + `<div class="card">`
        + toggle('autoKeyboard', s.autoKeyboard, T.autoKeyboard)
        + toggle('mouseModeButton', s.mouseModeButton, T.mouseModeButton) + `</div>`;

      h += '@@desktop@@' + `<div class="card">` + toggle('autoHide', s.autoHide, T.autoHide)
        + toggle('widgets', s.widgets, T.widgets) + toggle('dnd', s.dnd, T.dnd)
        + `<div class="row"><div class="label">${esc(T.iconSize)}</div><div class="seg">`
        + [[0, T.small], [1, T.medium], [2, T.large]].map(([n, l]) =>
            `<button class="${s.iconSize === n ? 'on' : ''}" onclick="send('iconSize', ${n})">${esc(l)}</button>`).join('')
        + `</div></div>` + toggle('workspaces', s.workspaces, T.workspaces) + toggle('hotCorners', s.hotCorners, T.hotCorners) + `</div>`
        + `<h2>${esc(T.presets)}</h2><div class="card">`
        + (s.presets.length ? s.presets.map(p => {
            const pid = JSON.stringify(p.id).replace(/"/g, '&quot;');
            return `<div class="row"><div class="label">${esc(p.name)} <span class="sub">(${p.count} ${esc(T.windowsCount)})</span></div>`
              + `<button onclick="send('applyPreset', ${pid})">${esc(T.applyPreset)}</button> `
              + `<button onclick="send('deletePreset', ${pid})">×</button></div>`;
          }).join('') : `<div class="row"><div class="label muted">${esc(T.noPresets)}</div></div>`)
        + `<div class="row"><input id="preset-name" placeholder="${esc(T.presetPlaceholder)}" style="flex:1;margin-right:8px">`
        + `<button onclick="const el = document.getElementById('preset-name'); if (el && el.value.trim()) { send('savePreset', el.value.trim()); el.value = ''; }">${esc(T.savePreset)}</button></div></div>`;

      h += '@@display@@';
      if (s.connected) {
        h += `<div class="card"><div class="disp-preview"><div class="disp-bezel" style="background-image:${wallpaperStyle(s, s.wallpaper)}"><div class="mbar"></div><div class="mdock"></div></div>`
          + `<div><div style="font-size:14px;font-weight:600">${esc(s.current || T.display)}</div>`
          + `<div class="sub">${esc(T.subDisplay)}</div></div></div></div>`;
        h += `<div class="card">`;
        const orderedScales = s.scales.slice();
        h += `<div class="scale-grid">` + orderedScales.map(n => {
          const factor = 0.72 + ((n - 80) / 120) * 0.48;
          const mw = Math.round(48 * factor), mh = Math.round(28 * factor);
          const cap = n === orderedScales[0] ? T.moreSpace : n === 100 ? T.defaultScale : n === orderedScales[orderedScales.length - 1] ? T.largerText : '';
          return `<button class="scale-card ${s.scale === n ? 'on' : ''}" onclick="send('scale', ${n})">`
            + `<div class="scale-thumb"><div class="scale-miniwin" style="width:${mw}px;height:${mh}px"></div></div>`
            + `<span class="scale-cap">${n}%</span>` + (cap ? `<span class="scale-sub">${esc(cap)}</span>` : '') + `</button>`;
        }).join('') + `</div>`;
        h += slider('brightnessSet', T.brightness, s.brightness / 100, 0.2, 1.0, 0.05, s.brightness + '%');
        const resOpts = [{ v: '', l: T.auto }].concat(s.resolutions.map(r => ({ v: r, l: r.replace('x', ' × ') })));
        h += `<div class="row"><div class="label">${esc(T.resolution)}</div>` + dropdown('res', 'resolution', s.resolution, resOpts) + `</div>`;
        const hzOpts = [{ v: 0, l: T.auto }].concat((s.refreshRates || [30, 60]).map(hz => ({ v: hz, l: hz + ' Hz' })));
        h += `<div class="row"><div class="label">${esc(T.refreshRate)}</div>` + dropdown('hz', 'refreshRate', s.refreshRate || 0, hzOpts) + `</div>`;
        h += toggle('overscan', s.overscan, T.overscan) + `</div>`;
      }
      h += `<div class="card"><div class="row"><div class="label">${esc(T.zoom)}</div><div class="seg">`
        + s.zooms.map(z => `<button class="${s.zoom === z ? 'on' : ''}" onclick="send('zoom', ${z})">${z}%</button>`).join('')
        + `</div></div></div>`;

      h += '@@wallpaper@@' + `<div class="wall-hero">`
        + `<div class="wall-mini" style="background-image:${wallpaperStyle(s, s.wallpaper)}"></div>`
        + `<div class="card" style="flex:1;margin-bottom:0">`
        + `<div class="row"><div class="label">${esc(wallpaperName(s, s.wallpaper))}</div><button onclick="send('photo')">${esc(T.photo)}</button><button onclick="send('video')">${esc(T.video)}</button></div>`
        + `<div class="row"><div class="label">${esc(T.nightFilter)}</div><div class="seg">`
        + [[0, T.off], [1, T.schedule], [2, T.always]].map(([n, l]) =>
            `<button class="${s.night === n ? 'on' : ''}" onclick="send('night', ${n})">${esc(l)}</button>`).join('')
        + `</div></div></div></div><div class="wall-sep"></div>`
        + `<h2 style="margin-top:0">${esc(T.wallpapersHeading)}</h2><div class="walls">`;
      s.wallpapers.forEach((c, i) => {
        h += `<div class="wall-item ${s.wallpaper === i ? 'on' : ''}" onclick="send('wallpaper', ${i})"><div class="wall" style="background-image:${wallpaperStyle(s, i)}"></div><span class="wall-lbl">${esc(wallpaperName(s, i))}</span></div>`;
      });
      h += `<div class="wall-item ${s.wallpaper === -2 ? 'on' : ''}" onclick="send('wallpaper', -2)"><div class="wall" style="background-image:linear-gradient(115deg, #62b6ff 0%, #3b7be8 49.5%, #1c2254 50.5%, #0c1028 100%)"></div><span class="wall-lbl">${esc(T.dynamic)}</span></div>`;
      if (s.custom) h += `<div class="wall-item ${s.wallpaper === -1 ? 'on' : ''}" onclick="send('wallpaper', -1)"><div class="wall" style="background-image:url(${s.custom})"></div><span class="wall-lbl">${esc(T.custom)}</span></div>`;
      if (s.video) h += `<div class="wall-item ${s.wallpaper === -3 ? 'on' : ''}" onclick="send('wallpaper', -3)"><div class="wall" style="background-image:url(${s.video})"></div><span class="wall-lbl">${esc(T.videoWall)}</span></div>`;
      h += `</div>`;

      h += '@@windows@@' + `<div class="card"><div class="row"><div class="label">${esc(T.maxWindows)}</div><div class="seg">`;
      [-1, 2, 3, 4, 6, 8, 0].forEach(n => {
        const label = n < 0 ? T.auto : n ? n : T.noLimit;
        h += `<button class="${s.maxWindows === n ? 'on' : ''}" onclick="send('maxWindows', ${n})">${esc(label)}</button>`;
      });
      h += `</div></div>` + toggle('reopenApps', s.reopenApps, T.reopenApps) + `</div>`;

      h += '@@browser@@' + `<div class="card">`
        + `<div class="row"><div class="label">${esc(T.browserLink)}</div>`
        + `<button onclick="send('browserSettings')">${esc(T.openBrowser)}</button><span class="chev">›</span></div>`
        + `<div class="row"><div class="label">${esc(T.historyLink)}</div>`
        + `<button onclick="send('historyPage')">${esc(T.openBrowser)}</button><span class="chev">›</span></div>`
        + `</div>`;

      h += '@@lock@@' + `<div class="card">` + toggle('lock', s.lock, T.lockToggle)
        + `<div class="row"><div class="label">${esc(T.saverLabel)}</div><div class="seg">`
        + [0, 5, 10, 15, 30].map(n => `<button class="${s.saver === n ? 'on' : ''}" onclick="send('saver', ${n})">${n ? n + ' ' + esc(T.min) : esc(T.never)}</button>`).join('')
        + `</div></div><div class="row"><div class="label">${esc(T.security)}</div><button onclick="send('lockNow')">${esc(T.lockNow)}</button></div></div>`;

      h += '@@typing@@' + `<div class="card">` + s.replacements.map(([a, b]) =>
          `<div class="row"><div class="label"><b>${esc(a)}</b> -> ${esc(b)}</div><button data-short="${esc(a)}" onclick="send('removeReplacement', this.dataset.short)">×</button></div>`).join('')
        + `<div class="row"><input id="rs" placeholder="${esc(T.short)}" style="width:90px"> <input id="rp" placeholder="${esc(T.phrase)}" style="flex:1;margin:0 8px">`
        + `<button onclick="const a = document.getElementById('rs').value, b = document.getElementById('rp').value; if (a && b) send('addReplacement', a + '\\u0001' + b)">${esc(T.add)}</button></div></div>`;

      h += '@@trackpad@@' + `<div class="card">` + slider('pointerSet', T.pointer, s.pointerNum, 0.6, 4.0, 0.2, s.pointer)
        + slider('scrollSet', T.scroll, s.scrollNum, 0.8, 6.0, 0.4, s.scroll)
        + `<div class="row"><div class="label">${esc(T.direction)}</div><div class="seg">`
        + `<button class="${s.natural ? 'on' : ''}" onclick="send('natural', 1)">${esc(T.natural)}</button>`
        + `<button class="${s.natural ? '' : 'on'}" onclick="send('natural', 0)">${esc(T.traditional)}</button></div></div>`
        + `<div class="row"><div class="label"></div><button onclick="send('resetSpeeds')">${esc(T.reset)}</button></div></div>`;

      const parts = h.split('@@');
      const secs = [];
      for (let i = 1; i < parts.length; i += 2) secs.push({ id: parts[i], html: parts[i + 1] });
      const badges = {
        general:   ['linear-gradient(180deg, #8e8e93, #636366)', '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.6 1.6 0 0 0 .3 1.8l.1.1a2 2 0 0 1-2.8 2.8l-.1-.1a1.6 1.6 0 0 0-1.8-.3 1.6 1.6 0 0 0-1 1.5V21a2 2 0 0 1-4 0v-.1a1.6 1.6 0 0 0-1-1.5 1.6 1.6 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.6 1.6 0 0 0 .3-1.8 1.6 1.6 0 0 0-1.5-1H3a2 2 0 0 1 0-4h.1a1.6 1.6 0 0 0 1.5-1 1.6 1.6 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.6 1.6 0 0 0 1.8.3h.1a1.6 1.6 0 0 0 1-1.5V3a2 2 0 0 1 4 0v.1a1.6 1.6 0 0 0 1 1.5 1.6 1.6 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.6 1.6 0 0 0-.3 1.8v.1a1.6 1.6 0 0 0 1.5 1H21a2 2 0 0 1 0 4h-.1a1.6 1.6 0 0 0-1.5 1z"/>', false],
        access:    ['linear-gradient(180deg, #3294ff, #0a84ff)', '<circle cx="12" cy="6" r="1.8"/><path d="M6 10h12M12 10v5l-3 5M12 15l3 5"/>', false],
        desktop:   ['linear-gradient(180deg, #3a3a3e, #242427)', '<rect x="3" y="4" width="18" height="16" rx="2.5"/><path d="M3 16h18"/>', true],
        display:   ['linear-gradient(180deg, #3a96ff, #006be6)', '<circle cx="12" cy="12" r="4"/><path d="M12 3v2M12 19v2M3 12h2M19 12h2M5.6 5.6l1.4 1.4M17 17l1.4 1.4M18.4 5.6L17 7M7 17l-1.4 1.4"/>', false],
        wallpaper: ['linear-gradient(180deg, #4cd0e6, #1b9eb5)', '<circle cx="12" cy="12" r="7"/><circle cx="12" cy="8.5" r="2.2"/><circle cx="15.3" cy="13.5" r="2.2"/><circle cx="8.7" cy="13.5" r="2.2"/>', false],
        windows:   ['linear-gradient(180deg, #c774f0, #983bc7)', '<rect x="3" y="5" width="14" height="11" rx="2"/><path d="M7 19h12a2 2 0 0 0 2-2V9"/>', false],
        browser:   ['linear-gradient(180deg, #3291ff, #0066dc)', '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3a13 13 0 0 1 0 18M12 3a13 13 0 0 0 0 18"/>', false],
        lock:      ['linear-gradient(180deg, #7a78f2, #4d4bd1)', '<rect x="5" y="11" width="14" height="9" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>', false],
        typing:    ['linear-gradient(180deg, #ffb340, #e88300)', '<rect x="2" y="6" width="20" height="12" rx="2"/><path d="M6 10h2M11 10h2M16 10h2M7 14h10"/>', false],
        trackpad:  ['linear-gradient(180deg, #4ce072, #22b348)', '<rect x="4" y="4" width="16" height="16" rx="3"/><path d="M4 15h16M12 15v5"/>', false],
      };
      const names = { general: T.general, access: T.accessibility, desktop: T.desktopDock, display: T.display, wallpaper: T.wallpaper,
                      windows: T.windows, browser: T.browser, lock: T.security, typing: T.typing, trackpad: T.trackpad };
      const keywords = {
        general: [T.subGeneral, T.softwareUpdate, T.autoUpdateLabel, T.guide],
        access: [T.subAccess, T.autoKeyboard, T.mouseModeButton],
        desktop: [T.subDesktop, T.autoHide, T.iconSize, T.widgets, T.dnd, T.workspaces, T.presets, T.hotCorners],
        display: [T.subDisplay, T.brightness, T.resolution, T.refreshRate, T.scale, T.zoom, T.overscan],
        wallpaper: [T.subWallpaper, T.wallpapersHeading, T.dynamic, T.nightFilter, T.photo],
        windows: [T.subWindows, T.maxWindows, T.reopenApps],
        browser: [T.subBrowser, T.browserLink, T.historyLink, T.blockAds, T.bookmarksBar],
        lock: [T.subLock, T.lockToggle, T.saverLabel, T.lockNow],
        typing: [T.subTyping, T.replacements],
        trackpad: [T.subTrackpad, T.pointer, T.scroll, T.direction],
      };
      if (!secs.some(x => x.id === window.__pane)) {
        window.__pane = secs[0].id;
        window.__hist = [window.__pane];
        window.__histIdx = 0;
      } else if (window.__hist.length === 0) {
        window.__hist = [window.__pane];
        window.__histIdx = 0;
      }
      const q = (window.__query || '').trim().toLowerCase();
      const visibleSecs = q ? secs.filter(x => {
        const hay = [names[x.id] || '', ...(keywords[x.id] || [])].join(' ').toLowerCase();
        return hay.includes(q);
      }) : secs;
      const cur = visibleSecs.find(x => x.id === window.__pane) || visibleSecs[0] || null;
      const group1 = new Set(['general', 'access', 'desktop', 'display', 'wallpaper']);
      let addedSep = false;
      const side = visibleSecs.length ? visibleSecs.map(x => {
        let sep = '';
        if (!addedSep && !group1.has(x.id)) {
          addedSep = true;
          if (visibleSecs.some(v => group1.has(v.id))) sep = '<div class="navsep"></div>';
        }
        const b = badges[x.id] || ['linear-gradient(180deg, #636366, #48484a)', '', false];
        return sep + `<button class="nav ${cur && x.id === cur.id ? 'on' : ''}" onclick="pane('${x.id}')">`
          + `<span class="ic${b[2] ? ' darkic' : ''}" style="background:${b[0]}"><svg viewBox="0 0 24 24">${b[1]}</svg></span>`
          + `<span class="lbl">${esc(names[x.id])}</span></button>`;
      }).join('') : `<div class="sub" style="padding:10px 8px;text-align:center">${esc(T.noMatchingSettings)}</div>`;
      const canBack = window.__histIdx > 0;
      const canFwd = window.__histIdx < window.__hist.length - 1;
      const prevSide = document.querySelector('.sideBody');
      const prevPane = document.querySelector('.pane');
      const sideScroll = prevSide ? prevSide.scrollTop : 0;
      const paneScroll = window.__resetPaneScroll ? 0 : (prevPane ? prevPane.scrollTop : 0);
      window.__resetPaneScroll = false;
      const hadFocus = document.activeElement && document.activeElement.id === 'settings-search';
      const selStart = hadFocus ? document.activeElement.selectionStart : null;
      const paneTitle = cur ? names[cur.id] : T.search;
      const paneHTML = cur ? cur.html : `<div class="card"><div class="row"><div class="label muted">${esc(T.noMatchingSettings)}</div></div></div>`;
      document.getElementById('root').innerHTML = `<div class="split"><nav class="side"><div class="sideCap"></div><div class="sideBody">`
        + `<div class="searchwrap"><svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="6.5"/><path d="M16 16l5 5"/></svg>`
        + `<input id="settings-search" placeholder="${esc(T.search)}" value="${esc(window.__query)}" oninput="onSearch(this.value)"></div>`
        + `<div class="identity"><div class="avatar"><svg viewBox="0 0 24 24"><rect x="3" y="4" width="18" height="12" rx="2"/><path d="M8 20h8M12 16v4"/></svg></div><div class="meta"><div class="idname">iDesk</div><div class="idsub">${esc(T.desktopMode)} · ${esc(s.version)}</div></div></div>`
        + `${side}</div></nav>`
        + `<div class="paneWrap"><div class="topbar">`
        + `<button class="navbtn" ${canBack ? '' : 'disabled'} onclick="goHist(-1)"><svg viewBox="0 0 24 24"><path d="M15 5l-7 7 7 7"/></svg></button>`
        + `<button class="navbtn" ${canFwd ? '' : 'disabled'} onclick="goHist(1)"><svg viewBox="0 0 24 24"><path d="M9 5l7 7-7 7"/></svg></button>`
        + `<span class="topTitle">${esc(paneTitle)}</span>`
        + `</div><main class="pane"><div class="paneInner">${paneHTML}</div></main></div></div>`;
      const newSide = document.querySelector('.sideBody');
      const newPane = document.querySelector('.pane');
      if (newSide) newSide.scrollTop = sideScroll;
      if (newPane) newPane.scrollTop = paneScroll;
      if (hadFocus) {
        const inp = document.getElementById('settings-search');
        if (inp) { inp.focus(); if (selStart !== null) inp.setSelectionRange(selStart, selStart); }
      }
    }
    function pane(id, record = true) {
      if (id !== window.__pane && record) {
        window.__hist = window.__hist.slice(0, window.__histIdx + 1);
        window.__hist.push(id);
        window.__histIdx = window.__hist.length - 1;
      }
      window.__resetPaneScroll = true;
      window.__pane = id; window.__shown = null; render(window.__state);
    }
    function goHist(delta) {
      const next = window.__histIdx + delta;
      if (next < 0 || next >= window.__hist.length) return;
      window.__histIdx = next;
      pane(window.__hist[next], false);
    }
    function onSearch(val) { window.__query = val; window.__shown = null; render(window.__state); }
    """#

    private static let historyScript = #"""
    let state = null;
    function render(s) {
      const key = JSON.stringify(s); if (key === window.__shown) return; window.__shown = key;
      state = s;
      const root = document.getElementById('root');
      if (!document.getElementById('list')) {
        // Built once, so the search field keeps what is typed in it while the lists update.
        root.innerHTML = `<div class="app-shell">`
          + `<div class="app-body-wrap"><div class="app-body">`
          + `<div class="btabs"><button class="btab on">${esc(T.title)}</button>`
          + `<button class="btab" onclick="send('tabPage', 'browser')">${esc(T.browserTitle)}</button></div>`
          + `<div class="action-bar"><input id="q" style="flex:1" placeholder="${esc(T.search)}" oninput="drawHistory()">`
          + `<button class="danger" onclick="twice(this, 'clear')">${esc(T.clear)}</button></div>`
          + `<h2 style="margin-top:0">${esc(T.bookmarks)}</h2><div class="card" id="marks"></div>`
          + `<h2>${esc(T.history)}</h2><div class="card" id="list"></div>`
          + `</div></div></div>`;
      }
      let m = '';
      if (!s.bookmarks.length) m = `<p class="note" style="padding:10px 0">${esc(T.noBookmarks)}</p>`;
      s.bookmarks.forEach(b => {
        m += `<div class="app"><div class="info"><a class="name" href="${esc(b.url)}">${esc(b.title)}</a>
          <div class="status muted">${esc(b.host)}</div></div><div class="actions">
          <button ${b.desktop ? 'class="on"' : ''} onclick="send('desktop', ${JSON.stringify(b.url).replace(/"/g, '&quot;')})">${esc(b.desktop ? T.onDesktop : T.toDesktop)}</button>
          <button class="danger" onclick="send('unbookmark', ${JSON.stringify(b.url).replace(/"/g, '&quot;')})">${esc(T.remove)}</button></div></div>`;
      });
      document.getElementById('marks').innerHTML = m;
      drawHistory();
    }
    function drawHistory() {
      if (!state) return;
      const q = (document.getElementById('q').value || '').toLowerCase();
      let h = '', day = '';
      const items = state.history.filter(e => !q || e.title.toLowerCase().includes(q) || e.url.toLowerCase().includes(q));
      if (!items.length) h = `<p class="note" style="padding:10px 0">${esc(T.noHistory)}</p>`;
      items.forEach(e => {
        if (e.day !== day) { day = e.day; h += `<div class="day">${esc(day)}</div>`; }
        const arg = JSON.stringify(e.id + ' ' + e.url).replace(/"/g, '&quot;');
        h += `<div class="entry"><span class="time">${esc(e.time)}</span><a href="${esc(e.url)}">${esc(e.title)}</a>
          <span class="muted">${esc(e.host)}</span><button class="x" onclick="send('forget', ${arg})">×</button></div>`;
      });
      document.getElementById('list').innerHTML = h;
    }
    """#

    private static let appsScript = #"""
    window.__appsTab = window.__appsTab || '';
    window.__webCat = window.__webCat || 'all';
    window.__webQuery = window.__webQuery || '';
    function render(s) {
      const key = JSON.stringify(s) + '|' + window.__appsTab + '|' + window.__webCat + '|' + window.__webQuery;
      if (key === window.__shown) return;
      window.__shown = key;
      if (!window.__appsTab) window.__appsTab = (s.apps && s.apps.length) ? 'ipa' : 'web';
      const tab = window.__appsTab;
      let h = `<div class="app-shell">`
        + `<div class="app-body-wrap"><div class="app-body">`
        + `<div class="action-bar" style="gap:10px;flex-wrap:wrap">`
        + `<div class="seg"><button class="${tab === 'web' ? 'on' : ''}" onclick="window.__appsTab='web';render(window.__lastApps)">${esc(T.webStoreTab)}</button>`
        + `<button class="${tab === 'ipa' ? 'on' : ''}" onclick="window.__appsTab='ipa';render(window.__lastApps)">${esc(T.iosAppsTab)}</button></div>`
        + `<div style="flex:1"></div>`;
      if (tab === 'ipa') {
        h += `<button class="primary" ${s.adding ? 'disabled' : ''} onclick="send('add')">${esc(s.adding || T.add)}</button>`;
      }
      h += `</div>`;
      window.__lastApps = s;

      if (tab === 'web') {
        const cats = [['all', T.catAll], ['productivity', T.catProductivity], ['media', T.catMedia], ['dev', T.catDev]];
        const q = (window.__webQuery || '').toLowerCase();
        const items = (s.webApps || []).filter(w => {
          if (window.__webCat !== 'all' && w.category !== window.__webCat) return false;
          if (q) return w.title.toLowerCase().includes(q) || w.subtitle.toLowerCase().includes(q);
          return true;
        });
        h += `<p class="note" style="margin:6px 0 12px">${esc(T.webStoreSubtitle)}</p>`
          + `<div class="row" style="padding:0 0 12px;border-top:0;gap:10px;flex-wrap:wrap">`
          + `<div class="seg">` + cats.map(([id, label]) =>
              `<button class="${window.__webCat === id ? 'on' : ''}" onclick="window.__webCat='${id}';render(window.__lastApps)">${esc(label)}</button>`).join('')
          + `</div><input id="webq" placeholder="${esc(T.webSearch)}" value="${esc(window.__webQuery)}" oninput="window.__webQuery=this.value;render(window.__lastApps)" style="flex:1;min-width:160px"></div>`
          + `<div class="card">`;
        items.forEach(w => {
          const id = esc(w.id).replace(/'/g, '');
          h += `<div class="app">${w.icon ? `<img src="${w.icon}">` : '<div class="noicon"></div>'}`
            + `<div class="info"><div class="name">${esc(w.title)}${w.installed ? ` <span class="good" style="font-size:11px;font-weight:500">(${esc(T.installed)})</span>` : ''}</div>`
            + `<div class="status muted">${esc(w.subtitle)}</div></div>`
            + `<div class="actions">`
            + (w.installed
                ? `<button class="primary" onclick="send('webOpen','${id}')">${esc(T.open)}</button>`
                  + `<button onclick="send('webPin','${id}')">${esc(w.pinned ? T.unpin : T.pin)}</button>`
                  + `<button class="danger" onclick="twice(this,'webRemove','${id}')">${esc(T.delete)}</button>`
                : `<button class="primary" onclick="send('webInstall','${id}')">${esc(T.install)}</button>`
                  + `<button onclick="send('webOpen','${id}')">${esc(T.open)}</button>`)
            + `</div></div>`;
        });
        h += `</div></div></div></div>`;
        document.getElementById('root').innerHTML = h;
        const iq = document.getElementById('webq');
        if (iq && window.__focusWebQ) { iq.focus(); iq.setSelectionRange(iq.value.length, iq.value.length); }
        if (iq) iq.onfocus = () => { window.__focusWebQ = true; };
        if (iq) iq.onblur = () => { window.__focusWebQ = false; };
        return;
      }

      h += `<div class="action-bar" style="padding-top:4px"><h2 style="margin:0;flex:1">${esc(T.stageTitle)}</h2></div>`;
      const stage = !s.apps.length ? 0 : s.needsInstall ? 1 : 2;
      h += `<div class="card">`
        + [T.stageAdd, s.needsCertificate ? T.stageCertificate : T.stageInstall, T.stageOpen].map((label, i) =>
            `<div class="row"><span class="${stage === i ? 'good' : 'muted'}">${i + 1}.</span><div class="label ${stage === i ? '' : 'muted'}">${esc(label)}</div></div>`).join('')
        + `</div>`;
      if (s.export !== null) {
        h += `<h2>${esc(T.preparing)}</h2><div class="card" style="padding:14px 16px"><div class="bar"><div style="width:${s.export}%"></div></div></div>`;
      } else if (s.canExport) {
        h += `<div class="card" style="padding:12px 14px"><button class="primary" onclick="send('export')">${esc(s.reinstallOnly ? T.reinstall : T.export)}</button></div>`;
      }
      h += `<h2>${esc(s.total)}</h2><div class="card">`;
      if (!s.apps.length) {
        h += `<p class="note" style="padding:10px 0 0">${esc(T.empty)}</p><p style="margin:14px 0 6px;font-weight:600">${esc(T.howTo)}</p><ol class="note" style="line-height:1.6;padding-left:20px">`
          + [T.step1, T.step2, T.step3, T.step4].map(x => `<li>${esc(x)}</li>`).join('') + `</ol><p class="note" style="padding-bottom:10px">${esc(T.webNote)}</p>`;
      }
      s.apps.forEach(a => {
        const id = esc(a.id).replace(/'/g, '');
        h += `<div class="app">${a.icon ? `<img src="${a.icon}">` : '<div class="noicon"></div>'}
          <div class="info"><div class="name">${esc(a.name)}</div><div class="status ${a.tone}">${esc(a.status)}</div>
          ${a.compat ? `<div class="status ${a.compatTone}">${esc(a.compat)}</div>` : ''}</div>
          <div class="actions"><button class="primary" onclick="send('open','${id}')">${esc(a.open ? T.focus : T.open)}</button>
          <button onclick="send('pin','${id}')">${esc(a.pinned ? T.unpin : T.pin)}</button>
          <button onclick="send('report','${id}')">${esc(T.report)}</button>
          <button class="danger" onclick="twice(this,'${a.removal}','${id}')">${esc(T[a.removal])}</button></div></div>`;
      });
      h += `</div>`;
      if (s.known.length) {
        h += `<h2>${esc(T.known)}</h2><div class="card">` + s.known.map(k =>
          `<div class="app"><div class="info"><div class="name">${esc(k.name)}</div><div class="status ${k.tone}">${esc(k.note)}</div></div></div>`).join('')
          + `</div>`;
      }
      if (s.caches) {
        h += `<div class="card"><div class="row"><div class="label">${esc(T.caches)} · <b>${esc(s.caches)}</b></div>`
          + `<button ${s.cleanPending ? 'class="on"' : ''} onclick="send('clearCaches')">${esc(s.cleanPending ? T.cancelClear : T.clearCaches)}</button></div></div>`;
      }
      h += `<p><button onclick="send('advanced')">${esc(T.advanced)}</button></p></div></div></div>`;
      document.getElementById('root').innerHTML = h;
    }
    """#
}

/// Buttons on the Settings, Apps, Notes, Calculator, Media, Photos, Monitor, PDF, and Editor pages.
final class PageBridge: NSObject, WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              let url = message.webView?.url,
              let page = DesktopPage(url),
              page != .files,
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }
        if page == .editor {
            switch action {
            case "save":
                TextEditor.save(body["value"] as? String ?? "", to: url)
            case "saveAs":
                if let webView = message.webView {
                    TextEditor.saveAs(body["value"] as? String ?? "", name: body["name"] as? String ?? "", from: url, in: webView)
                }
            case "openFile":
                if let p = body["path"] as? String, let webView = message.webView {
                    DesktopPage.editor.load(in: webView, address: TextEditor.url(for: p))
                }
            case "newFile":
                if let n = body["name"] as? String, let webView = message.webView {
                    TextEditor.newFile(named: n, beside: url, in: webView)
                }
            case "runScript":
                TextEditor.runOrPreview(url: url)
            default:
                break
            }
            return
        }
        if page == .pdf {
            if let webView = message.webView { PDFReader.handle(body, in: webView) }
            return
        }
        if page == .media { MediaPlayerApp.handle(body); return }
        if page == .photos { PhotosApp.handle(body); return }
        if page == .monitor { ActivityMonitorApp.handle(body); return }
        let val = body["value"] as? String ?? ""
        if action == "tabPage", let next = DesktopPage(rawValue: val), next.opensInBrowserTab,
           let webView = message.webView {
            next.load(in: webView)
            return
        }
        DesktopPages.handle(page, action: action, value: val)
    }
}
