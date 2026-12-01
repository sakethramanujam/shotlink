import AppKit
import ScreenCaptureKit

/// Presents a full-screen overlay highlighting the on-screen window under the
/// cursor; clicking finishes with the chosen SCWindow, Esc cancels.
@MainActor
final class WindowSelectionController: NSWindowController {
    var onFinish: ((SCWindow?) -> Void)?

    private let selectionView: WindowSelectionView

    init(windows: [SCWindow]) {
        selectionView = WindowSelectionView(windows: windows)
        let window = OverlayWindow()
        selectionView.frame = window.contentView?.bounds ?? .zero
        selectionView.autoresizingMask = [.width, .height]
        window.contentView = selectionView
        super.init(window: window)
        selectionView.onFinish = { [weak self] window in
            NSCursor.pop()
            self?.onFinish?(window)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(selectionView)
        NSCursor.pointingHand.push()
        selectionView.updateHighlight(forScreenPoint: NSEvent.mouseLocation)
    }
}

final class WindowSelectionView: NSView {
    var onFinish: ((SCWindow?) -> Void)?

    private let windows: [SCWindow]
    private var highlighted: SCWindow?

    init(windows: [SCWindow]) {
        self.windows = windows
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    /// AppKit global screen point -> highlight state update.
    func updateHighlight(forScreenPoint point: CGPoint) {
        // SCWindow frames are in CG global coordinates (top-left origin).
        let cgPoint = DisplayMath.appKitToCG(CGRect(origin: point, size: .zero)).origin
        let hit = windows.first { $0.frame.contains(cgPoint) }
        if hit?.windowID != highlighted?.windowID {
            highlighted = hit
            needsDisplay = true
        }
    }

    override func mouseMoved(with event: NSEvent) {
        updateHighlight(forScreenPoint: NSEvent.mouseLocation)
    }

    override func mouseDown(with event: NSEvent) {
        updateHighlight(forScreenPoint: NSEvent.mouseLocation)
        onFinish?(highlighted)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onFinish?(nil)
        }
    }

    override func draw(_ dirty: NSRect) {
        guard let highlighted else {
            OverlayDrawing.dim(bounds, cutout: nil)
            OverlayDrawing.centeredPill(text: "Hover a window, click to capture · Esc to cancel", in: bounds)
            return
        }

        let rect = viewRect(for: highlighted.frame)
        OverlayDrawing.dim(bounds, cutout: rect)

        NSColor.controlAccentColor.setStroke()
        let border = NSBezierPath(rect: rect.insetBy(dx: -1, dy: -1))
        border.lineWidth = 2.5
        border.stroke()

        let appName = highlighted.owningApplication?.applicationName ?? "Window"
        let trimmedTitle: String
        if let t = highlighted.title, !t.isEmpty {
            trimmedTitle = String(t.prefix(48))
        } else {
            trimmedTitle = ""
        }
        let label = trimmedTitle.isEmpty ? appName : "\(appName) — \(trimmedTitle)"

        var origin = CGPoint(x: rect.minX, y: rect.minY - 30)
        if origin.y < 8 { origin.y = rect.minY + 8 }
        OverlayDrawing.pill(text: label, at: origin)
    }

    /// SCWindow frame (CG global) -> view coordinates.
    private func viewRect(for cgFrame: CGRect) -> CGRect {
        guard let window else { return .zero }
        let appKitRect = DisplayMath.cgToAppKit(cgFrame)
        let inWindow = window.convertFromScreen(appKitRect)
        return convert(inWindow, from: nil)
    }
}
