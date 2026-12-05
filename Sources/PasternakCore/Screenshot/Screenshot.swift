import CoreGraphics
import Foundation

/// Converts a selection in global AppKit points (origin bottom-left of the main display)
/// into a pixel rect inside one display's captured image (origin top-left).
public enum ScreenGeometry {
    public static func pixelRect(of selection: CGRect, on screenFrame: CGRect, scale: CGFloat) -> CGRect {
        let clipped = selection.intersection(screenFrame)
        guard !clipped.isNull, !clipped.isEmpty else { return .zero }
        let x = (clipped.minX - screenFrame.minX) * scale
        let y = (screenFrame.maxY - clipped.maxY) * scale
        return CGRect(x: x, y: y, width: clipped.width * scale, height: clipped.height * scale).integral
    }
}

/// How a screenshot enters history and the clipboard.
public enum Screenshot {
    public static let source = SourceApp(bundleID: nil, name: "Screenshot")

    public static func historyItem(png: Data, now: Date) -> ClipItem? {
        Classifier.classify(PasteboardSnapshot(items: [[PBType.png: png]]), source: source, now: now)
    }

    /// Clipboard contents for a screenshot: the image plus our own marker, so the monitor doesn't store it again.
    public static func pasteboardTypes(png: Data) -> [String: Data] {
        [PBType.png: png, CaptureFilter.ownMarkerType: Data()]
    }
}
