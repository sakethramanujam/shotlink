import AppKit
import ServiceManagement

@MainActor
final class PreferencesWindowController: NSWindowController, NSTextFieldDelegate {
    private let settings = Settings.shared

    private var modeControl: NSSegmentedControl!
    private var endpointField: NSTextField!
    private var tokenField: NSSecureTextField!
    private var portField: NSTextField!
    private var permissionLabel: NSTextField!
    private var loginCheckbox: NSButton!

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 340),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "ShotLink Preferences"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildUI()
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        refreshPermissionLabel()
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - UI

    private func buildUI() {
        guard let content = window?.contentView else { return }

        modeControl = NSSegmentedControl(labels: ["Local network server", "Custom endpoint"],
                                         trackingMode: .selectOne, target: self, action: #selector(modeChanged))
        modeControl.selectedSegment = settings.shareMode == .local ? 0 : 1

        endpointField = NSTextField(string: settings.endpointURL)
        endpointField.placeholderString = "https://your-server.example/upload"
        endpointField.delegate = self
        endpointField.target = self
        endpointField.action = #selector(fieldCommitted(_:))

        tokenField = NSSecureTextField(string: settings.endpointToken)
        tokenField.placeholderString = "Optional bearer token"
        tokenField.delegate = self
        tokenField.target = self
        tokenField.action = #selector(fieldCommitted(_:))

        portField = NSTextField(string: "\(settings.serverPort)")
        portField.delegate = self
        portField.target = self
        portField.action = #selector(fieldCommitted(_:))

        loginCheckbox = NSButton(checkboxWithTitle: "Launch ShotLink at login",
                                 target: self, action: #selector(loginToggled))
        loginCheckbox.state = settings.launchAtLogin ? .on : .off

        permissionLabel = NSTextField(labelWithString: "")
        permissionLabel.font = .systemFont(ofSize: 11)
        permissionLabel.textColor = .secondaryLabelColor

        let permissionButton = NSButton(title: "Grant Screen Recording…", target: self, action: #selector(openPermissionSettings))
        let folderButton = NSButton(title: "Open Shots Folder", target: self, action: #selector(openShotsFolder))

        let grid = NSGridView(views: [
            [label("Sharing:"), modeControl],
            [label("Endpoint:"), endpointField],
            [label("Token:"), tokenField],
            [label("Server port:"), portField],
            [label(""), loginCheckbox],
            [label("Permissions:"), NSStackView(views: [permissionLabel, permissionButton])],
            [label(""), folderButton],
        ])
        grid.rowSpacing = 14
        grid.columnSpacing = 12
        grid.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(grid)

        endpointField.translatesAutoresizingMaskIntoConstraints = false
        tokenField.translatesAutoresizingMaskIntoConstraints = false
        portField.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            grid.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            endpointField.widthAnchor.constraint(equalToConstant: 300),
            tokenField.widthAnchor.constraint(equalToConstant: 300),
            portField.widthAnchor.constraint(equalToConstant: 80),
        ])

        updateEndpointEnabledState()
    }

    private func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.alignment = .right
        return field
    }

    private func updateEndpointEnabledState() {
        let endpointMode = settings.shareMode == .endpoint
        endpointField.isEnabled = endpointMode
        tokenField.isEnabled = endpointMode
        portField.isEnabled = !endpointMode
    }

    // MARK: - Actions

    @objc private func modeChanged() {
        settings.shareMode = modeControl.selectedSegment == 0 ? .local : .endpoint
        updateEndpointEnabledState()
    }

    @objc private func fieldCommitted(_ sender: NSTextField) {
        applyFields()
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        applyFields()
    }

    private func applyFields() {
        if endpointField.stringValue != settings.endpointURL {
            settings.endpointURL = endpointField.stringValue
        }
        if tokenField.stringValue != settings.endpointToken {
            settings.endpointToken = tokenField.stringValue
        }
        let portText = portField.stringValue.trimmingCharacters(in: .whitespaces)
        if let port = Int(portText), (1024...65535).contains(port), port != settings.serverPort {
            settings.serverPort = port
        } else {
            portField.stringValue = "\(settings.serverPort)"
        }
    }

    @objc private func loginToggled() {
        let enabled = loginCheckbox.state == .on
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            settings.launchAtLogin = enabled
        } catch {
            loginCheckbox.state = settings.launchAtLogin ? .on : .off
            (NSApp.delegate as? AppDelegate)?.showError(error)
        }
    }

    @objc private func openPermissionSettings() {
        CGRequestScreenCaptureAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    @objc private func openShotsFolder() {
        (NSApp.delegate as? AppDelegate)?.openShotsFolder()
    }

    private func refreshPermissionLabel() {
        let granted = CGPreflightScreenCaptureAccess()
        permissionLabel.stringValue = granted ? "Screen Recording: granted ✓" : "Screen Recording: needed"
        permissionLabel.textColor = granted ? .systemGreen : .systemOrange
    }
}
