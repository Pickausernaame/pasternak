import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Turns a screen recording into a looping GIF: sampled at a low frame rate, scaled down,
/// with runs of identical frames merged into one longer frame.
public enum GIFEncoder {
    public struct Frame { public let image: CGImage; public var delay: Double }

    public static func merge(_ frames: [(CGImage, Double)]) -> [Frame] {
        var out: [Frame] = []
        var lastPixels: Data?
        for (image, delay) in frames {
            let pixels = image.dataProvider?.data as Data?
            if let pixels, pixels == lastPixels, !out.isEmpty {
                out[out.count - 1].delay += delay
            } else {
                out.append(Frame(image: image, delay: delay))
                lastPixels = pixels
            }
        }
        return out
    }

    public static func encode(_ frames: [Frame]) -> Data? {
        let data = NSMutableData()
        guard !frames.isEmpty,
              let dest = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, frames.count, nil) else { return nil }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for frame in frames {
            let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frame.delay,
                                                         kCGImagePropertyGIFUnclampedDelayTime: frame.delay]]
            CGImageDestinationAddImage(dest, frame.image, props as CFDictionary)
        }
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// The first frame of a video, for thumbnails.
    public static func poster(ofVideo url: URL, maxSide: CGFloat = 960) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.maximumSize = CGSize(width: maxSide, height: maxSide)
        generator.appliesPreferredTrackTransform = true
        return try? await generator.image(at: .zero).image
    }

    /// Converts a video file to GIF data. `fps` 10 and a 960 px long side keep a typical clip at a few MB.
    public static func gif(fromVideo url: URL, fps: Double = 10, maxSide: CGFloat = 960) async throws -> Data {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let generator = AVAssetImageGenerator(asset: asset)
        generator.maximumSize = CGSize(width: maxSide, height: maxSide)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let step = 1 / fps
        let times = stride(from: 0.0, to: max(duration, step), by: step).map { CMTime(seconds: $0, preferredTimescale: 600) }
        var frames: [(CGImage, Double)] = []
        for await result in generator.images(for: times) {
            if let image = try? result.image { frames.append((image, step)) }
        }
        guard let data = encode(merge(frames)) else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}
