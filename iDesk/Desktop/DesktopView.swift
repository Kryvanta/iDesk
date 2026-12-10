import SwiftUI
import WebKit

enum Wallpapers {
    static let assetNames = [
        "mac_wall_sequoia",
        "mac_wall_sonoma",
        "mac_wall_ventura",
        "mac_wall_monterey",
        "mac_wall_graphite",
    ]
    static let all: [[Color]] = [
        [Color(red: 0.11, green: 0.26, blue: 0.61), Color(red: 0.56, green: 0.43, blue: 0.85), Color(red: 0.91, green: 0.48, blue: 0.51)],
        [Color(red: 0.15, green: 0.20, blue: 0.46), Color(red: 0.09, green: 0.58, blue: 0.42), Color(red: 0.07, green: 0.29, blue: 0.38)],
        [Color(red: 0.13, green: 0.23, blue: 0.56), Color(red: 0.35, green: 0.21, blue: 0.56), Color(red: 0.84, green: 0.31, blue: 0.21)],
        [Color(red: 0.13, green: 0.07, blue: 0.30), Color(red: 0.41, green: 0.16, blue: 0.58), Color(red: 0.07, green: 0.07, blue: 0.22)],
        [Color(red: 0.12, green: 0.12, blue: 0.15), Color(red: 0.20, green: 0.20, blue: 0.24), Color(red: 0.08, green: 0.08, blue: 0.10)],
    ]
    static var count: Int { all.count }
}

/// Classic macOS 15 Sequoia dark chrome: frosted matte surfaces tinted charcoal without Liquid Glass.
private enum MacChrome {
    static let menuBarTint = Color(red: 0.08, green: 0.08, blue: 0.11).opacity(0.30)
    static let dockTint = Color(red: 0.08, green: 0.08, blue: 0.11).opacity(0.32)
    static let panelTint = Color(red: 0.11, green: 0.11, blue: 0.14).opacity(0.38)
    static let cardStroke = Color.white.opacity(0.14)
    static let menuHighlight = Color(red: 0.04, green: 0.48, blue: 1.0)
}

/// The whole UI on the external display.
struct DesktopView: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                WallpaperView(index: model.wallpaper,
                              image: model.customWallpaper,
                              videoURL: model.videoWallpaperURL,
                              videoVersion: model.videoWallpaperVersion)
                    .frame(width: geo.size.width, height: geo.size.height)

                DesktopIconsView(model: model, cursor: model.cursor)

                if model.showWidgets {
                    DesktopWidgetsView(model: model, cursor: model.cursor)
                }

                // Sticky notes lie on the desktop, under the windows.
                StickiesView(model: model, cursor: model.cursor)

                ForEach(model.windows) { w in
                    WindowView(window: w, focused: w.id == model.focusedID, cursor: model.cursor)
                }

                StickiesView(model: model, cursor: model.cursor, floating: true)

                if let f = model.fillSuggestion {
                    FillSuggestionView(model: model, cursor: model.cursor, suggestion: f)
                }

                if let r = model.snapPreview {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.12))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.5), lineWidth: 2))
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                }

                if model.showTilePicker {
                    TilePickerView(model: model)
                }

                if model.showSpotlight {
                    SpotlightView(model: model, cursor: model.cursor)
                        .panelAppear(.center)
                }

                if model.showClipboard {
                    ClipboardPanelView(model: model, cursor: model.cursor)
                        .panelAppear(.bottom)
                }

                if model.showDownloads {
                    DownloadsPanelView(model: model, cursor: model.cursor)
                        .panelAppear(.topTrailing)
                }

                if model.showEmoji {
                    EmojiPanelView(model: model, cursor: model.cursor)
                }

                if model.menuBarVisible {
                    MenuBarView(model: model, cursor: model.cursor)
                }

                if model.showLauncher {
                    LauncherView(model: model, cursor: model.cursor)
                        .transition(.opacity.combined(with: .scale(scale: 1.03)))
                }

                if model.taskbarVisible {
                    // topLeading is load-bearing: the dock's children sit at absolute offsets, and a
                    // centered frame would push them off the bottom of the screen.
                    TaskbarView(model: model, cursor: model.cursor)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                        .transition(.move(edge: .bottom))
                }

                if let preview = model.taskPreview, model.taskbarVisible {
                    TaskPreviewView(preview: preview, screenWidth: geo.size.width, dockTop: model.dockRect.minY)
                }

                if let switcher = model.switcher {
                    SwitcherView(model: model, switcher: switcher)
                        .frame(width: geo.size.width, height: geo.size.height)
                }

                if let recents = model.recents {
                    RecentsView(model: model, recents: recents, cursor: model.cursor)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .panelAppear(.bottom)
                }

                if model.showQuickPanel {
                    QuickPanelView(model: model, cursor: model.cursor)
                        .panelAppear(.topTrailing)
                }

                if model.showNotificationCenter {
                    NotificationCenterView(model: model, cursor: model.cursor)
                        .panelAppear(.topTrailing)
                }

                if let banner = model.banner {
                    NotificationCard(notification: banner)
                        .frame(width: model.bannerRect.width, height: model.bannerRect.height)
                        .floatingPanel(cornerRadius: 14, shadow: 14)
                        .offset(x: model.bannerRect.minX, y: model.bannerRect.minY)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }

                if model.showShortcuts {
                    ShortcutsView()
                        .frame(width: geo.size.width, height: geo.size.height)
                }

                if model.showAbout {
                    AboutDeskView(model: model, cursor: model.cursor)
                }

                if let menu = model.contextMenu {
                    ContextMenuView(menu: menu, cursor: model.cursor)
                }

                if let url = model.quickLook {
                    Color.black.opacity(0.35)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .allowsHitTesting(false)
                    QuickLookView(url: url, rect: model.quickLookRect)
                }

                if let icon = model.iconDrag {
                    DraggedIconView(shortcut: icon, point: model.cursor.point)
                }

                if let toast = model.toast {
                    Text(toast)
                        .font(.system(size: 13.5, weight: .medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background {
                            ZStack {
                                Capsule().fill(.regularMaterial)
                                Capsule().fill(MacChrome.panelTint)
                            }
                        }
                        .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.75))
                        .shadow(color: .black.opacity(0.42), radius: 12, y: 4)
                        .frame(maxWidth: min(560, geo.size.width - 32))
                        .padding(.top, Layout.menuBar + 12)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                        .allowsHitTesting(false)
                }

                if let shot = model.screenshotPreview {
                    ScreenshotPreviewView(preview: shot, rect: model.screenshotPreviewRect,
                                          hovered: model.screenshotPreviewRect.contains(model.cursor.hover))
                }

                if let c = model.capture {
                    CaptureOverlayView(state: c, size: geo.size)
                }

                if let p = model.laser {
                    LaserDot(point: p)
                }

                if model.showScreenSaver {
                    ScreenSaverView(size: geo.size).transition(.opacity)
                }

                if model.isLocked {
                    LockScreenView(model: model, size: geo.size).transition(.opacity)
                }

                CursorView(cursor: model.cursor, point: model.cursor.point)
                    .opacity(model.cursor.isHidden || model.isLocked || model.showScreenSaver ? 0 : 1)

                MediaHUDView(size: geo.size)

                NightFilterView(mode: NightFilter.mode)
                    .frame(width: geo.size.width, height: geo.size.height)

                if model.externalBrightness < 0.99 {
                    Color.black.opacity(1 - model.externalBrightness)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .onAppear { model.screenSize = geo.size }
            .onChange(of: geo.size) { _, newSize in model.screenSize = newSize }
        }
        .ignoresSafeArea()
        // No allowsHitTesting(false) here: it disables interaction on a parent view, and UIKit then ignores
        // actions inside guest apps (see GuestWindowHost). The external display receives no touches anyway.
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
    }
}

struct WallpaperView: View {
    let index: Int
    var image: UIImage?
    var videoURL: URL? = nil
    var videoVersion = 0
    var watermark = false

    var body: some View {
        if index == DynamicWallpaper.index {
            TimelineView(.periodic(from: .now, by: 300)) { ctx in
                LinearGradient(colors: DynamicWallpaper.colors(at: ctx.date), startPoint: .topLeading, endPoint: .bottomTrailing)
                    .animation(.easeInOut(duration: 2), value: ctx.date)
            }
        } else if index == VideoWallpaper.index, let videoURL {
            VideoWallpaperPlayer(url: videoURL)
                .id(videoVersion)
        } else if index < 0, let image {
            Image(uiImage: image).resizable().scaledToFill().clipped()
        } else {
            let idx = max(0, index) % Wallpapers.count
            let colors = Wallpapers.all[idx]
            Group {
                if UIImage(named: Wallpapers.assetNames[idx]) != nil {
                    Image(Wallpapers.assetNames[idx])
                        .resizable()
                        .scaledToFill()
                        .clipped()
                } else {
                    GeometryReader { g in
                        let w = g.size.width, h = g.size.height
                        let diag = max(w, h)
                        ZStack {
                            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                            RadialGradient(colors: [.clear, Color.black.opacity(0.32)],
                                           center: .center, startRadius: diag * 0.25, endRadius: diag * 0.85)
                        }
                    }
                }
            }
            .overlay(alignment: .center) {
                if watermark {
                    Text("iDesk")
                        .font(.system(size: 96, weight: .black, design: .rounded))
                        .foregroundStyle(.white.opacity(0.06))
                }
            }
            .animation(.easeInOut(duration: 0.4), value: index)
        }
    }
}

enum BuiltInAppIcon: Equatable {
    case finder, browser, settings, calendar, terminal, sftp, apps, history, editor, reader, office
    case notes, calculator, media, photos, monitor, pdf

    init?(shortcut: Shortcut) {
        guard shortcut.app == nil, !shortcut.webApp, shortcut.file == nil else { return nil }
        if shortcut.url == DesktopModel.terminalURL { self = .terminal; return }
        if shortcut.url == "https://www.google.com" { self = .browser; return }
        if let page = DesktopPage(URL(string: shortcut.url)) {
            self.init(page: page)
            return
        }
        return nil
    }

    init?(window: DeskWindow) {
        switch window.kind {
        case .browser:
            if window.isWebApp { return nil }
            self = .browser
        case .terminal: self = .terminal
        case .system(let page): self.init(page: page)
        case .guest: return nil
        }
    }

    init(page: DesktopPage) {
        switch page {
        case .files: self = .finder
        case .settings: self = .settings
        case .calendar: self = .calendar
        case .sftp: self = .sftp
        case .apps: self = .apps
        case .history: self = .history
        case .editor: self = .editor
        case .reader: self = .reader
        case .office: self = .office
        case .notes: self = .notes
        case .calculator: self = .calculator
        case .media: self = .media
        case .photos: self = .photos
        case .monitor: self = .monitor
        case .pdf: self = .pdf
        case .browser: self = .browser
        }
    }
}

struct MacBuiltInIcon: View {
    let kind: BuiltInAppIcon
    let size: CGFloat

