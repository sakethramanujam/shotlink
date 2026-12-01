import AppKit
import Carbon

/// Global hotkeys via Carbon RegisterEventHotKey — works for LSUIElement apps
/// without requiring Accessibility permissions.
final class HotKeyManager: @unchecked Sendable {
    static let shared = HotKeyManager()

    private var handlers: [UInt32: () -> Void] = [:]
    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var installed = false

    private init() {}

    /// ⌃⇧2 region, ⌃⇧3 window, ⌃⇧4 full screen.
    func registerDefaults(
        region: @escaping () -> Void,
        window: @escaping () -> Void,
        fullScreen: @escaping () -> Void
    ) {
        installIfNeeded()
        register(id: 1, keyCode: UInt32(kVK_ANSI_2), handler: region)
        register(id: 2, keyCode: UInt32(kVK_ANSI_3), handler: window)
        register(id: 3, keyCode: UInt32(kVK_ANSI_4), handler: fullScreen)
    }

    private func register(id: UInt32, keyCode: UInt32, handler: @escaping () -> Void) {
        handlers[id] = handler
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x534C4E4B) /* 'SLNK' */, id: id)
        let modifiers = UInt32(controlKey | shiftKey)
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetEventDispatcherTarget(), 0, &ref)
        if status == noErr {
            hotKeyRefs.append(ref)
        } else {
            NSLog("ShotLink: failed to register hotkey \(id), status \(status)")
        }
    }

    private func installIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, _ -> OSStatus in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                let handler = HotKeyManager.shared.handlers[hotKeyID.id]
                DispatchQueue.main.async { handler?() }
                return noErr
            },
            1,
            &spec,
            nil,
            nil
        )
    }
}
