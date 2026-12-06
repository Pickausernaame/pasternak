import CoreGraphics

/// Stitches consecutive captures of a scrolling area into one tall image.
/// Rows identical at the same position in the first two frames are a sticky header/footer and appear once.
public struct Stitcher {
    public enum AddResult: Equatable { case appended(rows: Int), unchanged, mismatch }

    private struct Frame { let image: CGImage; let rows: [UInt64] }
    private var frames: [Frame] = []
    private var deltas: [Int] = []  // new content rows contributed by frames[1...]
    private var header = 0, footer = 0

    public init() {}

    public var height: Int {
        guard let first = frames.first else { return 0 }
        return first.image.height + deltas.reduce(0, +)
    }

    /// `expectedDelta`: roughly how many pixel rows we scrolled; only breaks ties on repetitive content.
    public mutating func add(_ image: CGImage, expectedDelta: Int? = nil) -> AddResult {
        let rows = Self.rowHashes(image)
        guard let prev = frames.last else {
            frames.append(Frame(image: image, rows: rows))
            return .appended(rows: image.height)
        }
        guard rows.count == prev.rows.count else { return .mismatch }
        if rows == prev.rows { return .unchanged }
        if frames.count == 1 {
            header = zip(prev.rows, rows).prefix { $0 == $1 }.count
            footer = zip(prev.rows.reversed(), rows.reversed()).prefix { $0 == $1 }.count
        }
        guard let delta = Self.scrollDelta(prev.rows, rows, header: header, footer: footer, expected: expectedDelta)
        else { return .mismatch }
        frames.append(Frame(image: image, rows: rows))
        deltas.append(delta)
        return .appended(rows: delta)
    }

    public func image() -> CGImage? {
        guard let first = frames.first else { return nil }
        let width = first.image.width, h = first.image.height
        let total = height
        guard let ctx = CGContext(data: nil, width: width, height: total, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var y = 0  // rows written so far, counted from the top
        func put(_ image: CGImage, rows: Range<Int>) {
            guard !rows.isEmpty, let slice = image.cropping(to: CGRect(x: 0, y: rows.lowerBound, width: width, height: rows.count))
            else { return }
            ctx.draw(slice, in: CGRect(x: 0, y: total - y - rows.count, width: width, height: rows.count))
            y += rows.count
        }
        put(first.image, rows: 0..<(h - footer))
        for (frame, delta) in zip(frames.dropFirst(), deltas) {
            put(frame.image, rows: (h - footer - delta)..<(h - footer))
        }
        put(frames.last!.image, rows: (h - footer)..<h)
        return ctx.makeImage()
    }

    /// Smallest-error shift of the content band: new row i == previous row i + delta.
    static func scrollDelta(_ prev: [UInt64], _ new: [UInt64], header: Int, footer: Int, expected: Int?) -> Int? {
        let band = prev.count - header - footer
        let minOverlap = max(8, band / 10)
        guard band > minOverlap else { return nil }
        var best: (delta: Int, score: Double)?
        for delta in 1...(band - minOverlap) {
            let overlap = band - delta
            var same = 0
            for i in 0..<overlap where new[header + i] == prev[header + delta + i] { same += 1 }
            let score = Double(same) / Double(overlap)
            guard score >= 0.95 else { continue }
            if let b = best {
                let closer = expected.map { abs(delta - $0) < abs(b.delta - $0) } ?? false
                if score > b.score || (score == b.score && closer) { best = (delta, score) }
            } else {
                best = (delta, score)
            }
        }
        return best?.delta
    }

    /// One FNV-1a hash per pixel row (top to bottom) of the image rendered as RGBA8.
    public static func rowHashes(_ image: CGImage) -> [UInt64] {
        let width = image.width, height = image.height, bpr = width * 4
        var buffer = [UInt8](repeating: 0, count: bpr * height)
        let drawn: Bool = buffer.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: bpr, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return [] }
        return (0..<height).map { row in  // CGContext memory starts with the top row
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            for byte in buffer[(row * bpr)..<((row + 1) * bpr)] {
                hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3
            }
            return hash
        }
    }
}
