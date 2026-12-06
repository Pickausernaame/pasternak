import AppKit
import CoreImage
import Vision

/// One annotation in image pixel coordinates (origin top-left).
struct Annotation: Identifiable, Equatable {
    enum Shape: Equatable {
        case arrow(CGPoint, CGPoint)
        case rect(CGRect)
        case text(CGPoint, String)
        case blur(CGRect)
        case number(CGPoint, Int)
    }

    let id = UUID()
    var shape: Shape
    var color: NSColor
    var width: CGFloat  // stroke width in image pixels
    var filled = true   // text only: on a colored plate, or bare colored letters

    var bounds: CGRect {
        switch shape {
        case .arrow(let a, let b): CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        case .rect(let r), .blur(let r): r
        case .text(let p, let s):
            CGRect(origin: p, size: Annotation.textSize(s, width: width)).insetBy(dx: -width, dy: -width)
        case .number(let c, _):
            CGRect(x: c.x - numberRadius, y: c.y - numberRadius, width: numberRadius * 2, height: numberRadius * 2)
        }
    }

    var numberRadius: CGFloat { width * 2.2 + 10 }

    func moved(by d: CGSize) -> Annotation {
        var copy = self
        let shift = { (p: CGPoint) in CGPoint(x: p.x + d.width, y: p.y + d.height) }
        switch shape {
        case .arrow(let a, let b): copy.shape = .arrow(shift(a), shift(b))
        case .rect(let r): copy.shape = .rect(r.offsetBy(dx: d.width, dy: d.height))
        case .blur(let r): copy.shape = .blur(r.offsetBy(dx: d.width, dy: d.height))
        case .text(let p, let s): copy.shape = .text(shift(p), s)
        case .number(let c, let n): copy.shape = .number(shift(c), n)
        }
        return copy
    }

    static func font(width: CGFloat) -> NSFont { .systemFont(ofSize: width * 5 + 14, weight: .semibold) }

    static func textSize(_ s: String, width: CGFloat) -> CGSize {
        let size = (s.isEmpty ? " " : s as NSString).size(withAttributes: [.font: font(width: width)])
        return CGSize(width: size.width + width * 4, height: size.height + width * 2)
    }
}

/// Editor state: the base image (may lose its background), annotations, tool settings, undo/redo.
@MainActor @Observable
final class EditorModel {
    enum Tool: String, CaseIterable { case select, arrow, rect, text, blur, number }

    static let widths: [CGFloat] = [2, 4, 7]  // in points; multiplied by pixelsPerPoint

    var base: CGImage
    var annotations: [Annotation] = []
    var tool: Tool = .arrow
    var color: NSColor = NSColor(hex: "FF3B30")!
    var textBackground = true
    var widthIndex = 1
    var selectedID: UUID?
    var editingTextID: UUID?
    var isRemovingBackground = false
    let pixelsPerPoint: CGFloat

    private var undoStack: [(CGImage, [Annotation])] = []
    private var redoStack: [(CGImage, [Annotation])] = []

    init(image: CGImage, pixelsPerPoint: CGFloat) {
        base = image
        self.pixelsPerPoint = pixelsPerPoint
    }

    var strokeWidth: CGFloat { Self.widths[widthIndex] * pixelsPerPoint }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var nextNumber: Int {
        (annotations.compactMap { if case .number(_, let n) = $0.shape { n } else { nil } }.max() ?? 0) + 1
    }

    /// Call before every change that should be undoable.
    func checkpoint() {
        undoStack.append((base, annotations))
        redoStack.removeAll()
    }

    /// Forgets the last checkpoint when nothing changed after it (a click that didn't drag).
    func dropCheckpoint() { _ = undoStack.popLast() }

    func undo() {
        guard let state = undoStack.popLast() else { return }
        redoStack.append((base, annotations))
        (base, annotations) = state
        selectedID = nil
    }

    func redo() {
        guard let state = redoStack.popLast() else { return }
        undoStack.append((base, annotations))
        (base, annotations) = state
        selectedID = nil
    }

    func deleteSelected() {
        guard let id = selectedID else { return }
        checkpoint()
        annotations.removeAll { $0.id == id }
        selectedID = nil
    }

