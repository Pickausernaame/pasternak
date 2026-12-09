import AppKit
import ScreenCaptureKit

/// A display as seen by AppKit, passed to the capture code (which runs off the main actor).
struct DisplayInfo: Sendable {
    let id: CGDirectDisplayID
    let frame: CGRect  // global AppKit points
    let scale: CGFloat

    @MainActor init(_ screen: NSScreen) {
        id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        frame = screen.frame
        scale = screen.backingScaleFactor
    }
}

/// An on-screen window that can be picked in window mode (front to back).
struct WindowTarget: Sendable {
    let id: CGWindowID
    let frame: CGRect  // global AppKit points
    var pid: pid_t = 0
}

enum CaptureError: Error { case displayNotFound, windowNotFound }

/// ScreenCaptureKit wrappers. Pasternak's own windows are never captured.
enum ScreenCapturer {
    /// The whole display; windows of `hiddenApps` (bundle ids) are left out too.
    static func freeze(_ display: DisplayInfo, hiddenApps: Set<String> = []) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let scDisplay = content.displays.first(where: { $0.displayID == display.id }) else {
            throw CaptureError.displayNotFound
        }
        let own = content.windows.filter {
            $0.owningApplication?.processID == getpid() || hiddenApps.contains($0.owningApplication?.bundleIdentifier ?? "")
        }
        let config = SCStreamConfiguration()
        config.width = Int(display.frame.width * display.scale)
        config.height = Int(display.frame.height * display.scale)
        config.showsCursor = false
        config.captureResolution = .best
        return try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(display: scDisplay, excludingWindows: own), configuration: config)
    }

    /// Captures just `rect` (global AppKit points) of a display; Pasternak's own windows (the HUD) are left out.
    static func capture(_ rect: CGRect, on display: DisplayInfo) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let scDisplay = content.displays.first(where: { $0.displayID == display.id }) else {
            throw CaptureError.displayNotFound
        }
        let own = content.windows.filter { $0.owningApplication?.processID == getpid() }
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: rect.minX - display.frame.minX, y: display.frame.maxY - rect.maxY,
                                   width: rect.width, height: rect.height)  // display-local, top-left origin
        config.width = Int((rect.width * display.scale).rounded())
        config.height = Int((rect.height * display.scale).rounded())
        config.showsCursor = false
        config.captureResolution = .best
        return try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(display: scDisplay, excludingWindows: own), configuration: config)
    }

    /// Exactly the window, without the system shadow (its offset made the window sit off-center
    /// and its translucency turned white in apps that flatten images); framing is `WindowBackdrop`'s job.
    static func capture(window id: CGWindowID, scale: CGFloat) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == id }) else { throw CaptureError.windowNotFound }
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width * scale)
        config.height = Int(window.frame.height * scale)
        config.showsCursor = false
        config.captureResolution = .best
        config.ignoreShadowsSingleWindow = true
        return try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config)
    }

    /// Normal app windows currently on screen, frontmost first (CGWindowList keeps z-order).
    @MainActor static func windowTargets() -> [WindowTarget] {
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let number = info[kCGWindowNumber as String] as? Int,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let cg = CGRect(dictionaryRepresentation: boundsDict),
                  cg.width > 40, cg.height > 40 else { return nil }
            let frame = CGRect(x: cg.minX, y: mainHeight - cg.maxY, width: cg.width, height: cg.height)
            return WindowTarget(id: CGWindowID(number), frame: frame, pid: pid)
        }
    }
}
