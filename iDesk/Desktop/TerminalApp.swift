import UIKit
import SwiftUI
import Combine
import CryptoKit
import SwiftTerm
import Citadel
import NIOCore
import NIOSSH

extension Error {
    /// What went wrong while connecting, in words: Citadel's own errors only describe themselves by number.
    var sshDescription: String {
        if case .allAuthenticationOptionsFailed? = self as? SSHClientError {
            return String(localized: "Wrong username or password, or the server does not accept passwords.")
        }
        return localizedDescription
    }
}

/// Trust-On-First-Use (TOFU) SSH host-key validator persisted in UserDefaults.
final class TOFUHostKeyValidator: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    enum ValidationError: LocalizedError {
        case hostKeyChanged(hostKey: String, expected: String, actual: String)
        var errorDescription: String? {
            switch self {
            case .hostKeyChanged(let hostKey, let expected, let actual):
                return "WARNING: SSH host key for \(hostKey) has changed! Expected \(expected), got \(actual). Connection rejected."
            }
        }
    }

    private static let storeKey = "iDesk.terminal.knownHostKeys"
    private static let storeLock = NSLock()
    private let hostId: String
    private let onNotice: @Sendable (String) -> Void

    init(host: String, port: Int, onNotice: @escaping @Sendable (String) -> Void) {
        self.hostId = "\(host.lowercased()):\(port)"
        self.onNotice = onNotice
    }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        let raw = Data(String(openSSHPublicKey: hostKey).utf8)
        let digest = SHA256.hash(data: raw)
        let fp = "SHA256:" + Data(digest).base64EncodedString().trimmingCharacters(in: CharacterSet(charactersIn: "="))
        Self.storeLock.lock()
        var known = (UserDefaults.standard.dictionary(forKey: Self.storeKey) as? [String: String]) ?? [:]
        let expected = known[hostId]
        if expected == nil {
            known[hostId] = fp
            UserDefaults.standard.set(known, forKey: Self.storeKey)
        }
        Self.storeLock.unlock()

        if let expected {
            if expected == fp {
                validationCompletePromise.succeed(())
            } else {
                validationCompletePromise.fail(ValidationError.hostKeyChanged(hostKey: hostId, expected: expected, actual: fp))
            }
        } else {
            onNotice("Trusted new host key for \(hostId) (\(fp))\r\n")
            validationCompletePromise.succeed(())
        }
    }
}

/// A terminal window hosting an SSH session connected through Citadel. Everything is driven by iDesk's own
/// keyboard routing - the desktop's touch shield means text fields and the terminal view never become first
/// responder, so typing arrives through DesktopModel.send / sendKey.
final class TerminalSession: ObservableObject {
    /// A remembered SSH host and username (never stores passwords).
    struct SSHProfile: Codable, Equatable {
        var host: String
        var port: Int
        var user: String
        var label: String { port == 22 ? "\(user)@\(host)" : "\(user)@\(host):\(port)" }
    }

    /// Where the session is: choosing a profile, asking for SSH details, connecting, or live.
    enum Stage: Equatable {
        case pickMode, askHost, askUser, askPass, askDeleteProfile, connecting, connected, closed
    }
    @Published private(set) var stage: Stage = .pickMode

    let terminalView: TerminalView
    var displayView: TerminalView { terminalView }
    /// The SSH client, boxed so a nonisolated deinit can close it (Swift 6 deinit rules).
    private final class ConnBox: @unchecked Sendable { var client: SSHClient? }
    private let connBox = ConnBox()
    private var stdin: TTYStdinWriter?
    private var lastCols = 80, lastRows = 24

    private var host = "", user = "", pass = "", port = 22
    /// The line being typed while answering a prompt.
    private var draft = ""

