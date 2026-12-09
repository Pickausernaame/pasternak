import CoreGraphics
import Foundation
import Testing
@testable import PasternakCore

struct WindowBackdropTests {
    /// A solid opaque image, like a window captured without its shadow.
    private func square(_ side: Int) -> CGImage { rect(width: side, height: side) }

    private func rect(width: Int, height: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    /// RGBA of one pixel, top-left origin.
    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return p
    }

    @Test func centersWindowOnBackgroundAndRoundTripsSettings() {
        let window = square(20)
        var style = WindowBackdrop(fill: .color(RGBA(r: 0, g: 0, b: 1)), padding: 10, shadow: false, cornerRadius: 0)

        // Equal margins on every side (scale 2: 10 pt = 20 px), background behind, window untouched.
        let framed = style.render(window, scale: 2)
        #expect(framed.width == 60 && framed.height == 60)
        #expect(pixel(framed, 1, 1) == [0, 0, 255, 255])
        #expect(pixel(framed, 58, 58) == [0, 0, 255, 255])
        #expect(pixel(framed, 30, 30) == [255, 0, 0, 255])

        // Moved inside the backdrop (editor): pixels from center, clamped so the center stays on the canvas.
        let moved = style.render(window, scale: 2, placement: Placement(offset: CGSize(width: 100, height: -5)))
        #expect(moved.width == 60 && moved.height == 60)  // the frame doesn't grow
        #expect(pixel(moved, 55, 20) == [255, 0, 0, 255])
        #expect(pixel(moved, 30, 30) == [0, 0, 255, 255])

        // Scaled and rotated about the image's center (90° clockwise turns a wide image tall).
        let wide = rect(width: 20, height: 10)
        let turned = style.render(wide, scale: 1, placement: Placement(scale: 1, rotation: .pi / 2))
        #expect(turned.width == 40 && turned.height == 30)
        #expect(pixel(turned, 20, 7) == [255, 0, 0, 255])
        #expect(pixel(turned, 12, 15) == [0, 0, 255, 255])
        let half = style.render(window, scale: 2, placement: Placement(scale: 0.5))
        #expect(pixel(half, 30, 30) == [255, 0, 0, 255])
        #expect(pixel(half, 23, 23) == [0, 0, 255, 255])

        // No background: the exact window, with only the corners rounded off.
        style.fill = .none
        style.cornerRadius = 4
        let bare = style.render(window, scale: 2)
        #expect(bare.width == 20 && bare.height == 20)
        #expect(pixel(bare, 0, 0)[3] == 0)
        #expect(pixel(bare, 10, 10) == [255, 0, 0, 255])

        let suite = "backdrop-\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!
        #expect(WindowBackdrop.load(from: defaults) == .default)
        style.fill = .gradient(3)
        style.save(to: defaults)
        #expect(WindowBackdrop.load(from: defaults) == style)
        // A random gradient is two different colors, and it's kept like any other choice.
        style.fill = WindowBackdrop.randomGradient()
        guard case .custom(let a, let b) = style.fill else { Issue.record("not a custom gradient"); return }
        #expect(a != b)
        style.save(to: defaults)
        #expect(WindowBackdrop.load(from: defaults) == style)
    }
}