    var body: some View {
        let radius = size * 0.235
        Group {
            switch kind {
            case .finder: assetIcon("mac_icon_finder")
            case .browser: assetIcon("mac_icon_browser")
            case .settings: assetIcon("mac_icon_settings")
            case .calendar: calendar
            case .terminal: assetIcon("mac_icon_terminal")
            case .sftp: assetIcon("mac_icon_sftp")
            case .apps: gradientGlyph("shippingbox.fill", [Color(red: 0.22, green: 0.62, blue: 1.0), Color(red: 0.05, green: 0.34, blue: 0.85)])
            case .history: gradientGlyph("book.fill", [Color(red: 0.25, green: 0.56, blue: 0.96), Color(red: 0.14, green: 0.28, blue: 0.66)])
            case .editor: gradientGlyph("doc.text.fill", [Color(red: 0.42, green: 0.45, blue: 0.52), Color(red: 0.22, green: 0.24, blue: 0.28)])
            case .reader: gradientGlyph("book.closed.fill", [Color(red: 1.0, green: 0.60, blue: 0.18), Color(red: 0.88, green: 0.36, blue: 0.08)])
            case .office: gradientGlyph("doc.richtext.fill", [Color(red: 0.30, green: 0.68, blue: 0.98), Color(red: 0.10, green: 0.40, blue: 0.82)])
            case .notes: gradientGlyph("note.text", [Color(red: 0.99, green: 0.80, blue: 0.24), Color(red: 0.88, green: 0.60, blue: 0.08)])
            case .calculator: gradientGlyph("plus.forwardslash.minus", [Color(red: 0.98, green: 0.58, blue: 0.14), Color(red: 0.32, green: 0.34, blue: 0.39)])
            case .media: gradientGlyph("play.rectangle.fill", [Color(red: 0.65, green: 0.34, blue: 0.96), Color(red: 0.35, green: 0.18, blue: 0.72)])
            case .photos: gradientGlyph("photo.on.rectangle.angled", [Color(red: 0.24, green: 0.74, blue: 0.98), Color(red: 0.16, green: 0.44, blue: 0.90)])
            case .monitor: gradientGlyph("waveform.path.ecg", [Color(red: 0.20, green: 0.78, blue: 0.48), Color(red: 0.08, green: 0.44, blue: 0.28)])
            case .pdf: gradientGlyph("doc.richtext.fill", [Color(red: 0.94, green: 0.30, blue: 0.26), Color(red: 0.70, green: 0.14, blue: 0.12)])
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
            .stroke(Color.white.opacity(0.18), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.32), radius: 3, y: 1.5)
    }

    private func assetIcon(_ name: String) -> some View {
        Image(name)
            .resizable()
            .interpolation(.high)
            .scaledToFill()
    }

    private var calendar: some View {
        let now = Date()
        let month = now.formatted(.dateTime.month(.abbreviated)).uppercased()
        let day = Calendar.current.component(.day, from: now)
        return VStack(spacing: 0) {
            ZStack {
                LinearGradient(colors: [Color(red: 0.94, green: 0.27, blue: 0.23), Color(red: 0.81, green: 0.15, blue: 0.12)],
                               startPoint: .top, endPoint: .bottom)
                Text(verbatim: month)
                    .font(.system(size: max(6.5, size * 0.17), weight: .bold, design: .rounded))
                    .tracking(0.4)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .frame(height: size * 0.285)
            .shadow(color: .black.opacity(0.16), radius: 1, y: 1)
            ZStack {
                LinearGradient(colors: [.white, Color(red: 0.925, green: 0.935, blue: 0.955)], startPoint: .top, endPoint: .bottom)
                Text(verbatim: "\(day)")
                    .font(.system(size: size * 0.50, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color(white: 0.11))
            }
        }
    }

    private func gradientGlyph(_ symbol: String, _ colors: [Color]) -> some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
            Image(systemName: symbol)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
        }
    }
}

struct AppIcon: View {
    let shortcut: Shortcut
    let size: CGFloat

    var body: some View {
        if let icon = shortcut.app?.icon
            ?? (shortcut.webApp ? WebApps.shared.icon(for: shortcut.url) : nil) {
            Image(uiImage: icon)
                .resizable()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                .shadow(color: .black.opacity(0.32), radius: 3, y: 1.5)
        } else if let builtIn = BuiltInAppIcon(shortcut: shortcut) {
            MacBuiltInIcon(kind: builtIn, size: size)
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(LinearGradient(colors: [Color(hue: shortcut.hue, saturation: 0.65, brightness: 0.95),
                                          Color(hue: shortcut.hue, saturation: 0.8, brightness: 0.65)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay(Image(systemName: shortcut.symbol)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(.white))
            .shadow(color: .black.opacity(0.32), radius: 3, y: 1.5)
    }
}

// MARK: - Desktop icons

private struct DesktopIconsView: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var cursor: CursorModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Where a dragged icon would land.
            if let slot = model.iconDropSlot {
                let r = model.iconRect(slot)
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
            }
            ForEach(model.desktopLayout, id: \.slot) { entry in
                let s = entry.item, r = model.iconRect(entry.slot)
                let hovered = r.contains(cursor.hover) && model.topWindow(at: cursor.hover) == nil
                let selected = model.selectedIcon == entry.slot
                let dragged = model.iconDrag.map { DesktopModel.key(of: $0) == DesktopModel.key(of: s) } ?? false
                let k = DesktopModel.iconScale(model.iconSize)
                let box = (54 * k).rounded()
                VStack(spacing: 5 * k) {
                    AppIcon(shortcut: s, size: (48 * k).rounded())
                        .frame(width: box, height: box)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selected ? Color.white.opacity(0.14) : hovered ? Color.white.opacity(0.08) : .clear))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(selected ? Color.white.opacity(0.42) : .clear, lineWidth: 1.5))
                    Text(s.name)
                        .font(.system(size: (11.5 * k).rounded(), weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(selected ? MacChrome.menuHighlight : .clear))
                        .shadow(color: selected ? .clear : .black.opacity(0.85), radius: 2, y: 1)
                }
                .frame(width: r.width, height: r.height)
                .opacity(dragged ? 0.35 : 1)
                .offset(x: r.minX, y: r.minY)
            }
        }
    }
}

/// The icon being dragged (from the desktop, the app menu or Files), under the pointer.
private struct DraggedIconView: View {
    let shortcut: Shortcut
    @ObservedObject var point: CursorPoint

    var body: some View {
        VStack(spacing: 4) {
            AppIcon(shortcut: shortcut, size: 48)
            Text(shortcut.name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .shadow(color: .black.opacity(0.8), radius: 2)
        }
        .frame(width: Layout.iconCell.width)
        .opacity(0.85)
        .offset(x: point.value.x - Layout.iconCell.width / 2, y: point.value.y - 30)
        .allowsHitTesting(false)
    }
}

// MARK: - Windows

private struct WindowView: View {
    @ObservedObject var window: DeskWindow
    @ObservedObject private var browsing = Browsing.shared      // the bookmarks bar comes and goes with bookmarks
    let focused: Bool
    let cursor: CursorModel
    @State private var appeared = false                          // open animation (0.9.21)

    var body: some View {
        let f = window.frame
        let radius: CGFloat = window.isFullscreen ? 0 : window.isMaximized ? 6 : 12
        let unified = window.usesUnifiedHeader && !window.isFullscreen
        VStack(spacing: 0) {
            if !window.isFullscreen && !unified {
                if window.showsAddressBar {
                    SafariToolbar(window: window, focused: focused, cursor: cursor)
                        .frame(height: Layout.safariBar)
                    if window.showsTabStrip {
                        SafariTabStrip(titles: window.tabs.indices.map { window.title(ofTab: $0) },
                                       active: window.activeTab, focused: focused, frame: f, cursor: cursor)
                            .frame(height: Layout.safariTabBar)
                    }
                    if window.showsBookmarksBar {
                        BookmarksBar(frame: f, topOffset: window.bookmarksTopOffset, focused: focused, cursor: cursor)
                            .frame(height: Layout.bookmarksBar)
                    }
                } else {
                    TitleBar(title: window.title, focused: focused, frame: f, cursor: cursor,
                             tabs: window.showsTabs ? window.tabs.indices.map { window.title(ofTab: $0) } : nil,
                             activeTab: window.activeTab, keepOnTop: window.keepOnTop)
                        .frame(height: Layout.titleBar)
                }
            }
            if let guest = window.guestWindow {
                GuestWindowHost(guest: guest, hidden: !window.isShown, area: window.guestRect) { on in window.onFullscreen?(on) }
            } else if let process = window.process {
                ProcessWindowHost(process: process, size: window.contentSize).allowsHitTesting(false)
            } else if let term = window.terminal {
                TerminalHost(session: term)                     // touches stay with the shield
                    .allowsHitTesting(false)
            } else if let web = window.webView {
                WebViewHost(webView: web).id(ObjectIdentifier(web))     // another tab: another web view
                    .overlay(alignment: .topTrailing) {
                        if let q = window.findQuery { FindBar(query: q, count: window.findCount, index: window.findIndex) }
                    }
            }
        }
        .overlay(alignment: .topLeading) {
            if unified {
                TitleButtons(frame: f, focused: focused, cursor: cursor, unified: true)
                    .padding(.leading, 16)
                    .padding(.top, 18)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topTrailing) {
            if unified && window.keepOnTop {
                Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.yellow)
                    .padding(.trailing, 12)
                    .padding(.top, 17)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: f.width, height: f.height)
        .background(Color(white: 0.115), ignoresSafeAreaEdges: [])
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(Color.white.opacity(focused ? 0.18 : 0.09),
                        lineWidth: window.isFullscreen ? 0 : 0.5)
                .padding(window.isFullscreen ? 0 : 0.5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(Color.black.opacity(0.72),
                        lineWidth: window.isFullscreen ? 0 : 0.5)
        )
        .shadow(color: .black.opacity(focused ? 0.56 : 0.24), radius: focused ? 32 : 12, y: focused ? 14 : 5)
        .offset(x: f.minX, y: f.minY)
        .scaleEffect(window.isClosing ? 0.94 : appeared ? 1 : 0.93)
        .onAppear { withAnimation(.easeOut(duration: 0.18)) { appeared = true } }
        // Minimized: shrink into the window's dock button (or Recent apps when it does not fit) (0.9.17).
        .scaleEffect(window.isMinimized
                     ? min(1, DesktopModel.shared.minimizeTarget(for: window.id).height / max(1, f.height))
                     : window.isShown ? 1 : 0.85)
        .offset(window.isMinimized
                ? CGSize(width: DesktopModel.shared.minimizeTarget(for: window.id).midX - f.midX,
                         height: DesktopModel.shared.minimizeTarget(for: window.id).midY - f.midY)
                : .zero)
        .opacity(window.isShown ? (window.isClosing || !appeared ? 0 : 1) : 0)   // keep the web view alive while minimized or on another workspace
        .allowsHitTesting(!window.isClosing)
    }
}

/// Find in page: what is typed, whether it is on the page, and the keys.
private struct FindBar: View {
    let query: String
    let count: Int
    let index: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            Group {
                if query.isEmpty { Text("Find in page").foregroundStyle(.secondary) }
                else { Text(verbatim: query) + Text(verbatim: "|").foregroundColor(.accentColor) }
            }
            .frame(minWidth: 140, alignment: .leading)
            if !query.isEmpty {
                if count == 0 { Text("Not found").foregroundStyle(.red) }
                else { Text("\(index) of \(count)").foregroundStyle(.secondary).monospacedDigit() }
            }
            Text("Enter: next · Esc: close").foregroundStyle(.secondary).font(.system(size: 11))
        }
        .font(.system(size: 13))
        .padding(.horizontal, 12)
        .frame(height: 34)
        .floatingPanel(cornerRadius: 9, shadow: 8)
        .padding(10)
        .allowsHitTesting(false)
    }
}