    init() {
        let font = UIFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        terminalView = TerminalView(frame: CGRect(x: 0, y: 0, width: 720, height: 480), font: font)
        terminalView.isUserInteractionEnabled = false   // iDesk's shield owns all touches
        terminalView.nativeBackgroundColor = UIColor(white: 0.08, alpha: 1)
        terminalView.nativeForegroundColor = UIColor(white: 0.92, alpha: 1)
        host = UserDefaults.standard.string(forKey: Keys.host) ?? ""
        user = UserDefaults.standard.string(forKey: Keys.user) ?? ""
        banner()
    }

    private func banner() {
        let profiles = Self.loadProfiles()
        feedText("iDesk SSH Terminal\r\n\r\n")
        feedText("  1. New SSH connection (PC, server, or WSL)\r\n")
        for (i, p) in profiles.enumerated() {
            feedText("  \(i + 2). SSH     \(p.label)\r\n")
        }
        var extra: [String] = []
        if !profiles.isEmpty {
            feedText("  D. Delete  remove a saved SSH host\r\n")
            extra.append("D")
        }
        let maxNum = profiles.count + 1
        let rangeText = maxNum == 1 ? "1" : "1-\(maxNum)"
        let prompt = extra.isEmpty ? rangeText : "\(rangeText) or " + extra.joined(separator: ", ")
        feedText("\r\nType \(prompt): ")
    }

    private enum Keys {
        static let host = "iDesk.terminal.host"
        static let user = "iDesk.terminal.user"
        static let profiles = "iDesk.terminal.sshProfiles"
    }

    static func loadProfiles() -> [SSHProfile] {
        guard let data = UserDefaults.standard.data(forKey: Keys.profiles) else { return [] }
        return (try? JSONDecoder().decode([SSHProfile].self, from: data)) ?? []
    }

