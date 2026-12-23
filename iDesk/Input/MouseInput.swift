import GameController
import Combine
import QuartzCore
import UIKit

/// A real mouse (USB or Bluetooth). Two ways in, and iDesk draws its own pointer on the external display either way
/// (iOS shows no pointer there):
/// - GameController (`GCMouse`): raw motion, buttons and wheel, with nothing on the iPhone's screen. Preferred.
///   Whether iOS hands a mouse to an iPhone app this way depends on the device and the iOS version, so it is only
///   known by trying (the Mouse check screen counts what arrives).
/// - AssistiveTouch: iOS's own pointer on the iPhone's screen, which TrackpadView reads (hover, pointer touches,
///   wheel). The fallback; while GameController delivers, its events are ignored so nothing is handled twice.
final class MouseInput: ObservableObject {
    static let shared = MouseInput()
    var scrollSpeed: CGFloat = 12

    enum Source { case none, gameController, assistiveTouch }

    @Published private(set) var mouseConnected = false
    @Published private(set) var mouseActive = false      // actually received mouse data
    @Published private(set) var source: Source = .none   // which path the mouse input arrives through
    @Published private(set) var keyboardConnected = false

    /// What has arrived through each path since launch, for the Mouse check screen (read on a timer, not published:
    /// a mouse sends hundreds of events a second).
    struct Counters {
        var miceFound = 0, connects = 0, disconnects = 0, withoutInput = 0
        var moves = 0, buttons = 0, rightButtons = 0, middleButtons = 0, scrolls = 0
        var pointerHover = 0, pointerPresses = 0, pointerRightPresses = 0, pointerScrolls = 0
        var lastMouseName = ""
    }
    private(set) var counters = Counters()

    /// Last GameController event; while recent, the AssistiveTouch path stands aside (see TrackpadView).
    private(set) var lastEvent: CFTimeInterval = 0
    var recentlyActive: Bool { CACurrentMediaTime() - lastEvent < 0.4 }

    private var attached = Set<ObjectIdentifier>()

    /// Motion and wheel waiting for the main thread. A mouse reports up to 1000 times a second; moving the desktop
    /// pointer (hover, hot corners, a SwiftUI redraw) for each report lags behind, so reports that arrive before the
    /// main thread gets to them are added up and applied once.
    private let pendingLock = NSLock()
    private var pendingMove = CGVector.zero, pendingScroll = CGVector.zero
    private var pendingMoveCount = 0, pendingScrollCount = 0
    private var flushQueued = false

    private func queue(move: CGVector = .zero, scroll: CGVector = .zero,
                       moves: Int = 0, scrolls: Int = 0) {
        pendingLock.lock()
        pendingMove.dx += move.dx; pendingMove.dy += move.dy
        pendingScroll.dx += scroll.dx; pendingScroll.dy += scroll.dy
        pendingMoveCount += moves
        pendingScrollCount += scrolls
        let schedule = !flushQueued
        flushQueued = true
        pendingLock.unlock()
        if schedule { DispatchQueue.main.async { [weak self] in self?.flush() } }
    }

    /// Applies what has added up (on the main thread). Buttons call it first, so a click lands where the pointer is.
    private func flush() {
        pendingLock.lock()
        let move = pendingMove, scroll = pendingScroll
        let moves = pendingMoveCount, scrolls = pendingScrollCount
        pendingMove = .zero; pendingScroll = .zero
        pendingMoveCount = 0; pendingScrollCount = 0
        flushQueued = false
        pendingLock.unlock()
        if moves > 0 || scrolls > 0 {
            touch()
            counters.moves += moves
            counters.scrolls += scrolls
        }
        let model = DesktopModel.shared
        if move != .zero { model.moveCursor(dx: move.dx, dy: move.dy) }
        if scroll != .zero { model.scroll(dx: scroll.dx, dy: scroll.dy) }
    }

    /// Pointer acceleration, as on a computer: slow, small movements stay precise (about 1:1), quick ones go
    /// further, so one sweep of the hand crosses a large display.
    private static func accelerated(_ dx: CGFloat, _ dy: CGFloat) -> CGVector {
        let k = InputSettings.pointerSpeed / CGFloat(InputSettings.defaultPointer)
        let gain = k * (1 + min(hypot(dx, dy), 40) / 14)
        return CGVector(dx: dx * gain, dy: dy * gain)
    }

    /// Called by TrackpadView when the indirect pointer (mouse via AssistiveTouch) is active.
    func indirectPointerSeen() {
        if source != .gameController {
            source = .assistiveTouch
            mouseConnected = true
            mouseActive = true
        }
    }