private struct TitleBar: View {
    let title: String
    let focused: Bool
    let frame: CGRect
    let cursor: CursorModel
    /// Tab titles of a web window (nil for an app window, which shows its name instead).
    var tabs: [String]? = nil
    var activeTab = 0
    var keepOnTop = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: focused
                    ? [Color(white: 0.175), Color(white: 0.155)]
                    : [Color(white: 0.13), Color(white: 0.13)],
                startPoint: .top, endPoint: .bottom
            )
            .overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.45)).frame(height: 0.5) }
            if keepOnTop {
                Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.yellow)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .padding(.trailing, 10)
            }
            HStack {
                TitleButtons(frame: frame, focused: focused, cursor: cursor)
                Spacer()
            }
            .padding(.leading, 12)
            .frame(maxHeight: .infinity)
            if let tabs {
                TabStrip(titles: tabs, active: activeTab, focused: focused, frame: frame, cursor: cursor)
            } else {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(focused ? .primary : .secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 90)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// A browser window's tabs, as in a desktop browser: the one shown is lighter, × closes, + opens a new one.
private struct TabStrip: View {
    let titles: [String]
    let active: Int
    let focused: Bool
    let frame: CGRect
    @ObservedObject var cursor: CursorModel

    var body: some View {
        let n = titles.count, p = cursor.hover
        ZStack(alignment: .topLeading) {
            ForEach(titles.indices, id: \.self) { i in
                let r = Layout.tabRect(i, count: n, in: frame)
                let hovered = r.contains(p)
                let closeHovered = Layout.tabCloseRect(i, count: n, in: frame).insetBy(dx: -3, dy: -3).contains(p)
                HStack(spacing: 6) {
                    Text(titles[i]).font(.system(size: 12, weight: i == active ? .semibold : .regular)).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.white.opacity(closeHovered ? 0.25 : 0)))
                        .opacity(i == active || hovered ? 1 : 0)
                }
                .padding(.leading, 10).padding(.trailing, 4)
                .frame(width: r.width, height: r.height)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(i == active ? Color.white.opacity(focused ? 0.16 : 0.1) : hovered ? Color.white.opacity(0.07) : .clear))
                .foregroundStyle(Color.white.opacity(i == active ? 1 : 0.62))
                .offset(x: r.minX - frame.minX, y: r.minY - frame.minY)
            }
            let plus = Layout.newTabRect(count: n, in: frame)
            Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                .frame(width: plus.width, height: plus.height)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(plus.contains(p) ? 0.14 : 0)))
                .offset(x: plus.minX - frame.minX, y: plus.minY - frame.minY)
        }
    }
}

/// Unified 44pt macOS Safari toolbar: traffic lights, navigation, centered URL capsule with inline reload, and right tools.
private struct SafariToolbar: View {
    @ObservedObject var window: DeskWindow
    let focused: Bool
    @ObservedObject var cursor: CursorModel
    @ObservedObject private var browsing = Browsing.shared

    var body: some View {
        let f = window.frame, p = cursor.hover
        let back = Layout.backButton(in: f), fwd = Layout.forwardButton(in: f)
        let field = Layout.addressField(in: f), reload = Layout.reloadButton(in: f)
        let mark = Layout.bookmarkButton(in: f), plus = Layout.safariNewTabButton(in: f), menu = Layout.browserMenuButton(in: f)
        let url = window.webView?.url
        let marked = url.map(browsing.isBookmarked) ?? false

        ZStack(alignment: .topLeading) {
            Color(white: focused ? 0.165 : 0.13)
            TitleButtons(frame: f, focused: focused, cursor: cursor, unified: true)
                .offset(x: 14, y: 16)
            navButton("chevron.left", enabled: window.canGoBack, hovered: back.contains(p))
                .offset(x: back.minX - f.minX, y: back.minY - f.minY)
            navButton("chevron.right", enabled: window.canGoForward, hovered: fwd.contains(p))
                .offset(x: fwd.minX - f.minX, y: fwd.minY - f.minY)
            urlField(hovered: field.contains(p), reloadHovered: reload.contains(p), width: field.width)
                .offset(x: field.minX - f.minX, y: field.minY - f.minY)
            Image(systemName: marked ? "star.fill" : "star")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(marked ? Color.yellow : (Browsing.isWebPage(url) ? Color.white.opacity(0.82) : Color.secondary.opacity(0.4)))
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(mark.contains(p) && Browsing.isWebPage(url) ? Color.white.opacity(0.12) : .clear))
                .offset(x: mark.minX - f.minX, y: mark.minY - f.minY)
            navButton("plus", enabled: true, hovered: plus.contains(p))
                .offset(x: plus.minX - f.minX, y: plus.minY - f.minY)
            navButton("ellipsis", enabled: true, hovered: menu.contains(p))
                .offset(x: menu.minX - f.minX, y: menu.minY - f.minY)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottom) {
            if !window.showsTabStrip {
                Rectangle().fill(Color.black.opacity(0.45)).frame(height: 0.5)
            }
        }
    }

    private func navButton(_ symbol: String, enabled: Bool, hovered: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(enabled ? Color.white.opacity(0.85) : Color.secondary.opacity(0.42))
            .frame(width: 28, height: 28)
            .background(RoundedRectangle(cornerRadius: 6).fill(hovered && enabled ? Color.white.opacity(0.12) : .clear))
    }

    private func urlField(hovered: Bool, reloadHovered: Bool, width: CGFloat) -> some View {
        let editing = window.addressDraft != nil
        return ZStack {
            if let draft = window.addressDraft {
                HStack(spacing: 6) {
                    Image(systemName: window.currentURL.scheme == "https" ? "lock.fill" : "globe")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    if draft.isEmpty {
                        Text("Search or enter website name").foregroundStyle(.secondary)
                            + Text(verbatim: "|").foregroundColor(.accentColor)
                    } else {
                        Text(verbatim: draft) + Text(verbatim: "|").foregroundColor(.accentColor)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 10)
                .padding(.trailing, 30)
            } else if let page = DesktopPage(window.currentURL) {
                HStack(spacing: 5) {
                    Image(systemName: page.symbol)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Text(verbatim: page.title)
                        .foregroundStyle(.white.opacity(focused ? 0.90 : 0.62))
                }
                .padding(.horizontal, 28)
            } else {
                HStack(spacing: 5) {
                    Image(systemName: window.currentURL.scheme == "https" ? "lock.fill" : "globe")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Text(verbatim: Self.shown(window.currentURL))
                        .foregroundStyle(.white.opacity(focused ? 0.90 : 0.62))
                }
                .padding(.horizontal, 28)
            }
            HStack {
                Spacer(minLength: 0)
                Image(systemName: window.isLoading ? "xmark" : "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(reloadHovered ? 0.95 : 0.62))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(reloadHovered ? 0.14 : 0)))
            }
            .padding(.trailing, 3)
        }
        .font(.system(size: 12.5))
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(width: width, height: 28)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(editing ? Color.black.opacity(0.38) : hovered ? Color.white.opacity(0.12) : Color.white.opacity(0.085)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .stroke(editing ? Color.accentColor : Color.white.opacity(0.11), lineWidth: editing ? 1.5 : 0.5))
    }

    private static func shown(_ url: URL) -> String {
        var s = url.absoluteString
        for prefix in ["https://", "http://"] where s.hasPrefix(prefix) { s.removeFirst(prefix.count) }
        if s.hasSuffix("/") { s.removeLast() }
        return s
    }
}

/// Separate full-width tab strip under SafariToolbar when 2+ tabs are open.
private struct SafariTabStrip: View {
    let titles: [String]
    let active: Int
    let focused: Bool
    let frame: CGRect
    @ObservedObject var cursor: CursorModel

    var body: some View {
        let n = titles.count, p = cursor.hover
        ZStack(alignment: .topLeading) {
            Color(white: focused ? 0.145 : 0.12)
            ForEach(titles.indices, id: \.self) { i in
                let r = Layout.tabRect(i, count: n, in: frame, belowSafariBar: true)
                let hovered = r.contains(p)
                let closeHovered = Layout.tabCloseRect(i, count: n, in: frame, belowSafariBar: true).insetBy(dx: -3, dy: -3).contains(p)
                HStack(spacing: 6) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        .frame(width: 15, height: 15)
                        .background(Circle().fill(Color.white.opacity(closeHovered ? 0.25 : 0)))
                        .opacity(i == active || hovered ? 0.85 : 0)
                    Spacer(minLength: 0)
                    Text(titles[i]).font(.system(size: 11.5, weight: i == active ? .semibold : .regular)).lineLimit(1)
                    Spacer(minLength: 0)
                    Color.clear.frame(width: 15, height: 15)
                }
                .padding(.horizontal, 6)
                .frame(width: r.width, height: r.height)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(i == active ? Color.white.opacity(focused ? 0.16 : 0.1) : hovered ? Color.white.opacity(0.07) : Color.white.opacity(0.03)))
                .overlay(alignment: .trailing) {
                    if i < n - 1 && i != active && i + 1 != active {
                        Rectangle().fill(Color.white.opacity(0.10)).frame(width: 1, height: 14)
                    }
                }
                .foregroundStyle(Color.white.opacity(i == active ? 0.95 : 0.62))
                .offset(x: r.minX - frame.minX, y: 2)
            }
            let plus = Layout.newTabRect(count: n, in: frame, belowSafariBar: true)
            Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: plus.width, height: plus.height)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(plus.contains(p) ? 0.14 : 0)))
                .offset(x: plus.minX - frame.minX, y: 3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.45)).frame(height: 0.5) }
    }
}

/// A web window's bookmarks strip under the toolbar or tab strip.
private struct BookmarksBar: View {
    let frame: CGRect
    let topOffset: CGFloat
    let focused: Bool
    @ObservedObject var cursor: CursorModel
    @ObservedObject private var browsing = Browsing.shared

    var body: some View {
        let marks = browsing.bookmarks
        let layout = Layout.bookmarkItems(marks.map(\.title), in: frame, topOffset: topOffset)
        ZStack(alignment: .topLeading) {
            ForEach(Array(layout.items.enumerated()), id: \.offset) { i, r in
                item(marks[i], hovered: r.contains(cursor.hover))
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX - frame.minX, y: r.minY - frame.minY - topOffset)
            }
            if let more = layout.more {
                Image(systemName: "chevron.right.2")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: more.width, height: more.height)
                    .background(RoundedRectangle(cornerRadius: 6).fill(more.contains(cursor.hover) ? Color.white.opacity(0.12) : .clear))
                    .offset(x: more.minX - frame.minX, y: more.minY - frame.minY - topOffset)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(focused ? Color(white: 0.155) : Color(white: 0.125), ignoresSafeAreaEdges: [])
        .overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.45)).frame(height: 0.5) }
        .clipped()
    }

    private func item(_ mark: WebEntry, hovered: Bool) -> some View {
        HStack(spacing: 6) {
            if let icon = DeskWindow.cachedFavicon(mark.url) {
                Image(uiImage: icon).resizable().scaledToFit().frame(width: 14, height: 14).clipShape(RoundedRectangle(cornerRadius: 3))
            } else {
                Image(systemName: "globe").font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 14, height: 14)
            }
            Text(verbatim: mark.title).font(Font(Layout.bookmarkFont)).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(.white.opacity(focused ? 0.9 : 0.65))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 6).fill(hovered ? Color.white.opacity(0.12) : .clear))
    }
}

