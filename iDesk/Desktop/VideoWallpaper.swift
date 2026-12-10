import SwiftUI
import AVFoundation

/// Wallpaper index -3: the user's video (a muted loop), chosen in Settings > Wallpaper.
enum VideoWallpaper {
    static let index = -3
    private static var library: URL { FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0] }
    static var file: URL { library.appendingPathComponent("iDeskWallpaper.mov") }
    static var thumbnailFile: URL { library.appendingPathComponent("iDeskWallpaperVideo.jpg") }
}

extension DesktopModel {
    /// Takes a clip as the wallpaper. `source` is moved into iDesk's own storage (the picker's copy is temporary).
    func setVideoWallpaper(from source: URL) {
        let fm = FileManager.default
        let dest = VideoWallpaper.file
        do {
            try? fm.removeItem(at: dest)
            try fm.moveItem(at: source, to: dest)
        } catch {
            notice = String(localized: "Could not read this video.")
            return
        }
        Task { @MainActor [weak self] in
            let asset = AVURLAsset(url: dest)
            guard let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty else {
                try? fm.removeItem(at: dest)
                self?.videoWallpaperURL = nil
                self?.notice = String(localized: "Could not read this video.")
                return
            }
            // A still of the first frame: for the Settings swatch and for the lock screen, which does not play it.
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 1280, height: 1280)
            var still: UIImage?
            if let frame = try? await generator.image(at: .zero).image {
                still = UIImage(cgImage: frame)
                try? still?.jpegData(compressionQuality: 0.8)?.write(to: VideoWallpaper.thumbnailFile, options: .atomic)
            }
            guard let self else { return }
            self.videoWallpaperThumbnail = still
            self.videoWallpaperURL = dest
            self.videoWallpaperVersion += 1
            self.wallpaper = VideoWallpaper.index      // last, so the Settings page sees the swatch too
        }
    }
}

/// A video wallpaper: the clip plays muted, in a loop, filling the desktop. Only the picture track is played, so it
/// never takes the audio session away from music or from an app running in a window.
struct VideoWallpaperPlayer: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> VideoWallpaperUIView {
        let view = VideoWallpaperUIView()
        view.load(url)
        return view
    }

    func updateUIView(_ uiView: VideoWallpaperUIView, context: Context) {}

    static func dismantleUIView(_ uiView: VideoWallpaperUIView, coordinator: ()) { uiView.stop() }
}

final class VideoWallpaperUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var observers: [NSObjectProtocol] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .black
        playerLayer.videoGravity = .resizeAspectFill
        // Playing is paused while the app is in the background and picked up again on return.
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.player?.play()
        })
        observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.player?.pause()
        })
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func load(_ url: URL) {
        let asset = AVURLAsset(url: url)
        Task { @MainActor [weak self] in
            let item = await Self.pictureOnlyItem(for: asset) ?? AVPlayerItem(asset: asset)
            guard let self else { return }
            let queue = AVQueuePlayer()
            queue.isMuted = true
            queue.preventsDisplaySleepDuringVideoPlayback = false
            self.looper = AVPlayerLooper(player: queue, templateItem: item)
            self.player = queue
            self.playerLayer.player = queue
            queue.play()
        }
    }

    func stop() {
        player?.pause()
        playerLayer.player = nil
        looper?.disableLooping()
        looper = nil
        player = nil
    }

    /// The clip without its sound track (nil when it cannot be built: the plain clip is used, muted).
    private static func pictureOnlyItem(for asset: AVURLAsset) async -> AVPlayerItem? {
        do {
            guard let source = try await asset.loadTracks(withMediaType: .video).first else { return nil }
            let duration = try await asset.load(.duration)
            let transform = try await source.load(.preferredTransform)
            let composition = AVMutableComposition()
            guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: source, at: .zero)
            track.preferredTransform = transform
            return AVPlayerItem(asset: composition)
        } catch {
            return nil
        }
    }
}
