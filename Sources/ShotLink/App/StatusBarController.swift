import AppKit

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private weak var app: AppDelegate?

    init(app: AppDelegate) {
        self.app = app
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = item.button {
            let image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "ShotLink")
                ?? NSImage(systemSymbolName: "camera", accessibilityDescription: "ShotLink")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "ShotLink — screenshot, annotate, share"
        }

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild(menu)
    }

    // MARK: - Menu construction

    private func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()

        menu.addItem(makeItem("Capture Region", hint: "⌃⇧2", action: #selector(captureRegion)))
        menu.addItem(makeItem("Capture Window", hint: "⌃⇧3", action: #selector(captureWindow)))
        menu.addItem(makeItem("Capture Full Screen", hint: "⌃⇧4", action: #selector(captureFullScreen)))
        menu.addItem(.separator())

        let recent = app?.recentRecords ?? []
        if recent.isEmpty {
            let empty = NSMenuItem(title: "No Recent Shots", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            let header = NSMenuItem(title: "Recent Shots — click to copy link", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            for record in recent.prefix(8) {
                let title = "\(formatter.string(from: record.createdAt)) · \(record.width)×\(record.height)"
                let item = NSMenuItem(title: title, action: #selector(copyRecent(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = record.id
                item.image = NSImage(systemSymbolName: "link", accessibilityDescription: nil)
                if Settings.shared.shareMode == .endpoint && record.url == nil {
                    item.isEnabled = false
                }
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())

        menu.addItem(makeItem("Open Shots Folder", hint: "", action: #selector(openShotsFolder)))
        menu.addItem(makeItem("Preferences…", hint: "", action: #selector(showPreferences)))
        menu.addItem(.separator())
        menu.addItem(makeItem("Quit ShotLink", hint: "⌘Q", action: #selector(quit)))
    }

    private func makeItem(_ title: String, hint: String, action: Selector) -> NSMenuItem {
        let fullTitle = hint.isEmpty ? title : "\(title)  \(hint)"
        let item = NSMenuItem(title: fullTitle, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    // MARK: - Actions

    @objc private func captureRegion() { app?.captureManager.captureRegion() }
    @objc private func captureWindow() { app?.captureManager.captureWindow() }
    @objc private func captureFullScreen() { app?.captureManager.captureFullScreen() }

    @objc private func copyRecent(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        app?.copyLink(for: id)
    }

    @objc private func openShotsFolder() { app?.openShotsFolder() }
    @objc private func showPreferences() { app?.showPreferences() }
    @objc private func quit() { NSApp.terminate(nil) }
}