/// Three round buttons; symbols appear when the pointer hovers (like macOS).
private struct TitleButtons: View {
    let frame: CGRect
    let focused: Bool
    @ObservedObject var cursor: CursorModel
    var unified = false

    var body: some View {
        let hovered = Layout.titleButtons(in: frame, unified: unified).contains(cursor.hover)
        let active = focused || hovered
        HStack(spacing: 8) {
            dot(Color(red: 1, green: 0.37, blue: 0.34), "xmark", 7, active, hovered)
            dot(Color(red: 1, green: 0.74, blue: 0.18), "minus", 7, active, hovered)
            dot(Color(red: 0.16, green: 0.78, blue: 0.25), "arrow.up.left.and.arrow.down.right", 6, active, hovered)
        }
    }

    private func dot(_ c: Color, _ symbol: String, _ size: CGFloat, _ active: Bool, _ hovered: Bool) -> some View {
        Circle().fill(active ? c : Color(white: 0.35))
            .frame(width: 12, height: 12)
            .overlay(Circle().stroke(Color.black.opacity(0.22), lineWidth: 0.5))
            .overlay(Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(.black.opacity(0.65))
                .opacity(hovered ? 1 : 0))
    }
}

private struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Shows a guest app's window inside a desktop window.
///
/// The guest window stays an independent UIWindow at the origin; here we only "project" its image
/// (portal). Two simpler approaches were tried and both broke:
/// - adding the UIWindow as a subview: the guest's views treat iDesk's window as their own, so alerts and
///   sheets cover the whole screen and the desktop pointer cannot reach them;
/// - adding its layer here: "window to screen" conversions then return desktop positions that do not match
///   the touch coordinates, so SwiftUI buttons ignore taps.
private struct GuestWindowHost: UIViewRepresentable {
    let guest: UIWindow
    let hidden: Bool
    /// Where the app is drawn inside the window (narrower than the window when maximized, see DeskWindow.guestRect).
    let area: CGRect
    /// The app wants landscape (fullscreen video) or no longer does.
    let onLandscape: (Bool) -> Void

    func makeUIView(context: Context) -> GuestContainerView { GuestContainerView() }

    func updateUIView(_ view: GuestContainerView, context: Context) {
        view.guest = guest
        view.isMinimized = hidden
        view.area = area
        view.onLandscape = onLandscape
        view.attach()
    }

    static func dismantleUIView(_ view: GuestContainerView, coordinator: ()) {
        // Closing the desktop window: the guest app stays in the process (code cannot be unloaded), sent to the
        // background by DesktopModel.close.
        view.detach()
    }
}

/// Shows the screen of an app running in a process of its own (GuestProcess): a scene of that process, kept at the
/// size of the window's content. Input goes through DesktopModel, as for in-process apps.
private struct ProcessWindowHost: UIViewRepresentable {
    let process: GuestProcess
    let size: CGSize

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.clipsToBounds = true
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        if process.view.superview !== view { view.addSubview(process.view) }
        if process.view.frame.size != size { process.resize(size) }
    }
}

final class GuestContainerView: UIView {
    var guest: UIWindow?
    var isMinimized = false
    /// Where the app's screen goes in this view; empty: all of it.
    var area: CGRect = .zero { didSet { if area != oldValue { setNeedsLayout() } } }
    var onLandscape: ((Bool) -> Void)?
    private var wantsLandscape = false
    /// One portal per window of the app (main window, overlays, etc.), bottom to top.
    private var portals: [ObjectIdentifier: UIView] = [:]
    /// Windows that fill the app's screen (the main one, full-screen overlays): sized to the desktop window.
    /// Smaller ones (a HUD, a floating button) keep their own frame.
    private var fullScreen = Set<ObjectIdentifier>()
    private var watchdog: Timer?
    /// Shown until the app shows its first window (many apps create it a moment after launching).
    private let spinner = UIActivityIndicatorView(style: .large)

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = .black          // the sides of a maximized phone app
        isUserInteractionEnabled = false
        spinner.color = .white
        spinner.hidesWhenStopped = true
        addSubview(spinner)
        let events: [Notification.Name] = [UIWindow.didBecomeVisibleNotification, UIWindow.didBecomeHiddenNotification,
                                           UIWindow.didBecomeKeyNotification,
                                           .GuestRuntimeWindowsChanged]
        for name in events {
            NotificationCenter.default.addObserver(self, selector: #selector(windowsChanged), name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func attach() {
        guard let guest, window != nil else { return }
        // GuestRuntime keeps every window of the app below iDesk's own (solid black) window, so nothing of the
        // app shows on the iPhone screen; the user sees the projections here.
        let windows = isMinimized ? [] : GuestRuntime.windowsOfApp(with: guest)
        // Only on a change, so leaving fullscreen with Esc sticks until the app asks again.
        let landscape = GuestRuntime.appWantsLandscape(with: guest)
        if landscape != wantsLandscape {
            wantsLandscape = landscape
            DispatchQueue.main.async { [onLandscape] in onLandscape?(landscape) }
        }
        let screen = area.isEmpty ? bounds : area
        spinner.center = CGPoint(x: screen.midX, y: screen.midY)
        if windows.isEmpty && !isMinimized { spinner.startAnimating() } else { spinner.stopAnimating() }
        let size = screen.size
        var alive = Set<ObjectIdentifier>()
        var ordered: [UIView] = []
        for w in windows {
            let id = ObjectIdentifier(w)
            alive.insert(id)
            if portals[id] == nil, w.frame.size == w.screen.bounds.size || w.frame.size == size {
                fullScreen.insert(id)
            }
            if fullScreen.contains(id), w.frame.size != size || w.frame.origin != .zero {
                w.frame = CGRect(origin: .zero, size: size)
            }
            // hidesSource: do not draw the window at its original place on the iPhone screen.
            if portals[id] == nil { portals[id] = Portal.make(of: w, hidesSource: true) }
            if let portal = portals[id] {
                ordered.append(portal)
                let frame = fullScreen.contains(id) ? screen : w.frame.offsetBy(dx: screen.minX, dy: screen.minY)
                if portal.frame != frame { portal.frame = frame }
            } else if w.layer.superlayer !== layer {
                // No portal available (iOS changed the private API): attach the layer directly and accept coordinate glitches.
                layer.addSublayer(w.layer)
            }
            cancelSafeArea(of: w)
        }
        for (id, portal) in portals where !alive.contains(id) {
            portal.removeFromSuperview()
            portals[id] = nil
            fullScreen.remove(id)
        }
        // Stack the portals like the app's windows; only touch the hierarchy when the order changed.
        if subviews.filter({ ordered.contains($0) }) != ordered || ordered.contains(where: { $0.superview !== self }) {
            ordered.forEach { addSubview($0) }
        }
        if watchdog == nil {
            // Windows shown, hidden or made key, and rotation requests, update at once (see init). A slow check
            // catches what iOS announces nowhere, such as the app swapping its root view controller.
            watchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.attach() }
            watchdog?.tolerance = 0.3
        }
    }

    /// A guest window belongs to the iPhone scene, so it gets insets for the notch / home indicator even
    /// though it is shown inside a desktop window. Cancel them with negative safe-area insets until they are 0.
    private func cancelSafeArea(of w: UIWindow) {
        guard let root = w.rootViewController, root.isViewLoaded else { return }
        let extra = root.view.safeAreaInsets
        guard extra != .zero else { return }
        let a = root.additionalSafeAreaInsets
        root.additionalSafeAreaInsets = UIEdgeInsets(top: a.top - extra.top, left: a.left - extra.left,
                                                     bottom: a.bottom - extra.bottom, right: a.right - extra.right)
    }

    /// Several events in a row (an app showing two windows at once) update once.
    private var updatePending = false
    @objc private func windowsChanged() {
        guard watchdog != nil, !updatePending else { return }
        updatePending = true
        DispatchQueue.main.async { [weak self] in
            self?.updatePending = false
            self?.attach()
        }
    }

    func detach() {
        watchdog?.invalidate()
        watchdog = nil
        portals.values.forEach { $0.removeFromSuperview() }
        portals = [:]
        fullScreen = []
        guard let guest else { return }
        for w in GuestRuntime.windowsOfApp(with: guest) where w.layer.superlayer === layer { w.layer.removeFromSuperlayer() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        attach()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        attach()
    }
}

// MARK: - Menu bar

/// Classic macOS Sequoia dark top menu bar: system menu, active app/File/Edit/View/Window menus, and status tray.
private struct MenuBarView: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var cursor: CursorModel

    var body: some View {
        let p = cursor.hover
        let system = model.systemMenuRect, app = model.appMenuRect
        let keyboard = model.navButtonRect(.keyboard), search = model.navButtonRect(.search)
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(.thinMaterial)
                .overlay(MacChrome.menuBarTint)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.black.opacity(0.35)).frame(height: 0.5)
                }
                .frame(width: model.screenSize.width, height: Layout.menuBar)
            Group {
                menuButton(system, .system, p) {
                    Image(systemName: "apple.logo").font(.system(size: 13.5, weight: .regular))
                }
                menuButton(app, .app, p) {
                    Text(verbatim: model.appMenuTitle).font(.system(size: 13, weight: .bold)).lineLimit(1)
                }
                if let fr = model.fileMenuRect {
                    menuButton(fr, .file, p) { Text(verbatim: model.fileMenuTitle).lineLimit(1) }
                }
                if let er = model.editMenuRect {
                    menuButton(er, .edit, p) { Text(verbatim: model.editMenuTitle).lineLimit(1) }
                }
                if let vr = model.viewMenuRect {
                    menuButton(vr, .view, p) { Text(verbatim: model.viewMenuTitle).lineLimit(1) }
                }
                if let hr = model.historyMenuRect {
                    menuButton(hr, .history, p) { Text(verbatim: model.historyMenuTitle).lineLimit(1) }
                }
                if let br = model.bookmarksMenuRect {
                    menuButton(br, .bookmarks, p) { Text(verbatim: model.bookmarksMenuTitle).lineLimit(1) }
                }
                if let gr = model.goMenuRect {
                    menuButton(gr, .go, p) { Text(verbatim: model.goMenuTitle).lineLimit(1) }
                }
                if let wr = model.windowMenuRect {
                    menuButton(wr, .window, p) { Text(verbatim: model.windowMenuTitle).lineLimit(1) }
                }
                if let hpr = model.helpMenuRect {
                    menuButton(hpr, .help, p) { Text(verbatim: model.helpMenuTitle).lineLimit(1) }
                }
                if let r = model.recordButtonRect {
                    RecordButton(hovered: r.contains(p))
                        .offset(x: r.minX, y: r.minY)
                }
                if let r = model.downloadsButtonRect {
                    DownloadsButton(hovered: r.contains(p), open: model.showDownloads)
                        .offset(x: r.minX, y: r.minY)
                }
                if model.showsKeyboardButton {
                    item(keyboard, hovered: keyboard.contains(p), active: model.isSoftKeyboardVisible) {
                        Image(systemName: "keyboard")
                    }
                }
                if let hr = model.healthStatusRect {
                    statusButton(hr, hovered: hr.contains(p), active: model.activeMenuBarItem == .battery && model.batteryStatusRect == nil) {
                        HealthStatusLabel(compact: model.screenSize.width < 700)
                    }
                }
                if let br = model.batteryStatusRect {
                    statusButton(br, hovered: br.contains(p), active: model.activeMenuBarItem == .battery) {
                        BatteryStatusLabel(compact: model.screenSize.width < 700)
                    }
                }
                let wifiRect = model.wifiStatusRect
                statusButton(wifiRect, hovered: wifiRect.contains(p), active: model.activeMenuBarItem == .wifi) {
                    WifiStatusIcon()
                }
                statusButton(search, hovered: search.contains(p), active: model.showSpotlight) {
                    Image(systemName: "magnifyingglass")
                }
                let ccRect = model.controlCenterRect
                statusButton(ccRect, hovered: ccRect.contains(p), active: model.showQuickPanel) {
                    Image(systemName: "switch.2")
                }
                let clockRect = model.clockStatusRect
                statusButton(clockRect, hovered: clockRect.contains(p), active: model.showNotificationCenter) {
                    ClockStatusLabel(compact: model.screenSize.width < 700)
                }
            }
            .foregroundStyle(.white)
        }
    }

    private func menuButton<Content: View>(_ r: CGRect, _ kind: DesktopModel.MenuBarItem, _ p: CGPoint,
                                           @ViewBuilder _ content: () -> Content) -> some View {
        let open = model.activeMenuBarItem == kind
        return item(r, hovered: r.contains(p), active: open, openFill: Color.white.opacity(0.22), content)
    }

    private func statusButton<Content: View>(_ r: CGRect, hovered: Bool, active: Bool,
                                             @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .font(.system(size: 13, weight: .medium))
            .frame(width: r.width, height: r.height)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(active ? Color.white.opacity(0.22) : hovered ? Color.white.opacity(0.14) : .clear)
                .padding(.vertical, 2))
            .offset(x: r.minX, y: r.minY)
    }

    private func item<Content: View>(_ r: CGRect, hovered: Bool, active: Bool = false,
                                     openFill: Color = Color.accentColor.opacity(0.65),
                                     @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 6)
            .frame(width: r.width, height: r.height)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(active ? openFill : hovered ? Color.white.opacity(0.14) : .clear)
                .padding(.vertical, 2))
            .offset(x: r.minX, y: r.minY)
    }
}

