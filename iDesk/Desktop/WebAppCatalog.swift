import UIKit

/// Curated desktop web apps that install in one click without sideloading IPAs.
enum WebAppCatalog {
    struct Entry {
        let id: String
        let title: String
        let url: String
        let category: String
        let subtitle: String.LocalizationValue
        let symbol: String
        let colors: (UIColor, UIColor)
    }

    static let entries: [Entry] = [
        Entry(id: "chatgpt", title: "ChatGPT", url: "https://chatgpt.com", category: "productivity",
              subtitle: "AI assistant for writing, code, and research", symbol: "sparkles",
              colors: (UIColor(red: 0.10, green: 0.65, blue: 0.52, alpha: 1), UIColor(red: 0.05, green: 0.42, blue: 0.35, alpha: 1))),
        Entry(id: "claude", title: "Claude", url: "https://claude.ai", category: "productivity",
              subtitle: "AI workspace for analysis, coding, and docs", symbol: "brain.head.profile",
              colors: (UIColor(red: 0.85, green: 0.46, blue: 0.28, alpha: 1), UIColor(red: 0.65, green: 0.28, blue: 0.14, alpha: 1))),
        Entry(id: "notion", title: "Notion", url: "https://www.notion.so", category: "productivity",
              subtitle: "Connected docs, wikis, and databases", symbol: "doc.plaintext.fill",
              colors: (UIColor(red: 0.26, green: 0.26, blue: 0.29, alpha: 1), UIColor(red: 0.12, green: 0.12, blue: 0.15, alpha: 1))),
        Entry(id: "gdocs", title: "Google Docs", url: "https://docs.google.com", category: "productivity",
              subtitle: "Online document editor", symbol: "doc.text.fill",
              colors: (UIColor(red: 0.22, green: 0.53, blue: 0.96, alpha: 1), UIColor(red: 0.11, green: 0.34, blue: 0.78, alpha: 1))),
        Entry(id: "gsheets", title: "Google Sheets", url: "https://sheets.google.com", category: "productivity",
              subtitle: "Spreadsheets and formulas", symbol: "tablecells.fill",
              colors: (UIColor(red: 0.16, green: 0.70, blue: 0.40, alpha: 1), UIColor(red: 0.08, green: 0.48, blue: 0.24, alpha: 1))),
        Entry(id: "gdrive", title: "Google Drive", url: "https://drive.google.com", category: "productivity",
              subtitle: "Cloud storage and shared folders", symbol: "externaldrive.fill.badge.icloud",
              colors: (UIColor(red: 0.25, green: 0.56, blue: 0.95, alpha: 1), UIColor(red: 0.15, green: 0.38, blue: 0.78, alpha: 1))),

        Entry(id: "youtube", title: "YouTube", url: "https://www.youtube.com", category: "media",
              subtitle: "Desktop video streaming and playlists", symbol: "play.rectangle.fill",
              colors: (UIColor(red: 0.95, green: 0.14, blue: 0.16, alpha: 1), UIColor(red: 0.68, green: 0.06, blue: 0.08, alpha: 1))),
        Entry(id: "spotify", title: "Spotify", url: "https://open.spotify.com", category: "media",
              subtitle: "Music streaming web player", symbol: "waveform",
              colors: (UIColor(red: 0.12, green: 0.80, blue: 0.38, alpha: 1), UIColor(red: 0.06, green: 0.54, blue: 0.24, alpha: 1))),
        Entry(id: "discord", title: "Discord", url: "https://discord.com/app", category: "media",
              subtitle: "Voice, text channels, and communities", symbol: "bubble.left.and.bubble.right.fill",
              colors: (UIColor(red: 0.38, green: 0.42, blue: 0.96, alpha: 1), UIColor(red: 0.24, green: 0.26, blue: 0.74, alpha: 1))),
        Entry(id: "telegram", title: "Telegram", url: "https://web.telegram.org", category: "media",
              subtitle: "Fast desktop messaging", symbol: "paperplane.fill",
              colors: (UIColor(red: 0.18, green: 0.65, blue: 0.95, alpha: 1), UIColor(red: 0.09, green: 0.44, blue: 0.76, alpha: 1))),
        Entry(id: "whatsapp", title: "WhatsApp", url: "https://web.whatsapp.com", category: "media",
              subtitle: "Linked desktop chat client", symbol: "message.fill",
              colors: (UIColor(red: 0.16, green: 0.78, blue: 0.38, alpha: 1), UIColor(red: 0.08, green: 0.54, blue: 0.22, alpha: 1))),
        Entry(id: "netflix", title: "Netflix", url: "https://www.netflix.com", category: "media",
              subtitle: "Movies and series in desktop mode", symbol: "film.fill",
              colors: (UIColor(red: 0.85, green: 0.10, blue: 0.14, alpha: 1), UIColor(red: 0.45, green: 0.04, blue: 0.06, alpha: 1))),

        Entry(id: "vscode", title: "VS Code Web", url: "https://vscode.dev", category: "dev",
              subtitle: "Full browser code editor", symbol: "chevron.left.forwardslash.chevron.right",
              colors: (UIColor(red: 0.10, green: 0.56, blue: 0.95, alpha: 1), UIColor(red: 0.05, green: 0.34, blue: 0.72, alpha: 1))),
        Entry(id: "github", title: "GitHub", url: "https://github.com", category: "dev",
              subtitle: "Repositories, pull requests, and issues", symbol: "square.stack.3d.up.fill",
              colors: (UIColor(red: 0.22, green: 0.24, blue: 0.28, alpha: 1), UIColor(red: 0.10, green: 0.11, blue: 0.13, alpha: 1))),
        Entry(id: "figma", title: "Figma", url: "https://www.figma.com", category: "dev",
              subtitle: "Collaborative interface design", symbol: "paintbrush.pointed.fill",
              colors: (UIColor(red: 0.62, green: 0.34, blue: 0.95, alpha: 1), UIColor(red: 0.38, green: 0.16, blue: 0.72, alpha: 1))),
        Entry(id: "photopea", title: "Photopea", url: "https://www.photopea.com", category: "dev",
              subtitle: "Layer-based PSD and image editor", symbol: "slider.horizontal.3",
              colors: (UIColor(red: 0.14, green: 0.64, blue: 0.62, alpha: 1), UIColor(red: 0.07, green: 0.40, blue: 0.40, alpha: 1))),
        Entry(id: "excalidraw", title: "Excalidraw", url: "https://excalidraw.com", category: "dev",
              subtitle: "Whiteboard diagrams and sketches", symbol: "pencil.and.outline",
              colors: (UIColor(red: 0.42, green: 0.40, blue: 0.96, alpha: 1), UIColor(red: 0.24, green: 0.22, blue: 0.74, alpha: 1))),
        Entry(id: "canva", title: "Canva", url: "https://www.canva.com", category: "dev",
              subtitle: "Presentations, posters, and graphics", symbol: "square.on.circle",
              colors: (UIColor(red: 0.08, green: 0.72, blue: 0.82, alpha: 1), UIColor(red: 0.38, green: 0.28, blue: 0.88, alpha: 1))),
    ]

