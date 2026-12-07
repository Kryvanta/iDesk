import UIKit

/// Which iOS apps are known to work inside iDesk, from compat.json in the GitHub repository (so the list grows without
/// a new iDesk), with the copy below when GitHub can't be reached. People report how an app ran with a ready-made
/// GitHub issue.
final class Compatibility: ObservableObject {
    static let shared = Compatibility()

    struct Entry: Codable, Equatable {
        let id: String
        let name: String
        let status: String          // works · partial · broken
        let vi: String
        let en: String
        let zhHans: String?
        enum CodingKeys: String, CodingKey {
            case id, name, status, vi, en
            case zhHans = "zh-Hans"
        }
        var note: String {
            let lang = Locale.preferredLanguages.first ?? ""
            if lang.hasPrefix("vi") { return vi }
            if lang.hasPrefix("zh") { return zhHans ?? en }
            return en
        }
    }
    private struct List: Codable { let apps: [Entry] }

    @Published private(set) var entries: [Entry] = Compatibility.cached ?? Compatibility.builtIn

    private static let url = URL(string: "https://raw.githubusercontent.com/Kryvanta/iDesk/main/compat.json")!
    private static let cacheKey = "iDesk.compatList"
    private var fetched = false

    func entry(for id: String) -> Entry? { entries.first { $0.id == id } }

    /// Fetches the latest list once per launch.
    func refresh() {
        guard !fetched else { return }
        fetched = true
        var request = URLRequest(url: Self.url, timeoutInterval: 15)
        request.setValue("iDesk", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data, let list = try? JSONDecoder().decode(List.self, from: data), !list.apps.isEmpty else { return }
            UserDefaults.standard.set(data, forKey: Self.cacheKey)
            DispatchQueue.main.async { self.entries = list.apps }
        }.resume()
    }

    /// A GitHub issue, filled in with the app, its version, the device and iDesk, for the user to say how it ran.
    static func reportURL(for app: GuestApp) -> URL? {
        let info = NSDictionary(contentsOf: app.bundleURL.appendingPathComponent("Info.plist"))
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let body = """
        **App:** \(app.name) \(version) (\(app.id))
        **iDesk:** \(UpdateChecker.current)
        **iPhone / iPad:** \(Device.summary)
        **Bản gốc hay bản mod / Original or modded:**

        **Chạy thế nào? / How did it run?** (mở được, đăng nhập, phát video, văng... / opens, signs in, plays video, crashes...)

        """
        return Device.newIssue(title: "[App] \(app.name) \(version)", label: "app-report", body: body)
    }

    private static var cached: [Entry]? {
        UserDefaults.standard.data(forKey: cacheKey).flatMap { try? JSONDecoder().decode(List.self, from: $0).apps }
    }

    private static let builtIn: [Entry] = [
        Entry(id: "com.google.ios.youtube", name: "YouTube", status: "partial",
              vi: "Bản gốc có thể không phát được video.",
              en: "The original app may not play video.",
              zhHans: "原版应用可能无法播放视频。"),
        Entry(id: "com.facebook.Facebook", name: "Facebook", status: "partial",
              vi: "Có thể bị hỏi captcha khi đăng nhập.",
              en: "May ask for a captcha at sign-in.",
              zhHans: "登录时可能会要求人机验证。"),
        Entry(id: "com.zhiliaoapp.musically", name: "TikTok", status: "works",
              vi: "Chạy tốt.",
              en: "Works.",
              zhHans: "运行正常。"),
    ]
}