// MARK: - Dock

/// Classic floating macOS Dock with subtle proximity magnification, hover labels, Launchpad, Mission Control, and Trash.
private struct TaskbarView: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var cursor: CursorModel

    var body: some View {
        let p = cursor.hover, dock = model.dockRect
        let dockInteractive = dock.contains(p) && model.contextMenu == nil && !model.showLauncher && model.recents == nil
        let hoveredSlot: DesktopModel.DockSlot? = dockInteractive
            ? model.dockSlots.first(where: {
                if case .workspace? = $0.kind { return false }
                return $0.rect.contains(p)
            })
            : nil
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.thinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(MacChrome.dockTint))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.22), lineWidth: 0.5))
                .overlay(RoundedRectangle(cornerRadius: 18.5, style: .continuous).stroke(Color.black.opacity(0.45), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.42), radius: 22, y: 10)
                .frame(width: dock.width, height: dock.height)
                .offset(x: dock.minX, y: dock.minY)
            if let hoveredSlot, model.taskPreview == nil, let label = label(for: hoveredSlot) {
                dockTooltip(label)
                    .frame(width: 240, height: 34, alignment: .bottom)
                    .offset(x: min(max(8, hoveredSlot.rect.midX - 120), model.screenSize.width - 248),
                            y: dock.minY - 40)
                    .allowsHitTesting(false)
            }
            ForEach(model.dockSlots) { slot in
                let factor = magnificationFactor(for: slot, pointer: p, active: dockInteractive)
                let scale = 1 + 0.22 * factor
                let lift = -6 * factor
                slotView(slot, p)
                    .scaleEffect(scale, anchor: .bottom)
                    .offset(x: slot.rect.minX, y: slot.rect.minY + lift)
                    .zIndex(Double(factor))
                    .animation(.interactiveSpring(response: 0.16, dampingFraction: 0.78), value: dockInteractive ? p.x : -1)
            }
            if let r = model.dockDividerRect {
                Rectangle().fill(Color.white.opacity(0.24))
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
            }
        }
    }

    private func magnificationFactor(for slot: DesktopModel.DockSlot, pointer p: CGPoint, active: Bool) -> CGFloat {
        guard active else { return 0 }
        if case .workspace? = slot.kind { return 0 }
        let radius = max(1, slot.rect.width * 1.6)
        let dist = abs(p.x - slot.rect.midX)
        return dist < radius ? 0.5 * (1 + cos(.pi * dist / radius)) : 0
    }

    private func label(for slot: DesktopModel.DockSlot) -> String? {
        switch slot.kind {
        case .launcher: return String(localized: "Launchpad")
        case .recents: return String(localized: "Mission Control")
        case .trash: return String(localized: "Trash")
        case .workspace(let n): return String(localized: "Workspace \(n + 1)")
        case nil:
            if let w = slot.entry?.window { return w.title }
            if case let .pinned(s, _)? = slot.entry { return s.name }
            return nil
        }
    }

    private func dockTooltip(_ title: String) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .floatingPanel(cornerRadius: 7, shadow: 10)
            Path { path in
                path.move(to: CGPoint(x: 0, y: 0))
                path.addLine(to: CGPoint(x: 10, y: 0))
                path.addLine(to: CGPoint(x: 5, y: 5))
                path.closeSubpath()
            }
            .fill(Color(red: 0.17, green: 0.17, blue: 0.20))
            .frame(width: 10, height: 5)
        }
    }

    @ViewBuilder private func slotView(_ slot: DesktopModel.DockSlot, _ p: CGPoint) -> some View {
        let size = max(24, slot.rect.width - 6)
        switch slot.kind {
        case .launcher: dockImageIcon(slot, asset: "mac_icon_launchpad", active: model.showLauncher, size: size)
        case .recents: dockImageIcon(slot, asset: "mac_icon_mission", active: model.recents != nil, size: size)
        case .trash: trashIcon(slot, size: size)
        case .workspace(let n): workspaceSlot(n, slot, p)
        case nil:
            if let w = slot.entry?.window {
                WindowSlot(window: w, focused: w.id == model.focusedID, size: size)
                    .frame(width: slot.rect.width, height: slot.rect.height)
            } else if case let .pinned(shortcut, _)? = slot.entry {
                VStack(spacing: 3) {
                    AppIcon(shortcut: shortcut, size: size)
                    Color.clear.frame(width: 4, height: 4)
                }
                .frame(width: slot.rect.width, height: slot.rect.height)
            }
        }
    }

    private func dockImageIcon(_ slot: DesktopModel.DockSlot, asset: String, active: Bool, size s: CGFloat) -> some View {
        VStack(spacing: 3) {
            Image(asset)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: s, height: s)
                .clipShape(RoundedRectangle(cornerRadius: s * 0.235, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: s * 0.235, style: .continuous)
                    .stroke(active ? Color.accentColor : Color.white.opacity(0.24), lineWidth: active ? 1.5 : 0.6))
                .shadow(color: .black.opacity(0.32), radius: 3, y: 1.5)
            Color.clear.frame(width: 4, height: 4)
        }
        .frame(width: slot.rect.width, height: slot.rect.height)
    }

    private func trashIcon(_ slot: DesktopModel.DockSlot, size s: CGFloat) -> some View {
        VStack(spacing: 3) {
            Image("mac_icon_trash")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: s * 1.04, height: s * 1.04)
                .shadow(color: .black.opacity(0.38), radius: 3, y: 2)
            Color.clear.frame(width: 4, height: 4)
        }
        .frame(width: slot.rect.width, height: slot.rect.height)
    }

    // Workspaces (when turned on): the one shown is highlighted, a dot marks those with windows.
    private func workspaceSlot(_ n: Int, _ slot: DesktopModel.DockSlot, _ p: CGPoint) -> some View {
        let current = n == model.workspace
        let used = model.windows.contains { $0.workspace == n }
        return VStack(spacing: 2) {
            Text(verbatim: "\(n + 1)")
                .font(.system(size: 12, weight: current ? .bold : .medium).monospacedDigit())
                .foregroundStyle(current ? Color.primary : Color.secondary)
            Circle().fill(used ? Color.primary.opacity(current ? 0.9 : 0.5) : .clear)
                .frame(width: 4, height: 4)
        }
        .frame(width: slot.rect.width, height: slot.rect.height)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(current ? Color.white.opacity(0.18)
                  : slot.rect.contains(p) ? Color.white.opacity(0.1) : .clear))
    }
}

/// A running window in the dock: its app icon, a dot under it (brighter when focused), dimmed while
/// minimized so it reads as parked (0.9.18).
private struct WindowSlot: View {
    @ObservedObject var window: DeskWindow
    let focused: Bool
    let size: CGFloat

    var body: some View {
        let active = focused && !window.isMinimized
        VStack(spacing: 3) {
            Group {
                if let builtIn = BuiltInAppIcon(window: window) {
                    MacBuiltInIcon(kind: builtIn, size: size)
                } else if let icon = window.icon {
                    Image(uiImage: icon).resizable()
                        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                } else {
                    Image(systemName: window.symbol).font(.system(size: size * 0.44, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(white: 0.28), in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                }
            }
            .frame(width: size, height: size)
            .opacity(window.isMinimized ? 0.55 : 1)
            Circle()
                .fill(Color.white.opacity(active ? 1 : 0.55))
                .frame(width: 4, height: 4)
        }
    }
}

/// Compact memory and thermal health badges shown when pressure rises.
private struct HealthStatusLabel: View {
    let compact: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { _ in
            HStack(spacing: 5) {
                let memory = MemoryStatus.level
                if memory != .fine {
                    HStack(spacing: 4) {
                        Image(systemName: "memorychip")
                        if !compact {
                            Text(verbatim: MemoryStatus.format(MemoryStatus.used))
                                .font(.system(size: 12).monospacedDigit())
                        }
                    }
                    .foregroundStyle(memory == .critical ? Color.red : Color.orange)
                }
                let heat = ProcessInfo.processInfo.thermalState
                if heat == .serious || heat == .critical {
                    Image(systemName: "thermometer.high")
                        .foregroundStyle(heat == .critical ? Color.red : Color.orange)
                }
            }
        }
    }
}

/// Independent battery percentage and icon badge on the menu bar.
private struct BatteryStatusLabel: View {
    let compact: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { _ in
            let level = UIDevice.current.batteryLevel
            if level >= 0 {
                HStack(spacing: 4) {
                    if !compact || MemoryStatus.level == .fine {
                        Text("\(Int((level * 100).rounded()))%")
                            .font(.system(size: 11.5).monospacedDigit())
                    }
                    MacBatteryIcon(level: CGFloat(level), state: UIDevice.current.batteryState)
                }
            }
        }
    }
}

/// Independent Wi-Fi / network status icon on the menu bar.
private struct WifiStatusIcon: View {
    @ObservedObject private var network = NetworkStatus.shared

    var body: some View {
        Image(systemName: network.symbol)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(network.kind == .offline ? Color.secondary : Color.primary)
    }
}

