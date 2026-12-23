import UIKit
import Network
import Combine
import VideoToolbox
import CoreMedia
import CoreVideo
import CoreImage
import Security

/// A laptop (or any computer) as the display: iDesk serves the desktop to a browser on the same Wi-Fi.
/// The browser shows it and sends its mouse and keyboard back. No cable and nothing to install: laptops'
/// HDMI and USB-C ports send video out and do not take it in, so a cable from the iPhone shows nothing.
///
/// http://<iPhone>:8080 serves the web client and file/info API; the picture (H.264 or JPEG frames),
/// input (JSON), and two-way clipboard sync go over a WebSocket on 8081.
/// The desktop itself runs on the iPhone's screen (LaptopModeController), shaped like the browser window.
final class RemoteDisplay: ObservableObject {
    static let shared = RemoteDisplay()
    static let httpPort: UInt16 = 8080, socketPort: UInt16 = 8081
    private static let maxHeaderBytes = 32 * 1024
    private static let maxUploadBytes: Int64 = 256 * 1024 * 1024
    private static let pinCookieName = "idesk_pin"
    private static let maxPinFailures = 5
    private static let pinLockoutSeconds: TimeInterval = 60

    enum StreamQuality: String, CaseIterable {
        case high = "high"
        case balanced = "balanced"
        case smooth = "smooth"

        var label: String {
            switch self {
            case .high: return "1080p"
            case .balanced: return "720p"
            case .smooth: return String(localized: "Light")
            }
        }

        var maxWidth: CGFloat {
            switch self {
            case .high: return 1920
            case .balanced, .smooth: return 1280
            }
        }

        var maxHeight: CGFloat {
            switch self {
            case .high: return 1080
            case .balanced, .smooth: return 720
            }
        }

        var bitRate: Int {
            switch self {
            case .high: return 8_000_000
            case .balanced: return 4_000_000
            case .smooth: return 2_200_000
            }
        }
    }

    private static let qualityPrefKey = "iDesk.remoteDisplay.quality"
    private static let fpsPrefKey = "iDesk.remoteDisplay.fps"

    @Published private(set) var isOn = false
    @Published private(set) var viewers = 0
    @Published private(set) var failure: String?
    @Published private(set) var pairingPin = ""
    @Published var streamQuality: StreamQuality = StreamQuality(rawValue: UserDefaults.standard.string(forKey: "iDesk.remoteDisplay.quality") ?? "") ?? .high {
        didSet {
            guard streamQuality != oldValue else { return }
            UserDefaults.standard.set(streamQuality.rawValue, forKey: Self.qualityPrefKey)
            reconfigureEncoder()
        }
    }
    @Published var targetFPS: Int = {
        let saved = UserDefaults.standard.integer(forKey: "iDesk.remoteDisplay.fps")
        return saved == 30 ? 30 : 60
    }() {
        didSet {
            let clamped = targetFPS <= 30 ? 30 : 60
            if targetFPS != clamped { targetFPS = clamped; return }
            guard targetFPS != oldValue else { return }
            UserDefaults.standard.set(targetFPS, forKey: Self.fpsPrefKey)
            reconfigureEncoder()
            queue.async { [weak self] in self?.updateTargetFrameRate() }
        }
    }

    private func reconfigureEncoder() {
        queue.async { [weak self] in
            guard let self else { return }
            self.h264?.invalidate()
            self.h264 = nil
            for client in self.clients.values { client.needsKeyframe = true }
        }
    }
    /// The desktop's size: the shape of the laptop's browser window (no black bars), 720 to 900 points high.
    @Published private(set) var desktopSize = CGSize(width: 1280, height: 720)
    /// Pixels per point of the frames: the laptop screen's own (2 on a Retina laptop), so the picture is as sharp
    /// as the screen; at most about 4 million pixels a frame, to keep the frame rate.
    private var frameScale: CGFloat = 1
    private var activePin = ""
    private var failedPinAttempts: [String: (failures: Int, lockedUntil: Date?)] = [:]
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private var pageListener: NWListener?
    private var socketListener: NWListener?
    private var continuityService: NetService?
    private var clients: [ObjectIdentifier: Client] = [:]
    private var h264: H264Encoder?
    private var streamStartTime: CFTimeInterval = 0
    private var link: CADisplayLink?
    private var cursorWatch: AnyCancellable?
    private var refreshRateWatch: AnyCancellable?
    private let queue = DispatchQueue(label: "iDesk.remote-display")

    /// A browser showing the desktop. JPEG mode uses explicit acks (at most 2 frames in flight);
    /// H.264 mode tracks socket send completion and requests a fresh keyframe if frames are skipped.
    private final class Client {
        let connection: NWConnection
        var sent: [CFTimeInterval] = []
        var roundTrip: CFTimeInterval = 0.05
        var wantsH264 = false
        var needsKeyframe = true
        var inFlightH264 = 0
        init(_ connection: NWConnection) { self.connection = connection }
    }

    /// The address to type in the laptop's browser.
    var address: String? { Self.wifiAddress().map { "http://\($0):\(Self.httpPort)" } }
    /// Address with embedded session PIN for QR code quick pairing.
    var qrAddress: String? {
        guard let addr = address, !pairingPin.isEmpty else { return address }
        return "\(addr)/?pin=\(pairingPin)"
    }

