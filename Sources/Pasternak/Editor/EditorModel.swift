import AppKit
import CoreImage
import PasternakCore
import Vision

/// One object on the editor's canvas (arrow, frame, text, picture…), in canvas pixels, origin top-left. Without a
/// background the canvas is the image itself; with one it is the whole frame, and objects don't follow the image.
struct Annotation: Identifiable, Equatable {
    enum Shape: Equatable {
        case arrow(CGPoint, CGPoint)
        case rect(CGRect)
        case text(CGPoint, String)
        case blur(CGRect)
        case number(CGPoint, Int)
        /// A picture laid on the image (pasted or one of several opened together): frame and clockwise turn.
        case image(CGImage, CGRect, Double)
    }

    var isImage: Bool { if case .image = shape { true } else { false } }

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
        case .image(_, let r, let angle):
            Annotation.corners(of: r, turned: angle).reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
        }
    }

    /// Corners of `r` turned clockwise by `angle` about its center (top-left, top-right, bottom-right, bottom-left).
    static func corners(of r: CGRect, turned angle: Double) -> [CGPoint] {
        let c = CGPoint(x: r.midX, y: r.midY)
        let t = CGAffineTransform(translationX: -c.x, y: -c.y)
            .concatenating(CGAffineTransform(rotationAngle: angle))
            .concatenating(CGAffineTransform(translationX: c.x, y: c.y))
        return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY),
                CGPoint(x: r.minX, y: r.maxY)].map { $0.applying(t) }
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
        case .image(let img, let r, let angle): copy.shape = .image(img, r.offsetBy(dx: d.width, dy: d.height), angle)
        }
        return copy
    }

    static func font(width: CGFloat) -> NSFont { .systemFont(ofSize: width * 5 + 14, weight: .semibold) }

    static func textSize(_ s: String, width: CGFloat) -> CGSize {
        let size = (s.isEmpty ? " " : s as NSString).size(withAttributes: [.font: font(width: width)])
        return CGSize(width: size.width + width * 4, height: size.height + width * 2)
    }
}

