import SwiftUI
import AVFoundation
import MediaPlayer
import Photos
import WebKit

/// Records the external display to a video (⌘ + Shift + 5, the desktop menu, or the quick panel): 20 frames a
/// second at the display's size, pointer included. While recording a red button with the time shows on the taskbar;
/// clicking it (or ⌘ + Shift + 5 again) stops, and the video goes to Photos and Files.
final class ScreenRecorder: ObservableObject {
    static let shared = ScreenRecorder()
    @Published private(set) var isRecording = false
    @Published private(set) var started: Date?

    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var link: CADisplayLink?
    private var url: URL?
    private var size: CGSize = .zero
    private var frames: Int64 = 0
    private static let fps: Int32 = 20

    func toggle() { isRecording ? stop() : start() }

    func start() {
        let model = DesktopModel.shared
        guard !isRecording, model.isExternalConnected, let view = ExternalSceneDelegate.desktopView else { return }
        // Even sizes (H.264), at most 1920 wide.
        let k = min(1, 1920 / max(1, view.bounds.width))
        size = CGSize(width: (view.bounds.width * k / 2).rounded() * 2, height: (view.bounds.height * k / 2).rounded() * 2)
        let name = String(localized: "Screen recording") + " " + Self.stamp() + ".mp4"
        let url = FileStore.uniqueURL(in: FileStore.downloads, name: name)
        do {
            let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 6_000_000, AVVideoMaxKeyFrameIntervalKey: 40],
            ])
            input.expectsMediaDataInRealTime = true
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
            ])
            writer.add(input)
            guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            writer.startSession(atSourceTime: .zero)
            self.writer = writer; self.input = input; self.adaptor = adaptor; self.url = url
        } catch {
            model.showToast(String(localized: "Could not start recording: \(error.localizedDescription)"))
            return
        }
        frames = 0
        started = Date()
        isRecording = true
        let link = CADisplayLink(target: DisplayLinkProxy { [weak self] link in
            guard let self else { link.invalidate(); return }
            self.capture()
        }, selector: #selector(DisplayLinkProxy.fire(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: Float(Self.fps), maximum: Float(Self.fps), preferred: Float(Self.fps))
        link.add(to: .main, forMode: .common)
        self.link = link
        model.showToast(String(localized: "Recording the screen. ⌘ + Shift + 5 or the red button stops it."))
        model.objectWillChange.send()
    }

    fileprivate func capture() {
        // Each frame's drawing makes temporary objects; without a pool per frame they pile up until recording stops.
        autoreleasepool { captureFrame() }
    }

    private func captureFrame() {
        guard isRecording, let view = ExternalSceneDelegate.desktopView, let adaptor, let input, input.isReadyForMoreMediaData,
              let pool = adaptor.pixelBufferPool else { return }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
                               bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: size.width / view.bounds.width, y: -size.height / view.bounds.height)
            UIGraphicsPushContext(ctx)
            view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
            UIGraphicsPopContext()
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        adaptor.append(buffer, withPresentationTime: CMTime(value: frames, timescale: Self.fps))
        frames += 1
    }

    func stop() {
        guard isRecording else { return }
        isRecording = false
        started = nil
        link?.invalidate()
        link = nil
        let model = DesktopModel.shared
        model.objectWillChange.send()
        guard let writer, let input, let url else { return }
        input.markAsFinished()
        writer.finishWriting { [weak self] in
            DispatchQueue.main.async {
                self?.writer = nil; self?.input = nil; self?.adaptor = nil; self?.url = nil
                guard writer.status == .completed else {
                    model.showToast(String(localized: "The recording could not be saved.")); return
                }
                model.refreshFilesPages()
                DesktopModel.saveToPhotosLibrary({ PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url) }) { savedToPhotos in
                    if savedToPhotos {
                        model.showToast(String(localized: "Screen recording saved to Photos and Files"))
                    } else {
                        model.showToast(String(localized: "Screen recording saved to Files"))
                    }
                }
            }
        }
    }

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return f
    }()

    private static func stamp() -> String {
        stampFormatter.string(from: Date())
    }
}

extension DesktopModel {
    /// The red stop button on the menu bar while recording (left of Downloads and keyboard controls).
    var recordButtonRect: CGRect? {
        guard ScreenRecorder.shared.isRecording else { return nil }
        let right = downloadsButtonRect?.minX ?? navButtonRect(.keyboard).minX
        return CGRect(x: right - 92, y: 3, width: 86, height: Layout.menuBar - 6)
    }
}