    private static func saveProfiles(_ list: [SSHProfile]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: Keys.profiles)
        }
    }

    static func rememberProfile(_ p: SSHProfile) {
        var list = loadProfiles().filter { !($0.host == p.host && $0.port == p.port && $0.user == p.user) }
        list.insert(p, at: 0)
        if list.count > 7 { list.removeLast(list.count - 7) }
        saveProfiles(list)
    }

    // MARK: Prompts

    private func startSSH() {
        port = 22
        feedText("\r\n\u{1B}[1mSSH mode.\u{1B}[0m Host keys are pinned on first connection (TOFU).\r\n\r\n")
        askHost()
    }

    private func askHost() {
        stage = .askHost
        draft = ""
        feedText(host.isEmpty ? "Host: " : "Host [\(host)]: ")
    }
    private func askUser() {
        stage = .askUser
        draft = ""
        feedText(user.isEmpty ? "Username: " : "Username [\(user)]: ")
    }
    private func askPass() {
        stage = .askPass
        draft = ""
        feedText("Password: ")
    }

    private func feedText(_ s: String) { displayView.feed(text: s) }

    /// A visible error, then Enter starts over.
    private func fail(_ message: String) {
        stage = .closed
        feedText("\r\n\u{1b}[31m" + message + "\u{1b}[0m\r\nPress Enter to try again.\r\n")
    }

    // MARK: Input from iDesk's keyboard routing

    /// Ordinary typed text.
    func sendText(_ s: String) {
        switch stage {
        case .connected:
            write(s.replacingOccurrences(of: "\n", with: "\r"))
        case .pickMode:
            if s == "1" { startSSH() }
            else if (s == "d" || s == "D") {
                let profiles = Self.loadProfiles()
                if !profiles.isEmpty {
                    stage = .askDeleteProfile
                    draft = ""
                    feedText("\r\nDelete saved host # (2-\(profiles.count + 1), Enter to cancel): ")
                }
            } else if s.count == 1, let digit = Int(s), (2...9).contains(digit) {
                let profiles = Self.loadProfiles()
                let idx = digit - 2
                if profiles.indices.contains(idx) {
                    let p = profiles[idx]
                    host = p.host
                    port = p.port
                    user = p.user
                    feedText("\r\nConnecting to \(p.label)...\r\n")
                    askPass()
                }
            }
        case .askHost, .askUser:
            draft += s
            feedText(s)
        case .askDeleteProfile:
            let digits = s.filter(\.isNumber)
            if !digits.isEmpty {
                draft += digits
                feedText(digits)
            }
        case .askPass:
            draft += s
            feedText(String(repeating: "*", count: s.count))
        case .connecting, .closed:
            break
        }
    }

    func keyBackspace() {
        switch stage {
        case .connected:
            write("\u{7f}")
        case .askHost, .askUser, .askPass, .askDeleteProfile:
            guard !draft.isEmpty else { return }
            draft.removeLast()
            feedText("\u{8}\u{20}\u{8}")        // erase the echoed character
        case .pickMode, .connecting, .closed:
            break
        }
    }

    static func splitHostPort(_ raw: String, defaultPort: Int) -> (host: String, port: Int) {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var port = defaultPort
        if let colon = host.lastIndex(of: ":"), colon != host.startIndex,
           let p = Int(host[host.index(after: colon)...]), (1...65535).contains(p) {
            port = p
            host = String(host[..<colon])
        }
        return (host, port)
    }

    func keyEnter() {
        switch stage {
        case .pickMode:
            break
        case .askHost:
            if !draft.isEmpty { host = draft }
            let parsed = Self.splitHostPort(host, defaultPort: port)
            host = parsed.host
            port = parsed.port
            UserDefaults.standard.set(host, forKey: Keys.host)
            feedText("\r\n")
            askUser()
        case .askUser:
            if !draft.isEmpty { user = draft }
            UserDefaults.standard.set(user, forKey: Keys.user)
            feedText("\r\n")
            askPass()
        case .askPass:
            pass = draft
            draft = ""
            feedText("\r\n")
            connect()
        case .askDeleteProfile:
            if let num = Int(draft) {
                var profiles = Self.loadProfiles()
                let idx = num - 2
                if profiles.indices.contains(idx) {
                    let removed = profiles.remove(at: idx)
                    Self.saveProfiles(profiles)
                    feedText("\r\nRemoved \(removed.label).\r\n\r\n")
                } else {
                    feedText("\r\nInvalid number.\r\n\r\n")
                }
            } else {
                feedText("\r\n\r\n")
            }
            draft = ""
            stage = .pickMode
            banner()
        case .connected:
            write("\r")
        case .closed:
            feedText("\r\n")
            stage = .pickMode
            banner()
        case .connecting:
            break
        }
    }

    /// Arrows, Escape and friends: the escape sequences a shell expects.
    func keySpecial(_ key: String) {
        guard stage == .connected else { return }
        switch key {
        case "ArrowUp": write("\u{1b}[A")
        case "ArrowDown": write("\u{1b}[B")
        case "ArrowRight": write("\u{1b}[C")
        case "ArrowLeft": write("\u{1b}[D")
        case "Escape": write("\u{1b}")
        case "Tab": write("\t")
        case "Home": write("\u{1b}[H")
        case "End": write("\u{1b}[F")
        case "Delete": write("\u{1b}[3~")
        case "PageUp": write("\u{1b}[5~")
        case "PageDown": write("\u{1b}[6~")
        case "ShiftTab": write("\u{1b}[Z")
        case "F1": write("\u{1b}OP")
        case "F2": write("\u{1b}OQ")
        case "F3": write("\u{1b}OR")
        case "F4": write("\u{1b}OS")
        case "F5": write("\u{1b}[15~")
        case "F6": write("\u{1b}[17~")
        case "F7": write("\u{1b}[18~")
        case "F8": write("\u{1b}[19~")
        case "F9": write("\u{1b}[20~")
        case "F10": write("\u{1b}[21~")
        case "F11": write("\u{1b}[23~")
        case "F12": write("\u{1b}[24~")
        default: break
        }
    }

    /// Ctrl + letter (from KeyCapture): the control byte.
    func control(_ letter: Character) {
        guard stage == .connected, let v = letter.uppercased().first?.asciiValue, v >= 65, v <= 90 else { return }
        write(String(bytes: [v - 64], encoding: .utf8) ?? "")
    }

    /// Trackpad / mouse wheel: scroll the terminal's scrollback (the desktop's shield keeps touches).
    func scroll(dx: CGFloat, dy: CGFloat) {
        let v = displayView
        let minY = -v.adjustedContentInset.top
        let maxY = max(minY, v.contentSize.height - v.bounds.height)
        let y = max(minY, min(v.contentOffset.y + dy, maxY))
        if y != v.contentOffset.y { v.setContentOffset(CGPoint(x: v.contentOffset.x, y: y), animated: false) }
    }

    /// The terminal's text - everything (scrollback + screen) or just the visible screen - with
    /// trailing blank lines trimmed. Copy-out for the right-click / long-press menu: the shield
    /// keeps touches, so there is no drag selection, but the text itself is always reachable.
    func dumpText(screenOnly: Bool) -> String {
        let t = displayView.getTerminal()
        var out: [String] = []
        if screenOnly {
            for row in 0..<t.rows { out.append(t.getLine(row: row)?.translateToString(trimRight: true) ?? "") }
        } else {
            // Scrollback + screen: scroll-invariant rows return nil past the buffer's end.
            var row = 0
            while let line = t.getScrollInvariantLine(row: row) {
                out.append(line.translateToString(trimRight: true))
                row += 1
            }
        }
        while out.last?.isEmpty == true { out.removeLast() }
        return out.joined(separator: "\n")
    }

    private func write(_ s: String) {
        guard let stdin else { return }
        Task { try? await stdin.write(ByteBuffer(string: s)) }
    }

    /// The window changed size: tell the remote the terminal's new columns and rows.
    func updateSize() {
        let t = displayView.getTerminal()
        guard let stdin, t.cols != lastCols || t.rows != lastRows else { return }
        lastCols = t.cols
        lastRows = t.rows
        displayView.setNeedsDisplay(displayView.bounds)
        Task { try? await stdin.changeSize(cols: t.cols, rows: t.rows, pixelWidth: 0, pixelHeight: 0) }
    }

    // MARK: SSH

    private func connect() {
        stage = .connecting
        feedText("Connecting to \(user)@\(host):\(port)...\r\n")
        let host = self.host, user = self.user, pass = self.pass, port = self.port
        self.pass = ""
        let validator = TOFUHostKeyValidator(host: host, port: port) { [weak self] notice in
            DispatchQueue.main.async { self?.feedText(notice) }
        }
        Task { [weak self] in
            guard let self else { return }
            do {
                let settings = SSHClientSettings(
                    host: host, port: port,
                    authenticationMethod: { .passwordBased(username: user, password: pass) },
                    hostKeyValidator: .custom(validator))
                let client = try await SSHClient.connect(to: settings)
                self.connBox.client = client
                let pty = SSHChannelRequestEvent.PseudoTerminalRequest(
                    wantReply: true, term: "xterm-256color",
                    terminalCharacterWidth: lastCols, terminalRowHeight: lastRows,
                    terminalPixelWidth: 0, terminalPixelHeight: 0,
                    terminalModes: .init([:]))
                try await client.withPTY(pty) { inbound, outbound in
                    await MainActor.run {
                        Self.rememberProfile(SSHProfile(host: host, port: port, user: user))
                        self.stdin = outbound
                        self.stage = .connected
                        self.updateSize()
                    }
                    for try await out in inbound {
                        let bytes: [UInt8]
                        switch out {
                        case .stdout(let b), .stderr(let b): bytes = Array(b.readableBytesView)
                        }
                        await MainActor.run { self.terminalView.feed(byteArray: bytes[...]) }
                    }
                }
                await MainActor.run { if self.stage == .connected { self.fail("Connection closed.") } }
            } catch {
                await MainActor.run { self.fail("Connection failed: \(error.sshDescription)") }
            }
        }
    }

    deinit {
        let client = connBox.client
        Task.detached { try? await client?.close() }
    }
}

