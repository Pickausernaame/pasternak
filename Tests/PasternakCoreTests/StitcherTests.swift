import CoreGraphics
import Testing
@testable import PasternakCore

/// A tall page of distinct rows: row r is filled with a color derived from r.
private func page(height: Int, width: Int = 8) -> CGImage {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for r in 0..<height {
        let v = UInt32(truncatingIfNeeded: (r &* 2_654_435_761) >> 7)
        ctx.setFillColor(red: CGFloat(v & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                         blue: CGFloat((v >> 16) & 0xFF) / 255, alpha: 1)
        ctx.fill(CGRect(x: 0, y: height - r - 1, width: width, height: 1))  // row r counted from the top
    }
    return ctx.makeImage()!
}

/// What the screen shows: header rows, a window into `content` at `offset`, footer rows.
private func frame(_ content: CGImage, header: CGImage, footer: CGImage, offset: Int, viewport: Int) -> CGImage {
    let width = content.width, height = header.height + viewport + footer.height
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(footer, in: CGRect(x: 0, y: 0, width: width, height: footer.height))
    let slice = content.cropping(to: CGRect(x: 0, y: offset, width: width, height: viewport))!
    ctx.draw(slice, in: CGRect(x: 0, y: footer.height, width: width, height: viewport))
    ctx.draw(header, in: CGRect(x: 0, y: footer.height + viewport, width: width, height: header.height))
    return ctx.makeImage()!
}

struct StitcherTests {
    @Test func stitchesUnevenScrollsWithStickyHeaderAndFooter() throws {
        let content = page(height: 400)
        let header = page(height: 900).cropping(to: CGRect(x: 0, y: 600, width: 8, height: 12))!
        let footer = page(height: 900).cropping(to: CGRect(x: 0, y: 880, width: 8, height: 6))!
        let viewport = 100
        var stitcher = Stitcher()
        for offset in [0, 37, 90, 171, 260, 300, 300] {  // last two: end of page, no movement
            _ = stitcher.add(frame(content, header: header, footer: footer, offset: offset, viewport: viewport))
        }
        let result = try #require(stitcher.image())
        #expect(result.height == header.height + 400 + footer.height)
        let expected = frame(content, header: header, footer: footer, offset: 0, viewport: 400)
        #expect(Stitcher.rowHashes(result) == Stitcher.rowHashes(expected))
    }

    /// Real windows have parts that don't scroll with the page: an overlay scrollbar whose thumb moves,
    /// a notification over a corner. Those columns must not stop the frames from lining up.
    @Test func stitchesPastOverlaysThatDoNotScroll() throws {
        let width = 64, viewport = 100
        let content = page(height: 400, width: width)
        var stitcher = Stitcher()
        for offset in [0, 60, 130, 190, 250, 300] {  // steps under one viewport, as ScrollCapture does
            let ctx = CGContext(data: nil, width: width, height: viewport, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(content.cropping(to: CGRect(x: 0, y: offset, width: width, height: viewport))!,
                     in: CGRect(x: 0, y: 0, width: width, height: viewport))
            ctx.setFillColor(gray: 0.5, alpha: 1)
            ctx.fill(CGRect(x: width - 3, y: viewport - 20 - offset / 5, width: 3, height: 20))  // scrollbar thumb
            ctx.setFillColor(gray: 0.9, alpha: 1)
            ctx.fill(CGRect(x: width - 16, y: viewport - 15, width: 12, height: 12))  // notification in the corner
            #expect(stitcher.add(ctx.makeImage()!) != .mismatch, "offset \(offset)")
        }
        #expect(stitcher.height == 400)
    }

    @Test func reportsWhenContentStopsMoving() {
        let content = page(height: 300)
        var stitcher = Stitcher()
        let f = frame(content, header: page(height: 4), footer: page(height: 3), offset: 50, viewport: 120)
        #expect(stitcher.add(f) == .appended(rows: f.height))
        #expect(stitcher.add(f) == .unchanged)
    }
}