    static func install(_ id: String, openAfter: Bool = false) {
        guard let entry = entries.first(where: { $0.id == id }), let url = URL(string: entry.url) else { return }
        WebApps.shared.install(url, title: entry.title, icon: makeIcon(for: entry))
        let model = DesktopModel.shared
        model.objectWillChange.send()
        if openAfter {
            model.openWebApp(entry.url)
        } else {
            model.showToast(String(localized: "Added \(entry.title) to Launchpad and Desktop"))
        }
    }

    static func remove(_ id: String) {
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        WebApps.shared.remove(entry.url)
        DesktopModel.shared.objectWillChange.send()
    }

    static func togglePin(_ id: String) {
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        let shortcut = Shortcut(name: entry.title, symbol: "app.badge", url: entry.url, hue: 0.5, webApp: true)
        DesktopModel.shared.togglePin(shortcut)
    }

    static func stateList() -> [[String: Any]] {
        let model = DesktopModel.shared
        return entries.map { e in
            let installed = WebApps.shared.isInstalled(e.url)
            let shortcut = Shortcut(name: e.title, symbol: "app.badge", url: e.url, hue: 0.5, webApp: true)
            let pinned = installed && model.isPinned(shortcut)
            return [
                "id": e.id,
                "title": e.title,
                "url": e.url,
                "category": e.category,
                "subtitle": String(localized: e.subtitle),
                "installed": installed,
                "pinned": pinned,
                "icon": dataURL(for: e),
            ]
        }
    }

    static func makeIcon(for entry: Entry) -> UIImage {
        let size = CGSize(width: 128, height: 128)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(origin: .zero, size: size)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: 28)
            path.addClip()
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: [entry.colors.0.cgColor, entry.colors.1.cgColor] as CFArray,
                                     locations: [0, 1]) {
                cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: size.height), options: [])
            } else {
                cg.setFillColor(entry.colors.0.cgColor)
                cg.fill(rect)
            }

            let cfg = UIImage.SymbolConfiguration(pointSize: 54, weight: .semibold)
            if let sym = UIImage(systemName: entry.symbol, withConfiguration: cfg)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                let s = sym.size
                sym.draw(in: CGRect(x: (size.width - s.width) / 2, y: (size.height - s.height) / 2, width: s.width, height: s.height))
            }
        }
    }

    private static var iconCache: [String: String] = [:]
    private static func dataURL(for entry: Entry) -> String {
        if let hit = iconCache[entry.id] { return hit }
        let img = makeIcon(for: entry)
        let b64 = img.pngData()?.base64EncodedString() ?? ""
        let url = "data:image/png;base64," + b64
        iconCache[entry.id] = url
        return url
    }
}
