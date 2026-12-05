import CoreGraphics
import Foundation
import Testing
@testable import PasternakCore

@MainActor
struct ScreenshotTests {
    @Test func selectionToPixelCropRect() {
        // Main display 1440×900 pt at 2×; selection in global AppKit points (origin bottom-left).
        let main = CGRect(x: 0, y: 0, width: 1440, height: 900)
        #expect(ScreenGeometry.pixelRect(of: CGRect(x: 100, y: 700, width: 200, height: 100), on: main, scale: 2)
                == CGRect(x: 200, y: 200, width: 400, height: 200))  // flipped: 900-700-100 = 100 pt from top
        // Second display to the left and higher, 1920×1080 at 1×.
        let side = CGRect(x: -1920, y: 300, width: 1920, height: 1080)
        #expect(ScreenGeometry.pixelRect(of: CGRect(x: -1900, y: 1280, width: 50, height: 50), on: side, scale: 1)
                == CGRect(x: 20, y: 50, width: 50, height: 50))
        // A selection that spills past the display edge is clipped to it.
        #expect(ScreenGeometry.pixelRect(of: CGRect(x: 1400, y: -20, width: 100, height: 60), on: main, scale: 2)
                == CGRect(x: 2800, y: 1720, width: 80, height: 80))
    }

    @Test func screenshotLandsInHistoryOnce() {
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
        let png = Fx.png(width: 4, height: 4)
        let item = Screenshot.historyItem(png: png, now: Fx.now)
        #expect(item?.kind == .image)
        #expect(item?.source == Screenshot.source)
        store.add(item!)
        // The clipboard copy is tagged as our own write, so the monitor rejects it.
        let snapshot = PasteboardSnapshot(items: [Screenshot.pasteboardTypes(png: png)])
        #expect(CaptureFilter().decide(snapshot, source: Fx.safari) == .reject(.ownWrite))
        #expect(store.items.count == 1)
    }
}
