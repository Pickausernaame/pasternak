import AppKit
import PasternakCore

enum ScrollCaptureError: LocalizedError {
    case needsAccessibility
    var errorDescription: String? {
        "Scrolling capture needs Accessibility access (System Settings › Privacy & Security › Accessibility)."
    }
}

/// Scrolls the content under a selected area with synthetic scroll-wheel events and stitches the frames.
/// Stops at the end of the content, on Esc, when frames no longer line up, or at 30 000 px.
@MainActor
enum ScrollCapture {
    static let maxHeight = 30_000

    static func run(_ rect: CGRect, on display: DisplayInfo) async throws -> CGImage? {
        // Without Accessibility macOS silently drops the synthetic scroll events and only one frame is captured.
        guard SystemAccessibility().isTrusted(prompt: true) else {
            log.notice("Scrolling capture: no Accessibility access, asked for it")
            throw ScrollCaptureError.needsAccessibility
        }
        let hud = HUD(around: rect)
        defer { hud.close() }
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        let center = CGPoint(x: rect.midX, y: mainHeight - rect.midY)  // CG global, top-left origin
        let savedCursor = CGEvent(source: nil)?.location
        CGWarpMouseCursorPosition(center)  // scroll events go to whatever is under the pointer
        defer { if let savedCursor { CGWarpMouseCursorPosition(savedCursor) } }

        var stitcher = Stitcher()
        _ = stitcher.add(try await ScreenCapturer.capture(rect, on: display))
        let step = max(40, rect.height * 0.6)  // points per step; keeps a large overlap for matching
        var stillFrames = 0
        while stitcher.height < maxHeight, !escPressed {
            scroll(by: step, at: center)
            try await Task.sleep(for: .milliseconds(280))  // let smooth scrolling settle
            let frame = try await ScreenCapturer.capture(rect, on: display)
            switch stitcher.add(frame, expectedDelta: Int(step * display.scale)) {
            case .appended:
                stillFrames = 0
                hud.update(height: stitcher.height)
            case .unchanged:
                stillFrames += 1
                if stillFrames >= 2 {  // end of the page
                    log.notice("Scrolling capture: content stopped moving at \(stitcher.height, privacy: .public) px")
                    return stitcher.image()
                }
            case .mismatch:
                log.notice("Scrolling capture: frames stopped lining up at \(stitcher.height, privacy: .public) px")
                return stitcher.image()
            }
        }
        return stitcher.image()
    }

    private static var escPressed: Bool {
        CGEventSource.keyState(.combinedSessionState, key: 53)
    }

    private static func scroll(by points: CGFloat, at location: CGPoint) {
        // A few small ticks scroll more reliably than one big jump in browsers and editors.
        let ticks = 4
        for _ in 0..<ticks {
            guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                      wheel1: -Int32(points / CGFloat(ticks)), wheel2: 0, wheel3: 0) else { continue }
            event.location = location
            event.post(tap: .cghidEventTap)
        }
    }

    /// A border around the area and a status pill; Pasternak's windows are excluded from the capture.
    @MainActor
    private final class HUD {
        private let border: NSPanel
        private let label: NSTextField
        private let pill: NSPanel

        init(around rect: CGRect) {
            border = NSPanel(contentRect: rect.insetBy(dx: -3, dy: -3), styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
            border.level = .screenSaver
            border.isOpaque = false
            border.backgroundColor = .clear
            border.ignoresMouseEvents = true
            let box = NSView()
            box.wantsLayer = true
            box.layer?.borderColor = NSColor.controlAccentColor.cgColor
            box.layer?.borderWidth = 3
            box.layer?.cornerRadius = 4
            border.contentView = box
            border.orderFrontRegardless()

            label = NSTextField(labelWithString: "Scrolling…  Esc to stop")
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.textColor = .white
            label.sizeToFit()
            let size = NSSize(width: label.frame.width + 24, height: 28)
            var origin = CGPoint(x: rect.midX - size.width / 2, y: rect.minY - size.height - 10)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) }),
               origin.y < screen.visibleFrame.minY {
                origin.y = rect.maxY + 10
            }
            pill = NSPanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
            pill.level = .screenSaver
            pill.isOpaque = false
            pill.backgroundColor = .clear
            pill.ignoresMouseEvents = true
            let background = NSView(frame: NSRect(origin: .zero, size: size))
            background.wantsLayer = true
            background.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
            background.layer?.cornerRadius = 14
            label.frame.origin = CGPoint(x: 12, y: (size.height - label.frame.height) / 2)
            background.addSubview(label)
            pill.contentView = background
            pill.orderFrontRegardless()
        }

        func update(height: Int) {
            label.stringValue = "Scrolling… \(height) px  ·  Esc to stop"
        }

        func close() {
            border.orderOut(nil)
            pill.orderOut(nil)
        }
    }
}
