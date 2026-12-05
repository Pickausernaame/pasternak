import AppKit
@testable import PasternakCore

enum Fx {
    static let safari = SourceApp(bundleID: "com.apple.Safari", name: "Safari")
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func text(_ s: String) -> PasteboardSnapshot {
        PasteboardSnapshot(items: [["public.utf8-plain-text": Data(s.utf8)]])
    }

    static func png(width: Int, height: Int) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        return rep.representation(using: .png, properties: [:])!
    }

    static func tiff(width: Int, height: Int) -> Data {
        NSBitmapImageRep(data: png(width: width, height: height))!.tiffRepresentation!
    }

    static func item(_ s: String, source: SourceApp = safari, at date: Date = now) -> ClipItem {
        Classifier.classify(text(s), source: source, now: date)!
    }
}
