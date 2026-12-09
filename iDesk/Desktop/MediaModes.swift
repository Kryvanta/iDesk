import SwiftUI
import WebKit

// MARK: - Floating video

/// Window menu > Floating video: the biggest video on the page fills the window, which shrinks to a small player in
/// the corner and stays on top of the other windows; the same item (or the green button) brings the page back.
enum FloatingVideo {
    /// Marks the biggest video (playing first) and makes it fill the page; returns false when there is none.
    static let enterScript = """
    (() => {
      const vids = Array.from(document.querySelectorAll('video')).filter(v => v.getClientRects().length);
      if (!vids.length) return false;
      vids.sort((a, b) => (b.paused ? 0 : 1) - (a.paused ? 0 : 1) || (b.clientWidth * b.clientHeight) - (a.clientWidth * a.clientHeight));
      const v = vids[0];
      if (!document.getElementById('idesk-float-css')) {
        const st = document.createElement('style'); st.id = 'idesk-float-css';
        st.textContent = 'html.idesk-float, html.idesk-float body{overflow:hidden!important}'
          + 'video.idesk-float-video{position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;'
          + 'max-width:none!important;max-height:none!important;z-index:2147483647!important;background:#000!important;object-fit:contain!important;transform:none!important}';
        (document.head || document.documentElement).appendChild(st);
      }
      v.classList.add('idesk-float-video');
      document.documentElement.classList.add('idesk-float');
      if (v.paused) v.play().catch(() => {});
      return true;
    })()
    """
    static let exitScript = """
    document.querySelectorAll('.idesk-float-video').forEach(v => v.classList.remove('idesk-float-video'));
    document.documentElement.classList.remove('idesk-float');
    """
}

extension DesktopModel {
    func toggleFloatingVideo(_ w: DeskWindow) {
        guard let web = w.webView else { return }
        if let r = w.floatingRestore {
            web.evaluateJavaScript(FloatingVideo.exitScript)
            w.floatingRestore = nil
            w.keepOnTop = r.keepOnTop
            w.isMaximized = r.maximized
            w.isSnapped = r.snapped
            w.frame = r.frame
            focus(w)
            return
        }
        web.evaluateJavaScript(FloatingVideo.enterScript) { [weak self, weak w] result, _ in
            guard let self, let w else { return }
            guard result as? Bool == true else { self.showToast(String(localized: "No video on this page")); return }
            if w.isFullscreen { self.setFullscreen(w, false) }
            w.floatingRestore = (w.frame, w.isMaximized, w.isSnapped, w.keepOnTop)
            let width: CGFloat = min(480, self.desktopArea.width * 0.35)
            let size = CGSize(width: width, height: (width * 9 / 16).rounded() + Layout.titleBar)
            w.isMaximized = false
            w.isSnapped = false
            w.frame = CGRect(x: self.desktopArea.maxX - size.width - 16, y: self.desktopArea.maxY - size.height - 16,
                             width: size.width, height: size.height)
            w.keepOnTop = true
            self.focus(w)
        }
    }
}

// MARK: - Presentation mode

/// Window menu > Present: the window goes fullscreen and the iPhone becomes a remote (next, previous, a laser
/// pointer that follows the finger, the time since the start).
struct PresentationState {
    let window: UUID
    let started = Date()
}

extension DesktopModel {
    func startPresentation(_ w: DeskWindow) {
        closePanels()
        if w.floatingRestore != nil { toggleFloatingVideo(w) }
        focus(w)
        setFullscreen(w, true)
        presentation = PresentationState(window: w.id)
    }

    func endPresentation() {
        if let id = presentation?.window, let w = windows.first(where: { $0.id == id }), w.isFullscreen { setFullscreen(w, false) }
        presentation = nil
        laser = nil
    }

    /// Next / previous slide: arrow keys for slides, page keys for a PDF.
    func presentationStep(_ delta: Int) {
        guard let id = presentation?.window, let w = windows.first(where: { $0.id == id }) else { return }
        focus(w)
        let pdf = w.currentURL.pathExtension.lowercased() == "pdf"
        let key = pdf ? (delta > 0 ? "PageDown" : "PageUp") : (delta > 0 ? "ArrowRight" : "ArrowLeft")
        let code = pdf ? (delta > 0 ? 34 : 33) : (delta > 0 ? 39 : 37)
        sendKey(key, code, false)
    }
}

/// The red dot of the laser pointer.
struct LaserDot: View {
    let point: CGPoint
    var body: some View {
        Circle().fill(Color.red)
            .frame(width: 16, height: 16)
            .shadow(color: .red, radius: 10)
            .shadow(color: .red.opacity(0.6), radius: 22)
            .offset(x: point.x - 8, y: point.y - 8)
            .allowsHitTesting(false)
    }
}

