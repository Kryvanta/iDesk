import UIKit
import SwiftUI

/// iPhone screen: trackpad + keyboard controller for the desktop on the external display.
final class PhoneSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = PhoneWindow(windowScene: windowScene)
        window.rootViewController = PhoneHostingController(rootView: ControllerView(model: .shared))
        window.makeKeyAndVisible()
        PhoneWindow.current = window
        window.claimKeyboard()
        self.window = window
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        PhoneWindow.current?.claimKeyboard()
        GuestRuntime.forwardSceneEvent(#selector(UISceneDelegate.sceneDidBecomeActive(_:)), scene: scene)
    }

    // The guest app has no scene of its own: forward the iPhone scene's lifecycle events to it.
    func sceneWillResignActive(_ scene: UIScene) {
        GuestRuntime.forwardSceneEvent(#selector(UISceneDelegate.sceneWillResignActive(_:)), scene: scene)
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        GuestRuntime.forwardSceneEvent(#selector(UISceneDelegate.sceneDidEnterBackground(_:)), scene: scene)
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        GuestRuntime.forwardSceneEvent(#selector(UISceneDelegate.sceneWillEnterForeground(_:)), scene: scene)
    }

    /// "Open in iDesk" from Files / a signing app: install the shared IPAs.
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        let ipas = URLContexts.map(\.url).filter { $0.pathExtension.lowercased() == "ipa" }
        GuestStore.shared.install(ipas: ipas) { results in
            var next: String?
            #if !targetEnvironment(simulator)
            if !GuestStore.canLoadOutsideBundle { next = LaunchDiagnostics.installTip }
            #endif
            DesktopModel.shared.notice = GuestStore.summary(of: results, next: next)
        }
    }
}

/// Controller screen on the iPhone: follows device rotation; mouse mode is always landscape.
final class PhoneHostingController: UIHostingController<ControllerView> {
    private static var landscapeOnly = false

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        Self.landscapeOnly ? .landscape : UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }

    /// Three-finger swipes are trackpad gestures here, not iOS's undo / redo / copy gestures.
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }

    static func setLandscape(_ on: Bool) {
        landscapeOnly = on
        guard let window = PhoneWindow.current, let scene = window.windowScene else { return }
        window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        // Entering mouse mode: rotate to landscape now. Leaving: back to portrait, unless the iPhone is held sideways.
        // (Only allowing portrait again is not enough: with rotation lock on, iOS would keep the screen landscape.)
        if on, !scene.interfaceOrientation.isLandscape {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { _ in }
        } else if !on, scene.interfaceOrientation.isLandscape, !UIDevice.current.orientation.isLandscape {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
        }
    }
}

/// External display (HDMI/USB-C): shows the desktop. This scene receives no touches,
/// so all input goes through DesktopModel (self-drawn pointer + own hit testing).
final class ExternalSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    /// The desktop view on the external display, mirrored on the iPhone in mouse mode.
    static weak var desktopView: UIView?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        ExternalDisplay.connected(windowScene.screen)
        NotificationCenter.default.post(name: .iDeskExternalDisplay, object: true)
        let model = DesktopModel.shared

        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = .dark          // menus and panels match iDesk's dark windows
        let host = UIHostingController(rootView: DesktopView(model: model))
        host.view.backgroundColor = .black
        // The desktop sits in a plain root: it is laid out smaller (or larger) than the screen and scaled to fill it.
        let root = UIViewController()
        root.view.backgroundColor = .black
        root.addChild(host)
        host.safeAreaRegions = []
        host.view.layer.anchorPoint = .zero
        host.view.autoresizingMask = []          // fitToScreen alone sizes this transformed view
        root.view.addSubview(host.view)
        host.didMove(toParent: root)
        window.rootViewController = root
        window.isHidden = false
        Self.desktopView = host.view
        self.window = window
        self.desktop = host.view
        fitToScreen()
        scaleObserver = NotificationCenter.default.addObserver(forName: ExternalDisplay.scaleChanged,
                                                               object: nil, queue: .main) { [weak self] _ in
            self?.fitToScreen()
        }
        // A new resolution (automatic at connection, or from Settings): the desktop takes the screen's new size.
        // The scene does not resize its window by itself when the mode changes after the window exists.
        modeObserver = NotificationCenter.default.addObserver(forName: UIScreen.modeDidChangeNotification,
                                                              object: windowScene.screen, queue: .main) { [weak self] _ in
            self?.fitToScreen()
        }
        DispatchQueue.main.async { [weak self] in self?.fitToScreen() }

        model.externalConnected()
    }

    private var modeObserver: NSObjectProtocol?
    private var scaleObserver: NSObjectProtocol?
    private weak var desktop: UIView?

    private func fitToScreen() {
        guard let window, let desktop, let screen = window.windowScene?.screen else { return }
        let size = screen.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        if window.frame.size != size { window.frame = CGRect(origin: .zero, size: size) }
        let k = ExternalDisplay.effectiveScale(forWidth: size.width)
        let logical = CGSize(width: (size.width / k).rounded(), height: (size.height / k).rounded())
        desktop.transform = .identity
        desktop.bounds = CGRect(origin: .zero, size: logical)
        desktop.layer.position = .zero
        desktop.traitOverrides.displayScale = screen.scale * k      // draw at the screen's pixels, not upscaled
        desktop.transform = CGAffineTransform(scaleX: size.width / logical.width, y: size.height / logical.height)
        DesktopModel.shared.screenSize = logical
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        if let modeObserver { NotificationCenter.default.removeObserver(modeObserver) }
        modeObserver = nil
        if let scaleObserver { NotificationCenter.default.removeObserver(scaleObserver) }
        scaleObserver = nil
        DesktopModel.shared.externalDisconnected()
        ExternalDisplay.disconnected()
        NotificationCenter.default.post(name: .iDeskExternalDisplay, object: false)
        window = nil
    }
}

extension Notification.Name {
    /// A real external display (cable or AirPlay) connected or disconnected; object is true/false.
    static let iDeskExternalDisplay = Notification.Name("iDeskExternalDisplay")
}