/// Editor state: the base image (may lose its background), annotations, an optional background around the
/// image (`backdrop`, with the image moved, scaled and turned by `placement`), tool settings, undo/redo.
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
    /// Selected objects; `imageSelected` adds the image itself (on a background, where it can move).
    var selectedIDs: Set<UUID> = []
    var imageSelected = false
    /// The one selected object, if exactly one is selected (handles, recolor, text editing).
    var selectedID: UUID? {
        get { selectedIDs.count == 1 && !imageSelected ? selectedIDs.first : nil }
        set { selectedIDs = newValue.map { [$0] } ?? []; imageSelected = false }
    }
    var hasSelection: Bool { !selectedIDs.isEmpty || imageSelected }
    var editingTextID: UUID?
    var isRemovingBackground = false
    /// nil: no background, the image as is. Set it through `setBackdrop` so objects keep their place on the image.
    private(set) var backdrop: WindowBackdrop?
    /// Where the image sits on the background: moved, scaled, turned. Identity without a background.
    var placement = Placement.identity
    let pixelsPerPoint: CGFloat

    private struct State { var base: CGImage; var annotations: [Annotation]; var backdrop: WindowBackdrop?; var placement: Placement }
    private var undoStack: [State] = []
    private var redoStack: [State] = []
    private var state: State {
        get { State(base: base, annotations: annotations, backdrop: backdrop, placement: placement) }
        set { (base, annotations, backdrop, placement) = (newValue.base, newValue.annotations, newValue.backdrop, newValue.placement) }
    }
    @ObservationIgnored private var backgroundCache: (key: WindowBackdrop, size: CGSize, image: CGImage?)?

    init(image: CGImage, backdrop: WindowBackdrop? = nil, pixelsPerPoint: CGFloat) {
        base = image
        self.backdrop = backdrop
        self.pixelsPerPoint = pixelsPerPoint
    }

    /// The frame (image plus padding) and the image's center on it, in pixels, top-left origin.
    var layout: (canvas: CGSize, center: CGPoint) {
        let size = CGSize(width: base.width, height: base.height)
        return backdrop?.layout(content: size, scale: pixelsPerPoint, placement: placement)
            ?? (size, CGPoint(x: size.width / 2, y: size.height / 2))
    }

    /// Image pixel → canvas pixel, through the placement (move, scale, turn about the image's center).
    var imageToCanvas: CGAffineTransform {
        guard backdrop != nil else { return .identity }
        let c = layout.center
        return CGAffineTransform(translationX: -CGFloat(base.width) / 2, y: -CGFloat(base.height) / 2)
            .concatenating(CGAffineTransform(scaleX: placement.scale, y: placement.scale))
            .concatenating(CGAffineTransform(rotationAngle: placement.rotation))
            .concatenating(CGAffineTransform(translationX: c.x, y: c.y))
    }

    /// The background picture for the current layout; cached because padding and offset drags redraw often.
    var backgroundImage: CGImage? {
        guard let backdrop else { return nil }
        let size = layout.canvas
        if let c = backgroundCache, c.key == backdrop, c.size == size { return c.image }
        let image = backdrop.background(size: size)
        backgroundCache = (backdrop, size, image)
        return image
    }

    /// Turns the background on (last used in Settings, or the default) or off.
    func setBackdrop(on: Bool) {
        checkpoint()
        placement = .identity
        if on {
            let saved = WindowBackdrop.load(from: .standard)
            setBackdrop(saved.isFramed ? saved : .default)
        } else {
            setBackdrop(nil)
        }
    }

    /// Changes the background; when the frame grows or shrinks (padding, on/off), objects shift with the image
    /// so marks drawn on it stay where they were.
    func setBackdrop(_ new: WindowBackdrop?) {
        let before = layout.center
        backdrop = new
        let after = layout.center
        let d = CGSize(width: after.x - before.x, height: after.y - before.y)
        if d != .zero { annotations = annotations.map { $0.moved(by: d) } }
    }

    static let scaleRange: ClosedRange<CGFloat> = 0.1...4

    /// Moves the image (pixels from center); its center stays on the canvas.
    func moveImage(to offset: CGSize) {
        guard backdrop != nil else { return }
        let half = CGSize(width: layout.canvas.width / 2, height: layout.canvas.height / 2)
        var p = placement
        p.offset = CGSize(width: min(max(offset.width, -half.width), half.width),
                          height: min(max(offset.height, -half.height), half.height))
        placement = p
    }

    func scaleImage(to scale: CGFloat) {
        var p = placement
        p.scale = min(max(scale, Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
        placement = p
    }

    /// Radians, normalized to -π…π.
    func rotateImage(to angle: Double) {
        var p = placement
        p.rotation = atan2(sin(angle), cos(angle))
        placement = p
    }

    /// Moves, scales or turns the image alone: objects on the canvas stay where they are.
    func resetPlacement() { placement = .identity }

    /// True when the last checkpoint holds the same background and position as now (nothing to undo).
    var backdropUnchangedSinceCheckpoint: Bool {
        guard let last = undoStack.last else { return false }
        return last.backdrop == backdrop && last.placement == placement && last.annotations == annotations && last.base === base
    }

    var strokeWidth: CGFloat { Self.widths[widthIndex] * pixelsPerPoint }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var nextNumber: Int {
        (annotations.compactMap { if case .number(_, let n) = $0.shape { n } else { nil } }.max() ?? 0) + 1
    }

    /// Call before every change that should be undoable.
    func checkpoint() {
        undoStack.append(state)
        redoStack.removeAll()
    }

    /// Forgets the last checkpoint when nothing changed after it (a click that didn't drag).
    func dropCheckpoint() { _ = undoStack.popLast() }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(state)
        state = previous
        selectedID = nil
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(state)
        state = next
        selectedID = nil
    }

    /// Removes the selected objects (the image itself stays).
    func deleteSelected() {
        guard !selectedIDs.isEmpty else { return }
        checkpoint()
        annotations.removeAll { selectedIDs.contains($0.id) }
        selectedID = nil
    }

    /// ⌘A: every object, and the image when it can move (on a background).
    func selectAll() {
        selectedIDs = Set(annotations.map(\.id))
        imageSelected = backdrop != nil
    }

    /// The image's area on the canvas (turned with it), for hit testing and selection.
    var imageCorners: [CGPoint] {
        let w = CGFloat(base.width), h = CGFloat(base.height)
        return [CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0), CGPoint(x: w, y: h), CGPoint(x: 0, y: h)].map { $0.applying(imageToCanvas) }
    }

    func isOnImage(_ p: CGPoint) -> Bool {
        CGRect(x: 0, y: 0, width: base.width, height: base.height).contains(p.applying(imageToCanvas.inverted()))
    }

    /// Selects what a dragged rectangle touches; with `adding` keeps what was selected.
    func select(in rect: CGRect, adding: Bool) {
        let hits = Set(annotations.filter { $0.bounds.insetBy(dx: -1, dy: -1).intersects(rect) }.map(\.id))
        let image = backdrop != nil && imageCorners.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }.intersects(rect)
        if adding { selectedIDs.formUnion(hits); imageSelected = imageSelected || image }
        else { selectedIDs = hits; imageSelected = image }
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
            case .image(_, let r, let angle):
                // Undo the turn, then test the plain frame.
                let c = CGPoint(x: r.midX, y: r.midY)
                let q = CGPoint(x: p.x - c.x, y: p.y - c.y).applying(CGAffineTransform(rotationAngle: -angle))
                return r.contains(CGPoint(x: q.x + c.x, y: q.y + c.y))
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

    /// Applies a change to every selected object as one undo step.
    func changeSelected(_ change: (inout Annotation) -> Void) {
        guard annotations.contains(where: { selectedIDs.contains($0.id) }) else { return }
        checkpoint()
        for i in annotations.indices where selectedIDs.contains(annotations[i].id) { change(&annotations[i]) }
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

    /// What pixelation reads, in canvas pixels: the background, the image and the pictures on it, so a pixelated
    /// area hides whatever lies under it.
    var composite: CGImage {
        let layers = annotations.filter(\.isImage)
        guard backdrop != nil || !layers.isEmpty else { return base }
        if let c = compositeCache, c.base === base, c.layers == layers, c.backdrop == backdrop, c.placement == placement {
            return c.image
        }
        let image = renderCanvas(layers: layers, shadow: false) ?? base
        compositeCache = (base, layers, backdrop, placement, image)
        return image
    }
    @ObservationIgnored private var compositeCache: (base: CGImage, layers: [Annotation], backdrop: WindowBackdrop?,
                                                     placement: Placement, image: CGImage)?

    /// Puts a picture over the image, centered and at most 80% of it, selected, ready to move.
    func addImage(_ image: CGImage, pixelsPerPoint ppp: CGFloat) {
        let k = pixelsPerPoint / max(ppp, 0.1)
        var size = CGSize(width: CGFloat(image.width) * k, height: CGFloat(image.height) * k)
        let shown = CGSize(width: CGFloat(base.width) * placement.scale, height: CGFloat(base.height) * placement.scale)
        let fit = min(1, shown.width * 0.8 / size.width, shown.height * 0.8 / size.height)
        size = CGSize(width: size.width * fit, height: size.height * fit)
        let c = layout.center
        let rect = CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
        checkpoint()
        let a = Annotation(shape: .image(image, rect, 0), color: color, width: strokeWidth)
        annotations.append(a)
        selectedID = a.id
        tool = .select
    }

    /// The final picture: the canvas with every object burned in. Pictures go under the other marks, with the
    /// image's shadow when the background has one.
    func render() -> CGImage? {
        guard backdrop != nil else { return AnnotationRenderer.render(base: base, annotations) }
        let layers = annotations.filter(\.isImage)
        guard let ctx = canvasContext(layers: layers, shadow: true) else { return nil }
        let under = composite
        for a in annotations where !a.isImage { AnnotationRenderer.draw(a, base: under, in: ctx, scale: 1) }
        return ctx.makeImage()
    }

    private func renderCanvas(layers: [Annotation], shadow: Bool) -> CGImage? {
        guard backdrop != nil else { return AnnotationRenderer.render(base: base, layers) }
        return canvasContext(layers: layers, shadow: shadow)?.makeImage()
    }

    /// The framed image with `layers` on it, in a top-left context the size of the canvas.
    private func canvasContext(layers: [Annotation], shadow: Bool) -> CGContext? {
        guard let backdrop else { return nil }
        let framed = backdrop.render(base, scale: pixelsPerPoint, placement: placement)
        let w = framed.width, h = framed.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(framed, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)  // objects use top-left coordinates
        if !layers.isEmpty {
            ctx.saveGState()
            if shadow, backdrop.shadow, backdrop.isFramed {  // shadow offsets ignore the flip: negative is down
                ctx.setShadow(offset: CGSize(width: 0, height: -10 * pixelsPerPoint), blur: 30 * pixelsPerPoint,
                              color: CGColor(gray: 0, alpha: 0.45))
            }
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            for a in layers { AnnotationRenderer.draw(a, base: base, in: ctx, scale: 1) }
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
        return ctx
    }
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
        // Pictures go under every mark, and pixelation reads them too.
        let layers = annotations.filter(\.isImage)
        for a in layers { AnnotationRenderer.draw(a, base: base, in: ctx, scale: 1) }
        let under = layers.isEmpty ? base : (ctx.makeImage() ?? base)
        for a in annotations where !a.isImage { AnnotationRenderer.draw(a, base: under, in: ctx, scale: 1) }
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
        case .image(let image, let r, let angle):
            ctx.translateBy(x: r.midX * s, y: r.midY * s)
            ctx.rotate(by: angle)  // top-left context: positive turns clockwise
            ctx.translateBy(x: 0, y: r.height * s / 2)
            ctx.scaleBy(x: 1, y: -1)
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: -r.width * s / 2, y: 0, width: r.width * s, height: r.height * s))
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
