import Foundation

extension Notification.Name {
    static let shotLinkSettingsChanged = Notification.Name("ShotLinkSettingsChanged")
}

final class Settings {
    static let shared = Settings()

    enum ShareMode: String {
        case local    // built-in LAN server
        case endpoint // custom upload endpoint
    }

    private let defaults = UserDefaults.standard

    private enum Key {
        static let shareMode = "shareMode"
        static let endpointURL = "endpointURL"
        static let endpointToken = "endpointToken"
        static let serverPort = "serverPort"
        static let launchAtLogin = "launchAtLogin"
    }

    var shareMode: ShareMode {
        get { ShareMode(rawValue: defaults.string(forKey: Key.shareMode) ?? ShareMode.local.rawValue) ?? .local }
        set { defaults.set(newValue.rawValue, forKey: Key.shareMode); notifyChanged() }
    }

    /// Custom upload endpoint (used when shareMode == .endpoint).
    var endpointURL: String {
        get { defaults.string(forKey: Key.endpointURL) ?? "" }
        set { defaults.set(newValue, forKey: Key.endpointURL); notifyChanged() }
    }

    /// Optional bearer token sent as Authorization header to the endpoint.
    var endpointToken: String {
        get { defaults.string(forKey: Key.endpointToken) ?? "" }
        set { defaults.set(newValue, forKey: Key.endpointToken); notifyChanged() }
    }

    /// Port for the built-in LAN server.
    var serverPort: Int {
        get {
            let p = defaults.integer(forKey: Key.serverPort)
            return p == 0 ? 8787 : p
        }
        set { defaults.set(newValue, forKey: Key.serverPort); notifyChanged() }
    }

    var launchAtLogin: Bool {
        get { defaults.bool(forKey: Key.launchAtLogin) }
        set { defaults.set(newValue, forKey: Key.launchAtLogin) }
    }

    private func notifyChanged() {
        NotificationCenter.default.post(name: .shotLinkSettingsChanged, object: nil)
    }
}