/// On the iPhone while presenting: previous / next, a pad for the laser pointer, the time, and End.
struct PresentationRemote: View {
    @ObservedObject var model: DesktopModel
    let state: PresentationState

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Label("Presenting", systemImage: "play.rectangle.fill").font(.headline)
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(Self.elapsed(since: state.started, now: ctx.date)).font(.title3.monospacedDigit())
                }
            }
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color(white: 0.13))
                    .overlay(Text("Hold and move your finger here for the laser pointer")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            let s = model.screenSize
                            model.laser = CGPoint(x: min(max(0, g.location.x / geo.size.width), 1) * s.width,
                                                  y: min(max(0, g.location.y / geo.size.height), 1) * s.height)
                        }
                        .onEnded { _ in model.laser = nil })
            }
            HStack(spacing: 14) {
                Button { model.presentationStep(-1) } label: {
                    Label("Previous", systemImage: "chevron.left").frame(maxWidth: .infinity, minHeight: 64)
                }
                Button { model.presentationStep(1) } label: {
                    Label("Next", systemImage: "chevron.right").frame(maxWidth: .infinity, minHeight: 64)
                }
            }
            .buttonStyle(.borderedProminent)
            .font(.title3.weight(.semibold))
            Button(role: .destructive) { model.endPresentation() } label: {
                Text("End presentation").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
        }
        .padding(16)
    }

    static func elapsed(since start: Date, now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

// MARK: - Volume of web videos

/// On iOS a page cannot change a video's hardware volume via HTMLMediaElement.volume (the iPhone's hardware buttons
/// control it), so a player's volume slider only mutes at 0 unless Web Audio attenuates it. Here, routable media passes
/// through a GainNode (combined with iDesk's master web volume), and if Web Audio is suspended or the stream is
/// cross-origin, page-initiated slider changes are forwarded to iDesk's native volume controller.
enum WebVolume {
    static let messageName = "ideskVolume"

    static let script = WKUserScript(source: #"""
    (() => {
      const proto = HTMLMediaElement.prototype;
      if (proto.__ideskVolume) return; proto.__ideskVolume = true;
      const volumes = new WeakMap(), routes = new WeakMap();
      const unroutable = new WeakSet(), masterMuted = new WeakSet();
      const tracked = new Set(), pending = new Set(), refs = new WeakMap();
      function refFor(el) {
        let r = refs.get(el);
        if (!r) { r = typeof WeakRef === 'function' ? new WeakRef(el) : { deref: () => el }; refs.set(el, r); }
        return r;
      }
      function drainRefs(set, fn) {
        for (const r of Array.from(set)) {
          const el = r.deref();
          if (!el || (!el.isConnected && el.paused)) { set.delete(r); continue; }
          fn(el);
        }
      }
      let ctx = null, masterVolume = 1, userInteracted = false, lastNativeSent = -1;

      function routable(el) {
        if (unroutable.has(el)) return false;
        const src = el.currentSrc || el.src || '';
        if (!src || src.startsWith('blob:') || src.startsWith('data:') || src.startsWith('file:')) return true;
        try { return new URL(src, location.href).origin === location.origin || !!el.crossOrigin; } catch (e) { return false; }
      }

      function context() {
        if (!ctx) {
          try { ctx = new (window.AudioContext || window.webkitAudioContext)(); } catch (e) { return null; }
          ctx.onstatechange = () => {
            if (ctx && ctx.state === 'running') {
              drainRefs(pending, el => applyTo(el, false));
            }
          };
        }
        if (ctx.state !== 'running') ctx.resume().catch(() => {});
        return ctx;
      }

      function postNativeVolume(v) {
        const clamped = Math.max(0, Math.min(1, Number(v)));
        if (Math.abs(clamped - lastNativeSent) < 0.01) return;
        lastNativeSent = clamped;
        const h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.ideskVolume;
        if (h) h.postMessage({ volume: clamped });
      }

      function applyTo(el, fromPageSet) {
        if (!el) return;
        const elRef = refFor(el);
        tracked.add(elRef);
        const pageVol = volumes.has(el) ? volumes.get(el) : 1;
        const eff = Math.max(0, Math.min(1, pageVol * masterVolume));

        if (masterVolume <= 0.005) {
          if (!el.muted) { el.muted = true; masterMuted.add(el); }
        } else if (masterMuted.has(el)) {
          masterMuted.delete(el);
          el.muted = false;
        }

        if (routable(el)) {
          let r = routes.get(el);
          if (!r) {
            if (eff >= 1) { pending.delete(elRef); return; }
            const c = context();
            if (!c || c.state !== 'running') {
              pending.add(elRef);
              if (fromPageSet && (userInteracted || !el.paused)) postNativeVolume(pageVol);
              return;
            }
            try {
              const gain = c.createGain();
              c.createMediaElementSource(el).connect(gain).connect(c.destination);
              r = { gain };
              routes.set(el, r);
            } catch (e) {
              unroutable.add(el);
              pending.delete(elRef);
              if (fromPageSet && (userInteracted || !el.paused)) postNativeVolume(pageVol);
              return;
            }
          }
          pending.delete(elRef);
          r.gain.gain.value = eff;
          return;
        }

        if (fromPageSet && (userInteracted || !el.paused)) {
          postNativeVolume(pageVol);
        }
      }

      window.__ideskSetMasterVolume = function(v) {
        masterVolume = Math.max(0, Math.min(1, Number(v)));
        document.querySelectorAll('video, audio').forEach(el => applyTo(el, false));
        drainRefs(tracked, el => applyTo(el, false));
      };

      const markUser = () => {
        userInteracted = true;
        if (pending.size > 0) context();
      };
      ['pointerdown', 'mousedown', 'touchstart', 'keydown', 'input', 'change'].forEach(ev => {
        window.addEventListener(ev, markUser, true);
      });

      document.addEventListener('play', e => {
        if (e.target instanceof HTMLMediaElement) {
          context();
          applyTo(e.target, false);
        }
      }, true);

      Object.defineProperty(proto, 'volume', {
        configurable: true, enumerable: true,
        get() { return volumes.has(this) ? volumes.get(this) : 1; },
        set(v) {
          v = Number(v);
          if (!(v >= 0 && v <= 1)) throw new DOMException('The volume must be between 0 and 1.', 'IndexSizeError');
          if (volumes.get(this) === v) return;
          volumes.set(this, v);
          applyTo(this, true);
          this.dispatchEvent(new Event('volumechange'));
        }
      });
    })();
    """#, injectionTime: .atDocumentStart, forMainFrameOnly: false)
}

final class VolumeBridge: NSObject, WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let level = body["volume"] as? Double else { return }
        MediaControl.shared.setVolume(Float(level), fromPage: true)
    }
}
