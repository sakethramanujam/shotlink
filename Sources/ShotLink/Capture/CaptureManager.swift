import AppKit
import ScreenCaptureKit

struct CapturedImage {
    enum Source {
        case region, window, fullScreen
    }

    let cgImage: CGImage
    /// Size in points (what the editor works in). Pixels = points * scale.
    let pointSize: NSSize
    let scale: CGFloat
    let source: Source

    var nsImage: NSImage {
        NSImage(cgImage: cgImage, size: pointSize)
    }
}

@MainActor
final class CaptureManager: NSObject {
    var onImageCaptured: ((CapturedImage) -> Void)?

    private var activeOverlay: NSWindowController?

    // MARK: - Entry points

    func captureRegion() {
        guard Self.ensurePermission() else { return }
        let controller = RegionSelectionController()
        controller.onFinish = { [weak self, weak controller] rect in
            controller?.window?.orderOut(nil)
            self?.activeOverlay = nil
            guard let rect, rect.width > 4, rect.height > 4 else { return }
            Task { await self?.grabRegion(appKitRect: rect) }
        }
        activeOverlay = controller
        controller.show()
    }

    func captureWindow() {
        guard Self.ensurePermission() else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let myPID = ProcessInfo.processInfo.processIdentifier
                let windows = content.windows.filter {
                    $0.owningApplication?.processID != myPID
                        && $0.isOnScreen
                        && $0.frame.width >= 60
                        && $0.frame.height >= 40
                }
                guard !windows.isEmpty else { throw CaptureError.noWindows }
                self.showWindowOverlay(windows: windows)
            } catch {
                self.showError(error)
            }
        }
    }

    func captureFullScreen() {
        guard Self.ensurePermission() else { return }
        Task { [weak self] in await self?.grabFullScreen() }
    }

    // MARK: - Window selection overlay

    private func showWindowOverlay(windows: [SCWindow]) {
        let controller = WindowSelectionController(windows: windows)
        controller.onFinish = { [weak self, weak controller] window in
            controller?.window?.orderOut(nil)
            self?.activeOverlay = nil
            guard let window else { return }
            Task { await self?.grabWindow(window) }
        }
        activeOverlay = controller
        controller.show()
    }

    // MARK: - Grabs (ScreenCaptureKit)

    private func grabRegion(appKitRect: CGRect) async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let cgRect = DisplayMath.appKitToCG(appKitRect)
            guard let display = bestDisplay(for: cgRect, in: content.displays) else {
                throw CaptureError.noDisplay
            }
            let scale = scale(for: display)
            let filter = SCContentFilter(display: display, excludingWindows: ourWindows(in: content))
            let config = baseConfig(width: Int(display.frame.width * scale),
                                    height: Int(display.frame.height * scale))
            let full = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

            // Crop to the selected region (in this display's pixel space).
            let crop = CGRect(
                x: (cgRect.minX - display.frame.minX) * scale,
                y: (cgRect.minY - display.frame.minY) * scale,
                width: cgRect.width * scale,
                height: cgRect.height * scale
            ).integral
            let imageBounds = CGRect(x: 0, y: 0, width: full.width, height: full.height)
            let clipped = crop.intersection(imageBounds)
            guard !clipped.isNull, !clipped.isEmpty, let cropped = full.cropping(to: clipped) else {
                throw CaptureError.cropFailed
            }
            emit(CapturedImage(
                cgImage: cropped,
                pointSize: NSSize(width: clipped.width / scale, height: clipped.height / scale),
                scale: scale,
                source: .region
            ))
        } catch {
            showError(error)
        }
    }

    private func grabWindow(_ window: SCWindow) async {
        do {
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let scale = scaleForScreen(containing: DisplayMath.cgToAppKit(window.frame))
            let config = baseConfig(width: Int(window.frame.width * scale),
                                    height: Int(window.frame.height * scale))
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            emit(CapturedImage(
                cgImage: image,
                pointSize: NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale),
                scale: scale,
                source: .window
            ))
        } catch {
            showError(error)
        }
    }

    private func grabFullScreen() async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let mouse = NSEvent.mouseLocation
            let cgPoint = DisplayMath.appKitToCG(CGRect(origin: mouse, size: .zero)).origin
            let display = content.displays.first { $0.frame.contains(cgPoint) } ?? content.displays.first
            guard let display else { throw CaptureError.noDisplay }
            let scale = scale(for: display)
            let filter = SCContentFilter(display: display, excludingWindows: ourWindows(in: content))
            let config = baseConfig(width: Int(display.frame.width * scale),
                                    height: Int(display.frame.height * scale))
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            emit(CapturedImage(
                cgImage: image,
                pointSize: NSSize(width: display.frame.width, height: display.frame.height),
                scale: scale,
                source: .fullScreen
            ))
        } catch {
            showError(error)
        }
    }

    // MARK: - Helpers

    private func baseConfig(width: Int, height: Int) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        config.width = max(width, 1)
        config.height = max(height, 1)
        config.showsCursor = false
        config.captureResolution = .best
        config.scalesToFit = true
        return config
    }

    private func emit(_ capture: CapturedImage) {
        onImageCaptured?(capture)
    }

    /// Windows belonging to this process, so overlays never appear in captures.
    private func ourWindows(in content: SCShareableContent) -> [SCWindow] {
        let myPID = ProcessInfo.processInfo.processIdentifier
        return content.windows.filter { $0.owningApplication?.processID == myPID }
    }

    /// The display with the largest intersection with the given CG-space rect.
    private func bestDisplay(for cgRect: CGRect, in displays: [SCDisplay]) -> SCDisplay? {
        displays.max { lhs, rhs in
            lhs.frame.intersection(cgRect).area < rhs.frame.intersection(cgRect).area
        }
    }

    private func scale(for display: SCDisplay) -> CGFloat {
        let screen = NSScreen.screens.first { DisplayMath.displayID(for: $0) == display.displayID }
        return screen?.backingScaleFactor ?? 2
    }

    private func scaleForScreen(containing appKitRect: CGRect) -> CGFloat {
        let screen = NSScreen.screens.max { lhs, rhs in
            lhs.frame.intersection(appKitRect).area < rhs.frame.intersection(appKitRect).area
        }
        return screen?.backingScaleFactor ?? 2
    }

    static func ensurePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        CGRequestScreenCaptureAccess()
        (NSApp.delegate as? AppDelegate)?.showPermissionAlert()
        return false
    }

    private func showError(_ error: Error) {
        (NSApp.delegate as? AppDelegate)?.showError(error)
    }
}

private extension CGRect {
    var area: CGFloat {
        (isNull || isEmpty) ? 0 : width * height
    }
}
