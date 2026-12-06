import AppKit
import ImageIO
import Testing
@testable import PasternakCore

struct GIFTests {
    func frame(_ w: Int) -> CGImage { NSBitmapImageRep(data: Fx.png(width: w, height: 10))!.cgImage! }

    /// Recordings sit still a lot; repeated frames must become one longer frame, not bloat the GIF.
    @Test func identicalFramesMergeIntoOneLongerFrame() throws {
        let a = frame(10), b = frame(12)
        let merged = GIFEncoder.merge([(a, 0.1), (a, 0.1), (a, 0.1), (b, 0.1)])
        #expect(merged.count == 2)
        #expect(abs(merged[0].delay - 0.3) < 0.0001)
        let gif = try #require(GIFEncoder.encode(merged))
        let source = try #require(CGImageSourceCreateWithData(gif as CFData, nil))
        #expect(CGImageSourceGetCount(source) == 2)
    }
}
