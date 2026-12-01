import AppKit

/// The annotation canvas. Annotations are kept in image-point coordinates;
/// the view scales them for display and export, so window resizing and
/// Retina exports need no coordinate rewrites.
final class AnnotationCanvasView: NSView, NSTextFieldDelegate {
    enum Tool: Int {
        case arrow = 0, box, text
    }

    let capture: CapturedImage

    var tool: Tool = .arrow
    var strokeColor: NSColor = .systemRed
    var lineWidth: CGFloat = 3
    var fontSize: CGFloat = 24

    private(set) var annotations: [Annotation] = []
    private var undoStack: [[Annotation]] = []
    private var pending: Annotation?
    private var dragStart: CGPoint?

    private var textField: NSTextField?
    private var textOrigin: CGPoint = .zero

    init(capture: CapturedImage) {
        self.capture = capture
        super.init(frame: NSRect(origin: .zero, size: capture.pointSize))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { capture.pointSize }

    /// Display scale: view points per image point.
    private var viewScale: CGFloat {
        capture.pointSize.width > 0 ? bounds.width / capture.pointSize.width : 1
    }

    // MARK: - Drawing

    override func draw(_ dirty: NSRect) {
        capture.nsImage.draw(in: bounds)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.scaleBy(x: viewScale, y: viewScale)
        for annotation in annotations {
            AnnotationDrawing.draw(annotation)
        }
        if let pending {
            AnnotationDrawing.draw(pending)
        }
        ctx.restoreGState()
    }

    // MARK: - Mouse

    private func modelPoint(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x / viewScale, y: p.y / viewScale)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = modelPoint(event)
        if tool == .text {
            commitText()
            startText(at: point)
            return
        }
        commitText()
        dragStart = point
        pending = Annotation(
            kind: tool == .arrow ? .arrow : .box,
            start: point, end: point,
            color: strokeColor, lineWidth: lineWidth, fontSize: fontSize
        )
    }

    override func mouseDragged(with event: NSEvent) {
        guard var annotation = pending, let start = dragStart else { return }
        var end = modelPoint(event)
        if event.modifierFlags.contains(.shift) {
            end = AnnotationDrawing.constrain(end: end, from: start, kind: annotation.kind)
        }
        annotation.end = end
        pending = annotation
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard var annotation = pending else { return }
        if event.modifierFlags.contains(.shift), let start = dragStart {
            annotation.end = AnnotationDrawing.constrain(end: annotation.end, from: start, kind: annotation.kind)
        }
        let length = hypot(annotation.end.x - annotation.start.x, annotation.end.y - annotation.start.y)
        if length > 3 {
            pushUndo()
            annotations.append(annotation)
        }
        pending = nil
        dragStart = nil
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 { // delete / forward delete = undo
            undo()
        } else {
            super.keyDown(with: event)
        }
    }

    // MARK: - Text editing

    private func startText(at modelOrigin: CGPoint) {
        let origin = CGPoint(x: modelOrigin.x * viewScale, y: modelOrigin.y * viewScale)
        let height = fontSize * viewScale * 1.4
        let field = NSTextField(frame: NSRect(x: origin.x, y: origin.y, width: 160, height: height))
        field.font = .systemFont(ofSize: fontSize * viewScale, weight: .semibold)
        field.textColor = strokeColor
        field.backgroundColor = NSColor.white.withAlphaComponent(0.9)
        field.isBordered = true
        field.bezelStyle = .roundedBezel
        field.focusRingType = .none
        field.placeholderString = "Type, then Enter"
        field.delegate = self
        field.target = self
        field.action = #selector(textAction(_:))
        addSubview(field)
        window?.makeFirstResponder(field)
        textField = field
        textOrigin = modelOrigin
    }

    @objc private func textAction(_ sender: NSTextField) {
        commitText()
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitText()
    }

    func controlTextDidChange(_ obj: Notification) {
        // Grow the field as the user types.
        guard let field = textField else { return }
        let size = (field.stringValue as NSString).size(withAttributes: [.font: field.font!])
        field.frame.size.width = max(160, size.width + 24)
    }

    private func commitText() {
        guard let field = textField else { return }
        textField = nil
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.removeFromSuperview()
        guard !value.isEmpty else { return }
        pushUndo()
        annotations.append(Annotation(
            kind: .text, start: textOrigin, end: textOrigin,
            color: strokeColor, lineWidth: lineWidth, text: value, fontSize: fontSize
        ))
        needsDisplay = true
    }

    // MARK: - Undo / clear

    private func pushUndo() {
        undoStack.append(annotations)
    }

    func undo() {
        commitText()
        guard let previous = undoStack.popLast() else { return }
        annotations = previous
        needsDisplay = true
    }

    func clear() {
        commitText()
        guard !annotations.isEmpty else { return }
        pushUndo()
        annotations.removeAll()
        needsDisplay = true
    }

    // MARK: - Export

    /// Renders the screenshot plus annotations into PNG data at full capture
    /// resolution (Retina-aware).
    func flattenedPNG() -> Data? {
        commitText()
        let pixelWidth = capture.cgImage.width
        let pixelHeight = capture.cgImage.height
        let exportScale = CGFloat(pixelWidth) / capture.pointSize.width

        let image = NSImage(size: NSSize(width: CGFloat(pixelWidth), height: CGFloat(pixelHeight)), flipped: true) { rect in
            self.capture.nsImage.draw(in: rect)
            if let ctx = NSGraphicsContext.current?.cgContext {
                ctx.saveGState()
                ctx.scaleBy(x: exportScale, y: exportScale)
                for annotation in self.annotations {
                    AnnotationDrawing.draw(annotation)
                }
                ctx.restoreGState()
            }
            return true
        }
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
