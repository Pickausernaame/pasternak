import CoreGraphics
import Foundation
import ImageIO

/// An sRGB color, stored as "#rrggbb".
public struct RGBA: Equatable, Sendable {
    public var r, g, b: Double
    public init(r: Double, g: Double, b: Double) { (self.r, self.g, self.b) = (r, g, b) }

    public var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    public var hex: String {
        String(format: "#%02x%02x%02x", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
    public init?(hex: String) {
        guard hex.hasPrefix("#"), hex.count == 7, let v = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(r: Double(v >> 16 & 0xff) / 255, g: Double(v >> 8 & 0xff) / 255, b: Double(v & 0xff) / 255)
    }
}

/// Where an image sits on its background (editor): moved from the center, scaled and turned about its center.
public struct Placement: Equatable, Sendable {
    public var offset: CGSize    // pixels from the centered position
    public var scale: CGFloat     // 1 = original size
    public var rotation: Double   // radians, clockwise on screen
    public init(offset: CGSize = .zero, scale: CGFloat = 1, rotation: Double = 0) {
        (self.offset, self.scale, self.rotation) = (offset, scale, rotation)
    }
    public static let identity = Placement()
}

/// How a window screenshot is framed: on a background with padding and a shadow, or bare.
/// Windows are always captured without the system shadow, so the window sits exactly in the middle.
public struct WindowBackdrop: Equatable, Sendable {
    public enum Fill: Equatable, Sendable {
        case none
        case color(RGBA)
        case gradient(Int)  // index into `gradients`
        case custom(RGBA, RGBA)  // a diagonal gradient, e.g. a random one
        case image(URL)
    }

    public var fill: Fill
    public var padding: Double       // points on every side
    public var shadow: Bool
    public var cornerRadius: Double  // points; 0 keeps the window's own corners

    public init(fill: Fill, padding: Double, shadow: Bool, cornerRadius: Double) {
        (self.fill, self.padding, self.shadow, self.cornerRadius) = (fill, padding, shadow, cornerRadius)
    }

    public static let `default` = WindowBackdrop(fill: .gradient(0), padding: 48, shadow: true, cornerRadius: 0)
    public static let defaultColor = RGBA(r: 0.93, g: 0.93, b: 0.95)

    /// Diagonal gradients (top-left → bottom-right).
    public static let gradients: [(RGBA, RGBA)] = [
        (RGBA(hex: "#7f7fd5")!, RGBA(hex: "#91eae4")!),  // lavender → mint
        (RGBA(hex: "#ff9a8b")!, RGBA(hex: "#ff6a88")!),  // peach → pink
        (RGBA(hex: "#43cea2")!, RGBA(hex: "#185a9d")!),  // teal → ocean
        (RGBA(hex: "#f6d365")!, RGBA(hex: "#fda085")!),  // sunrise
        (RGBA(hex: "#a18cd1")!, RGBA(hex: "#fbc2eb")!),  // lilac
        (RGBA(hex: "#232526")!, RGBA(hex: "#414345")!),  // graphite
    ]

    /// Two harmonious colors a little apart on the color wheel, bright enough for a screenshot to stand out.
    public static func randomGradient() -> Fill {
        var rng = SystemRandomNumberGenerator()
        return randomGradient(using: &rng)
    }

    public static func randomGradient<G: RandomNumberGenerator>(using rng: inout G) -> Fill {
        let hue = Double.random(in: 0..<1, using: &rng)
        let shift = Double.random(in: 0.08...0.25, using: &rng) * (Bool.random(using: &rng) ? 1 : -1)
        let s = Double.random(in: 0.45...0.75, using: &rng)
        let a = hsb(hue, s, Double.random(in: 0.8...0.95, using: &rng))
        let b = hsb(hue + shift, s, Double.random(in: 0.7...0.95, using: &rng))
        return .custom(RGBA(hex: a.hex)!, RGBA(hex: b.hex)!)  // stored as hex, so keep exactly what's saved
    }

    private static func hsb(_ h: Double, _ s: Double, _ v: Double) -> RGBA {
        let h6 = (h - h.rounded(.down)) * 6, i = Int(h6) % 6, f = h6 - h6.rounded(.down)
        let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
        let (r, g, b) = [(v, t, p), (q, v, p), (p, v, t), (p, q, v), (t, p, v), (v, p, q)][i]
        return RGBA(r: r, g: g, b: b)
    }

    // MARK: Settings (keys shared with SettingsView's @AppStorage)

    public enum Key {
        public static let style = "windowBackdrop.style"      // none | color | gradient | image
        public static let color = "windowBackdrop.color"      // #rrggbb
        public static let gradient = "windowBackdrop.gradient"
        public static let color2 = "windowBackdrop.color2"    // second color of a custom gradient
        public static let image = "windowBackdrop.image"      // file path
        public static let padding = "windowBackdrop.padding"
        public static let shadow = "windowBackdrop.shadow"
        public static let corner = "windowBackdrop.corner"
    }

    public static func load(from defaults: UserDefaults) -> WindowBackdrop {
        let d = WindowBackdrop.default
        let fill: Fill
        switch defaults.string(forKey: Key.style) {
        case "none": fill = .none
        case "color": fill = .color(RGBA(hex: defaults.string(forKey: Key.color) ?? "") ?? defaultColor)
        case "image":
            let path = defaults.string(forKey: Key.image) ?? ""
            fill = path.isEmpty ? d.fill : .image(URL(fileURLWithPath: path))
        case "custom":
            if let a = RGBA(hex: defaults.string(forKey: Key.color) ?? ""), let b = RGBA(hex: defaults.string(forKey: Key.color2) ?? "") {
                fill = .custom(a, b)
            } else {
                fill = d.fill
            }
        case "gradient": fill = .gradient(min(max(defaults.integer(forKey: Key.gradient), 0), gradients.count - 1))
        default: fill = d.fill
        }
        return WindowBackdrop(fill: fill,
                              padding: defaults.object(forKey: Key.padding) as? Double ?? d.padding,
                              shadow: defaults.object(forKey: Key.shadow) as? Bool ?? d.shadow,
                              cornerRadius: defaults.object(forKey: Key.corner) as? Double ?? d.cornerRadius)
    }

    public func save(to defaults: UserDefaults) {
        switch fill {
        case .none: defaults.set("none", forKey: Key.style)
        case .color(let c): defaults.set("color", forKey: Key.style); defaults.set(c.hex, forKey: Key.color)
        case .gradient(let i): defaults.set("gradient", forKey: Key.style); defaults.set(i, forKey: Key.gradient)
        case .image(let url): defaults.set("image", forKey: Key.style); defaults.set(url.path, forKey: Key.image)
        case .custom(let a, let b):
            defaults.set("custom", forKey: Key.style); defaults.set(a.hex, forKey: Key.color); defaults.set(b.hex, forKey: Key.color2)
        }
        defaults.set(padding, forKey: Key.padding)
        defaults.set(shadow, forKey: Key.shadow)
        defaults.set(cornerRadius, forKey: Key.corner)
    }

    // MARK: Rendering

    /// Whether a background is drawn at all (a missing image file falls back to the bare window).
    public var isFramed: Bool {
        switch fill {
        case .none: false
        case .image(let url): FileManager.default.fileExists(atPath: url.path)
        default: true
        }
    }

    /// Canvas size (the frame: content plus padding, whatever the placement) and the content's center on it
    /// (pixels, top-left origin). The center is kept on the canvas.
    public func layout(content: CGSize, scale: CGFloat, placement: Placement = .identity) -> (canvas: CGSize, center: CGPoint) {
        let pad = isFramed ? (CGFloat(padding) * scale).rounded() : 0
        let canvas = CGSize(width: content.width + 2 * pad, height: content.height + 2 * pad)
        let x = min(max(canvas.width / 2 + placement.offset.width, 0), canvas.width)
        let y = min(max(canvas.height / 2 + placement.offset.height, 0), canvas.height)
        return (canvas, CGPoint(x: x, y: y))
    }

    /// Just the background (color, gradient or image) at `size` pixels; nil without one.
    public func background(size: CGSize) -> CGImage? {
        guard isFramed, let ctx = Self.context(size) else { return nil }
        drawBackground(in: ctx, size: size)
        return ctx.makeImage()
    }

    /// `window` is a shadowless window capture (or any image) in pixels; `scale` converts points to pixels.
    public func render(_ window: CGImage, scale: CGFloat, placement: Placement = .identity) -> CGImage {
        let w = CGFloat(window.width), h = CGFloat(window.height)
        let (size, center) = layout(content: CGSize(width: w, height: h), scale: scale, placement: placement)
        guard let ctx = Self.context(size) else { return window }
        if isFramed { drawBackground(in: ctx, size: size) }
        // CG is bottom-left and counter-clockwise; layout is top-left and clockwise. The shadow offset
        // ignores the transform, so it always falls downward.
        ctx.translateBy(x: center.x, y: size.height - center.y)
        ctx.rotate(by: -placement.rotation)
        ctx.scaleBy(x: placement.scale, y: placement.scale)
        let rect = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
        let radius = min(CGFloat(cornerRadius) * scale, min(w, h) / 2)
        // A transparency layer lets the shadow follow the rounded, clipped window rather than its bounding box.
        if isFramed && shadow {
            ctx.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 30 * scale,
                          color: CGColor(gray: 0, alpha: 0.45))
        }
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        if radius >= scale {
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.clip()
        }
        ctx.draw(window, in: rect)
        ctx.endTransparencyLayer()
        return ctx.makeImage() ?? window
    }

    private func drawBackground(in ctx: CGContext, size: CGSize) {
        switch fill {
        case .color(let c):
            ctx.setFillColor(c.cgColor)
            ctx.fill(CGRect(origin: .zero, size: size))
        case .gradient, .custom:
            let (a, b): (RGBA, RGBA) = if case .custom(let x, let y) = fill { (x, y) }
                else if case .gradient(let i) = fill { Self.gradients[min(max(i, 0), Self.gradients.count - 1)] }
                else { (.init(r: 0, g: 0, b: 0), .init(r: 0, g: 0, b: 0)) }
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [a.cgColor, b.cgColor] as CFArray,
                               locations: [0, 1])!
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: size.width, y: 0), options: [])
        case .image(let url):
            guard let bg = Self.loadImage(url) else { return }  // aspect-fill, centered
            let k = max(size.width / CGFloat(bg.width), size.height / CGFloat(bg.height))
            let bw = CGFloat(bg.width) * k, bh = CGFloat(bg.height) * k
            ctx.draw(bg, in: CGRect(x: (size.width - bw) / 2, y: (size.height - bh) / 2, width: bw, height: bh))
        case .none:
            break
        }
    }

    private static func context(_ size: CGSize) -> CGContext? {
        let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.interpolationQuality = .high
        return ctx
    }

    private static func loadImage(_ url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}
