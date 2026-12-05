import AppKit
import PasternakCore

/// Full-screen overlay over the frozen screens: drag to select an area, or hover/click a window.
/// Esc cancels, Space toggles area/window mode.
@MainActor
final class SelectionOverlay {
    enum Mode { case area, window }
    enum Result {
        case area(CGRect, displayIndex: Int)  // global AppKit points
        case window(WindowTarget, displayIndex: Int)
        case cancelled
    }

    fileprivate let displays: [DisplayInfo]
    fileprivate let images: [CGImage]
    fileprivate let windows: [WindowTarget]
    fileprivate var mode: Mode
    fileprivate var dragStart: CGPoint?
    fileprivate var cursor: CGPoint = NSEvent.mouseLocation
    private var panels: [OverlayPanel] = []
    private var completion: ((Result) -> Void)?

    init(displays: [DisplayInfo], images: [CGImage], windows: [WindowTarget], mode: Mode) {
        self.displays = displays
        self.images = images
        self.windows = windows
        self.mode = mode
    }

    func run() async -> Result {
        await withCheckedContinuation { continuation in
            completion = { continuation.resume(returning: $0) }
            show()
        }
    }

    private func show() {
        for (index, display) in displays.enumerated() {
            let panel = OverlayPanel(contentRect: display.frame, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.isOpaque = true
            panel.hasShadow = false
            panel.acceptsMouseMovedEvents = true
            panel.setFrame(display.frame, display: false)
            let view = OverlayView(overlay: self, displayIndex: index)
            panel.contentView = view
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        NSApp.activate()
        let start = displayIndex(at: cursor) ?? 0
        panels[start].makeKey()
        panels[start].makeFirstResponder(panels[start].contentView)
        NSCursor.crosshair.set()
    }

    fileprivate func displayIndex(at point: CGPoint) -> Int? {
        displays.firstIndex { $0.frame.contains(point) }
    }

    fileprivate var selection: CGRect? {
        guard let s = dragStart else { return nil }
        return CGRect(x: min(s.x, cursor.x), y: min(s.y, cursor.y), width: abs(s.x - cursor.x), height: abs(s.y - cursor.y))
    }

    fileprivate var hoveredWindow: WindowTarget? {
        windows.first { $0.frame.contains(cursor) }
    }

    fileprivate func refresh() {
        for panel in panels { panel.contentView?.needsDisplay = true }
        NSCursor.crosshair.set()
    }

    fileprivate func finish(_ result: Result) {
        guard let completion else { return }
        self.completion = nil
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
        NSCursor.arrow.set()
        completion(result)
    }

    // MARK: events from the views

    fileprivate func mouseDown(at p: CGPoint) {
        cursor = p
        if mode == .area { dragStart = p }
        refresh()
    }

    fileprivate func mouseDragged(to p: CGPoint) {
        cursor = p
        refresh()
    }

    fileprivate func mouseUp(at p: CGPoint) {
        cursor = p
        switch mode {
        case .area:
            if let rect = selection, rect.width >= 4, rect.height >= 4, let start = dragStart,
               let index = displayIndex(at: start) {
                finish(.area(rect, displayIndex: index))
            } else {
                dragStart = nil  // a click without a drag: keep selecting
                refresh()
            }
        case .window:
            if let window = hoveredWindow {
                let center = CGPoint(x: window.frame.midX, y: window.frame.midY)
                finish(.window(window, displayIndex: displayIndex(at: center) ?? displayIndex(at: p) ?? 0))
            }
        }
    }

    fileprivate func mouseMoved(to p: CGPoint) {
        cursor = p
        refresh()
    }

    fileprivate func key(_ event: NSEvent) {
        switch event.keyCode {
        case 53: finish(.cancelled)  // Esc
        case 49:  // Space
            mode = mode == .area ? .window : .area
            dragStart = nil
            refresh()
        default: break
        }
    }
}

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class OverlayView: NSView {
    private unowned let overlay: SelectionOverlay
    private let index: Int
    private var tracking: NSTrackingArea?

    init(overlay: SelectionOverlay, displayIndex: Int) {
        self.overlay = overlay
        self.index = displayIndex
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }

    private func global(_ event: NSEvent) -> CGPoint {
        window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
    }

    override func mouseDown(with event: NSEvent) { overlay.mouseDown(at: global(event)) }
    override func mouseDragged(with event: NSEvent) { overlay.mouseDragged(to: global(event)) }
    override func mouseUp(with event: NSEvent) { overlay.mouseUp(at: global(event)) }
    override func mouseMoved(with event: NSEvent) { overlay.mouseMoved(to: global(event)) }
    override func keyDown(with event: NSEvent) { overlay.key(event) }
    override func rightMouseDown(with event: NSEvent) { overlay.key(event) }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let display = overlay.displays[index]
        let image = overlay.images[index]
        ctx.draw(image, in: bounds)

        let toLocal = { (r: CGRect) in r.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY) }
        var hole: CGRect?
        switch overlay.mode {
        case .area: hole = overlay.selection.map(toLocal)
        case .window: hole = overlay.hoveredWindow.map { toLocal($0.frame) }
        }

        // Dim everything except the selection / hovered window.
        ctx.saveGState()
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.addRect(bounds)
        if let hole { ctx.addRect(hole) }
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()

        if let hole {
            if overlay.mode == .window {
                ctx.setFillColor(NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor)
                ctx.fill(hole)
                ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
                ctx.setLineWidth(3)
            } else {
                ctx.setStrokeColor(NSColor.white.cgColor)
                ctx.setLineWidth(1)
            }
            ctx.stroke(hole.insetBy(dx: 0.5, dy: 0.5))
        }

        let local = CGPoint(x: overlay.cursor.x - display.frame.minX, y: overlay.cursor.y - display.frame.minY)
        guard bounds.contains(local) else { return }
        if overlay.mode == .area {
            drawSizeLabel(near: local, display: display)
            drawMagnifier(at: local, display: display, image: image, ctx: ctx)
        } else {
            drawHint("Click a window · Space: area · Esc: cancel", near: local)
        }
    }