// MARK: - On-screen terminal key bar

/// Sticky modifiers shared by the key bar and the ordinary typing path: tap Ctrl on the bar,
/// then type c on the iPhone keyboard, and the terminal gets the control byte (0x03). One-shot:
/// a modifier releases after the next key. Alt sends the ESC prefix, like a PC's Meta key.
enum TerminalMods {
    static let changed = Notification.Name("iDeskTerminalModsChanged")
    static var ctrl = false { didSet { NotificationCenter.default.post(name: changed, object: nil) } }
    static var alt = false { didSet { NotificationCenter.default.post(name: changed, object: nil) } }
    static var shift = false { didSet { NotificationCenter.default.post(name: changed, object: nil) } }

    static func reset() { ctrl = false; alt = false; shift = false }

    /// Sends typed text to a terminal with the sticky modifiers applied.
    static func send(_ s: String, to term: TerminalSession) {
        let c = ctrl, a = alt, sh = shift
        reset()
        guard c || a || sh else { term.sendText(s); return }
        var out = ""
        for ch in s {
            if c, let v = ch.uppercased().first?.asciiValue, v >= 64, v <= 95 {
                if a { out.append("\u{1b}") }
                out.append(String(bytes: [v - 64], encoding: .utf8) ?? "")
            } else {
                if a { out.append("\u{1b}") }
                out.append(sh ? String(ch).uppercased() : String(ch))
            }
        }
        term.sendText(out)
    }
}