struct RecordButton: View {
    @ObservedObject var recorder = ScreenRecorder.shared
    let hovered: Bool
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let s = Int(ctx.date.timeIntervalSince(recorder.started ?? ctx.date))
            HStack(spacing: 6) {
                Circle().fill(Color.red).frame(width: 9, height: 9)
                Text(String(format: "%d:%02d", s / 60, s % 60)).font(.system(size: 12, weight: .semibold).monospacedDigit())
                Image(systemName: "stop.fill").font(.system(size: 9))
            }
            .frame(width: 86, height: Layout.menuBar - 6)
            .background(Capsule().fill(Color.red.opacity(hovered ? 0.45 : 0.28)))
        }
    }
}

// MARK: - Volume and media keys

/// The iPhone's volume shown on the big screen when it changes (buttons, or the keyboard's volume keys), and the
/// keyboard's media keys: F8 / play-pause plays or pauses what is playing on the desktop.
final class MediaControl: NSObject, ObservableObject {
    static let shared = MediaControl()
    @Published private(set) var hud: (symbol: String, level: Float?)?
    @Published private(set) var volume: Float = AVAudioSession.sharedInstance().outputVolume
    private var hudWork: DispatchWorkItem?
    private var volumeObservation: NSKeyValueObservation?
    private let volumeView: MPVolumeView = {
        let v = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 120, height: 30))
        v.alpha = 0.001
        v.isUserInteractionEnabled = false
        return v
    }()
    private var mutedLevel: Float?
    private var webMasterVolume: Float = 1
    private var hardwareVolumeResponds: Bool?
    private var hardwareCheckWork: DispatchWorkItem?

    func start() {
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(true)
        volume = session.outputVolume
        volumeObservation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let v = change.newValue else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                self.hardwareVolumeResponds = true
                if self.webMasterVolume < 0.999 {
                    self.webMasterVolume = 1
                    self.applyWebMasterVolume()
                }
                self.volume = v
                self.show(volume: v)
            }
        }
        let center = MPRemoteCommandCenter.shared()
        center.togglePlayPauseCommand.addTarget { [weak self] _ in self?.playPause(.toggle); return .success }
        center.playCommand.addTarget { [weak self] _ in self?.playPause(.play); return .success }
        center.pauseCommand.addTarget { [weak self] _ in self?.playPause(.pause); return .success }
    }

    private func show(volume: Float) {
        show(symbol: volume == 0 ? "speaker.slash.fill" : volume < 0.34 ? "speaker.wave.1.fill" : volume < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill",
             level: volume)
    }

    func show(symbol: String, level: Float?) {
        hud = (symbol, level)
        hudWork?.cancel()
        let work = DispatchWorkItem { [weak self] in withAnimation(.easeOut(duration: 0.25)) { self?.hud = nil } }
        hudWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }

    /// Sets the iPhone's volume via MPVolumeView, falling back to WebView GainNode scaling when hardware volume is fixed.
    func setVolume(_ v: Float, fromPage: Bool = false) {
        let clamped = max(0, min(1, v))
        volume = clamped
        if clamped > 0.005, !fromPage { mutedLevel = nil }
        applyHardwareVolume(clamped)
        if !fromPage {
            if hardwareVolumeResponds == false {
                webMasterVolume = clamped
                applyWebMasterVolume()
            } else {
                scheduleHardwareVolumeCheck()
            }
        }
        show(volume: clamped)
    }

    func applyWebVolume(to webView: WKWebView) {
        let level = webMasterVolume
        webView.evaluateJavaScript("window.__ideskSetMasterVolume && window.__ideskSetMasterVolume(\(level))")
    }

    private func applyWebMasterVolume() {
        for w in DesktopModel.shared.windows {
            for tab in w.tabs { applyWebVolume(to: tab) }
        }
    }

    private func ensureVolumeView() -> Bool {
        guard let window = PhoneWindow.current else { return false }
        let wasAttached = volumeView.superview != nil
        if volumeView.superview !== window { window.addSubview(volumeView) }
        volumeView.setNeedsLayout()
        volumeView.layoutIfNeeded()
        return !wasAttached
    }

    private func findVolumeSlider(in view: UIView) -> UISlider? {
        if let slider = view as? UISlider { return slider }
        for subview in view.subviews {
            if let found = findVolumeSlider(in: subview) { return found }
        }
        return nil
    }

    private func applyHardwareVolume(_ clamped: Float) {
        let newlyAttached = ensureVolumeView()
        if let slider = findVolumeSlider(in: volumeView) {
            slider.setValue(clamped, animated: false)
            slider.sendActions(for: .valueChanged)
        }
        if newlyAttached {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.volumeView.setNeedsLayout()
                self.volumeView.layoutIfNeeded()
                if let slider = self.findVolumeSlider(in: self.volumeView) {
                    slider.setValue(self.volume, animated: false)
                    slider.sendActions(for: .valueChanged)
                }
            }
        }
    }

    private func scheduleHardwareVolumeCheck() {
        hardwareCheckWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let hw = AVAudioSession.sharedInstance().outputVolume
            if abs(hw - self.volume) >= 0.05 {
                self.hardwareVolumeResponds = false
                self.webMasterVolume = self.volume
                self.applyWebMasterVolume()
            }
        }
        hardwareCheckWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    func skipForward() {
        let model = DesktopModel.shared
        let ordered = ([model.focused] + model.windows.reversed()).compactMap { $0?.webView }
        let script = """
        (() => {
          if (typeof window.__ideskMediaNext === 'function' && window.__ideskMediaNext()) return 'ok';
          const m = Array.from(document.querySelectorAll('video, audio')).find(x => !x.paused) || document.querySelector('video, audio');
          if (!m) return 'none';
          if (isFinite(m.duration)) m.currentTime = Math.min(m.duration, m.currentTime + 10);
          else m.currentTime += 10;
          return 'ok';
        })()
        """
        func attempt(_ i: Int) {
            guard i < ordered.count else { return }
            ordered[i].evaluateJavaScript(script) { [weak self] result, _ in
                if (result as? String) == "ok" { self?.show(symbol: "forward.fill", level: nil) }
                else { attempt(i + 1) }
            }
        }
        attempt(0)
    }

    func volumeStep(_ delta: Float) {
        mutedLevel = nil
        setVolume(volume + delta)
    }

    func toggleMute() {
        if let m = mutedLevel { setVolume(m); mutedLevel = nil } else { mutedLevel = max(volume, 0.1); setVolume(0) }
    }

    enum PlaybackCommand { case toggle, play, pause }

    /// Controls video/audio playback on the desktop: the focused window first, else any active media.
    func playPause(_ command: PlaybackCommand = .toggle) {
        let model = DesktopModel.shared
        let mode: String
        switch command {
        case .toggle: mode = "toggle"
        case .play: mode = "play"
        case .pause: mode = "pause"
        }
        let script = """
        ((mode) => {
          const media = Array.from(document.querySelectorAll('video, audio'));
          const playing = media.filter(m => !m.paused);
          if (mode === 'pause') {
            if (!playing.length) return 'none';
            playing.forEach(m => m.pause());
            return 'paused';
          }
          if (mode === 'toggle' && playing.length) {
            playing.forEach(m => m.pause());
            return 'paused';
          }
          const m = media.find(m => m.paused && m.currentTime > 0) || media.find(m => m.paused) || media[0];
          if (m && (m.paused || mode === 'play')) {
            m.play().catch(() => {});
            return 'playing';
          }
          return 'none';
        })('\(mode)')
        """
        let ordered = ([model.focused] + model.windows.reversed()).compactMap { $0?.webView }
        func attempt(_ i: Int) {
            guard i < ordered.count else { return }
            ordered[i].evaluateJavaScript(script) { [weak self] result, _ in
                let r = result as? String ?? "none"
                if r == "none" { attempt(i + 1); return }
                self?.show(symbol: r == "paused" ? "pause.fill" : "play.fill", level: nil)
            }
        }
        attempt(0)
    }
}

struct MediaHUDView: View {
    @ObservedObject var media = MediaControl.shared
    let size: CGSize
    var body: some View {
        if let hud = media.hud {
            VStack(spacing: 14) {
                Image(systemName: hud.symbol).font(.system(size: 44, weight: .medium)).frame(height: 54)
                if let level = hud.level {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.2))
                            Capsule().fill(Color.white).frame(width: g.size.width * CGFloat(level))
                        }
                    }
                    .frame(width: 150, height: 6)
                }
            }
            .padding(26)
            .frame(width: 200, height: 170)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .frame(width: size.width, height: size.height * 0.82, alignment: .bottom)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }
}