    private func drawSizeLabel(near p: CGPoint, display: DisplayInfo) {
        let text: String
        if let s = overlay.selection {
            text = "\(Int(s.width * display.scale)) × \(Int(s.height * display.scale))"
        } else {
            text = "Drag to capture · Space: window · Esc: cancel"
        }
        drawHint(text, near: p)
    }

    private func drawHint(_ text: String, near p: CGPoint) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white,
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        var box = CGRect(x: p.x + 16, y: p.y - 34, width: size.width + 12, height: size.height + 6)
        if box.maxX > bounds.maxX { box.origin.x = p.x - 16 - box.width }
        if box.minY < bounds.minY { box.origin.y = p.y + 16 }
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
        (text as NSString).draw(at: CGPoint(x: box.minX + 6, y: box.minY + 3), withAttributes: attrs)
    }

    private func drawMagnifier(at p: CGPoint, display: DisplayInfo, image: CGImage, ctx: CGContext) {
        let radius: CGFloat = 7  // points around the cursor
        let sample = CGRect(x: overlay.cursor.x - radius, y: overlay.cursor.y - radius,
                            width: radius * 2 + 1, height: radius * 2 + 1)
        let px = ScreenGeometry.pixelRect(of: sample, on: display.frame, scale: display.scale)
        guard let crop = image.cropping(to: px) else { return }
        let side: CGFloat = 120
        var box = CGRect(x: p.x + 20, y: p.y + 20, width: side, height: side)
        if box.maxX > bounds.maxX { box.origin.x = p.x - 20 - side }
        if box.maxY > bounds.maxY { box.origin.y = p.y - 20 - side }
        ctx.saveGState()
        let clip = CGPath(roundedRect: box, cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.addPath(clip)
        ctx.clip()
        ctx.interpolationQuality = .none
        ctx.draw(crop, in: box)
        ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor)
        ctx.setLineWidth(1)
        ctx.move(to: CGPoint(x: box.midX, y: box.minY)); ctx.addLine(to: CGPoint(x: box.midX, y: box.maxY))
        ctx.move(to: CGPoint(x: box.minX, y: box.midY)); ctx.addLine(to: CGPoint(x: box.maxX, y: box.midY))
        ctx.strokePath()
        ctx.restoreGState()
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(2)
        ctx.addPath(clip)
        ctx.strokePath()
    }
}
