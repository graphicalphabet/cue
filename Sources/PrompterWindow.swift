import AppKit

/// A panel that never takes focus and may sit over the menu bar.
final class PrompterPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
final class PrompterWindowController {
    let panel: PrompterPanel
    let view: PrompterView
    var onMoved: ((CGPoint) -> Void)?
    private var applying = false

    var isVisible: Bool { panel.isVisible }

    init() {
        let rect = NSRect(x: 0, y: 0, width: 560, height: 170)
        panel = PrompterPanel(contentRect: rect,
                              styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered,
                              defer: false)
        view = PrompterView(frame: rect)
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = view

        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.applying else { return }
                self.onMoved?(self.panel.frame.origin)
            }
        }
    }

    func show() { panel.orderFrontRegardless() }
    func hide() { panel.orderOut(nil) }

    func apply(_ s: AppSettings) {
        applying = true
        defer { applying = false }

        panel.sharingType = s.hideFromCapture ? NSWindow.SharingType.none : NSWindow.SharingType.readOnly
        let notch = s.displayMode == .notch
        view.isNotch = notch
        view.mirror = s.mirror
        view.eyeLineFraction = CGFloat(s.eyeLine)
        panel.hasShadow = !notch
        panel.level = notch ? NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1) : .floating

        let layout = frame(for: s)
        view.topInset = layout.inset
        view.notchWidth = layout.notchWidth
        if panel.frame != layout.frame { panel.setFrame(layout.frame, display: true) }
    }

    private func frame(for s: AppSettings) -> (frame: NSRect, inset: CGFloat, notchWidth: CGFloat) {
        let w = CGFloat(s.width)
        let h = CGFloat(s.height)

        if s.displayMode == .notch {
            let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens[0]
            let f = screen.frame
            let notchHeight = screen.safeAreaInsets.top
            var notchWidth: CGFloat = 0
            if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
                notchWidth = max(0, right.minX - left.maxX)
            }
            let width = max(w, notchWidth + 80)
            // Hang the panel from just below the notch (or the menu bar on screens
            // without one), so the menu bar either side stays usable.
            let top = notchHeight > 0 ? f.maxY - notchHeight : screen.visibleFrame.maxY
            return (NSRect(x: f.midX - width / 2, y: top - h, width: width, height: h), 0, notchWidth)
        }

        let screen = NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        var origin = CGPoint(x: vf.midX - w / 2, y: vf.maxY - h - 24)
        if let saved = s.floatingOrigin {
            let candidate = NSRect(origin: saved, size: CGSize(width: w, height: h))
            if NSScreen.screens.contains(where: { $0.frame.intersects(candidate) }) { origin = saved }
        }
        return (NSRect(origin: origin, size: CGSize(width: w, height: h)), 0, 0)
    }
}