/// The PC-keyboard bar above the iPhone keyboard while a terminal window is focused: Esc, Tab,
/// sticky Ctrl / Alt / Shift, arrows, editing keys, and an Fn page with F1-F12 - the keys the
/// phone keyboard does not have. Each key injects the bytes the shell expects, in both Local
/// and SSH mode (they share the same session input path).
final class TerminalKeyBar: UIView {
    private let model: DesktopModel
    private var watcher: AnyCancellable?
    private var modWatcher: NSObjectProtocol?
    private var showFn = false
    private let stack = UIStackView()
    private var modButtons: [UIButton] = []
    /// Set by KeyCaptureView: whether the on-screen keyboard is up.
    var keyboardShown = false { didSet { refresh() } }
    /// Fires when the bar should appear or disappear (focus or keyboard change).
    var onVisibilityChange: () -> Void = {}
    private var wasVisible = false

    init(model: DesktopModel) {
        self.model = model
        super.init(frame: CGRect(x: 0, y: 0, width: 100, height: 46))
        backgroundColor = UIColor(white: 0.13, alpha: 1)
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.frame = bounds.insetBy(dx: 8, dy: 6)
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        scroll.addSubview(stack)
        addSubview(scroll)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        watcher = model.$focusedID.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refresh() }
        modWatcher = NotificationCenter.default.addObserver(forName: TerminalMods.changed, object: nil,
                                                            queue: .main) { [weak self] _ in self?.syncMods() }
        rebuild()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { if let modWatcher { NotificationCenter.default.removeObserver(modWatcher) } }

    /// Visible only while the keyboard is up and the focused window is a terminal.
    var shouldShow: Bool { keyboardShown && model.focused?.terminal != nil }
    private func refresh() {
        let v = shouldShow
        if v != wasVisible { wasVisible = v; onVisibilityChange() }
    }