/// Independent date and time status label on the menu bar.
private struct ClockStatusLabel: View {
    let compact: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            HStack(spacing: 6) {
                if !compact {
                    Text(ctx.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                }
                Text(ctx.date.formatted(date: .omitted, time: .shortened)).monospacedDigit()
            }
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1)
        }
    }
}

/// Crisp macOS menu bar battery capsule gauge with terminal nub and charging bolt.
private struct MacBatteryIcon: View {
    let level: CGFloat
    let state: UIDevice.BatteryState

    var body: some View {
        let charging = state == .charging || state == .full
        let fillColor: Color = (!charging && level <= 0.2) ? Color(red: 1.0, green: 0.27, blue: 0.23) : .white
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .stroke(Color.white.opacity(0.55), lineWidth: 1)
                    .frame(width: 22, height: 11)
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(fillColor)
                    .frame(width: max(2, 18 * min(1, max(0, level))), height: 7)
                    .padding(.leading, 2)
                if charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8, weight: .black))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.85), radius: 1)
                        .frame(width: 22, height: 11)
                }
            }
            RoundedRectangle(cornerRadius: 0.75)
                .fill(Color.white.opacity(0.55))
                .frame(width: 1.5, height: 4)
        }
    }
}

// MARK: - App menu

private struct LauncherView: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var cursor: CursorModel

    var body: some View {
        let s = model.launcherSearchFieldRect
        let items = model.launcherPageItems
        ZStack(alignment: .topLeading) {
            WallpaperView(index: model.wallpaper,
                          image: model.wallpaper == VideoWallpaper.index ? (model.videoWallpaperThumbnail ?? model.customWallpaper) : model.customWallpaper)
                .frame(width: model.screenSize.width, height: model.screenSize.height)
                .blur(radius: 28, opaque: true)
                .overlay(Color.black.opacity(0.42))

            HStack(spacing: 6) {
                if model.launcherQuery.isEmpty { Spacer(minLength: 0) }
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                if model.launcherQuery.isEmpty {
                    Text("Search")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.62))
                    Spacer(minLength: 0)
                } else {
                    (Text(verbatim: model.launcherQuery) + Text(verbatim: "|").foregroundColor(.accentColor))
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.62))
                }
            }
            .padding(.horizontal, 12)
            .frame(width: s.width, height: s.height)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.14)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.white.opacity(0.24), lineWidth: 0.6))
            .offset(x: s.minX, y: s.minY)

            if items.isEmpty {
                let t = model.launcherSearchRect
                HStack(spacing: 8) {
                    Image(systemName: "globe").foregroundStyle(.white.opacity(0.75))
                    Text("Search the web for “\(model.launcherQuery)”").lineLimit(1).foregroundStyle(.white)
                    Spacer(minLength: 0)
                    Text("Enter ↵").foregroundStyle(.white.opacity(0.6))
                }
                .font(.system(size: 13))
                .padding(.horizontal, 14)
                .frame(width: t.width, height: t.height)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(t.contains(cursor.hover) ? 0.22 : 0.12)))
                .offset(x: t.minX, y: t.minY)
            } else {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    let t = model.launcherItemRect(i)
                    let hovered = t.contains(cursor.hover)
                    VStack(spacing: 8) {
                        AppIcon(shortcut: item, size: 70)
                        Text(item.name)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .shadow(color: .black.opacity(0.75), radius: 2, y: 1)
                    }
                    .padding(.horizontal, 6)
                    .frame(width: t.width, height: t.height, alignment: .top)
                    .padding(.top, 6)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(hovered ? Color.white.opacity(0.12) : .clear))
                    .offset(x: t.minX, y: t.minY)
                }
            }

            if model.launcherPageCount > 1 {
                let activePage = model.launcherEffectivePage
                ForEach(0..<model.launcherPageCount, id: \.self) { pg in
                    let d = model.launcherPageDotRect(pg)
                    Circle()
                        .fill(Color.white.opacity(pg == activePage ? 0.95 : 0.34))
                        .frame(width: 7, height: 7)
                        .frame(width: d.width, height: d.height)
                        .offset(x: d.minX, y: d.minY)
                }
            }
        }
        .frame(width: model.screenSize.width, height: model.screenSize.height, alignment: .topLeading)
    }
}

// MARK: - Alt+Tab switcher

private struct SwitcherView: View {
    @ObservedObject var model: DesktopModel
    let switcher: DesktopModel.Switcher

    var body: some View {
        let windows = switcher.ids.compactMap { id in model.windows.first { $0.id == id } }
        HStack(spacing: 12) {
            ForEach(Array(windows.enumerated()), id: \.element.id) { i, w in
                let selected = i == switcher.index
                VStack(spacing: 10) {
                    Group {
                        if let icon = w.icon {
                            Image(uiImage: icon).resizable()
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        } else if let builtIn = BuiltInAppIcon(window: w) {
                            MacBuiltInIcon(kind: builtIn, size: 64)
                        } else {
                            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.1))
                                .overlay(Image(systemName: w.symbol).font(.system(size: 28)))
                        }
                    }
                    .frame(width: 64, height: 64)
                    Text(w.title).font(.system(size: 12, weight: selected ? .semibold : .medium)).lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .padding(12)
                .frame(width: 132, height: 132)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(selected ? Color.white.opacity(0.16) : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? Color.white.opacity(0.24) : .clear, lineWidth: 1))
                .opacity(w.isMinimized ? 0.6 : 1)
            }
        }
        .padding(16)
        .floatingPanel(cornerRadius: 22, shadow: 24)
    }
}

// MARK: - Control Center & Notifications

/// macOS 15 Control Center Bento panel + notifications, opened from the menu bar status area.
private struct QuickPanelView: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var cursor: CursorModel
    @ObservedObject private var network = NetworkStatus.shared
    @ObservedObject private var media = MediaControl.shared

    var body: some View {
        let r = model.quickPanelRect, p = cursor.hover
        let leftCard = model.quickWifiCardRect
        let wifiTile = model.quickTileRect(5)
        let dockTile = model.quickTileRect(0)
        let nightTile = model.quickTileRect(1)
        let focusTile = model.quickTileRect(2)
        let shotTile = model.quickTileRect(3)
        let settingsTile = model.quickTileRect(4)
        let brightCard = model.brightnessCardRect
        let brightBar = model.brightnessBarRect
        let soundCard = model.soundCardRect
        let soundBar = model.soundBarRect
        let muteRect = model.soundMuteRect
        let mediaCard = model.mediaCardRect
        let playRect = model.mediaPlayRect
        let nextRect = model.mediaNextRect
        let nightOn = NightFilter.mode != .off

        ZStack(alignment: .topLeading) {
            // Left Bento Card: Wi-Fi, Auto-hide Dock, Night Shift (zero divider lines, 1:1 macOS)
            VStack(spacing: 0) {
                connectivityRow(symbol: network.symbol,
                                title: "Wi-Fi",
                                subtitle: network.kind == .offline ? "Offline" : "Connected",
                                active: network.kind != .offline,
                                color: MacChrome.menuHighlight,
                                hovered: wifiTile.contains(p))
                connectivityRow(symbol: "dock.arrow.down.rectangle",
                                title: "Auto-hide",
                                subtitle: model.autoHideTaskbar ? "On" : "Off",
                                active: model.autoHideTaskbar,
                                color: MacChrome.menuHighlight,
                                hovered: dockTile.contains(p))
                connectivityRow(symbol: "sun.haze.fill",
                                title: "Night Shift",
                                subtitle: nightOn ? "On" : "Off",
                                active: nightOn,
                                color: Color(red: 1.0, green: 0.62, blue: 0.04),
                                hovered: nightTile.contains(p))
            }
            .frame(width: leftCard.width, height: leftCard.height)
            .bentoCard()
            .offset(x: leftCard.minX - r.minX, y: leftCard.minY - r.minY)

            // Right Top Bento Card: Focus (Do Not Disturb)
            HStack(spacing: 10) {
                bentoCircle("moon.fill",
                            active: model.doNotDisturb,
                            color: Color(red: 0.37, green: 0.36, blue: 0.90))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Focus").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if model.doNotDisturb {
                        Text("On").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(width: focusTile.width, height: focusTile.height)
            .bentoCard(hovered: focusTile.contains(p))
            .offset(x: focusTile.minX - r.minX, y: focusTile.minY - r.minY)

            // Right Bottom Mini Card 1: Screen Capture
            miniBento(symbol: "camera.viewfinder", label: "Screen\nCapture", rect: shotTile, hovered: shotTile.contains(p))
                .offset(x: shotTile.minX - r.minX, y: shotTile.minY - r.minY)

            // Right Bottom Mini Card 2: System Settings
            miniBento(symbol: "gearshape", label: "System\nSettings", rect: settingsTile, hovered: settingsTile.contains(p))
                .offset(x: settingsTile.minX - r.minX, y: settingsTile.minY - r.minY)

            // Display Brightness Card
            VStack(alignment: .leading, spacing: 8) {
                Text("Display").font(.system(size: 12.5, weight: .semibold))
                bentoSlider(fraction: CGFloat((model.externalBrightness - 0.2) / 0.8),
                            width: brightBar.width,
                            height: brightBar.height,
                            symbol: "sun.max.fill")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .frame(width: brightCard.width, height: brightCard.height, alignment: .topLeading)
            .bentoCard()
            .offset(x: brightCard.minX - r.minX, y: brightCard.minY - r.minY)

            // Sound Volume Card
            VStack(alignment: .leading, spacing: 8) {
                Text("Sound").font(.system(size: 12.5, weight: .semibold))
                HStack(spacing: 10) {
                    bentoSlider(fraction: CGFloat(media.volume),
                                width: soundBar.width,
                                height: soundBar.height,
                                symbol: media.volume <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    Image(systemName: media.volume <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(muteRect.contains(p) ? Color.white.opacity(0.24) : Color.white.opacity(0.14)))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .frame(width: soundCard.width, height: soundCard.height, alignment: .topLeading)
            .bentoCard()
            .offset(x: soundCard.minX - r.minX, y: soundCard.minY - r.minY)

            // Now Playing Card
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(LinearGradient(colors: [Color(red: 0.98, green: 0.20, blue: 0.34),
                                                      Color(red: 0.84, green: 0.12, blue: 0.25)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 24, height: 24)
                        .overlay(Image(systemName: "music.note")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white))
                }
                .frame(width: 38, height: 38)
                Text("Now Playing")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "playpause.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(playRect.contains(p) ? 1.0 : 0.72))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(playRect.contains(p) ? Color.white.opacity(0.12) : .clear))
                Image(systemName: "forward.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(nextRect.contains(p) ? 1.0 : 0.62))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(nextRect.contains(p) ? Color.white.opacity(0.12) : .clear))
            }
            .padding(.horizontal, 12)
            .frame(width: mediaCard.width, height: mediaCard.height)
            .bentoCard()
            .offset(x: mediaCard.minX - r.minX, y: mediaCard.minY - r.minY)
        }
        .frame(width: r.width, height: r.height, alignment: .topLeading)
        .floatingPanel(cornerRadius: 20, shadow: 26)
        .offset(x: r.minX, y: r.minY)
    }

    private func connectivityRow(symbol: String, title: LocalizedStringKey, subtitle: LocalizedStringKey,
                                 active: Bool, color: Color, hovered: Bool) -> some View {
        HStack(spacing: 9) {
            bentoCircle(symbol, active: active, color: color)
            VStack(alignment: .leading, spacing: 0.5) {
                Text(title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(hovered ? Color.white.opacity(0.08) : .clear)
            .padding(3))
    }

    private func bentoSlider(fraction: CGFloat, width: CGFloat, height: CGFloat, symbol: String) -> some View {
        let clamped = min(1, max(0, fraction))
        let fillW = max(height, width * clamped)
        return ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.white.opacity(0.14))
                .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.5))
            Capsule()
                .fill(Color.white.opacity(0.92))
                .frame(width: fillW)
            Circle()
                .fill(.white)
                .frame(width: height, height: height)
                .shadow(color: .black.opacity(0.32), radius: 2, x: -1)
                .offset(x: fillW - height)
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.58))
                .padding(.leading, 6)
        }
        .frame(width: width, height: height)
    }

    private func bentoCircle(_ symbol: String, active: Bool, color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(active ? Color.white : Color.white.opacity(0.78))
            .frame(width: 28, height: 28)
            .background(Circle().fill(active ? color : Color.white.opacity(0.14)))
    }

    func miniBento(symbol: String, label: LocalizedStringKey, rect: CGRect, hovered: Bool) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium))
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(width: rect.width, height: rect.height)
        .bentoCard(hovered: hovered)
    }
}

