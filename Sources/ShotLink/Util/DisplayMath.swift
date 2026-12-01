import AppKit

enum CaptureError: LocalizedError {
    case noDisplay
    case cropFailed
    case noWindows
    case permissionDenied

    var errorDescription: String? {
        switch self {
        case .noDisplay: return "Couldn't find a display to capture."
        case .cropFailed: return "Couldn't crop the captured image."
        case .noWindows: return "No capturable windows found on screen."
        case .permissionDenied: return "Screen Recording permission is not granted."
        }
    }
}

/// Conversions between AppKit global coordinates (origin = bottom-left of the
/// primary screen) and Core Graphics / ScreenCaptureKit global coordinates
/// (origin = top-left of the primary screen).
enum DisplayMath {
    static var primaryScreenHeight: CGFloat {
        NSScreen.screens.first?.frame.height ?? 0
    }

    /// AppKit global rect -> CG global (top-left origin) rect.
    static func appKitToCG(_ rect: CGRect) -> CGRect {
        let h = primaryScreenHeight
        return CGRect(x: rect.minX, y: h - rect.maxY, width: rect.width, height: rect.height)
    }

    /// CG global (top-left origin) rect -> AppKit global rect.
    static func cgToAppKit(_ rect: CGRect) -> CGRect {
        let h = primaryScreenHeight
        return CGRect(x: rect.minX, y: h - rect.maxY, width: rect.width, height: rect.height)
    }

    /// The numeric display ID for an NSScreen.
    static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
