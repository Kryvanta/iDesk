import UIKit

/// Resolution and overscan of the external display.
///
/// A 4K monitor runs at its full resolution by default, which makes everything on the desktop tiny; picking a lower
/// mode (1920×1080, etc.) makes the monitor scale the picture up, so the desktop looks bigger and stays sharp. Some TVs
/// crop the edges of the picture (overscan): iOS can shrink the picture to fit inside them.
enum ExternalDisplay {
    private(set) static weak var screen: UIScreen?
    private static let modeKey = "iDesk.displayMode"        // "1920x1080", or absent for the display's own choice
    private static let overscanKey = "iDesk.overscan"       // true: shrink the picture to fit a TV's visible area
    private static let scaleKey = "iDesk.uiScale"
    private static let refreshRateKey = "iDesk.refreshRate" // 0: Automatic
    static let scales: [Double] = [0.8, 1, 1.25, 1.5, 1.75, 2]
    static let scaleChanged = Notification.Name("iDeskUIScale")
    static let refreshRateChanged = Notification.Name("iDeskRefreshRate")

    /// Maximum refresh rate supported by the active screen (at least 60 Hz).
    static var maxRefreshRate: Int {
        max(60, screen?.maximumFramesPerSecond ?? UIScreen.main.maximumFramesPerSecond)
    }

    /// Selectable display/stream refresh rates.
    static var refreshRates: [Int] {
        maxRefreshRate >= 120 ? [30, 60, 120] : [30, 60]
    }

    /// Preferred refresh rate in Hz (0 means automatic).
    static var preferredRefreshRate: Int {
        get { UserDefaults.standard.integer(forKey: refreshRateKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: refreshRateKey)
            NotificationCenter.default.post(name: refreshRateChanged, object: nil)
        }
    }

    /// How large iDesk draws its desktop, apart from the resolution (1: as is; less: more room).
    static var uiScale: Double {
        get { UserDefaults.standard.object(forKey: scaleKey) as? Double ?? 1 }
        set {
            UserDefaults.standard.set(newValue, forKey: scaleKey)
            NotificationCenter.default.post(name: scaleChanged, object: nil)
        }
    }

    /// The scale used on a screen this wide: never so large that the desktop gets narrower than 960 points.
    static func effectiveScale(forWidth width: CGFloat) -> CGFloat {
        min(CGFloat(uiScale), max(1, width / 960))
    }

    static func connected(_ screen: UIScreen) {
        self.screen = screen
        apply()
    }

    static func disconnected() { screen = nil }

    /// A real display is attached by cable or AirPlay.
    static var isConnected: Bool { screen != nil }

    /// The resolutions the display offers, largest first (each size once).
    static var resolutions: [CGSize] {
        guard let screen else { return [] }
        var seen = Set<String>()
        return screen.availableModes.map(\.size)
            .filter { seen.insert(name(of: $0)).inserted }
            .sorted { $0.width * $0.height > $1.width * $1.height }
    }

    static var resolution: CGSize? {
        get {
            guard let s = UserDefaults.standard.string(forKey: modeKey) else { return nil }
            return parseResolution(s)
        }
        set {
            if let newValue { UserDefaults.standard.set(name(of: newValue), forKey: modeKey) }
            else { UserDefaults.standard.removeObject(forKey: modeKey) }
            apply()
        }
    }

    static func parseResolution(_ raw: String) -> CGSize? {
        let parts = raw.split(separator: "x").compactMap { Double($0) }
        return parts.count == 2 ? CGSize(width: parts[0], height: parts[1]) : nil
    }

    /// Off unless chosen: scaling the picture in for a TV's hidden edges blurs every text on a monitor (which shows
    /// the whole picture anyway). A TV that cuts the edges off gets it from Settings.
    static var fitsOverscan: Bool {
        get { UserDefaults.standard.object(forKey: overscanKey) as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: overscanKey); apply() }
    }

    static var currentResolution: CGSize? { screen?.currentMode?.size }

    static func name(of size: CGSize) -> String { "\(Int(size.width))x\(Int(size.height))" }

    /// The display's own choice, unless that is a TV-standard 480p/576p while it offers HD: some adapters and TVs
    /// report the safe 720×480 as preferred (seen with the Simulator's display too), which leaves the desktop tiny
    /// and blurry. Then the largest mode up to 1920×1080 (or the smallest above it).
    private static func automaticMode(of screen: UIScreen) -> UIScreenMode? {
        guard let preferred = screen.preferredMode else { return screen.availableModes.first }
        guard preferred.size.height < 720 else { return preferred }
        let hd = screen.availableModes.filter { $0.size.height >= 720 }
        let upTo1080 = hd.filter { $0.size.height <= 1080 }.max { $0.size.width * $0.size.height < $1.size.width * $1.size.height }
        return upTo1080 ?? hd.min { $0.size.width * $0.size.height < $1.size.width * $1.size.height } ?? preferred
    }

    private static func apply() {
        guard let screen else { return }
        let wanted = resolution.flatMap { size in screen.availableModes.first { $0.size == size } } ?? automaticMode(of: screen)
        if let wanted, screen.currentMode != wanted { screen.currentMode = wanted }
        screen.overscanCompensation = fitsOverscan ? .scale : .none
    }
}

/// Breaks the CADisplayLink -> target retain cycle via an intermediate closure target.
final class DisplayLinkProxy: NSObject {
    private let handler: (CADisplayLink) -> Void

    init(_ handler: @escaping (CADisplayLink) -> Void) {
        self.handler = handler
    }

    @objc func fire(_ link: CADisplayLink) {
        handler(link)
    }
}
