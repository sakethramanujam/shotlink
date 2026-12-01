import AppKit
import UniformTypeIdentifiers

@MainActor
final class EditorWindowController: NSWindowController, NSWindowDelegate {
    let capture: CapturedImage
    let canvas: AnnotationCanvasView

    var onShare: ((Data) -> Void)?
    var onClose: (() -> Void)?

    private var toolSegments: NSSegmentedControl!
    private var statusLabel: NSTextField!
    private let toolbarHeight: CGFloat = 46

    init(capture: CapturedImage) {
        self.capture = capture
        self.canvas = AnnotationCanvasView(capture: capture)

        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxWidth = screen.width * 0.8
        let maxHeight = screen.height * 0.8 - 46
        let points = capture.pointSize
        let fit = min(1, maxWidth / points.width, maxHeight / points.height)
        let canvasSize = NSSize(width: max(1, floor(points.width * fit)),
                                height: max(1, floor(points.height * fit)))
        let contentWidth = max(canvasSize.width, 640)
        let contentHeight = canvasSize.height + 46

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: NSSize(width: contentWidth, height: contentHeight)),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "ShotLink — Annotate"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 640, height: 240)

        super.init(window: window)
        window.delegate = self
        buildUI(canvasSize: canvasSize, contentWidth: contentWidth, contentHeight: contentHeight)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - UI

    private func buildUI(canvasSize: NSSize, contentWidth: CGFloat, contentHeight: CGFloat) {
        guard let content = window?.contentView else { return }

        // Canvas below the toolbar.
        canvas.frame = NSRect(x: 0, y: 0, width: contentWidth, height: contentHeight - toolbarHeight)
        canvas.autoresizingMask = [.width, .height]
        content.addSubview(canvas)

        let toolbar = NSView(frame: NSRect(x: 0, y: contentHeight - toolbarHeight,
                                           width: contentWidth, height: toolbarHeight))
        toolbar.autoresizingMask = [.width, .minYMargin]
        content.addSubview(toolbar)

        let separator = NSBox(frame: NSRect(x: 0, y: 0, width: contentWidth, height: 1))
        separator.boxType = .separator
        separator.autoresizingMask = [.width, .maxYMargin]
        toolbar.addSubview(separator)

        // Tool segments: arrow / box / text.
        toolSegments = NSSegmentedControl(
            images: [
                symbol("arrow.up.right", fallback: "↗"),
                symbol("rectangle", fallback: "▭"),
                symbol("textformat", fallback: "T"),
            ],
            trackingMode: .selectOne,
            target: self,
            action: #selector(toolChanged(_:))
        )
        toolSegments.selectedSegment = 0
        toolSegments.toolTip = "Tool: Arrow / Box / Text"

        // Color.
        let colorWell = NSColorWell()
        colorWell.color = .systemRed
        colorWell.target = self
        colorWell.action = #selector(colorChanged(_:))
        colorWell.toolTip = "Annotation color"
        colorWell.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            colorWell.widthAnchor.constraint(equalToConstant: 28),
            colorWell.heightAnchor.constraint(equalToConstant: 24),
        ])

        // Line width.
        let widthPopup = NSPopUpButton()
        widthPopup.addItems(withTitles: ["2 pt", "3 pt", "5 pt", "8 pt"])
        widthPopup.selectItem(at: 1)
        widthPopup.target = self
        widthPopup.action = #selector(widthChanged(_:))
        widthPopup.toolTip = "Stroke width"

        // Font size (for text tool).
        let fontPopup = NSPopUpButton()
        fontPopup.addItems(withTitles: ["16 px", "24 px", "32 px", "48 px"])
        fontPopup.selectItem(at: 1)
        fontPopup.target = self
        fontPopup.action = #selector(fontChanged(_:))
        fontPopup.toolTip = "Text size"

        let undoButton = button(symbol: "arrow.uturn.backward", fallback: "Undo", action: #selector(undoClicked))
        undoButton.toolTip = "Undo (⌘Z)"
        undoButton.keyEquivalent = "z"
        undoButton.keyEquivalentModifierMask = [.command]

        let clearButton = button(symbol: "trash", fallback: "Clear", action: #selector(clearClicked))
        clearButton.toolTip = "Remove all annotations"

        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor

        let copyButton = button(symbol: "doc.on.doc", fallback: "Copy", action: #selector(copyClicked))
        copyButton.toolTip = "Copy annotated image to clipboard (⌘C)"
        copyButton.keyEquivalent = "c"
        copyButton.keyEquivalentModifierMask = [.command]

        let saveButton = button(symbol: "square.and.arrow.down", fallback: "Save", action: #selector(saveClicked))
        saveButton.toolTip = "Save annotated image as PNG (⌘S)"
        saveButton.keyEquivalent = "s"
        saveButton.keyEquivalentModifierMask = [.command]

        let shareButton = NSButton(title: "Share Link", target: self, action: #selector(shareClicked))
        shareButton.image = symbol("link", fallback: "")
        shareButton.bezelStyle = .rounded
        shareButton.bezelColor = .controlAccentColor
        shareButton.keyEquivalent = "\r"
        shareButton.keyEquivalentModifierMask = [.command]
        shareButton.toolTip = "Save, copy a shareable link to clipboard (⌘⏎)"

        let stack = NSStackView(views: [
            toolSegments, colorWell, widthPopup, fontPopup,
            undoButton, clearButton,
            statusLabel,
            copyButton, saveButton, shareButton,
        ])
        stack.orientation = .horizontal
        stack.spacing = 10
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: toolbar.trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
        ])
        statusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
    }

    private func symbol(_ name: String, fallback: String) -> NSImage {
        if let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) {
            return image
        }
        return NSImage()
    }

    private func button(symbol: String, fallback: String, action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: fallback)
        let button = NSButton(image: image ?? NSImage(), target: self, action: action)
        button.bezelStyle = .texturedRounded
        return button
    }

    // MARK: - Actions

    @objc private func toolChanged(_ sender: NSSegmentedControl) {
        canvas.tool = AnnotationCanvasView.Tool(rawValue: sender.selectedSegment) ?? .arrow
    }

    @objc private func colorChanged(_ sender: NSColorWell) {
        canvas.strokeColor = sender.color
    }

    @objc private func widthChanged(_ sender: NSPopUpButton) {
        let widths: [CGFloat] = [2, 3, 5, 8]
        canvas.lineWidth = widths[max(0, min(sender.indexOfSelectedItem, widths.count - 1))]
    }

    @objc private func fontChanged(_ sender: NSPopUpButton) {
        let sizes: [CGFloat] = [16, 24, 32, 48]
        canvas.fontSize = sizes[max(0, min(sender.indexOfSelectedItem, sizes.count - 1))]
    }

    @objc private func undoClicked() { canvas.undo() }
    @objc private func clearClicked() { canvas.clear() }

    @objc private func copyClicked() {
        guard let png = canvas.flattenedPNG(), let image = NSImage(data: png) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        setStatus("Image copied ✓")
    }

    @objc private func saveClicked() {
        guard let png = canvas.flattenedPNG() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "shotlink-\(Int(Date().timeIntervalSince1970)).png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try png.write(to: url)
            setStatus("Saved ✓")
        } catch {
            setStatus("Save failed")
        }
    }

    @objc private func shareClicked() {
        guard let png = canvas.flattenedPNG() else { return }
        onShare?(png)
    }

    func setStatus(_ text: String) {
        statusLabel?.stringValue = text
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}