    /// Topmost annotation under the point. Arrows and rectangles are hit near their lines only,
    /// so you can still draw inside a rectangle.
    func hit(_ p: CGPoint) -> Annotation? {
        let slop = 6 * pixelsPerPoint
        return annotations.last { a in
            let reach = slop + a.width / 2
            switch a.shape {
            case .arrow(let from, let to):
                return Self.distance(from: p, toSegment: from, to) <= reach + a.width
            case .rect(let r):
                return r.insetBy(dx: -reach, dy: -reach).contains(p)
                    && !r.insetBy(dx: reach, dy: reach).contains(p)
            case .text, .number, .blur:
                return a.bounds.insetBy(dx: -slop, dy: -slop).contains(p)
            }
        }
    }

    private static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        let t = len2 == 0 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    var selected: Annotation? { annotations.first { $0.id == selectedID } }

    /// Applies a change to the selected annotation as one undo step.
    func changeSelected(_ change: (inout Annotation) -> Void) {
        guard var a = selected else { return }
        checkpoint()
        change(&a)
        update(a)
    }

    func update(_ annotation: Annotation) {
        if let i = annotations.firstIndex(where: { $0.id == annotation.id }) { annotations[i] = annotation }
    }

    /// Keeps the main subject and makes everything else transparent (Vision, on device).
    func removeBackground() async -> Bool {
        isRemovingBackground = true
        defer { isRemovingBackground = false }
        let source = base
        let result: CGImage? = await Task.detached(priority: .userInitiated) {
            BackgroundRemover.foreground(of: source)
        }.value
        guard let result else { return false }
        checkpoint()
        base = result
        return true
    }

    /// The final picture: base image with every annotation burned in.
    func render() -> CGImage? { AnnotationRenderer.render(base: base, annotations) }
}

extension AnnotationRenderer {
    static func render(base: CGImage, _ annotations: [Annotation]) -> CGImage? {
        let w = base.width, h = base.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)  // annotations use top-left coordinates
        for a in annotations { AnnotationRenderer.draw(a, base: base, in: ctx, scale: 1) }
        return ctx.makeImage()
    }
}

enum BackgroundRemover {
    static func foreground(of image: CGImage) -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        guard (try? handler.perform([request])) != nil,
              let observation = request.results?.first, !observation.allInstances.isEmpty,
              let buffer = try? observation.generateMaskedImage(ofInstances: observation.allInstances, from: handler,
                                                                 croppedToInstancesExtent: false) else { return nil }
        return CIContext().createCGImage(CIImage(cvPixelBuffer: buffer), from: CGRect(x: 0, y: 0, width: image.width,
                                                                                     height: image.height))
    }
}

/// Draws annotations into a context whose origin is top-left; `scale` maps image pixels to context units.
enum AnnotationRenderer {