    private static func generatePin() -> String {
        var bytes = [UInt8](repeating: 0, count: 4)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let value = bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) } % 1_000_000
        return String(format: "%06u", value)
    }

    private static func constantTimeEquals(_ a: String, _ b: String) -> Bool {
        let ab = Array(a.utf8), bb = Array(b.utf8)
        guard ab.count == bb.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<ab.count { diff |= ab[i] ^ bb[i] }
        return diff == 0
    }

    private static func extractCookie(_ header: String?, name: String) -> String? {
        guard let header else { return nil }
        for part in header.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if let eq = trimmed.firstIndex(of: "=") {
                let k = trimmed[..<eq].trimmingCharacters(in: .whitespaces)
                if k == name {
                    return trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                }
            }
        }
        return nil
    }

    private func verifyPin(_ candidate: String?) -> Bool {
        guard let candidate, !candidate.isEmpty, !activePin.isEmpty else { return false }
        return Self.constantTimeEquals(candidate.trimmingCharacters(in: .whitespacesAndNewlines), activePin)
    }

    private func clientIP(for c: NWConnection) -> String {
        if case .hostPort(let host, _) = c.endpoint {
            return "\(host)"
        }
        return "unknown"
    }

    private func isLockedOut(_ ip: String) -> Bool {
        guard let state = failedPinAttempts[ip] else { return false }
        if let until = state.lockedUntil {
            if until > Date() { return true }
            failedPinAttempts.removeValue(forKey: ip)
        }
        return false
    }

    private func recordPinFailure(_ ip: String) -> Bool {
        let now = Date()
        if failedPinAttempts.count > 256 {
            failedPinAttempts = failedPinAttempts.filter { ($0.value.lockedUntil ?? .distantFuture) > now }
        }
        var current = failedPinAttempts[ip]?.failures ?? 0
        if let until = failedPinAttempts[ip]?.lockedUntil, until <= now {
            current = 0
        }
        current += 1
        if current >= Self.maxPinFailures {
            failedPinAttempts[ip] = (current, now.addingTimeInterval(Self.pinLockoutSeconds))
            return true
        }
        failedPinAttempts[ip] = (current, nil)
        return false
    }

    private func clearPinFailures(_ ip: String) {
        failedPinAttempts.removeValue(forKey: ip)
    }

    // MARK: Start / stop

    func start() {
        guard !isOn else { return }
        failure = nil
        let pin = Self.generatePin()
        activePin = pin
        pairingPin = pin
        queue.async { self.failedPinAttempts.removeAll() }
        guard let httpPort = NWEndpoint.Port(rawValue: Self.httpPort),
              let socketPort = NWEndpoint.Port(rawValue: Self.socketPort) else {
            failure = String(localized: "Invalid port configuration.")
            return
        }
        var page: NWListener?
        do {
            let httpListener = try NWListener(using: .tcp, on: httpPort)
            httpListener.service = NWListener.Service(name: "iDesk", type: "_http._tcp")
            httpListener.newConnectionHandler = { [weak self] c in self?.serveHTTP(c) }
            httpListener.stateUpdateHandler = { [weak self] state in self?.listenerChanged(state) }
            httpListener.start(queue: queue)
            page = httpListener

            // No Nagle delay: clicks and keys leave at once instead of waiting to be grouped.
            let tcp = NWProtocolTCP.Options()
            tcp.noDelay = true
            let params = NWParameters(tls: nil, tcp: tcp)
            let ws = NWProtocolWebSocket.Options()
            ws.autoReplyPing = true
            ws.setClientRequestHandler(queue) { [weak self] _, headers in
                guard let self else {
                    return .init(status: .reject, subprotocol: nil, additionalHeaders: nil)
                }
                let origin = headers.first { $0.name.caseInsensitiveCompare("Origin") == .orderedSame }?.value
                let cookieHeader = headers.first { $0.name.caseInsensitiveCompare("Cookie") == .orderedSame }?.value
                let headerPin = headers.first {
                    $0.name.caseInsensitiveCompare("X-Kryvanta-Pin") == .orderedSame
                        || $0.name.caseInsensitiveCompare("X-iDesk-Pin") == .orderedSame
                }?.value
                let candidate = headerPin ?? Self.extractCookie(cookieHeader, name: Self.pinCookieName)
                guard Self.isAllowedWebSocketOrigin(origin), self.verifyPin(candidate) else {
                    return .init(status: .reject, subprotocol: nil, additionalHeaders: nil)
                }
                return .init(status: .accept, subprotocol: nil, additionalHeaders: nil)
            }
            params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
            let socket = try NWListener(using: params, on: socketPort)
            socket.newConnectionHandler = { [weak self] c in self?.accept(c) }
            socket.stateUpdateHandler = { [weak self] state in self?.listenerChanged(state) }
            socket.start(queue: queue)

            pageListener = httpListener
            socketListener = socket
            let bonjour = NetService(domain: "local.", type: "_kryvanta._tcp.", name: "iDesk", port: Int32(Self.httpPort))
            bonjour.publish()
            continuityService = bonjour
        } catch {
            page?.cancel()
            failure = error.localizedDescription
            return
        }
        isOn = true
        streamStartTime = CACurrentMediaTime()
        ClipboardHistory.shared.onLocalCopy = { [weak self] text in
            self?.broadcast(["t": "clip", "text": text])
        }
        let link = CADisplayLink(target: DisplayLinkProxy { [weak self] _ in self?.frame() },
                               selector: #selector(DisplayLinkProxy.fire(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        updateTargetFrameRate()
        refreshRateWatch = NotificationCenter.default.publisher(for: ExternalDisplay.refreshRateChanged)
            .sink { [weak self] _ in self?.updateTargetFrameRate() }
        // The browser draws the pointer itself (no delay); it takes the desktop's shape: arrow, hand, I-beam, etc.
        cursorWatch = DesktopModel.shared.cursor.$style.removeDuplicates().sink { [weak self] style in
            self?.broadcast(["t": "cursor", "s": Self.css(style)])
        }
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        pairingPin = ""
        activePin = ""
        link?.invalidate()
        link = nil
        cursorWatch = nil
        refreshRateWatch = nil
        ClipboardHistory.shared.onLocalCopy = nil
        DesktopModel.shared.cursor.drawnByViewer = false
        pageListener?.cancel()
        socketListener?.cancel()
        continuityService?.stop()
        pageListener = nil
        socketListener = nil
        continuityService = nil
        queue.async {
            self.h264?.invalidate()
            self.h264 = nil
            self.clients.values.forEach { $0.connection.cancel() }
            self.clients.removeAll()
            DispatchQueue.main.async { self.viewers = 0 }
        }
    }

    private static func isAllowedWebSocketOrigin(_ origin: String?) -> Bool {
        guard let origin, !origin.isEmpty else { return false }
        guard let host = URL(string: origin)?.host?.lowercased() else { return false }
        if host == "localhost" || host == "127.0.0.1" { return true }
        if let wifi = wifiAddress()?.lowercased(), host == wifi { return true }
        return false
    }

    private func listenerChanged(_ state: NWListener.State) {
        guard case .failed(let error) = state else { return }
        DispatchQueue.main.async {
            self.failure = String(localized: "Could not start: \(error.localizedDescription). Allow iDesk to use the local network in the iPhone's Settings -> Privacy & Security -> Local Network.")
        }
    }

    // MARK: HTTP server & file API

    private func serveHTTP(_ c: NWConnection) {
        c.start(queue: queue)
        readHTTPHeader(c, buffer: Data())
    }

    private func readHTTPHeader(_ c: NWConnection, buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, isComplete, error in
            guard let self else { c.cancel(); return }
            var buf = buffer
            if let data { buf.append(data) }
            let sep = Data("\r\n\r\n".utf8)
            if let range = buf.range(of: sep) {
                let headerData = buf[..<range.lowerBound]
                let trailing = Data(buf[range.upperBound...])
                self.dispatchHTTP(c, headerData: Data(headerData), trailing: trailing)
                return
            }
            if buf.count > Self.maxHeaderBytes || isComplete || error != nil {
                self.sendHTTPText(c, status: "400 Bad Request", body: "Bad Request")
                return
            }
            self.readHTTPHeader(c, buffer: buf)
        }
    }

    private func dispatchHTTP(_ c: NWConnection, headerData: Data, trailing: Data) {
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            sendHTTPText(c, status: "400 Bad Request", body: "Invalid headers")
            return
        }
        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            sendHTTPText(c, status: "400 Bad Request", body: "Missing request line")
            return
        }
        let parts = requestLine.split(separator: " ", maxSplits: 2).map(String.init)
        guard parts.count >= 2 else {
            sendHTTPText(c, status: "400 Bad Request", body: "Malformed request")
            return
        }
        let method = parts[0].uppercased()
        let target = parts[1]
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[k] = v
            }
        }
        let components = URLComponents(string: "http://localhost" + target)
        let path = components?.path ?? "/"
        let query = components?.queryItems ?? []
        let ip = clientIP(for: c)
        let queryPin = query.first { $0.name == "pin" }?.value
        let headerPin = headers["x-kryvanta-pin"] ?? headers["x-idesk-pin"]
        let cookiePin = Self.extractCookie(headers["cookie"], name: Self.pinCookieName)
        let cookieHeader = "Set-Cookie: \(Self.pinCookieName)=\(activePin); HttpOnly; SameSite=Strict; Path=/\r\n"

        if method == "GET", path == "/api/continuity/info" {
            DispatchQueue.main.async {
                let info: [String: Any] = [
                    "protocol": 1,
                    "app": "idesk",
                    "version": UpdateChecker.current,
                    "device": UIDevice.current.name,
                    "port": Int(Self.httpPort),
                    "https": false,
                    "capabilities": ["desktop", "drop", "clipboard", "webcodecs"],
                ]
                self.queue.async {
                    self.sendHTTPJSON(c, status: "200 OK", object: info)
                }
            }
            return
        }

        if method == "POST", path == "/api/auth" {
            if isLockedOut(ip) {
                sendHTTPJSON(c, status: "429 Too Many Requests", object: ["ok": false, "error": "locked"])
                return
            }
            var candidate = headerPin ?? queryPin
            if candidate == nil, !trailing.isEmpty,
               let obj = try? JSONSerialization.jsonObject(with: trailing) as? [String: Any],
               let bodyPin = obj["pin"] as? String {
                candidate = bodyPin
            }
            if verifyPin(candidate) {
                clearPinFailures(ip)
                sendHTTPData(c, status: "200 OK", contentType: "application/json; charset=utf-8",
                             data: Data("{\"ok\":true}".utf8), extraHeaders: cookieHeader)
            } else {
                let locked = recordPinFailure(ip)
                sendHTTPJSON(c, status: locked ? "429 Too Many Requests" : "401 Unauthorized",
                             object: ["ok": false, "error": locked ? "locked" : "invalid_pin"])
            }
            return
        }

        if method == "GET", (path == "/" || path == "/index.html") {
            if let qp = queryPin {
                if isLockedOut(ip) {
                    sendHTTPData(c, status: "429 Too Many Requests", contentType: "text/html; charset=utf-8",
                                 data: Data(Self.pinGatePage(error: "Too many failed attempts. Wait 60 seconds.").utf8))
                } else if verifyPin(qp) {
                    clearPinFailures(ip)
                    sendHTTPData(c, status: "200 OK", contentType: "text/html; charset=utf-8",
                                 data: Data(Self.page.utf8), extraHeaders: cookieHeader)
                } else {
                    let locked = recordPinFailure(ip)
                    sendHTTPData(c, status: locked ? "429 Too Many Requests" : "401 Unauthorized",
                                 contentType: "text/html; charset=utf-8",
                                 data: Data(Self.pinGatePage(error: locked ? "Too many failed attempts. Wait 60 seconds." : "Invalid PIN. Check the 6-digit PIN on your iPhone.").utf8))
                }
                return
            }
            if verifyPin(headerPin ?? cookiePin) {
                sendHTTPData(c, status: "200 OK", contentType: "text/html; charset=utf-8", data: Data(Self.page.utf8))
            } else {
                sendHTTPData(c, status: "200 OK", contentType: "text/html; charset=utf-8",
                             data: Data(Self.pinGatePage(error: nil).utf8))
            }
            return
        }

        if isLockedOut(ip) {
            sendHTTPJSON(c, status: "429 Too Many Requests", object: ["error": "Too many attempts"])
            return
        }
        let supplied = queryPin ?? headerPin ?? cookiePin
        guard verifyPin(supplied) else {
            if let supplied, !supplied.isEmpty, recordPinFailure(ip) {
                sendHTTPJSON(c, status: "429 Too Many Requests", object: ["error": "Too many attempts"])
            } else {
                sendHTTPJSON(c, status: "401 Unauthorized", object: ["error": "Unauthorized"])
            }
            return
        }
        clearPinFailures(ip)

        switch (method, path) {
        case ("GET", "/api/info"):
            let viewerCount = clients.count
            DispatchQueue.main.async {
                let info: [String: Any] = [
                    "app": "iDesk",
                    "version": UpdateChecker.current,
                    "desktopWidth": Int(self.desktopSize.width),
                    "desktopHeight": Int(self.desktopSize.height),
                    "viewers": viewerCount,
                    "videoCodecs": ["h264", "jpeg"],
                ]
                self.queue.async {
                    self.sendHTTPJSON(c, status: "200 OK", object: info)
                }
            }
        case ("GET", "/api/files"):
            let list: [[String: Any]] = FileStore.items(in: "")
                .filter { !$0.isFolder }
                .map { item in
                    [
                        "name": item.url.lastPathComponent,
                        "size": item.size,
                        "modified": Int64(item.date.timeIntervalSince1970 * 1000),
                    ]
                }
            sendHTTPJSON(c, status: "200 OK", object: ["files": list])
        case ("GET", "/api/download"):
            let rawName = query.first { $0.name == "name" }?.value
            handleDownload(c, rawName: rawName)
        case ("POST", "/api/upload"):
            let rawName = query.first { $0.name == "name" }?.value
            handleUpload(c, rawName: rawName, headers: headers, initialBody: trailing)
        case ("POST", "/api/continuity/drop"):
            let headerName = headers["x-file-name"]?.removingPercentEncoding ?? headers["x-file-name"]
            let rawName = headerName ?? query.first { $0.name == "name" }?.value
            handleUpload(c, rawName: rawName, headers: headers, initialBody: trailing)
        case ("POST", "/api/continuity/clipboard"):
            handleContinuityClipboard(c, headers: headers, initialBody: trailing)
        default:
            sendHTTPJSON(c, status: "404 Not Found", object: ["error": "Not found"])
        }
    }

    private func handleContinuityClipboard(_ c: NWConnection, headers: [String: String], initialBody: Data) {
        let contentLength = Int(headers["content-length"] ?? "") ?? initialBody.count
        let capped = min(max(0, contentLength), 64 * 1024)
        func finish(with body: Data) {
            guard let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                  let text = obj["text"] as? String, !text.isEmpty else {
                sendHTTPJSON(c, status: "400 Bad Request", object: ["ok": false, "error": "empty clipboard"])
                return
            }
            DispatchQueue.main.async {
                ClipboardHistory.shared.copy(text)
                UIPasteboard.general.string = text
                DesktopModel.shared.showToast(String(localized: "Clipboard synced via Continuity."))
            }
            sendHTTPJSON(c, status: "200 OK", object: ["ok": true])
        }
        if initialBody.count >= capped {
            finish(with: initialBody.prefix(capped))
            return
        }
        let need = capped - initialBody.count
        c.receive(minimumIncompleteLength: need, maximumLength: need) { [weak self] data, _, _, _ in
            guard self != nil else { c.cancel(); return }
            var combined = initialBody
            if let data { combined.append(data) }
            finish(with: combined)
        }
    }

    private func handleDownload(_ c: NWConnection, rawName: String?) {
        guard let rawName, let clean = FileStore.cleanName(rawName),
              let url = FileStore.resolve(clean), !FileStore.isFolder(url),
              FileManager.default.fileExists(atPath: url.path),
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attrs[.size] as? NSNumber)?.int64Value,
              let handle = try? FileHandle(forReadingFrom: url) else {
            sendHTTPJSON(c, status: "404 Not Found", object: ["error": "File not found"])
            return
        }
        let asciiName = clean.map { $0.isASCII && $0 != "\"" && $0 != "\\" ? $0 : "_" }
        let encodedName = clean.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "download"
        let head = "HTTP/1.1 200 OK\r\n"
            + "Content-Type: application/octet-stream\r\n"
            + "Content-Length: \(size)\r\n"
            + "Content-Disposition: attachment; filename=\"\(String(asciiName))\"; filename*=UTF-8''\(encodedName)\r\n"
            + "Cache-Control: no-store\r\n"
            + "Connection: close\r\n\r\n"
        c.send(content: Data(head.utf8), completion: .contentProcessed { [weak self] error in
            if error != nil {
                try? handle.close()
                c.cancel()
                return
            }
            self?.streamDownloadChunk(c, handle: handle)
        })
    }

    private func streamDownloadChunk(_ c: NWConnection, handle: FileHandle) {
        let chunk = (try? handle.read(upToCount: 65536)) ?? Data()
        if chunk.isEmpty {
            try? handle.close()
            c.cancel()
            return
        }
        c.send(content: chunk, completion: .contentProcessed { [weak self] error in
            if error != nil {
                try? handle.close()
                c.cancel()
                return
            }
            self?.streamDownloadChunk(c, handle: handle)
        })
    }

    private func handleUpload(_ c: NWConnection, rawName: String?, headers: [String: String], initialBody: Data) {
        guard let lenStr = headers["content-length"], let contentLength = Int64(lenStr), contentLength >= 0 else {
            sendHTTPJSON(c, status: "411 Length Required", object: ["error": "Content-Length required"])
            return
        }
        guard contentLength <= Self.maxUploadBytes else {
            sendHTTPJSON(c, status: "413 Payload Too Large", object: ["error": "File exceeds 256 MB limit"])
            return
        }
        let clean = Self.sanitizeUploadName(rawName)
        let tempURL = FileStore.downloads.appendingPathComponent(".idesk-upload-\(UUID().uuidString).part")
        FileManager.default.createFile(atPath: tempURL.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: tempURL) else {
            try? FileManager.default.removeItem(at: tempURL)
            sendHTTPJSON(c, status: "500 Internal Server Error", object: ["error": "Cannot create file"])
            return
        }

        var remaining = contentLength
        if !initialBody.isEmpty && remaining > 0 {
            let take = Int(min(Int64(initialBody.count), remaining))
            do {
                try handle.write(contentsOf: initialBody.prefix(take))
                remaining -= Int64(take)
            } catch {
                try? handle.close()
                try? FileManager.default.removeItem(at: tempURL)
                sendHTTPJSON(c, status: "500 Internal Server Error", object: ["error": "Write failed"])
                return
            }
        }
        if remaining == 0 {
            finishUpload(c, handle: handle, tempURL: tempURL, cleanName: clean, totalSize: contentLength)
            return
        }
        readUploadChunk(c, handle: handle, tempURL: tempURL, cleanName: clean, totalSize: contentLength, remaining: remaining)
    }

    private func readUploadChunk(_ c: NWConnection, handle: FileHandle, tempURL: URL,
                                 cleanName: String, totalSize: Int64, remaining: Int64) {
        let want = Int(min(65536, remaining))
        c.receive(minimumIncompleteLength: 1, maximumLength: want) { [weak self] data, _, isComplete, error in
            guard let self else {
                try? handle.close()
                try? FileManager.default.removeItem(at: tempURL)
                c.cancel()
                return
            }
            var left = remaining
            if let data, !data.isEmpty {
                let take = Int(min(Int64(data.count), left))
                do {
                    try handle.write(contentsOf: data.prefix(take))
                    left -= Int64(take)
                } catch {
                    try? handle.close()
                    try? FileManager.default.removeItem(at: tempURL)
                    self.sendHTTPJSON(c, status: "500 Internal Server Error", object: ["error": "Write failed"])
                    return
                }
            }
            if left == 0 {
                self.finishUpload(c, handle: handle, tempURL: tempURL, cleanName: cleanName, totalSize: totalSize)
                return
            }
            if isComplete || error != nil {
                try? handle.close()
                try? FileManager.default.removeItem(at: tempURL)
                self.sendHTTPJSON(c, status: "400 Bad Request", object: ["error": "Incomplete upload"])
                return
            }
            self.readUploadChunk(c, handle: handle, tempURL: tempURL, cleanName: cleanName, totalSize: totalSize, remaining: left)
        }
    }

    private func finishUpload(_ c: NWConnection, handle: FileHandle, tempURL: URL, cleanName: String, totalSize: Int64) {
        try? handle.close()
        let dest = FileStore.uniqueURL(in: FileStore.downloads, name: cleanName)
        do {
            try FileManager.default.moveItem(at: tempURL, to: dest)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            sendHTTPJSON(c, status: "500 Internal Server Error", object: ["error": "Failed to save file"])
            return
        }
        let savedName = dest.lastPathComponent
        DispatchQueue.main.async {
            DesktopModel.shared.refreshFilesPages()
            DesktopModel.shared.showToast(String(localized: "Received \(savedName)"))
        }
        sendHTTPJSON(c, status: "200 OK", object: ["ok": true, "name": savedName, "size": totalSize])
    }

    private static func sanitizeUploadName(_ rawName: String?) -> String {
        guard let rawName else { return "upload.bin" }
        let normalized = rawName.replacingOccurrences(of: "\\", with: "-")
        return FileStore.cleanName(normalized) ?? "upload.bin"
    }

    private func sendHTTPJSON(_ c: NWConnection, status: String, object: [String: Any]) {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        sendHTTPData(c, status: status, contentType: "application/json; charset=utf-8", data: data)
    }

    private func sendHTTPText(_ c: NWConnection, status: String, body: String) {
        sendHTTPData(c, status: status, contentType: "text/plain; charset=utf-8", data: Data(body.utf8))
    }

    private func sendHTTPData(_ c: NWConnection, status: String, contentType: String, data: Data, extraHeaders: String = "") {
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(data.count)\r\n"
            + extraHeaders
            + "Cache-Control: no-store\r\nConnection: close\r\n\r\n"
        c.send(content: Data(head.utf8) + data, completion: .contentProcessed { _ in c.cancel() })
    }

    private static func pinGatePage(error: String?) -> String {
        let errText = error ?? ""
        return """
        <!doctype html>
        <html lang="en"><head>
        <meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>iDesk - Enter PIN</title>
        <style>
        :root{color-scheme:dark}
        body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:#0b0d12;color:#f5f7fb;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",system-ui,sans-serif}
        .card{width:min(360px,calc(100vw - 32px));padding:28px 24px;border-radius:16px;background:#141821;border:1px solid #262c3a;box-shadow:0 20px 50px rgba(0,0,0,.5);text-align:center}
        h1{margin:0 0 8px;font-size:20px;font-weight:600}
        p{margin:0 0 18px;color:#9aa4b6;font-size:13.5px;line-height:1.45}
        input{width:100%;box-sizing:border-box;padding:12px 14px;border-radius:10px;border:1px solid #30384a;background:#0c0f16;color:#fff;font-size:22px;letter-spacing:6px;text-align:center;font-family:monospace}
        button{width:100%;margin-top:14px;padding:12px;border:0;border-radius:10px;background:#0a84ff;color:#fff;font-size:15px;font-weight:600;cursor:pointer}
        button:disabled{opacity:.6;cursor:default}
        .err{min-height:18px;margin:12px 0 0;color:#ff6b6b;font-size:13px}
        </style></head><body>
        <form class="card" id="f">
          <h1>iDesk</h1>
          <p>Enter the 6-digit pairing PIN shown on your iPhone.</p>
          <input id="pin" type="password" inputmode="numeric" pattern="[0-9]*" maxlength="6" autocomplete="one-time-code" placeholder="000000" autofocus required>
          <button id="btn" type="submit">Connect</button>
          <p id="err" class="err">\(errText)</p>
        </form>
        <script>
        const f=document.getElementById('f'),i=document.getElementById('pin'),e=document.getElementById('err'),b=document.getElementById('btn');
        f.addEventListener('submit',async ev=>{
          ev.preventDefault();e.textContent='';b.disabled=true;
          try{
            const r=await fetch('/api/auth',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({pin:i.value.trim()})});
            if(r.ok){location.replace('/');return;}
            e.textContent=r.status===429?'Too many failed attempts. Wait 60 seconds.':'Invalid PIN. Check your iPhone.';
          }catch(_){e.textContent='Connection error. Please try again.';}
          finally{b.disabled=false;i.select();}
        });
        </script></body></html>
        """
    }

    // MARK: Viewers

    private func accept(_ c: NWConnection) {
        let client = Client(c)
        let id = ObjectIdentifier(client)
        c.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.drop(id)
            default: break
            }
        }
        clients[id] = client
        let n = clients.count
        DispatchQueue.main.async {
            self.viewers = n
            DesktopModel.shared.cursor.drawnByViewer = true
            self.send(["t": "cursor", "s": Self.css(DesktopModel.shared.cursor.style)], to: client)
        }
        c.start(queue: queue)
        receive(from: client, id: id)
    }

    private func drop(_ id: ObjectIdentifier) {
        clients[id] = nil
        let n = clients.count
        DispatchQueue.main.async {
            self.viewers = n
            if n == 0 { DesktopModel.shared.cursor.drawnByViewer = false }
        }
    }

    private func receive(from client: Client, id: ObjectIdentifier) {
        client.connection.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if let data, let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let kind = (event["t"] as? String) ?? (event["type"] as? String)
                switch kind {
                case "hello":
                    let codec = (event["codec"] as? String)?.lowercased() ?? "jpeg"
                    client.wantsH264 = codec == "webcodecs" || codec == "mse" || codec == "h264"
                    client.needsKeyframe = true
                    self.updateTargetFrameRate()
                case "keyframe":
                    client.needsKeyframe = true
                case "ack":
                    if !client.sent.isEmpty {
                        let rt = CACurrentMediaTime() - client.sent.removeFirst()
                        client.roundTrip = client.roundTrip * 0.8 + rt * 0.2
                    }
                case "size":
                    let w = event["w"] as? Double ?? 0, h = event["h"] as? Double ?? 0, r = event["r"] as? Double ?? 1
                    client.needsKeyframe = true
                    DispatchQueue.main.async { self.fit(width: w, height: h, pixelRatio: r) }
                case "clip":
                    if let text = event["text"] as? String, !text.isEmpty {
                        DispatchQueue.main.async {
                            ClipboardHistory.shared.setFromRemote(text)
                            DesktopModel.shared.showToast(String(localized: "Clipboard synced from laptop"))
                        }
                    }
                default:
                    DispatchQueue.main.async { RemoteInput.handle(event) }
                }
            }
            if error == nil { self.receive(from: client, id: id) } else { self.drop(id) }
        }
    }

    /// The browser window's shape (CSS pixels): the desktop takes it, so it fills the window.
    private func fit(width: Double, height: Double, pixelRatio: Double) {
        guard width > 200, height > 200 else { return }
        let h = min(900, max(720, height.rounded()))
        let w = min(1920, max(960, (h * width / height / 2).rounded() * 2))
        let size = CGSize(width: w, height: h)
        if size != desktopSize { desktopSize = size }
        // As many pixels as the laptop shows (its window in device pixels), at most 2× and about 4 million.
        let wanted = min(2, max(1, pixelRatio * height / h))
        frameScale = CGFloat(min(wanted, (4_000_000 / (w * h)).squareRoot()))
    }

    private func send(_ object: [String: Any], to client: Client) {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        let context = NWConnection.ContentContext(identifier: "text", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        client.connection.send(content: data, contentContext: context, isComplete: true, completion: .idempotent)
    }

    private func broadcast(_ object: [String: Any]) {
        queue.async { self.clients.values.forEach { self.send(object, to: $0) } }
    }

    private static func css(_ style: CursorStyle) -> String {
        switch style {
        case .arrow: return "default"
        case .pointer: return "pointer"
        case .text: return "text"
        case .grab: return "grabbing"
        case .resizeH: return "ew-resize"
        case .resizeV: return "ns-resize"
        case .resizeNWSE: return "nwse-resize"
        case .resizeNESW: return "nesw-resize"
        case .crosshair: return "crosshair"
        }
    }

    private func updateTargetFrameRate() {
        let wantsH264 = clients.values.contains { $0.wantsH264 }
        let userFps = Float(targetFPS <= 30 ? 30 : 60)
        let chosen = ExternalDisplay.preferredRefreshRate
        DispatchQueue.main.async { [weak self] in
            if chosen > 0 {
                let cap = min(Float(min(ExternalDisplay.maxRefreshRate, chosen)), userFps)
                let capped = wantsH264 ? cap : min(cap, 30)
                self?.link?.preferredFrameRateRange = CAFrameRateRange(minimum: min(24, capped), maximum: capped, preferred: capped)
            } else {
                let capped = wantsH264 ? userFps : min(userFps, 30)
                self?.link?.preferredFrameRateRange = CAFrameRateRange(minimum: min(24, capped), maximum: capped, preferred: capped)
            }
        }
    }

    // MARK: Frames

    private var encoding = false

    /// Captures one desktop frame on the main thread and sends hardware H.264 to capable browsers
    /// (up to 60 fps) or adaptive JPEG to fallback clients.
    private func frame() {
        guard viewers > 0, !encoding, let view = ExternalSceneDelegate.desktopView,
              view.bounds.width > 0, view.bounds.height > 0 else { return }
        encoding = true
        let viewSize = view.bounds.size
        let quality = streamQuality
        let fps = targetFPS <= 30 ? 30 : 60
        let h264Size = H264Encoder.targetSize(for: viewSize, scale: frameScale, maxWidth: quality.maxWidth, maxHeight: quality.maxHeight)
        queue.async { [weak self] in
            guard let self else { return }
            let needH264 = self.clients.values.contains { $0.wantsH264 }
            let needJPEG = self.clients.values.contains { !$0.wantsH264 && $0.sent.count < 2 }
            var pixelBuffer: CVPixelBuffer?
            if needH264 {
                if self.h264 == nil || self.h264?.width != Int(h264Size.width) || self.h264?.height != Int(h264Size.height) {
                    self.h264?.invalidate()
                    self.h264 = H264Encoder(width: Int(h264Size.width), height: Int(h264Size.height), bitRate: quality.bitRate, frameRate: fps)
                }
                pixelBuffer = self.h264?.makePixelBuffer()
            }
            let wantJPEG = needJPEG || (needH264 && pixelBuffer == nil)
            if pixelBuffer == nil && !wantJPEG {
                DispatchQueue.main.async { self.encoding = false }
                return
            }

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard let currentView = ExternalSceneDelegate.desktopView,
                      currentView.bounds.width > 0, currentView.bounds.height > 0 else {
                    self.encoding = false
                    return
                }
                let currentSize = currentView.bounds.size
                if let pb = pixelBuffer {
                    autoreleasepool {
                        CVPixelBufferLockBaseAddress(pb, [])
                        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
                        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
                        if let base = CVPixelBufferGetBaseAddress(pb),
                           let ctx = CGContext(data: base, width: w, height: h, bitsPerComponent: 8,
                                               bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                                               space: CGColorSpaceCreateDeviceRGB(),
                                               bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                            ctx.translateBy(x: 0, y: CGFloat(h))
                            ctx.scaleBy(x: CGFloat(w) / currentSize.width, y: -CGFloat(h) / currentSize.height)
                            UIGraphicsPushContext(ctx)
                            currentView.drawHierarchy(in: CGRect(origin: .zero, size: currentSize), afterScreenUpdates: false)
                            UIGraphicsPopContext()
                        }
                    }
                }
                var jpegImage: UIImage?
                if wantJPEG {
                    if let pb = pixelBuffer {
                        let ci = CIImage(cvPixelBuffer: pb)
                        if let cg = self.ciContext.createCGImage(ci, from: ci.extent) {
                            jpegImage = UIImage(cgImage: cg)
                        }
                    } else {
                        let format = UIGraphicsImageRendererFormat()
                        format.scale = self.frameScale
                        jpegImage = autoreleasepool {
                            UIGraphicsImageRenderer(size: currentSize, format: format).image { _ in
                                currentView.drawHierarchy(in: CGRect(origin: .zero, size: currentSize), afterScreenUpdates: false)
                            }
                        }
                    }
                }

                let ptsUs = Int64(max(0, (CACurrentMediaTime() - self.streamStartTime) * 1_000_000))
                self.queue.async {
                    if let pb = pixelBuffer, let encoder = self.h264 {
                        let h264Clients = self.clients.values.filter { $0.wantsH264 }
                        let forceKey = h264Clients.contains { $0.needsKeyframe }
                        if !h264Clients.isEmpty {
                            let encoded = encoder.encode(pixelBuffer: pb, ptsUs: ptsUs, forceKey: forceKey)
                            if let packet = encoded {
                                let context = NWConnection.ContentContext(identifier: "h264",
                                                                          metadata: [NWProtocolWebSocket.Metadata(opcode: .binary)])
                                for client in h264Clients {
                                    if client.needsKeyframe && !packet.isKey { continue }
                                    if client.inFlightH264 >= 3 && !packet.isKey {
                                        client.needsKeyframe = true
                                        continue
                                    }
                                    client.needsKeyframe = false
                                    client.inFlightH264 += 1
                                    client.connection.send(content: packet.data, contentContext: context, isComplete: true,
                                                           completion: .contentProcessed { [weak self, weak client] _ in
                                        self?.queue.async {
                                            guard let client else { return }
                                            client.inFlightH264 = max(0, client.inFlightH264 - 1)
                                        }
                                    })
                                }
                            }
                        }
                    }

                    if let image = jpegImage {
                        let fallbackNeeded = (pixelBuffer == nil) || (self.h264 == nil)
                        let waiting = self.clients.values.filter { ($0.wantsH264 ? fallbackNeeded : true) && $0.sent.count < 2 }
                        let slowest = waiting.map(\.roundTrip).max() ?? 0.05
                        let quality: CGFloat = slowest > 0.25 ? 0.55 : slowest > 0.12 ? 0.68 : 0.8
                        if !waiting.isEmpty, let jpeg = image.jpegData(compressionQuality: quality) {
                            let context = NWConnection.ContentContext(identifier: "frame",
                                                                      metadata: [NWProtocolWebSocket.Metadata(opcode: .binary)])
                            let now = CACurrentMediaTime()
                            for client in waiting {
                                client.sent.append(now)
                                client.connection.send(content: jpeg, contentContext: context, isComplete: true, completion: .idempotent)
                            }
                        }
                    }
                    DispatchQueue.main.async { self.encoding = false }
                }
            }
        }
    }

    // MARK: Hardware H.264 encoder

    private final class H264Encoder {
        struct Packet {
            let data: Data
            let isKey: Bool
        }

        let width: Int
        let height: Int
        private var session: VTCompressionSession?

        static func targetSize(for viewSize: CGSize, scale: CGFloat, maxWidth: CGFloat = 1920, maxHeight: CGFloat = 1080) -> CGSize {
            let rawW = max(2, viewSize.width * scale)
            let rawH = max(2, viewSize.height * scale)
            let k = min(1.0, min(maxWidth / rawW, maxHeight / rawH))
            let w = max(2, Int((rawW * k / 2).rounded()) * 2)
            let h = max(2, Int((rawH * k / 2).rounded()) * 2)
            return CGSize(width: w, height: h)
        }

        init?(width: Int, height: Int, bitRate: Int = 6_000_000, frameRate: Int = 60) {
            self.width = width
            self.height = height
            var created: VTCompressionSession?
            let poolAttrs: [CFString: Any] = [
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey: width,
                kCVPixelBufferHeightKey: height,
                kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
            ]
            let status = VTCompressionSessionCreate(
                allocator: nil,
                width: Int32(width),
                height: Int32(height),
                codecType: kCMVideoCodecType_H264,
                encoderSpecification: nil,
                imageBufferAttributes: poolAttrs as CFDictionary,
                compressedDataAllocator: nil,
                outputCallback: nil,
                refcon: nil,
                compressionSessionOut: &created
            )
            guard status == noErr, let s = created else { return nil }
            let effectiveBitrate = (width * height > 1_000_000) ? bitRate : min(bitRate, 4_500_000)
            let fps = max(15, min(60, frameRate))
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_Baseline_AutoLevel)
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: (fps * 2) as CFNumber)
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, value: 2.0 as CFNumber)
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: fps as CFNumber)
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_AverageBitRate, value: effectiveBitrate as CFNumber)
            VTCompressionSessionPrepareToEncodeFrames(s)
            self.session = s
        }

        func makePixelBuffer() -> CVPixelBuffer? {
            guard let session, let pool = VTCompressionSessionGetPixelBufferPool(session) else { return nil }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            return buffer
        }

        private final class EncodeBox {
            let lock = NSLock()
            var packet: Packet?
        }

        func encode(pixelBuffer: CVPixelBuffer, ptsUs: Int64, forceKey: Bool) -> Packet? {
            guard let session else { return nil }
            let props: CFDictionary? = forceKey
                ? ([kVTEncodeFrameOptionKey_ForceKeyFrame: kCFBooleanTrue] as CFDictionary)
                : nil
            let box = EncodeBox()
            let pts = CMTime(value: ptsUs, timescale: 1_000_000)
            let sem = DispatchSemaphore(value: 0)
            let status = VTCompressionSessionEncodeFrame(
                session,
                imageBuffer: pixelBuffer,
                presentationTimeStamp: pts,
                duration: .invalid,
                frameProperties: props,
                infoFlagsOut: nil
            ) { encodeStatus, _, sampleBuffer in
                defer { sem.signal() }
                guard encodeStatus == noErr, let sb = sampleBuffer else { return }
                let pkt = Self.annexBPacket(from: sb, ptsUs: ptsUs)
                box.lock.lock()
                box.packet = pkt
                box.lock.unlock()
            }
            if status == noErr {
                _ = sem.wait(timeout: .now() + 0.1)
            }
            box.lock.lock()
            let result = box.packet
            box.lock.unlock()
            return result
        }

        func invalidate() {
            if let session {
                VTCompressionSessionInvalidate(session)
                self.session = nil
            }
        }

        deinit { invalidate() }

        private static func annexBPacket(from sampleBuffer: CMSampleBuffer, ptsUs: Int64) -> Packet? {
            guard let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return nil }
            let totalLen = CMBlockBufferGetDataLength(dataBuffer)
            guard totalLen > 4 else { return nil }
            var copiedData: Data?
            var contiguousLen = 0
            var dataPtr: UnsafeMutablePointer<CChar>?
            if CMBlockBufferGetDataPointer(dataBuffer, atOffset: 0, lengthAtOffsetOut: &contiguousLen,
                                           totalLengthOut: nil, dataPointerOut: &dataPtr) != noErr ||
               dataPtr == nil || contiguousLen < totalLen {
                var buf = Data(count: totalLen)
                let copyStatus = buf.withUnsafeMutableBytes { raw -> OSStatus in
                    guard let base = raw.baseAddress else { return kCMBlockBufferBadLengthParameterErr }
                    return CMBlockBufferCopyDataBytes(dataBuffer, atOffset: 0, dataLength: totalLen, destination: base)
                }
                guard copyStatus == noErr else { return nil }
                copiedData = buf
            }

            var isKey = true
            if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[CFString: Any]],
               let first = attachments.first,
               let notSync = first[kCMSampleAttachmentKey_NotSync] as? Bool {
                isKey = !notSync
            }

            // Binary packet header: byte 0 = 0x48 ('H'), byte 1 = flags (1 = keyframe), bytes 2..9 = Int64 BE ptsUs
            var out = Data(capacity: 10 + totalLen + 64)
            out.append(0x48)
            out.append(isKey ? 1 : 0)
            var tsBE = ptsUs.bigEndian
            withUnsafeBytes(of: &tsBE) { out.append(contentsOf: $0) }

            let startCode: [UInt8] = [0, 0, 0, 1]
            if isKey, let desc = CMSampleBufferGetFormatDescription(sampleBuffer) {
                var paramCount = 0
                CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                    desc, parameterSetIndex: 0, parameterSetPointerOut: nil,
                    parameterSetSizeOut: nil, parameterSetCountOut: &paramCount, nalUnitHeaderLengthOut: nil
                )
                for idx in 0..<paramCount {
                    var pPtr: UnsafePointer<UInt8>?
                    var pSize = 0
                    if CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                        desc, parameterSetIndex: idx, parameterSetPointerOut: &pPtr,
                        parameterSetSizeOut: &pSize, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil
                    ) == noErr, let pPtr, pSize > 0 {
                        out.append(contentsOf: startCode)
                        out.append(pPtr, count: pSize)
                    }
                }
            }

            let extract: (UnsafeRawBufferPointer) -> Packet? = { raw in
                var offset = 0
                while offset + 4 <= totalLen {
                    let nalLen = (Int(raw[offset]) << 24)
                        | (Int(raw[offset + 1]) << 16)
                        | (Int(raw[offset + 2]) << 8)
                        | Int(raw[offset + 3])
                    offset += 4
                    guard nalLen > 0, offset + nalLen <= totalLen else { break }
                    out.append(contentsOf: startCode)
                    if let sliceBase = raw.baseAddress?.advanced(by: offset).assumingMemoryBound(to: UInt8.self) {
                        out.append(sliceBase, count: nalLen)
                    }
                    offset += nalLen
                }
                return out.count > 10 ? Packet(data: out, isKey: isKey) : nil
            }
            if let copiedData {
                return copiedData.withUnsafeBytes { extract($0) }
            }
            return extract(UnsafeRawBufferPointer(start: dataPtr, count: totalLen))
        }
    }

    // MARK: Wi-Fi address

    /// The iPhone's IPv4 address on Wi-Fi (en0), or on a hotspot/USB connection when there is no Wi-Fi.
    static func wifiAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var found: [String: String] = [:]
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = p.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: ifa.ifa_name)
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                found[name] = String(cString: host)
            }
        }
        return found["en0"] ?? found["bridge100"] ?? found.first { $0.key.hasPrefix("en") }?.value
    }

    // MARK: Page

    private static let page = #"""
    <!doctype html><html><head><meta charset="utf-8"><title>iDesk</title>
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <style>
    :root{--bg:#090A0D;--panel:rgba(18,20,26,.88);--border:rgba(255,255,255,.14);--text:#ffffff;--muted:#9EA6B8;--accent:#0a84ff;--accent-bright:#409cff}
    html,body{margin:0;height:100%;background:var(--bg);overflow:hidden;font:14px -apple-system,BlinkMacSystemFont,Segoe UI,sans-serif;color:var(--text)}
    canvas,video{position:fixed;inset:0;margin:auto;max-width:100vw;max-height:100vh;width:100vw;height:100vh;object-fit:contain;outline:none;cursor:default;touch-action:none;image-rendering:auto}
    #v{display:none}
    #msg{position:fixed;left:50%;top:50%;transform:translate(-50%,-50%);text-align:center;line-height:1.6;color:var(--muted);z-index:20}
    #hud{position:fixed;top:12px;right:12px;z-index:40;display:flex;align-items:center;gap:6px;padding:6px 8px;border-radius:999px;background:var(--panel);border:1px solid var(--border);backdrop-filter:blur(18px);-webkit-backdrop-filter:blur(18px);box-shadow:0 8px 28px rgba(0,0,0,.45)}
    .dot{width:8px;height:8px;border-radius:50%;background:#ff9f0a;margin:0 4px}
    .dot.on{background:#30d158}
    .hbtn{background:rgba(255,255,255,.08);color:var(--text);border:1px solid transparent;border-radius:999px;padding:5px 11px;font:500 12px/1.2 -apple-system,sans-serif;cursor:pointer}
    .hbtn:hover{background:rgba(255,255,255,.16)}
    .hbtn.on{background:var(--accent);color:#fff}
    .pop{position:fixed;top:56px;right:12px;width:320px;max-width:calc(100vw - 24px);background:var(--panel);border:1px solid var(--border);border-radius:14px;padding:12px;z-index:45;backdrop-filter:blur(22px);-webkit-backdrop-filter:blur(22px);box-shadow:0 16px 40px rgba(0,0,0,.6);display:none}
    .pop.open{display:block}
    .pop-head{display:flex;align-items:center;justify-content:space-between;margin-bottom:8px;font-weight:600;font-size:13px}
    .pop textarea{width:100%;box-sizing:border-box;height:96px;resize:vertical;border-radius:9px;border:1px solid var(--border);background:rgba(0,0,0,.38);color:var(--text);padding:8px;font:13px/1.4 -apple-system,sans-serif;outline:none}
    .row{display:flex;gap:8px;margin-top:8px;align-items:center}
    .btn{background:rgba(255,255,255,.1);color:var(--text);border:none;border-radius:8px;padding:6px 12px;font:500 12px -apple-system,sans-serif;cursor:pointer;text-decoration:none;display:inline-flex;align-items:center;justify-content:center}
    .btn:hover{background:rgba(255,255,255,.18)}
    .btn.primary{background:var(--accent);color:#fff}
    #filesDrawer{position:fixed;top:0;right:0;bottom:0;width:340px;max-width:100vw;background:var(--panel);border-left:1px solid var(--border);z-index:45;backdrop-filter:blur(24px);-webkit-backdrop-filter:blur(24px);box-shadow:-12px 0 36px rgba(0,0,0,.55);display:none;flex-direction:column;padding:14px;box-sizing:border-box}
    #filesDrawer.open{display:flex}
    #fileList{flex:1;overflow-y:auto;margin-top:10px;display:flex;flex-direction:column;gap:6px}
    .fitem{display:flex;align-items:center;justify-content:space-between;gap:8px;padding:8px 10px;border-radius:10px;background:rgba(255,255,255,.06);border:1px solid rgba(255,255,255,.06)}
    .fmeta{min-width:0;flex:1}
    .fname{font-size:13px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
    .fsize{font-size:11px;color:var(--muted);margin-top:2px}
    #uploadWrap{display:none;margin-top:8px}
    #uploadWrap.show{display:block}
    .pbar{height:5px;border-radius:999px;background:rgba(255,255,255,.12);overflow:hidden;margin-top:4px}
    #uploadBar{height:100%;width:0;background:var(--accent);transition:width .1s}
    #dropOverlay{position:fixed;inset:0;z-index:60;background:rgba(10,132,255,.22);border:3px dashed var(--accent);display:none;align-items:center;justify-content:center;font-size:20px;font-weight:600;color:#fff;backdrop-filter:blur(4px);pointer-events:none}
    #dropOverlay.show{display:flex}
    #toast{position:fixed;left:50%;bottom:24px;transform:translateX(-50%);background:rgba(28,28,32,.92);color:#fff;border:1px solid var(--border);padding:8px 14px;border-radius:999px;font-size:13px;z-index:70;opacity:0;transition:opacity .25s;pointer-events:none}
    #toast.show{opacity:1}
    </style></head><body>
    <canvas id="c" width="1280" height="720"></canvas>
    <video id="v" muted autoplay playsinline disablepictureinpicture></video>
    <div id="msg"></div>
    <div id="hud">
      <span id="dot" class="dot"></span>
      <button id="bCodec" class="hbtn" type="button">H.264</button>
      <button id="bLock" class="hbtn" type="button">Lock</button>
      <button id="bClip" class="hbtn" type="button">Clip</button>
      <button id="bFiles" class="hbtn" type="button">Files</button>
      <button id="bFull" class="hbtn" type="button"></button>
      <button id="bLang" class="hbtn" type="button">EN</button>
    </div>
    <div id="clipPop" class="pop">
      <div class="pop-head">
        <span id="clipTitle">Clipboard</span>
        <button id="clipClose" class="btn" type="button">x</button>
      </div>
      <textarea id="clipText" placeholder=""></textarea>
      <div class="row">
        <button id="clipSend" class="btn primary" type="button"></button>
        <button id="clipCopy" class="btn" type="button"></button>
      </div>
    </div>
    <div id="filesDrawer">
      <div class="pop-head">
        <span id="filesTitle">Files</span>
        <div style="display:flex;gap:6px">
          <button id="bUpload" class="btn primary" type="button"></button>
          <button id="bRefresh" class="btn" type="button"></button>
          <button id="filesClose" class="btn" type="button">x</button>
        </div>
      </div>
      <input id="fileInput" type="file" multiple hidden>
      <div id="uploadWrap">
        <div id="uploadLabel" style="font-size:12px;color:var(--muted)"></div>
        <div class="pbar"><div id="uploadBar"></div></div>
      </div>
      <div id="fileList"></div>
    </div>
    <div id="dropOverlay"></div>
    <div id="toast"></div>
    <textarea id="kb" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false"
      style="position:fixed;left:-1000px;top:0;width:10px;height:10px;opacity:0"></textarea>
    <script>
    if (new URLSearchParams(location.search).has('pin')) {
      const clean = new URL(location.href);
      clean.searchParams.delete('pin');
      history.replaceState(null, '', clean.pathname + clean.search + clean.hash);
    }
    const I18N = {
      en: {
        connecting: 'Connecting to iDesk on iPhone...',
        lost: 'Disconnected. Open iDesk on your iPhone, reconnecting...',
        clip: 'Clip', files: 'Files', search: 'Spotlight', full: 'Fullscreen', exitFull: 'Exit Full',
        clipTitle: 'Shared Clipboard', clipPh: 'Type or paste text to send to iPhone...',
        sendClip: 'Send to iPhone', copy: 'Copy', copied: 'Copied', sentClip: 'Sent to iPhone clipboard',
        receivedClip: 'Clipboard updated from iPhone', filesTitle: 'iDesk Files', upload: 'Upload',
        refresh: 'Refresh', download: 'Save', emptyFiles: 'No files in Downloads yet. Drop files here to upload.',
        dropHint: 'Drop files anywhere to upload to iDesk Files', uploading: 'Uploading',
        uploaded: 'Uploaded', uploadErr: 'Upload failed',
        codecTip: 'Switch stream mode (H.264 / JPEG)'
      },
      vi: {
        connecting: 'Đang kết nối với iDesk trên iPhone...',
        lost: 'Mất kết nối. Mở iDesk trên iPhone, đang thử lại...',
        clip: 'Clipboard', files: 'Tệp', search: 'Spotlight', full: 'Toàn màn hình', exitFull: 'Thoát',
        clipTitle: 'Clipboard dùng chung', clipPh: 'Nhập hoặc dán văn bản để gửi sang iPhone...',
        sendClip: 'Gửi sang iPhone', copy: 'Sao chép', copied: 'Đã sao chép', sentClip: 'Đã gửi clipboard sang iPhone',
        receivedClip: 'Đã nhận clipboard từ iPhone', filesTitle: 'Tệp trong iDesk', upload: 'Tải lên',
        refresh: 'Làm mới', download: 'Tải về', emptyFiles: 'Chưa có tệp nào trong Downloads. Kéo thả tệp vào đây để tải lên.',
        dropHint: 'Thả tệp vào bất kỳ đâu để gửi vào iDesk Files', uploading: 'Đang tải lên',
        uploaded: 'Đã tải lên', uploadErr: 'Tải lên thất bại',
        codecTip: 'Đổi chuẩn truyền hình ảnh (H.264 / JPEG)'
      },
      zh: {
        connecting: '正在连接到 iPhone 上的 iDesk...',
        lost: '连接已断开。请在 iPhone 上打开 iDesk，正在重连...',
        clip: '剪贴板', files: '文件', search: '聚焦搜索', full: '全屏', exitFull: '退出全屏',
        clipTitle: '共享剪贴板', clipPh: '输入或粘贴要发送到 iPhone 的文本...',
        sendClip: '发送到 iPhone', copy: '复制', copied: '已复制', sentClip: '已发送到 iPhone 剪贴板',
        receivedClip: '已从 iPhone 更新剪贴板', filesTitle: 'iDesk 文件', upload: '上传',
        refresh: '刷新', download: '保存', emptyFiles: '下载文件夹中暂无文件。将文件拖放到此处即可上传。',
        dropHint: '将文件拖放到任意位置即可上传到 iDesk 文件', uploading: '正在上传',
        uploaded: '已上传', uploadErr: '上传失败',
        codecTip: '切换画面传输模式（H.264 / JPEG）'
      }
    };
    const MsePlayer = (() => {
      class MsePlayer {
        constructor(video, onError) {
          this.video = video; this.onError = onError; this.source = null; this.buffer = null;
          this.queue = []; this.seq = 1; this.firstPts = null; this.held = null; this.ready = false; this.lastTrim = 0;
        }
        static supported() {
          const MS = window.MediaSource || window.ManagedMediaSource;
          return !!MS && MS.isTypeSupported('video/mp4; codecs="avc1.42E01F"');
        }
        push(data, ptsUs, key) {
          if (this.queue.length >= 12) { this.onError('MSE behind'); return; }
          if (!this.ready) {
            if (!key) return;
            const nals = splitNals(data);
            const sps = nals.find(n => (n[0] & 0x1f) === 7);
            const pps = nals.find(n => (n[0] & 0x1f) === 8);
            if (!sps || !pps) return;
            this.start(sps, pps);
          }
          const sample = { data: toAvcc(data), pts: ptsUs, key };
          if (this.held) {
            const duration = Math.max(1, Math.round((sample.pts - this.held.pts) * 0.09));
            this.append(this.fragment(this.held, duration));
          }
          this.held = sample;
        }
        start(sps, pps) {
          const MS = window.MediaSource || window.ManagedMediaSource;
          const codec = 'avc1.' + [sps[1], sps[2], sps[3]].map(b => b.toString(16).padStart(2, '0')).join('');
          const size = spsSize(sps);
          this.source = new MS();
          if (window.ManagedMediaSource && MS === window.ManagedMediaSource) this.video.disableRemotePlayback = true;
          this.url = URL.createObjectURL(this.source);
          this.video.src = this.url;
          this.ready = true;
          this.source.addEventListener('sourceopen', () => {
            if (!this.ready) return;
            try {
              this.buffer = this.source.addSourceBuffer('video/mp4; codecs="' + codec + '"');
              this.buffer.mode = 'segments';
              this.buffer.addEventListener('updateend', () => { if (this.ready) { this.catchUp(); this.flush(); } });
              this.buffer.addEventListener('error', () => this.onError('MSE error'));
              this.queue.unshift(initSegment(sps, pps, size.width, size.height));
              this.flush();
            } catch (e) { this.onError('MSE: ' + e.message); }
          }, { once: true });
          this.video.play().catch(() => {});
        }
        fragment(sample, duration) {
          if (this.firstPts === null) this.firstPts = sample.pts;
          const dts = Math.round((sample.pts - this.firstPts) * 0.09);
          return mediaSegment(this.seq++, dts, duration, sample.data, sample.key);
        }
        append(seg) { this.queue.push(seg); this.flush(); }
        flush() {
          const b = this.buffer;
          if (!b || b.updating || this.queue.length === 0) return;
          try { b.appendBuffer(this.queue.shift()); }
          catch (e) { if (e.name === 'QuotaExceededError') this.trim(true); else this.onError('MSE: ' + e.message); }
        }
        catchUp() {
          const v = this.video;
          if (v.buffered.length === 0) return;
          const end = v.buffered.end(v.buffered.length - 1), start = v.buffered.start(v.buffered.length - 1);
          if (v.currentTime < start || end - v.currentTime > 0.25) v.currentTime = Math.max(start, end - 0.08);
          if (v.paused) v.play().catch(() => {});
          const now = performance.now();
          if (now - this.lastTrim > 10000) { this.lastTrim = now; this.trim(false); }
        }
        trim(force) {
          const b = this.buffer, v = this.video;
          if (!b || b.updating || v.buffered.length === 0) return;
          const start = v.buffered.start(0);
          if (v.currentTime - start > (force ? 1 : 10)) b.remove(start, v.currentTime - 1);
        }
        close() {
          try { if (this.source && this.source.readyState === 'open') this.source.endOfStream(); } catch (_) {}
          this.ready = false;
          if (this.url) URL.revokeObjectURL(this.url);
        }
      }
      function splitNals(data) {
        const out = []; let i = 0, start = -1;
        while (i + 2 < data.length) {
          if (data[i] === 0 && data[i + 1] === 0 && (data[i + 2] === 1 || (data[i + 2] === 0 && data[i + 3] === 1))) {
            if (start >= 0) out.push(data.subarray(start, i));
            i += data[i + 2] === 1 ? 3 : 4; start = i;
          } else i++;
        }
        if (start >= 0) out.push(data.subarray(start));
        return out;
      }
      function toAvcc(data) {
        const nals = splitNals(data).filter(n => { const t = n[0] & 0x1f; return t !== 7 && t !== 8 && t !== 9; });
        let size = 0; for (const n of nals) size += 4 + n.length;
        const out = new Uint8Array(size), dv = new DataView(out.buffer);
        let o = 0; for (const n of nals) { dv.setUint32(o, n.length); out.set(n, o + 4); o += 4 + n.length; }
        return out;
      }
      function spsSize(sps) {
        const bs = [];
        for (let i = 0; i < sps.length; i++) { if (i >= 2 && sps[i] === 3 && sps[i - 1] === 0 && sps[i - 2] === 0) continue; bs.push(sps[i]); }
        let bit = 8;
        const u = n => { let v = 0; for (let k = 0; k < n; k++, bit++) v = (v << 1) | ((bs[bit >> 3] >> (7 - (bit & 7))) & 1); return v; };
        const ue = () => { let z = 0; while (u(1) === 0 && z < 32) z++; return (1 << z) - 1 + u(z); };
        const se = () => { const v = ue(); return v & 1 ? (v + 1) / 2 : -v / 2; };
        const profile = u(8); u(16); ue();
        let chroma = 1;
        if ([100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134, 135].includes(profile)) {
          chroma = ue(); if (chroma === 3) u(1); ue(); ue(); u(1);
          if (u(1)) for (let i = 0; i < (chroma !== 3 ? 8 : 12); i++) if (u(1)) { let last = 8, next = 8; for (let j = 0; j < (i < 6 ? 16 : 64); j++) { if (next) next = (last + se() + 256) % 256; last = next || last; } }
        }
        ue(); const poc = ue();
        if (poc === 0) ue(); else if (poc === 1) { u(1); se(); se(); const n = ue(); for (let i = 0; i < n; i++) se(); }
        ue(); u(1);
        const wMbs = ue() + 1, hMapUnits = ue() + 1, fmbs = u(1);
        if (!fmbs) u(1); u(1);
        let cl = 0, cr = 0, ct = 0, cb = 0;
        if (u(1)) { cl = ue(); cr = ue(); ct = ue(); cb = ue(); }
        const cx = chroma === 0 ? 1 : 2, cy = (chroma === 1 ? 2 : 1) * (2 - fmbs);
        return { width: wMbs * 16 - (cl + cr) * cx, height: (2 - fmbs) * hMapUnits * 16 - (ct + cb) * cy };
      }
      function box(type, ...parts) {
        let size = 8; for (const p of parts) size += p.length;
        const out = new Uint8Array(size); new DataView(out.buffer).setUint32(0, size);
        for (let i = 0; i < 4; i++) out[4 + i] = type.charCodeAt(i);
        let o = 8; for (const p of parts) { out.set(p, o); o += p.length; }
        return out;
      }
      const bytes = (...v) => new Uint8Array(v);
      const u16 = v => bytes((v >> 8) & 255, v & 255);
      const u32 = v => bytes((v >>> 24) & 255, (v >>> 16) & 255, (v >>> 8) & 255, v & 255);
      const u64 = v => new Uint8Array([...u32(Math.floor(v / 4294967296)), ...u32(v % 4294967296)]);
      const zeros = n => new Uint8Array(n);
      const str = s => new Uint8Array([...s].map(ch => ch.charCodeAt(0)));
      const MATRIX = new Uint8Array([...u32(0x00010000), ...u32(0), ...u32(0), ...u32(0), ...u32(0x00010000), ...u32(0), ...u32(0), ...u32(0), ...u32(0x40000000)]);
      function initSegment(sps, pps, width, height) {
        const ftyp = box('ftyp', str('isom'), u32(0x200), str('isom'), str('iso2'), str('avc1'), str('mp41'));
        const mvhd = box('mvhd', u32(0), u32(0), u32(0), u32(1000), u32(0), u32(0x00010000), u16(0x0100), zeros(10), MATRIX, zeros(24), u32(2));
        const tkhd = box('tkhd', u32(3), u32(0), u32(0), u32(1), u32(0), u32(0), zeros(8), u16(0), u16(0), u16(0), u16(0), MATRIX, u32(width << 16), u32(height << 16));
        const mdhd = box('mdhd', u32(0), u32(0), u32(0), u32(90000), u32(0), u16(0x55c4), u16(0));
        const hdlr = box('hdlr', u32(0), u32(0), str('vide'), zeros(12), str('VideoHandler'), zeros(1));
        const avcC = box('avcC', bytes(1, sps[1], sps[2], sps[3], 0xff, 0xe1), u16(sps.length), sps, bytes(1), u16(pps.length), pps);
        const avc1 = box('avc1', zeros(6), u16(1), zeros(16), u16(width), u16(height), u32(0x00480000), u32(0x00480000), u32(0), u16(1), zeros(32), u16(0x18), u16(0xffff), avcC);
        const stsd = box('stsd', u32(0), u32(1), avc1);
        const empty = t => box(t, u32(0), u32(0));
        const stbl = box('stbl', stsd, empty('stts'), empty('stsc'), box('stsz', u32(0), u32(0), u32(0)), empty('stco'));
        const dinf = box('dinf', box('dref', u32(0), u32(1), box('url ', u32(1))));
        const minf = box('minf', box('vmhd', u32(1), zeros(8)), dinf, stbl);
        const mdia = box('mdia', mdhd, hdlr, minf);
        const trak = box('trak', tkhd, mdia);
        const mvex = box('mvex', box('trex', u32(0), u32(1), u32(1), u32(0), u32(0), u32(0)));
        const moov = box('moov', mvhd, trak, mvex);
        const out = new Uint8Array(ftyp.length + moov.length);
        out.set(ftyp); out.set(moov, ftyp.length);
        return out;
      }
      function mediaSegment(seq, dts, duration, data, key) {
        const flags = key ? 0x02000000 : 0x01010000;
        const build = offset => box('moof',
          box('mfhd', u32(0), u32(seq)),
          box('traf',
            box('tfhd', u32(0x020000), u32(1)),
            box('tfdt', u32(0x01000000), u64(dts)),
            box('trun', u32(0x000701), u32(1), u32(offset), u32(duration), u32(data.length), u32(flags))));
        const moof = build(build(0).length + 8), mdat = box('mdat', data);
        const out = new Uint8Array(moof.length + mdat.length);
        out.set(moof); out.set(mdat, moof.length);
        return out;
      }
      return MsePlayer;
    })();
    const navLang = (navigator.language || '').toLowerCase();
    let lang = navLang.startsWith('vi') ? 'vi' : navLang.startsWith('zh') ? 'zh' : 'en';
    const tr = k => I18N[lang][k] || I18N.en[k] || k;
    const c = document.getElementById('c'), v = document.getElementById('v'), g = c.getContext('2d'), msg = document.getElementById('msg'),
          kb = document.getElementById('kb'), dot = document.getElementById('dot'), bCodec = document.getElementById('bCodec'),
          clipPop = document.getElementById('clipPop'), clipText = document.getElementById('clipText'),
          filesDrawer = document.getElementById('filesDrawer'), fileList = document.getElementById('fileList'),
          fileInput = document.getElementById('fileInput'), uploadWrap = document.getElementById('uploadWrap'),
          uploadLabel = document.getElementById('uploadLabel'), uploadBar = document.getElementById('uploadBar'),
          dropOverlay = document.getElementById('dropOverlay'), toast = document.getElementById('toast');
    const bestH264 = () => ('VideoDecoder' in window && window.isSecureContext) ? 'webcodecs' : (MsePlayer.supported() ? 'mse' : 'jpeg');
    let ws, last = 0, drawing = false, pending = null, toastTimer = null, dragDepth = 0;
    let streamMode = bestH264(), decoder = null, mse = null, pendingFrame = null, frames = 0, fps = 0;

    function updateCodecLabel() {
      const label = streamMode === 'jpeg' ? 'JPEG' : 'H.264';
      bCodec.textContent = fps > 0 ? `${label} ${fps} fps` : label;
      bCodec.title = tr('codecTip');
      bCodec.classList.toggle('on', streamMode !== 'jpeg');
    }
    setInterval(() => { fps = frames; frames = 0; updateCodecLabel(); }, 1000);
    if ('requestVideoFrameCallback' in v) {
      const countMseFrame = () => { if (streamMode === 'mse') frames++; v.requestVideoFrameCallback(countMseFrame); };
      v.requestVideoFrameCallback(countMseFrame);
    }

    function applySurface() {
      const useVideo = streamMode === 'mse';
      c.style.display = useVideo ? 'none' : 'block';
      v.style.display = useVideo ? 'block' : 'none';
      updateCodecLabel();
    }
    applySurface();

    function resetDecoders() {
      if (pendingFrame) { pendingFrame.close(); pendingFrame = null; }
      if (decoder && decoder.state !== 'closed') { try { decoder.close(); } catch (_) {} }
      decoder = null;
      if (mse) { mse.close(); mse = null; }
    }
    function switchCodec(nextMode) {
      streamMode = nextMode;
      resetDecoders();
      applySurface();
      send({t: 'hello', codec: streamMode});
    }
    bCodec.addEventListener('click', () => {
      const alt = bestH264();
      if (alt === 'jpeg') return;
      switchCodec(streamMode === 'jpeg' ? alt : 'jpeg');
    });

    function codecFromAnnexB(data) {
      for (let i = 0; i + 4 < data.length; i++) {
        if (data[i] === 0 && data[i + 1] === 0 && data[i + 2] === 1 && (data[i + 3] & 0x1f) === 7 && i + 6 < data.length) {
          const hex = b => b.toString(16).padStart(2, '0');
          return `avc1.${hex(data[i + 4])}${hex(data[i + 5])}${hex(data[i + 6])}`;
        }
      }
      return null;
    }
    function drawVideoFrame() {
      const f = pendingFrame; pendingFrame = null;
      if (!f) return;
      if (c.width !== f.displayWidth || c.height !== f.displayHeight) { c.width = f.displayWidth; c.height = f.displayHeight; }
      g.drawImage(f, 0, 0); f.close(); frames++;
    }
    function handleH264(buf) {
      if (streamMode === 'jpeg') return;
      const view = new DataView(buf);
      const isKey = (view.getUint8(1) & 1) !== 0;
      const ptsUs = Number(view.getBigInt64(2));
      const annexB = new Uint8Array(buf, 10);
      if (streamMode === 'mse') {
        if (!mse) mse = new MsePlayer(v, () => { switchCodec('jpeg'); });
        mse.push(annexB, ptsUs, isKey);
        return;
      }
      if (decoder && decoder.state !== 'closed' && decoder.decodeQueueSize > 8) {
        decoder.close(); decoder = null;
        if (!isKey) send({t: 'keyframe'});
      }
      if (!decoder || decoder.state === 'closed') {
        if (!isKey) return;
        const codec = codecFromAnnexB(annexB);
        if (!codec) return;
        decoder = new VideoDecoder({
          output(frame) {
            if (pendingFrame) pendingFrame.close();
            else requestAnimationFrame(drawVideoFrame);
            pendingFrame = frame;
          },
          error() { switchCodec(MsePlayer.supported() ? 'mse' : 'jpeg'); }
        });
        decoder.configure({ codec, optimizeForLatency: true });
      }
      decoder.decode(new EncodedVideoChunk({ type: isKey ? 'key' : 'delta', timestamp: ptsUs, data: annexB }));
    }

    function applyLang() {
      document.getElementById('bClip').textContent = tr('clip');
      document.getElementById('bFiles').textContent = tr('files');
      document.getElementById('bFull').textContent = document.fullscreenElement ? tr('exitFull') : tr('full');
      document.getElementById('bLang').textContent = lang === 'zh' ? '中文' : lang.toUpperCase();
      document.getElementById('clipTitle').textContent = tr('clipTitle');
      clipText.placeholder = tr('clipPh');
      document.getElementById('clipSend').textContent = tr('sendClip');
      document.getElementById('clipCopy').textContent = tr('copy');
      document.getElementById('filesTitle').textContent = tr('filesTitle');
      document.getElementById('bUpload').textContent = tr('upload');
      document.getElementById('bRefresh').textContent = tr('refresh');
      dropOverlay.textContent = tr('dropHint');
      updateCodecLabel();
      if (msg.style.display !== 'none') msg.textContent = ws && ws.readyState === 1 ? '' : tr('connecting');
    }
    applyLang();

    function showToast(text) {
      toast.textContent = text;
      toast.classList.add('show');
      clearTimeout(toastTimer);
      toastTimer = setTimeout(() => toast.classList.remove('show'), 2600);
    }

    const overlayOpen = () => clipPop.classList.contains('open') || filesDrawer.classList.contains('open');
    const send = o => { if (ws && ws.readyState === 1) ws.send(JSON.stringify(o)); };
    const tellSize = () => send({t: 'size', w: innerWidth, h: innerHeight, r: devicePixelRatio || 1});
    addEventListener('resize', () => { clearTimeout(window.__rs); window.__rs = setTimeout(tellSize, 250); });

    async function draw(blob) {
      if (c.style.display === 'none') { c.style.display = 'block'; v.style.display = 'none'; }
      if (drawing) { if (pending) send({t: 'ack'}); pending = blob; return; }
      drawing = true;
      try {
        const bmp = await createImageBitmap(blob);
        if (c.width !== bmp.width || c.height !== bmp.height) { c.width = bmp.width; c.height = bmp.height; }
        g.drawImage(bmp, 0, 0); bmp.close && bmp.close();
        frames++;
      } catch (e) {}
      send({t: 'ack'});
      drawing = false;
      if (pending) { const b = pending; pending = null; draw(b); }
    }

    function connect() {
      msg.style.display = 'block';
      msg.textContent = tr('connecting');
      ws = new WebSocket('ws://' + location.hostname + ':8081');
      ws.binaryType = 'arraybuffer';
      ws.onopen = () => {
        dot.classList.add('on');
        msg.style.display = 'none';
        resetDecoders();
        applySurface();
        send({t: 'hello', codec: streamMode});
        tellSize();
        if (!overlayOpen()) kb.focus();
      };
      ws.onclose = () => {
        dot.classList.remove('on');
        resetDecoders();
        msg.style.display = 'block';
        msg.textContent = tr('lost');
        setTimeout(connect, 1500);
      };
      ws.onmessage = e => {
        if (typeof e.data === 'string') {
          let m;
          try { m = JSON.parse(e.data); } catch (_) { return; }
          if (!m) return;
          if (m.t === 'cursor') { c.style.cursor = m.s; v.style.cursor = m.s; }
          if (m.t === 'clip' && typeof m.text === 'string') {
            clipText.value = m.text;
            showToast(tr('receivedClip'));
            if (document.hasFocus() && navigator.clipboard && navigator.clipboard.writeText) {
              navigator.clipboard.writeText(m.text).catch(() => {});
            }
          }
          return;
        }
        const bytes = new Uint8Array(e.data);
        if (bytes.length > 10 && bytes[0] === 0x48) { handleH264(e.data); return; }
        draw(new Blob([e.data], {type: 'image/jpeg'}));
      };
    }
    connect();

    function pos(e, el) {
      const r = el.getBoundingClientRect();
      const W = (el === v ? v.videoWidth : c.width) || 1280;
      const H = (el === v ? v.videoHeight : c.height) || 720;
      const scale = Math.min(r.width / W, r.height / H);
      const w = W * scale, h = H * scale;
      const x = (e.clientX - r.left - (r.width - w) / 2) / w;
      const y = (e.clientY - r.top - (r.height - h) / 2) / h;
      return [Math.min(1, Math.max(0, x)), Math.min(1, Math.max(0, y))];
    }
    const activeSurface = () => streamMode === 'mse' ? v : c;
    let lockedPos = [0.5, 0.5];
    const bLock = document.getElementById('bLock');
    const isLocked = () => document.pointerLockElement === activeSurface();
    document.addEventListener('pointerlockchange', () => {
      const locked = isLocked();
      bLock.classList.toggle('on', locked);
      bLock.textContent = locked ? 'Locked (Esc)' : 'Lock';
    });
    bLock.addEventListener('click', () => {
      if (isLocked()) document.exitPointerLock?.();
      else activeSurface().requestPointerLock?.();
    });
    for (const el of [c, v]) {
      el.addEventListener('mousemove', e => {
        if (overlayOpen()) return;
        if (isLocked()) {   // every movement counts, also those between two messages
          const r = el.getBoundingClientRect();
          lockedPos[0] = Math.min(1, Math.max(0, lockedPos[0] + (e.movementX || 0) / Math.max(1, r.width)));
          lockedPos[1] = Math.min(1, Math.max(0, lockedPos[1] + (e.movementY || 0) / Math.max(1, r.height)));
        }
        const n = performance.now(); if (n - last < 8) return; last = n;
        if (isLocked()) {
          send({t: 'm', x: lockedPos[0], y: lockedPos[1]});
          return;
        }
        const [x, y] = pos(e, el); lockedPos[0] = x; lockedPos[1] = y; send({t: 'm', x, y});
      });
      el.addEventListener('mousedown', e => {
        if (overlayOpen()) return;
        const [x, y] = isLocked() ? lockedPos : pos(e, el); send({t: 'd', b: e.button, x, y}); e.preventDefault(); kb.focus();
      });
      el.addEventListener('contextmenu', e => e.preventDefault());
      el.addEventListener('wheel', e => {
        if (overlayOpen()) return;
        const k = e.deltaMode === 1 ? 16 : 1;
        send({t: 'w', dx: e.deltaX * k, dy: e.deltaY * k}); e.preventDefault();
      }, {passive: false});
    }
    addEventListener('mouseup', e => {
      if (overlayOpen()) return;
      const [x, y] = isLocked() ? lockedPos : pos(e, activeSurface()); send({t: 'u', b: e.button, x, y});
    });

    const special = ['Enter','Backspace','Tab','Escape','ArrowLeft','ArrowRight','ArrowUp','ArrowDown','Delete','Home','End','PageUp','PageDown'];
    kb.addEventListener('keydown', e => {
      if (overlayOpen()) return;
      if (e.isComposing || e.keyCode === 229) return;
      const mod = e.metaKey || e.ctrlKey || e.altKey;
      if (mod || special.includes(e.key)) {
        send({t: 'k', key: e.key, code: e.code, meta: e.metaKey, ctrl: e.ctrlKey, alt: e.altKey, shift: e.shiftKey});
        e.preventDefault();
      }
    });
    kb.addEventListener('input', e => { if (overlayOpen() || e.isComposing) return; if (e.data) send({t: 'text', s: e.data}); kb.value = ''; });
    kb.addEventListener('compositionend', e => { if (overlayOpen()) return; if (e.data) send({t: 'text', s: e.data}); kb.value = ''; });
    document.addEventListener('paste', e => {
      if (overlayOpen()) return;
      const s = e.clipboardData.getData('text');
      if (s) send({t: 'text', s});
      e.preventDefault();
    });
    addEventListener('focus', () => { if (!overlayOpen()) kb.focus(); });

    // HUD & overlays
    function toggleClip(force) {
      const next = typeof force === 'boolean' ? force : !clipPop.classList.contains('open');
      if (next) filesDrawer.classList.remove('open');
      clipPop.classList.toggle('open', next);
      document.getElementById('bClip').classList.toggle('on', next);
      document.getElementById('bFiles').classList.toggle('on', filesDrawer.classList.contains('open'));
      if (next) clipText.focus(); else kb.focus();
    }
    function toggleFiles(force) {
      const next = typeof force === 'boolean' ? force : !filesDrawer.classList.contains('open');
      if (next) clipPop.classList.remove('open');
      filesDrawer.classList.toggle('open', next);
      document.getElementById('bFiles').classList.toggle('on', next);
      document.getElementById('bClip').classList.toggle('on', clipPop.classList.contains('open'));
      if (next) refreshFiles(); else kb.focus();
    }

    document.getElementById('bClip').addEventListener('click', () => toggleClip());
    document.getElementById('clipClose').addEventListener('click', () => toggleClip(false));
    document.getElementById('bFiles').addEventListener('click', () => toggleFiles());
    document.getElementById('filesClose').addEventListener('click', () => toggleFiles(false));
    document.getElementById('bFull').addEventListener('click', () => {
      if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
      else if (document.documentElement.requestFullscreen) document.documentElement.requestFullscreen().catch(() => {});
    });
    document.addEventListener('fullscreenchange', applyLang);
    const LANGS = ['en', 'vi', 'zh'];
    document.getElementById('bLang').addEventListener('click', () => {
      lang = LANGS[(LANGS.indexOf(lang) + 1) % LANGS.length];
      applyLang();
      if (filesDrawer.classList.contains('open')) refreshFiles();
    });

    document.getElementById('clipSend').addEventListener('click', () => {
      const text = clipText.value;
      if (!text.trim()) return;
      send({t: 'clip', text});
      showToast(tr('sentClip'));
    });
    document.getElementById('clipCopy').addEventListener('click', () => {
      if (!clipText.value) return;
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(clipText.value).then(() => showToast(tr('copied'))).catch(() => {});
      }
    });

    function fmtSize(b) {
      if (b < 1024) return b + ' B';
      if (b < 1048576) return (b / 1024).toFixed(1) + ' KB';
      return (b / 1048576).toFixed(1) + ' MB';
    }
    async function refreshFiles() {
      try {
        const res = await fetch('/api/files', {cache: 'no-store'});
        const data = await res.json();
        const files = data.files || [];
        fileList.innerHTML = '';
        if (!files.length) {
          const empty = document.createElement('div');
          empty.style.cssText = 'color:var(--muted);padding:12px 4px;line-height:1.5';
          empty.textContent = tr('emptyFiles');
          fileList.appendChild(empty);
          return;
        }
        for (const f of files) {
          const row = document.createElement('div');
          row.className = 'fitem';
          const meta = document.createElement('div');
          meta.className = 'fmeta';
          const name = document.createElement('div');
          name.className = 'fname';
          name.textContent = f.name;
          const size = document.createElement('div');
          size.className = 'fsize';
          size.textContent = fmtSize(f.size || 0);
          meta.appendChild(name); meta.appendChild(size);
          const dl = document.createElement('a');
          dl.className = 'btn';
          dl.textContent = tr('download');
          dl.href = '/api/download?name=' + encodeURIComponent(f.name);
          dl.download = f.name;
          row.appendChild(meta); row.appendChild(dl);
          fileList.appendChild(row);
        }
      } catch (e) {}
    }
    document.getElementById('bRefresh').addEventListener('click', refreshFiles);
    document.getElementById('bUpload').addEventListener('click', () => fileInput.click());
    fileInput.addEventListener('change', () => { uploadBatch(fileInput.files); fileInput.value = ''; });

    function uploadOne(file) {
      return new Promise(resolve => {
        const xhr = new XMLHttpRequest();
        xhr.open('POST', '/api/upload?name=' + encodeURIComponent(file.name || 'upload.bin'));
        uploadWrap.classList.add('show');
        uploadLabel.textContent = tr('uploading') + ': ' + file.name;
        uploadBar.style.width = '0%';
        xhr.upload.onprogress = e => {
          if (e.lengthComputable) uploadBar.style.width = Math.round((e.loaded / e.total) * 100) + '%';
        };
        xhr.onload = () => {
          if (xhr.status >= 200 && xhr.status < 300) showToast(tr('uploaded') + ': ' + file.name);
          else showToast(tr('uploadErr'));
          resolve();
        };
        xhr.onerror = () => { showToast(tr('uploadErr')); resolve(); };
        xhr.send(file);
      });
    }
    async function uploadBatch(files) {
      for (const f of Array.from(files || [])) await uploadOne(f);
      uploadWrap.classList.remove('show');
      if (filesDrawer.classList.contains('open')) refreshFiles();
    }

    addEventListener('dragenter', e => {
      if (e.dataTransfer && Array.from(e.dataTransfer.types || []).includes('Files')) {
        dragDepth++;
        dropOverlay.classList.add('show');
      }
    });
    addEventListener('dragover', e => { if (dragDepth > 0) e.preventDefault(); });
    addEventListener('dragleave', () => {
      dragDepth = Math.max(0, dragDepth - 1);
      if (dragDepth === 0) dropOverlay.classList.remove('show');
    });
    addEventListener('drop', e => {
      e.preventDefault();
      dragDepth = 0;
      dropOverlay.classList.remove('show');
      if (e.dataTransfer && e.dataTransfer.files && e.dataTransfer.files.length) uploadBatch(e.dataTransfer.files);
    });
    </script></body></html>
    """#
}

/// The laptop's mouse and keyboard, as the browser reports them.
enum RemoteInput {
    static func handle(_ e: [String: Any]) {
        let model = DesktopModel.shared
        guard model.isExternalConnected else { return }
        let size = model.screenSize
        func moveTo() {
            guard let x = e["x"] as? Double, let y = e["y"] as? Double else { return }
            let p = CGPoint(x: min(max(x, 0), 1) * size.width, y: min(max(y, 0), 1) * size.height)
            let c = model.cursor.position
            model.moveCursor(dx: p.x - c.x, dy: p.y - c.y)
        }
        switch e["t"] as? String {
        case "m": moveTo()
        case "d":
            moveTo()
            switch e["b"] as? Int {
            case 2: model.rightClick()
            case 1: model.middleClick()
            default: model.physicalPress()
            }
        case "u":
            if (e["b"] as? Int ?? 0) == 0, model.cursor.isPressed { model.physicalRelease() }
        case "w":
            let dx = CGFloat(e["dx"] as? Double ?? 0), dy = CGFloat(e["dy"] as? Double ?? 0)
            model.scroll(dx: dx, dy: dy)
        case "text":
            if let s = e["s"] as? String, !s.isEmpty { model.typeText(s) }
        case "k":
            key(e, model)
        default:
            break
        }
    }

    private static func key(_ e: [String: Any], _ model: DesktopModel) {
        let name = e["key"] as? String ?? "", code = e["code"] as? String ?? ""
        let shift = e["shift"] as? Bool ?? false
        var flags: UIKeyModifierFlags = []
        if e["meta"] as? Bool == true { flags.insert(.command) }
        if e["ctrl"] as? Bool == true { flags.insert(.control) }
        if e["alt"] as? Bool == true { flags.insert(.alternate) }
        if shift { flags.insert(.shift) }
        if !flags.subtracting(.shift).isEmpty {
            let chars = code.hasPrefix("Key") ? String(code.dropFirst(3)).lowercased()
                : code.hasPrefix("Digit") ? String(code.dropFirst(5)) : name.lowercased()
            // A focused terminal takes Ctrl + letter as a control byte (Ctrl+C, Ctrl+Z, etc.), not a shortcut.
            if flags.contains(.control), !flags.contains(.command), chars.count == 1, let c = chars.first,
               model.terminalControl(c) { return }
            if PhoneWindow.performShortcut(chars: chars, keyCode: usage(code), flags: flags) { return }
        }
        switch name {
        case "Enter": model.pressEnter()
        case "Backspace": model.backspace()
        case "Escape": model.escape()
        case "Tab": model.sendKey("Tab", 9, shift)
        case "ArrowLeft": model.sendKey("ArrowLeft", 37, shift)
        case "ArrowRight": model.sendKey("ArrowRight", 39, shift)
        case "ArrowUp": model.sendKey("ArrowUp", 38, shift)
        case "ArrowDown": model.sendKey("ArrowDown", 40, shift)
        case "Delete": model.sendKey("Delete", 46, shift)
        case "Home": model.sendKey("Home", 36, shift)
        case "End": model.sendKey("End", 35, shift)
        case "PageUp": model.sendKey("PageUp", 33, shift)
        case "PageDown": model.sendKey("PageDown", 34, shift)
        default:
            if name.count == 1, flags.subtracting(.shift).isEmpty { model.typeText(name) }
        }
    }

    /// Maps the browser's key code to the HID usage the shortcuts look at (arrows, Tab, the digits for screenshots).
    private static func usage(_ code: String) -> UIKeyboardHIDUsage {
        switch code {
        case "ArrowLeft": return .keyboardLeftArrow
        case "ArrowRight": return .keyboardRightArrow
        case "ArrowUp": return .keyboardUpArrow
        case "ArrowDown": return .keyboardDownArrow
        case "Tab": return .keyboardTab
        case "Space": return .keyboardSpacebar
        case "Digit3": return .keyboard3
        case "Digit4": return .keyboard4
        case "Digit5": return .keyboard5
        case "KeyS": return .keyboardS
        default: return .keyboardErrorUndefined
        }
    }
}
