import AppKit

/// Borderless, click-through-capable full-screen overlay used for region and
/// window selection. Spans all displays and floats above everything.
final class OverlayWindow: NSWindow {
    override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing bufferingType: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style, backing: bufferingType, defer: flag)
        configure()
    }

    convenience init() {
        let union = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }
        self.init(contentRect: union.isNull ? NSRect(x: 0, y: 0, width: 1440, height: 900) : union,
                  styleMask: .borderless, backing: .buffered, defer: false)
    }

    private func configure() {
        level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = false
        hasShadow = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

enum OverlayDrawing {
    /// Fill the whole rect dimmed, with `cutout` left clear.
    static func dim(_ bounds: CGRect, cutout: CGRect?) {
        let path = NSBezierPath(rect: bounds)
        if let cutout, !cutout.isNull, !cutout.isEmpty {
            path.append(NSBezierPath(rect: cutout))
        }
        path.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.35).setFill()
        path.fill()
    }

    /// Small dark pill with white text.
    static func pill(text: String, at origin: CGPoint, font: NSFont? = nil) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font ?? NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let rect = CGRect(x: origin.x, y: origin.y,
                          width: size.width + 16, height: size.height + 8)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
        (text as NSString).draw(at: CGPoint(x: rect.minX + 8, y: rect.minY + 4), withAttributes: attrs)
    }

    static func centeredPill(text: String, in bounds: CGRect) {
        let font = NSFont.systemFont(ofSize: 14, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let size = (text as NSString).size(withAttributes: attrs)
        let rect = CGRect(x: bounds.midX - size.width / 2 - 18,
                          y: bounds.height * 0.12,
                          width: size.width + 36, height: size.height + 16)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
        (text as NSString).draw(at: CGPoint(x: rect.minX + 18, y: rect.minY + 8), withAttributes: attrs)
    }
}