    /// TrackpadView's AssistiveTouch events, counted for the Mouse check screen.
    enum PointerEvent { case hover, press, rightPress, scroll }
    func count(_ event: PointerEvent) {
        switch event {
        case .hover: counters.pointerHover += 1
        case .press: counters.pointerPresses += 1
        case .rightPress: counters.pointerRightPresses += 1
        case .scroll: counters.pointerScrolls += 1
        }
    }

    func start() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: .GCMouseDidConnect, object: nil, queue: .main) { [weak self] note in
            guard let self, let mouse = note.object as? GCMouse else { return }
            self.counters.connects += 1
            self.attach(mouse, attempt: 0)
            self.refresh()
        }
        nc.addObserver(forName: .GCMouseDidDisconnect, object: nil, queue: .main) { [weak self] note in
            guard let self else { return }
            self.counters.disconnects += 1
            if let mouse = note.object as? GCMouse { self.attached.remove(ObjectIdentifier(mouse)) }
            self.refresh()
        }
        nc.addObserver(forName: .GCMouseDidBecomeCurrent, object: nil, queue: .main) { [weak self] note in
            if let mouse = note.object as? GCMouse { self?.attach(mouse, attempt: 0) }
        }
        nc.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        nc.addObserver(forName: .GCKeyboardDidDisconnect, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        // Coming back to the foreground: GameController may hand over mice it did not report while in the background.
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            GCMouse.mice().forEach { self?.attach($0, attempt: 0) }
            self?.refresh()
        }
        let mice = GCMouse.mice()
        counters.miceFound = mice.count
        mice.forEach { attach($0, attempt: 0) }
        refresh()
    }

    private func refresh() {
        let mice = GCMouse.mice()
        counters.miceFound = mice.count
        if !mice.isEmpty { mouseConnected = true }
        else if source != .assistiveTouch { mouseConnected = false }
        keyboardConnected = GCKeyboard.coalesced != nil
    }

    private func touch() {
        lastEvent = CACurrentMediaTime()
        if source != .gameController { source = .gameController }
        if !mouseConnected { mouseConnected = true }
        if !mouseActive { mouseActive = true }
    }

    /// Sets up the handlers. A freshly connected mouse may not have its input profile yet: try again a few times.
    private func attach(_ mouse: GCMouse, attempt: Int) {
        guard !attached.contains(ObjectIdentifier(mouse)) else { return }
        guard let input = mouse.mouseInput else {
            if attempt == 0 { counters.withoutInput += 1 }
            if attempt < 6 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 * Double(attempt + 1)) { [weak self] in
                    self?.attach(mouse, attempt: attempt + 1)
                }
            }
            return
        }
        attached.insert(ObjectIdentifier(mouse))
        counters.lastMouseName = mouse.vendorName ?? ""
        let model = DesktopModel.shared

        input.mouseMovedHandler = { [weak self] _, dx, dy in
            // GameController's Y axis points up, the screen's points down.
            self?.queue(move: Self.accelerated(CGFloat(dx), CGFloat(-dy)), moves: 1)
        }
        input.leftButton.pressedChangedHandler = { [weak self] _, _, pressed in
            DispatchQueue.main.async {
                self?.flush()
                self?.touch()
                if pressed { self?.counters.buttons += 1 }
                if pressed { model.physicalPress() } else { model.physicalRelease() }
            }
        }
        input.rightButton?.pressedChangedHandler = { [weak self] _, _, pressed in
            DispatchQueue.main.async {
                self?.flush()
                self?.touch()
                if pressed { self?.counters.rightButtons += 1; model.rightClick() }
            }
        }
        input.middleButton?.pressedChangedHandler = { [weak self] _, _, pressed in
            DispatchQueue.main.async {
                self?.flush()
                self?.touch()
                if pressed { self?.counters.middleButtons += 1; model.middleClick() }
            }
        }
        input.scroll.valueChangedHandler = { [weak self] _, x, y in
            let speed = (self?.scrollSpeed ?? 12) * InputSettings.scrollSpeed / CGFloat(InputSettings.defaultScroll)
            let k = speed * InputSettings.scrollDirection
            // GCMouse reports the wheel's vertical motion on the first axis (down is positive), horizontal on the second.
            self?.queue(scroll: CGVector(dx: CGFloat(y) * k, dy: CGFloat(x) * k), scrolls: 1)
        }
    }
}