    static func draw(_ a: Annotation, base: CGImage, in ctx: CGContext, scale s: CGFloat) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let w = a.width * s
        switch a.shape {
        case .arrow(let p0, let p1):
            let from = CGPoint(x: p0.x * s, y: p0.y * s), to = CGPoint(x: p1.x * s, y: p1.y * s)
            let angle = atan2(to.y - from.y, to.x - from.x)
            let head = w * 3 + 10 * s
            let shaftEnd = CGPoint(x: to.x - cos(angle) * head * 0.8, y: to.y - sin(angle) * head * 0.8)
            ctx.setShadow(offset: .zero, blur: 3 * s, color: NSColor.black.withAlphaComponent(0.35).cgColor)
            ctx.setStrokeColor(a.color.cgColor)
            ctx.setFillColor(a.color.cgColor)
            ctx.setLineWidth(w)
            ctx.setLineCap(.round)
            ctx.move(to: from)
            ctx.addLine(to: shaftEnd)
            ctx.strokePath()
            let left = CGPoint(x: to.x - cos(angle - .pi / 7) * head, y: to.y - sin(angle - .pi / 7) * head)
            let right = CGPoint(x: to.x - cos(angle + .pi / 7) * head, y: to.y - sin(angle + .pi / 7) * head)
            ctx.move(to: to)
            ctx.addLine(to: left)
            ctx.addLine(to: right)
            ctx.closePath()
            ctx.fillPath()
        case .rect(let r):
            ctx.setShadow(offset: .zero, blur: 3 * s, color: NSColor.black.withAlphaComponent(0.3).cgColor)
            ctx.setStrokeColor(a.color.cgColor)
            ctx.setLineWidth(w)
            ctx.addPath(CGPath(roundedRect: scaled(r, s), cornerWidth: w, cornerHeight: w, transform: nil))
            ctx.strokePath()
        case .blur(let r):
            guard let pixels = pixelated(base, rect: r.intersection(CGRect(x: 0, y: 0, width: base.width, height: base.height)))
            else { return }
            drawImage(pixels, in: scaled(r.intersection(CGRect(x: 0, y: 0, width: base.width, height: base.height)), s), ctx)
        case .text(let p, let string):
            let size = Annotation.textSize(string, width: a.width)
            let box = scaled(CGRect(origin: p, size: size), s)
            if a.filled {
                ctx.setFillColor(a.color.cgColor)
                ctx.addPath(CGPath(roundedRect: box, cornerWidth: 6 * s, cornerHeight: 6 * s, transform: nil))
                ctx.fillPath()
            } else {
                // Bare letters: a soft halo in the opposite tone keeps them readable on any picture.
                ctx.setShadow(offset: .zero, blur: 4 * s, color: a.color.contrastingText.withAlphaComponent(0.8).cgColor)
            }
            let font = Annotation.font(width: a.width)
            let attributed = NSAttributedString(string: string, attributes: [
                .font: NSFont.systemFont(ofSize: font.pointSize * s, weight: .semibold),
                .foregroundColor: a.filled ? a.color.contrastingText : a.color,
            ])
            drawText(attributed, at: CGPoint(x: box.minX + a.width * 2 * s, y: box.minY + a.width * s), ctx)
        case .number(let c, let n):
            let r = a.numberRadius * s
            let circle = CGRect(x: c.x * s - r, y: c.y * s - r, width: r * 2, height: r * 2)
            ctx.setShadow(offset: .zero, blur: 3 * s, color: NSColor.black.withAlphaComponent(0.35).cgColor)
            ctx.setFillColor(a.color.cgColor)
            ctx.fillEllipse(in: circle)
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(max(1, 2 * s))
            ctx.strokeEllipse(in: circle.insetBy(dx: s, dy: s))
            let text = NSAttributedString(string: "\(n)", attributes: [
                .font: NSFont.systemFont(ofSize: r * 1.1, weight: .bold), .foregroundColor: NSColor.white,
            ])
            let size = text.size()
            drawText(text, at: CGPoint(x: circle.midX - size.width / 2, y: circle.midY - size.height / 2), ctx)
        }
    }

    private static func scaled(_ r: CGRect, _ s: CGFloat) -> CGRect {
        CGRect(x: r.minX * s, y: r.minY * s, width: r.width * s, height: r.height * s)
    }

    /// Draws an image the right way up in a top-left-origin context.
    private static func drawImage(_ image: CGImage, in rect: CGRect, _ ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    private static func drawText(_ text: NSAttributedString, at origin: CGPoint, _ ctx: CGContext) {
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        text.draw(at: origin)
        NSGraphicsContext.current = previous
    }

    /// Big square pixels: the original detail is gone, not just smeared.
    private static func pixelated(_ base: CGImage, rect: CGRect) -> CGImage? {
        guard rect.width >= 1, rect.height >= 1, let crop = base.cropping(to: rect.integral) else { return nil }
        let block = max(8, min(rect.width, rect.height) / 8)
        let small = CGSize(width: max(1, (rect.width / block).rounded()), height: max(1, (rect.height / block).rounded()))
        guard let tiny = CGContext(data: nil, width: Int(small.width), height: Int(small.height), bitsPerComponent: 8,
                                   bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        tiny.interpolationQuality = .medium
        tiny.draw(crop, in: CGRect(origin: .zero, size: small))
        return tiny.makeImage()
    }
}

extension NSColor {
    /// "#RRGGBB" / "RRGGBB" / "RGB" → sRGB color.
    convenience init?(hex: String) {
        var h = hex.trimmingCharacters(in: .whitespaces).uppercased()
        if h.hasPrefix("#") { h.removeFirst() }
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    var hex: String {
        guard let c = usingColorSpace(.sRGB) else { return "000000" }
        let v = [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()).clamped(0, 255) }
        return String(format: "%02X%02X%02X", v[0], v[1], v[2])
    }

    /// Black or white, whichever reads better on this color.
    var contrastingText: NSColor {
        guard let c = usingColorSpace(.sRGB) else { return .white }
        let luminance = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
        return luminance > 0.6 ? .black : .white
    }
}

private extension Int {
    func clamped(_ lo: Int, _ hi: Int) -> Int { Swift.min(Swift.max(self, lo), hi) }
}