/// Notification Center & quick calendar popover opened from the menu bar date and time.
private struct NotificationCenterView: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var cursor: CursorModel

    var body: some View {
        let r = model.notificationCenterRect, p = cursor.hover
        let dndRect = model.ncDndButtonRect, calBtnRect = model.ncCalendarButtonRect
        let calCardRect = model.ncCalendarCardRect
        let now = Date()
        ZStack(alignment: .topLeading) {
            Text(now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                .font(.system(size: 13.5, weight: .semibold))
                .lineLimit(1)
                .frame(height: 26, alignment: .leading)
                .offset(x: 14, y: 18)

            HStack(spacing: 4) {
                Image(systemName: model.doNotDisturb ? "moon.fill" : "moon")
                    .font(.system(size: 11, weight: .semibold))
                Text("Focus").font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(model.doNotDisturb ? .white : .secondary)
            .frame(width: dndRect.width, height: dndRect.height)
            .background(Capsule().fill(model.doNotDisturb
                                       ? Color(red: 0.37, green: 0.36, blue: 0.90)
                                       : Color.white.opacity(dndRect.contains(p) ? 0.16 : 0.10)))
            .offset(x: dndRect.minX - r.minX, y: dndRect.minY - r.minY)

            HStack(spacing: 4) {
                Image(systemName: "calendar")
                    .font(.system(size: 11, weight: .semibold))
                Text("Open").font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.9))
            .frame(width: calBtnRect.width, height: calBtnRect.height)
            .background(Capsule().fill(Color.white.opacity(calBtnRect.contains(p) ? 0.18 : 0.10)))
            .offset(x: calBtnRect.minX - r.minX, y: calBtnRect.minY - r.minY)

            MiniCalendarCard(date: now, hovered: calCardRect.contains(p))
                .frame(width: calCardRect.width, height: calCardRect.height)
                .offset(x: calCardRect.minX - r.minX, y: calCardRect.minY - r.minY)

            if model.notifications.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "bell.slash")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(.secondary)
                    Text("No Notifications")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(width: r.width - 28, height: 84)
                .bentoCard()
                .offset(x: 14, y: model.ncNotificationsTop - r.minY)
            } else {
                let top = model.ncNotificationsTop
                Text("Notifications")
                    .font(.system(size: 12.5, weight: .semibold))
                    .offset(x: 14, y: top + 3 - r.minY)
                let clearRect = model.ncClearRect
                Text("Clear All")
                    .font(.system(size: 11.5, weight: .medium))
                    .frame(width: clearRect.width, height: clearRect.height)
                    .background(Capsule().fill(Color.white.opacity(clearRect.contains(p) ? 0.20 : 0.10)))
                    .offset(x: clearRect.minX - r.minX, y: clearRect.minY - r.minY)
                ForEach(Array(model.notifications.prefix(model.maxVisibleNotifications).enumerated()), id: \.element.id) { i, n in
                    let row = model.ncNotificationRect(i)
                    NotificationCard(notification: n)
                        .frame(width: row.width, height: row.height)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Color.white.opacity(row.contains(p) ? 0.14 : 0.08))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(MacChrome.cardStroke, lineWidth: 0.6)))
                        .overlay(alignment: .topTrailing) {
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                                .frame(width: 20, height: 20)
                                .background(Circle().fill(Color.white.opacity(model.ncNotificationCloseRect(i).contains(p) ? 0.30 : 0.12)))
                                .padding(6)
                                .opacity(row.contains(p) ? 1 : 0)
                        }
                        .offset(x: row.minX - r.minX, y: row.minY - r.minY)
                }
            }
        }
        .frame(width: r.width, height: r.height, alignment: .topLeading)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.regularMaterial)
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(red: 0.11, green: 0.11, blue: 0.125).opacity(0.72))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.18), lineWidth: 0.5))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.black.opacity(0.50), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.50), radius: 26, y: 10)
        .offset(x: r.minX, y: r.minY)
    }
}

private struct MiniCalendarCard: View {
    let date: Date
    let hovered: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MonthCalendarGrid(date: date, cellWidth: nil, gridSpacing: 4, daySize: 20, dayHeight: 20, titleSize: 11)
            Spacer(minLength: 0)
        }
        .padding(12)
        .bentoCard(hovered: hovered)
    }
}

/// Centered macOS-style "About This iDesk" modal card.
private struct AboutDeskView: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var cursor: CursorModel

    var body: some View {
        let r = model.aboutRect, p = cursor.hover
        let closeRect = model.aboutCloseRect, btnRect = model.aboutSettingsButtonRect
        let version = Bundle.iDesk.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let res = "\(Int(model.screenSize.width)) x \(Int(model.screenSize.height))"
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                Spacer().frame(height: 30)
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [Color(white: 0.25), Color(white: 0.14)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 72, height: 72)
                        .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.white.opacity(0.92))
                }
                Spacer().frame(height: 12)
                Text("iDesk")
                    .font(.system(size: 22, weight: .bold))
                Text("Version \(version)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
                Spacer().frame(height: 18)
                VStack(spacing: 7) {
                    specRow("Device", Device.summary)
                    specRow("Display", res)
                    specRow("Memory", MemoryStatus.format(MemoryStatus.used))
                    specRow("Windows", String(localized: "\(model.windows.count) open"))
                }
                .padding(.horizontal, 22)
                Spacer()
            }
            .frame(width: r.width, height: r.height, alignment: .top)

            Circle()
                .fill(Color(red: 1.0, green: 0.37, blue: 0.34))
                .frame(width: 12, height: 12)
                .overlay {
                    if closeRect.insetBy(dx: -4, dy: -4).contains(p) {
                        Image(systemName: "xmark")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(.black.opacity(0.7))
                    }
                }
                .frame(width: closeRect.width, height: closeRect.height)
                .offset(x: closeRect.minX - r.minX, y: closeRect.minY - r.minY)

            Text("System Settings…")
                .font(.system(size: 12.5, weight: .medium))
                .frame(width: btnRect.width, height: btnRect.height)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(btnRect.contains(p) ? 0.20 : 0.12)))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 0.5))
                .offset(x: btnRect.minX - r.minX, y: btnRect.minY - r.minY)
        }
        .frame(width: r.width, height: r.height, alignment: .topLeading)
        .floatingPanel(cornerRadius: 16, shadow: 24)
        .offset(x: r.minX, y: r.minY)
    }

    private func specRow(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .trailing)
            Text(verbatim: value)
                .font(.system(size: 11.5))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private extension View {
    func bentoCard(hovered: Bool = false) -> some View {
        background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color(red: 0.17, green: 0.17, blue: 0.185).opacity(hovered ? 0.94 : 0.86)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(Color.white.opacity(0.13), lineWidth: 0.5))
    }
}

/// One notification: the app's icon, title, text and time.
private struct NotificationCard: View {
    let notification: DeskNotification

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Group {
                if let icon = notification.app?.icon {
                    Image(uiImage: icon).resizable()
                } else {
                    RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.15))
                        .overlay(Image(systemName: "bell.fill").font(.system(size: 14)))
                }
            }
            .frame(width: 32, height: 32)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(notification.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(notification.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                        .padding(.trailing, 22)
                }
                if !notification.body.isEmpty {
                    Text(notification.body).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Dock preview

/// A picture of a window above its dock button, shown while the pointer rests on the button.
private struct TaskPreviewView: View {
    let preview: DesktopModel.TaskPreview
    let screenWidth: CGFloat
    let dockTop: CGFloat

    var body: some View {
        let width: CGFloat = 240, height: CGFloat = 170
        let x = min(max(8, preview.anchor.midX - width / 2), screenWidth - width - 8)
        VStack(alignment: .leading, spacing: 6) {
            Text(preview.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
            Group {
                if let image = preview.image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    Color(white: 0.15)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .padding(8)
        .frame(width: width, height: height)
        .floatingPanel(cornerRadius: 12, shadow: 14)
        .offset(x: x, y: dockTop - height - 8)
        .allowsHitTesting(false)
    }
}

// MARK: - Keyboard shortcuts

/// ⌘ + / (or the desktop menu): every shortcut on one panel.
private struct ShortcutsView: View {
    /// The workspace rows show only while workspaces are on.
    var workspaces = UserDefaults.standard.bool(forKey: DesktopModel.Keys.workspaces)

    private var rows: [(String, LocalizedStringKey)] {
        allRows.filter { workspaces || !$0.0.contains("Ctrl + ") || $0.0 == "Ctrl + Tab" }
    }
    private var gestures: [(String, LocalizedStringKey)] {
        allGestures.filter { workspaces || !$0.0.hasPrefix("4 ←") }
    }
    private let allRows: [(String, LocalizedStringKey)] = [
        ("⌘", "App menu (type to search)"),
        ("⌘ + Space", "Spotlight: apps, files, sums, the web"),
        ("⌘ + Tab", "Recent apps"),
        ("⌥ + Tab", "Switch windows"),
        ("⌘ + ← → ↑ ↓", "Snap, maximize, minimize the window"),
        ("⌘ + Ctrl + ← →", "Previous / next workspace"),
        ("⌘ + Ctrl + Shift + ← →", "Move the window to another workspace"),
        ("Esc  ·  ⌥ + ←", "Back"),
        ("⌘ + D", "Show desktop"),
        ("Space", "Quick Look of the file selected in Files"),
        ("⌘ + M  ·  ⌘ + H", "Minimize"),
        ("⌘ + W", "Close the tab or window"),
        ("⌘ + Q", "Close the window with all its tabs"),
        ("⌘ + `", "Next window"),
        ("⌘ + Y", "Bookmarks and history"),
        ("⌘ + F  ·  ⌘ + G", "Find in page  ·  next match"),
        ("⌘ + =  ·  ⌘ + −  ·  ⌘ + 0", "Zoom the page in, out, back to 100 %"),
        ("⌘ + T  ·  ⌘ + N", "New tab  ·  New window"),
        ("⌘ + Shift + T", "Reopen the last closed tab or window"),
        ("⌘ + L", "Address bar"),
        ("Ctrl + Tab", "Next tab"),
        ("⌘ + C / X / V", "Copy / cut / paste"),
        ("⌘ + Shift + V", "Clipboard history"),
        ("⌘ + Shift + 3", "Screenshot of the whole screen"),
        ("⌘ + Shift + 4", "Screenshot of an area or a window"),
        ("⌘ + /", "This list"),
    ]
    private let allGestures: [(String, LocalizedStringKey)] = [
        ("3 ↑", "Recent apps"),
        ("3 ↓", "Home"),
        ("3 ← →", "Next / previous app"),
        ("3 •", "Back"),
        ("4 ← →", "Next / previous workspace"),
        ("4 •", "App menu"),
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 28) {
                    column("Keyboard", rows)
                    column("Trackpad (fingers)", gestures)
                }
                // Apple key names; other keyboards' logo key and Alt do the same.
                Text("⌥ is the Option key. On a keyboard without ⌘ and ⌥, use the logo key (or Ctrl) and Alt.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(22)
            .floatingPanel(cornerRadius: 18, shadow: 24)
        }
        .allowsHitTesting(false)
    }

    private func column(_ title: LocalizedStringKey, _ items: [(String, LocalizedStringKey)]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 15, weight: .semibold)).padding(.bottom, 4)
            ForEach(items.indices, id: \.self) { i in
                HStack(spacing: 12) {
                    Text(verbatim: items[i].0)
                        .font(.system(size: 12, weight: .semibold).monospaced())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.12)))
                        .frame(width: 215, alignment: .leading)
                    Text(items[i].1).font(.system(size: 13))
                }
            }
        }
    }
}