    @discardableResult
    private func addKey(_ title: String, action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.title = title
        config.baseForegroundColor = .white
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.monospacedSystemFont(ofSize: 14, weight: .medium)
            return attributes
        }
        let b = UIButton(configuration: config)
        b.backgroundColor = UIColor(white: 0.28, alpha: 1)
        b.layer.cornerRadius = 6
        b.widthAnchor.constraint(greaterThanOrEqualToConstant: 38).isActive = true
        b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        stack.addArrangedSubview(b)
        return b
    }

    private func addMod(_ title: String, _ get: @escaping () -> Bool, _ set: @escaping (Bool) -> Void) {
        let b = addKey(title) { [weak self] in set(!get()); self?.syncMods() }
        b.tag = modButtons.count   // 0 = Ctrl, 1 = Alt, 2 = Shift
        modButtons.append(b)
    }

    private func syncMods() {
        let on = [TerminalMods.ctrl, TerminalMods.alt, TerminalMods.shift]
        for (i, b) in modButtons.enumerated() where i < on.count {
            b.backgroundColor = on[i] ? .systemBlue : UIColor(white: 0.28, alpha: 1)
        }
    }

    private func rebuild() {
        modButtons = []
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if showFn {
            addKey("\u{2039}") { [weak self] in self?.showFn = false; self?.rebuild() }
            for i in 1...12 {
                let name = "F\(i)"
                addKey(name) { [weak self] in self?.key(name) }
            }
            return
        }
        addKey("Esc") { [weak self] in self?.key("Escape") }
        addMod("Ctrl", { TerminalMods.ctrl }, { TerminalMods.ctrl = $0 })
        addMod("Alt", { TerminalMods.alt }, { TerminalMods.alt = $0 })
        addMod("Shift", { TerminalMods.shift }, { TerminalMods.shift = $0 })
        addKey("Tab") { [weak self] in self?.key("Tab") }
        addKey("\u{2190}") { [weak self] in self?.key("ArrowLeft") }
        addKey("\u{2191}") { [weak self] in self?.key("ArrowUp") }
        addKey("\u{2193}") { [weak self] in self?.key("ArrowDown") }
        addKey("\u{2192}") { [weak self] in self?.key("ArrowRight") }
        addKey("Home") { [weak self] in self?.key("Home") }
        addKey("End") { [weak self] in self?.key("End") }
        addKey("PgUp") { [weak self] in self?.key("PageUp") }
        addKey("PgDn") { [weak self] in self?.key("PageDown") }
        addKey("Del") { [weak self] in self?.key("Delete") }
        addKey("|") { [weak self] in self?.text("|") }
        addKey("`") { [weak self] in self?.text("`") }
        addKey("~") { [weak self] in self?.text("~") }
        addKey("Fn") { [weak self] in self?.showFn = true; self?.rebuild() }
        syncMods()
    }

    private func key(_ name: String) {
        if name == "Tab", TerminalMods.shift { model.terminalKey("ShiftTab") }
        else { model.terminalKey(name) }
        TerminalMods.reset()   // one-shot: a special key consumes the modifiers too
    }
    private func text(_ s: String) { model.terminalText(s) }
}

/// Hosts the terminal view inside a desktop window. Touches stay with iDesk's shield: the terminal
/// never handles them, it only draws. The container lets a reattached local session swap the old
/// session's live view in for this window's fresh one (resume), and forwards real layout resizes
/// to the session so the engine gets SIGWINCH exactly when the pixels change.
final class TerminalContainer: UIView {
    var onLayout: () -> Void = {}
    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout()
    }
}

struct TerminalHost: UIViewRepresentable {
    @ObservedObject var session: TerminalSession

    func makeUIView(context: Context) -> UIView {
        let container = TerminalContainer()
        container.backgroundColor = UIColor(white: 0.08, alpha: 1)
        container.onLayout = { [weak session] in session?.updateSize() }
        embed(session.displayView, in: container)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        if container.subviews.first != session.displayView {
            container.subviews.forEach { $0.removeFromSuperview() }
            embed(session.displayView, in: container)
        }
        session.updateSize()
    }

    private func embed(_ v: TerminalView, in container: UIView) {
        if container.bounds.width > 0 && container.bounds.height > 0 {
            v.frame = container.bounds
        }
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(v)
        if container.bounds.width > 0 && container.bounds.height > 0 {
            v.layoutIfNeeded()
        }
    }
}
