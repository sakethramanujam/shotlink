import AppKit
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var shotStore: ShotStore!
    private(set) var captureManager: CaptureManager!
    private var statusBar: StatusBarController!
    private var server: LocalShareServer!
    private var preferences: PreferencesWindowController?
    private var editors = Set<EditorWindowController>()

    /// Cache of recent shots for the (synchronous) menu delegate.
    private(set) var recentRecords: [ShotRecord] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        shotStore = ShotStore()
        server = LocalShareServer(store: shotStore)
        captureManager = CaptureManager()
        statusBar = StatusBarController(app: self)

        captureManager.onImageCaptured = { [weak self] capture in
            self?.openEditor(with: capture)
        }

        if Settings.shared.shareMode == .local {
            server.start(preferredPort: UInt16(clamping: Settings.shared.serverPort))
        }

        HotKeyManager.shared.registerDefaults(
            region: { [weak self] in self?.captureManager.captureRegion() },
            window: { [weak self] in self?.captureManager.captureWindow() },
            fullScreen: { [weak self] in self?.captureManager.captureFullScreen() }
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsChanged),
            name: .shotLinkSettingsChanged,
            object: nil
        )

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }

        Task { await refreshRecents() }

        if !CGPreflightScreenCaptureAccess() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.showPermissionAlert()
            }
        }
    }

    // MARK: - Recents

    func refreshRecents() async {
        recentRecords = await shotStore.history(limit: 50)
    }

    // MARK: - Editor lifecycle

    func openEditor(with capture: CapturedImage) {
        let editor = EditorWindowController(capture: capture)
        editor.onShare = { [weak self, weak editor] png in
            guard let editor else { return }
            self?.share(png: png, from: editor)
        }
        editor.onClose = { [weak self, weak editor] in
            guard let editor else { return }
            self?.editors.remove(editor)
        }
        editors.insert(editor)
        editor.show()
    }

    // MARK: - Sharing

    private func share(png: Data, from editor: EditorWindowController) {
        editor.setStatus("Sharing…")
        let width = editor.capture.cgImage.width
        let height = editor.capture.cgImage.height
        Task { [weak self, weak editor] in
            guard let self else { return }
            do {
                let record = try await self.shotStore.save(
                    png: png,
                    width: width,
                    height: height
                )
                let url: URL
                switch Settings.shared.shareMode {
                case .local:
                    self.ensureServerRunning()
                    guard let localURL = self.server.url(for: record.id) else {
                        throw ShareError.serverUnavailable
                    }
                    url = localURL
                case .endpoint:
                    let uploaded = try await Uploader.shared.upload(png: png, id: record.id)
                    await self.shotStore.attachURL(uploaded, to: record.id)
                    url = uploaded
                }
                await self.finishShare(url: url, record: record, editor: editor)
            } catch {
                await MainActor.run {
                    editor?.setStatus("Share failed")
                    self.showError(error)
                }
            }
        }
    }

    @MainActor
    private func finishShare(url: URL, record: ShotRecord, editor: EditorWindowController?) async {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        Notify.post(title: "ShotLink — Link copied", body: url.absoluteString)
        recentRecords.insert(record, at: 0)
        if recentRecords.count > 50 { recentRecords.removeLast() }
        editor?.setStatus("Link copied ✓")
        editor?.close()
    }

    func copyLink(for id: String) {
        switch Settings.shared.shareMode {
        case .local:
            ensureServerRunning()
            guard let url = server.url(for: id) else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
            Notify.post(title: "ShotLink — Link copied", body: url.absoluteString)
        case .endpoint:
            guard let record = recentRecords.first(where: { $0.id == id }),
                  let urlString = record.url else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(urlString, forType: .string)
            Notify.post(title: "ShotLink — Link copied", body: urlString)
        }
    }

    private func ensureServerRunning() {
        if !server.isRunning {
            server.start(preferredPort: UInt16(clamping: Settings.shared.serverPort))
        }
    }

    // MARK: - Menu actions

    func openShotsFolder() {
        NSWorkspace.shared.open(shotStore.directory)
    }

    func showPreferences() {
        if preferences == nil {
            preferences = PreferencesWindowController()
        }
        preferences?.show()
    }

    // MARK: - Settings

    @objc private func settingsChanged() {
        // Restart the server if the port changed or we switched to local mode.
        let desiredPort = UInt16(clamping: Settings.shared.serverPort)
        switch Settings.shared.shareMode {
        case .local:
            if !server.isRunning || server.port != desiredPort {
                server.start(preferredPort: desiredPort)
            }
        case .endpoint:
            server.stop()
        }
    }

    // MARK: - Permissions

    func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "Screen Recording Permission Needed"
        alert.informativeText = """
            ShotLink captures your screen with ScreenCaptureKit, which requires \
            Screen Recording permission.

            Enable ShotLink in System Settings → Privacy & Security → Screen Recording, \
            then relaunch the app.
            """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }

    // MARK: - Errors

    func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "ShotLink Error"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

enum ShareError: LocalizedError {
    case serverUnavailable
    var errorDescription: String? {
        switch self {
        case .serverUnavailable:
            return "The local share server could not start. Check the port in Preferences."
        }
    }
}
