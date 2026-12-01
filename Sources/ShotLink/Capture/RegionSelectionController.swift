import AppKit

/// Presents a full-screen overlay; user drags a rectangle. Finishes with the
/// selected rect in AppKit global screen coordinates, or nil on cancel.
@MainActor
final class RegionSelectionController: NSWindowController {
    var onFinish: ((CGRect?) -> Void)?

    private let selectionView = RegionSelectionView()

    init() {
        let window = OverlayWindow()
        selectionView.frame = window.contentView?.bounds ?? .zero
        selectionView.autoresizingMask = [.width, .height]
        window.contentView = selectionView
        super.init(window: window)
        selectionView.onFinish = { [weak self] rect in self?.finish(rect) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(selectionView)
        NSCursor.crosshair.push()
    }

    private func finish(_ rectInView: CGRect?) {
        NSCursor.pop()
        var screenRect: CGRect?
        if let rectInView, let window {
            let windowRect = selectionView.convert(rectInView, to: nil)
            screenRect = window.convertToScreen(windowRect)
        }
        onFinish?(screenRect)
    }
}

final class RegionSelectionView: NSView {
    var onFinish: ((CGRect?) -> Void)?

    private var dragStart: CGPoint?
    private var dragCurrent: CGPoint?
    private var mouse: CGPoint?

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

    // MARK: Mouse

    override func mouseMoved(with event: NSEvent) {
        mouse = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        dragStart = p
        dragCurrent = p
        mouse = p
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        dragCurrent = convert(event.locationInWindow, from: nil)
        mouse = dragCurrent
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        dragCurrent = convert(event.locationInWindow, from: nil)
        if let start = dragStart, let current = dragCurrent {
            let rect = normalizedRect(start, current)
            if rect.width > 4 && rect.height > 4 {
                onFinish?(rect)
                return
            }
        }
        dragStart = nil
        dragCurrent = nil
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onFinish?(nil)
        }
    }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        let selection: CGRect? = {
            guard let dragStart, let dragCurrent else { return nil }
            return normalizedRect(dragStart, dragCurrent)
        }()

        OverlayDrawing.dim(bounds, cutout: selection)

        if let selection {
            // Border around the selection.
            NSColor.controlAccentColor.setStroke()
            let border = NSBezierPath(rect: selection)
            border.lineWidth = 1.5
            border.stroke()

            // Size label.
            let label = "\(Int(selection.width)) × \(Int(selection.height))"
            var origin = CGPoint(x: selection.maxX - 90, y: selection.maxY + 8)
            if origin.y + 26 > bounds.height { origin.y = selection.maxY - 30 }
            if origin.x < 8 { origin.x = selection.minX }
            OverlayDrawing.pill(text: label, at: origin)
        } else if let mouse {
            // Crosshair before a drag starts.
            NSColor.white.withAlphaComponent(0.6).setStroke()
            let cross = NSBezierPath()
            cross.lineWidth = 0.5
            cross.move(to: CGPoint(x: 0, y: mouse.y))
            cross.line(to: CGPoint(x: bounds.width, y: mouse.y))
            cross.move(to: CGPoint(x: mouse.x, y: 0))
            cross.line(to: CGPoint(x: mouse.x, y: bounds.height))
            cross.stroke()
        }

        if selection == nil {
            OverlayDrawing.centeredPill(text: "Drag to select a region · Esc to cancel", in: bounds)
        }
    }

    private func normalizedRect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
               width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}
