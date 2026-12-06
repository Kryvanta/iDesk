import Foundation

extension Bundle {
    /// iDesk's own bundle. Bundle.main is not: while an iOS app runs inside iDesk it is that app's bundle, so iDesk's
    /// version and texts read from it would be the app's (YouTube's version in Settings, English texts, an update
    /// check against the wrong version).
    static let iDesk = Bundle(path: (OwnSignature.executablePath as NSString).deletingLastPathComponent) ?? .main
}

extension String {
    /// iDesk's texts, looked up in iDesk's own bundle (see Bundle.iDesk). Shadows Foundation's initializer for this
    /// module, so every `String(localized:)` in iDesk uses it.
    init(localized key: String.LocalizationValue, table: String? = nil) {
        self.init(localized: key, table: table, bundle: .iDesk)
    }

    /// Stable DJB2 hash for cache directory keys.
    var djb2: UInt {
        unicodeScalars.reduce(UInt(5381)) { ($0 &* 33) &+ UInt($1.value) }
    }

    /// Escapes HTML special characters for safe interpolation into generated HTML.
    var htmlEscaped: String {
        replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}