// MARK: - Recent apps

/// Every window as a card with a picture of it, like the iPhone's app switcher: click one to switch to it,
/// its × (or Delete) closes it, "Close all" closes everything.
private struct RecentsView: View {
    @ObservedObject var model: DesktopModel
    let recents: DesktopModel.Switcher
    @ObservedObject var cursor: CursorModel

    var body: some View {
        let count = recents.ids.count
        let p = cursor.hover
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.76)
            HStack(spacing: 8) {
                if model.workspacesEnabled {
                    ForEach(0..<DesktopModel.workspaceCount, id: \.self) { n in
                        Text(String(localized: "Workspace \(n + 1)"))
                            .font(.system(size: 12, weight: n == model.workspace ? .semibold : .medium))
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Capsule().fill(Color.white.opacity(n == model.workspace ? 0.22 : 0.08)))
                    }
                } else {
                    Text("Mission Control")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .frame(width: model.screenSize.width, height: 34)
            .offset(y: Layout.menuBar + 8)
            if count == 0 {
                Text("No recent apps")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: model.desktopArea.width, height: model.desktopArea.height)
            }
            ForEach(Array(recents.ids.enumerated()), id: \.element) { i, id in
                if let w = model.windows.first(where: { $0.id == id }) {
                    let r = model.recentsTileRect(i, of: count)
                    card(w, image: model.thumbnails[id], rect: r, selected: i == recents.index,
                         hovered: r.contains(p), closeHovered: model.recentsCloseRect(i, of: count).contains(p))
                        .offset(x: r.minX, y: r.minY)
                }
            }
            if count > 0 {
                let r = model.recentsCloseAllRect
                Text("Close all")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: r.width, height: r.height)
                    .background(Capsule().fill(Color.white.opacity(r.contains(p) ? 0.28 : 0.16)))
                    .offset(x: r.minX, y: r.minY)
            }
        }
    }

    private func card(_ w: DeskWindow, image: UIImage?, rect r: CGRect, selected: Bool,
                      hovered: Bool, closeHovered: Bool) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                if let icon = w.icon {
                    Image(uiImage: icon).resizable().frame(width: 20, height: 20)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                } else if let builtIn = BuiltInAppIcon(window: w) {
                    MacBuiltInIcon(kind: builtIn, size: 20)
                } else {
                    Image(systemName: w.symbol).font(.system(size: 14))
                }
                Text(w.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Spacer(minLength: 28)
            }
            .frame(height: Layout.recentsTitle - 6)
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(white: 0.12))
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else if let icon = w.icon {
                    Image(uiImage: icon).resizable().frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                } else if let builtIn = BuiltInAppIcon(window: w) {
                    MacBuiltInIcon(kind: builtIn, size: 64)
                } else {
                    Image(systemName: w.symbol).font(.system(size: 40)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
        .frame(width: r.width, height: r.height)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(selected ? Color(red: 0.12, green: 0.27, blue: 0.5) : Color(white: hovered ? 0.24 : 0.18)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
        .overlay(alignment: .topTrailing) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.white.opacity(closeHovered ? 0.35 : 0.14)))
                .padding(.top, 5).padding(.trailing, 4)
        }
        .opacity(w.isMinimized && !selected ? 0.85 : 1)
    }
}

// MARK: - Context menu

private struct ContextMenuView: View {
    let menu: ContextMenu
    @ObservedObject var cursor: CursorModel

    var body: some View {
        let f = menu.frame
        VStack(spacing: 0) {
            ForEach(Array(menu.items.enumerated()), id: \.offset) { i, item in
                if item.isSeparator {
                    Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
                        .padding(.horizontal, 8)
                        .frame(height: Layout.menuSeparatorHeight)
                } else {
                    let hovered = item.enabled && menu.itemRect(i).contains(cursor.hover)
                    HStack(spacing: 8) {
                        Group {
                            if let s = item.symbol {
                                Image(systemName: s).font(.system(size: 12, weight: .medium))
                            } else {
                                Color.clear
                            }
                        }
                        .frame(width: 16)
                        Text(item.title).font(.system(size: 13)).lineLimit(1)
                        Spacer(minLength: 8)
                        if let shortcut = item.shortcut {
                            Text(verbatim: shortcut)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(hovered ? .white.opacity(0.9) : .secondary)
                        }
                    }
                    .foregroundStyle(hovered ? .white : .primary)
                    .padding(.horizontal, 8)
                    .frame(height: Layout.menuItemHeight)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(hovered ? MacChrome.menuHighlight : .clear))
                    .opacity(item.enabled ? 1 : 0.38)
                }
            }
        }
        .padding(Layout.menuPadding)
        .frame(width: f.width, height: f.height, alignment: .top)
        .floatingPanel(cornerRadius: 10, shadow: 18)
        .offset(x: f.minX, y: f.minY)
    }
}

// MARK: - Panels

/// One-shot appear animation for floating panels (0.9.21): slight grow + fade, anchored so a
/// panel above the dock feels like it rises out of it.
private struct PanelAppear: ViewModifier {
    let anchor: UnitPoint
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown ? 1 : 0.95, anchor: anchor)
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: 0.16)) { shown = true } }
    }
}

extension View {
    /// Panels grow and fade in from their anchor (dock for bottom panels) instead of popping (0.9.21).
    func panelAppear(_ anchor: UnitPoint) -> some View { modifier(PanelAppear(anchor: anchor)) }

    /// The look of the panels that float over the desktop (app menu, Spotlight, menus, etc.): classic dark frosted
    /// chrome with a thin edge and a soft shadow.
    func floatingPanel(cornerRadius r: CGFloat, shadow: CGFloat = 20) -> some View {
        background {
            ZStack {
                RoundedRectangle(cornerRadius: r, style: .continuous).fill(.regularMaterial)
                RoundedRectangle(cornerRadius: r, style: .continuous).fill(MacChrome.panelTint)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).stroke(Color.white.opacity(0.18), lineWidth: 0.75))
        .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).stroke(Color.black.opacity(0.45), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.42), radius: shadow, y: shadow / 3)
    }
}

// MARK: - Pointer

private struct CursorView: View {
    @ObservedObject var cursor: CursorModel
    @ObservedObject var point: CursorPoint

    var body: some View {
        content.opacity(cursor.drawnByViewer || cursor.typingHidden ? 0 : 1)
    }

    private var content: some View {
        let p = point.value
        // The press bounce must scale around the hot spot itself, and must come BEFORE offset.
        // Scaling the whole thing after moving it drags the pointer toward the screen corner on every click.
        let press: CGFloat = (cursor.isPressed ? 0.85 : 1) * cursor.magnify
        return Group {
            switch cursor.style {
            case .arrow, .grab:
                // Hand-drawn arrow: its tip is at (0,0), so the hot spot = the tip.
                ArrowCursor()
                    .frame(width: 18, height: 26)
                    .scaleEffect(press, anchor: .topLeading)
                    .offset(x: p.x, y: p.y)
            case .pointer:
                // Hand: the index fingertip is near the top, aligned to the hot spot.
                glyph("hand.point.up.left.fill", 24)
                    .scaleEffect(press, anchor: .topLeading)
                    .offset(x: p.x - 6, y: p.y - 2)
            default:
                glyph(symbol, 18).frame(width: 28, height: 28)
                    .scaleEffect(press)
                    .offset(x: p.x - 14, y: p.y - 14)
            }
        }
    }

    private var symbol: String {
        switch cursor.style {
        case .text: return "character.cursor.ibeam"
        case .resizeH: return "arrow.left.and.right"
        case .resizeV: return "arrow.up.and.down"
        case .resizeNWSE: return "arrow.up.left.and.arrow.down.right"
        case .resizeNESW: return "arrow.up.right.and.arrow.down.left"
        case .crosshair: return "plus"
        case .arrow, .pointer, .grab: return "cursorarrow"
        }
    }

    private func glyph(_ name: String, _ size: CGFloat) -> some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .regular))
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 1)
            .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
    }
}

/// Classic macOS arrow pointer, tip at the origin (0,0).
private struct ArrowCursor: View {
    var body: some View {
        ArrowShape()
            .fill(.black)
            .overlay(ArrowShape().stroke(.white, lineWidth: 1.25))
            .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
    }
}

private struct ArrowShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: 0, y: 17.5))
        p.addLine(to: CGPoint(x: 4.3, y: 13.2))
        p.addLine(to: CGPoint(x: 7.2, y: 20))
        p.addLine(to: CGPoint(x: 10, y: 18.8))
        p.addLine(to: CGPoint(x: 7.2, y: 12.2))
        p.addLine(to: CGPoint(x: 13, y: 12.2))
        p.closeSubpath()
        return p
    }
}

/// `_UIPortalView` (private UIKit API): renders a view's content somewhere else without moving it,
/// even on another display (guest window on the iPhone to desktop; desktop to mirror on the iPhone).
enum Portal {
    static func make(of source: UIView, hidesSource: Bool) -> UIView? {
        guard let cls = NSClassFromString("_UIPortalView") as? UIView.Type else { return nil }
        let portal = cls.init(frame: .zero)
        let setters: [(String, Any)] = [
            ("sourceView", source),
            ("hidesSourceView", hidesSource),
            ("matchesPosition", false),
            ("matchesTransform", false),
            ("matchesAlpha", false),
        ]
        for (key, value) in setters {
            let setter = Selector("set" + key.prefix(1).uppercased() + key.dropFirst() + ":")
            guard portal.responds(to: setter) else { return key == "sourceView" ? nil : portal }
            portal.setValue(value, forKey: key)
        }
        if portal.layer.responds(to: Selector(("setCrossDisplay:"))) {
            portal.layer.setValue(true, forKey: "crossDisplay")
        }
        portal.isUserInteractionEnabled = false
        return portal
    }
}
