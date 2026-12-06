import CoreGraphics

/// Stitches consecutive captures of a scrolling area into one tall image.
/// Rows identical at the same position in the first two frames are a sticky header/footer and appear once.
/// Rows are compared in vertical strips, so parts that don't scroll with the page (an overlay scrollbar,
/// a notification over a corner, a header that sticks only after scrolling) don't stop frames lining up.
public struct Stitcher {
    public enum AddResult: Equatable { case appended(rows: Int), unchanged, mismatch }

    private struct Frame { let image: CGImage; let rows: [[UInt64]] }
    static let strips = 16
    static let minScore = 0.8  // share of strips that must line up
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
        let rows = Self.stripHashes(image)
        guard let prev = frames.last else {
            frames.append(Frame(image: image, rows: rows))
            return .appended(rows: image.height)
        }
        guard rows.count == prev.rows.count else { return .mismatch }
        if rows == prev.rows || Self.score(prev.rows, rows, from: 0, delta: 0, count: rows.count) >= 0.98 {
            return .unchanged  // only an overlay changed (a scrollbar fading out)
        }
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
    static func scrollDelta(_ prev: [[UInt64]], _ new: [[UInt64]], header: Int, footer: Int, expected: Int?) -> Int? {
        let band = prev.count - header - footer
        let minOverlap = max(8, band / 10)
        guard band > minOverlap else { return nil }
        var best: (delta: Int, score: Double)?
        for delta in 1...(band - minOverlap) {
            let score = score(prev, new, from: header, delta: delta, count: band - delta)
            guard score >= minScore else { continue }
            if let b = best {
                let closer = expected.map { abs(delta - $0) < abs(b.delta - $0) } ?? false
                if score > b.score || (score == b.score && closer) { best = (delta, score) }
            } else {
                best = (delta, score)
            }
        }
        return best?.delta
    }

    /// Share of strips where new row `from + i` equals previous row `from + delta + i`.
    static func score(_ prev: [[UInt64]], _ new: [[UInt64]], from: Int, delta: Int, count: Int) -> Double {
        guard count > 0 else { return 0 }
        var same = 0, total = 0
        for i in 0..<count {
            let a = new[from + i], b = prev[from + delta + i]
            for s in 0..<a.count where a[s] == b[s] { same += 1 }
            total += a.count
        }
        return Double(same) / Double(total)
    }

    /// One FNV-1a hash per pixel row (top to bottom) of the image rendered as RGBA8.
    public static func rowHashes(_ image: CGImage) -> [UInt64] { hashes(image, strips: 1).map { $0[0] } }

    /// Per row, one hash for each of `strips` vertical strips.
    static func stripHashes(_ image: CGImage) -> [[UInt64]] { hashes(image, strips: min(strips, image.width)) }

    private static func hashes(_ image: CGImage, strips: Int) -> [[UInt64]] {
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
            (0..<strips).map { strip in
                let start = row * bpr + strip * width / strips * 4, end = row * bpr + (strip + 1) * width / strips * 4
                var hash: UInt64 = 0xcbf2_9ce4_8422_2325
                for byte in buffer[start..<end] { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
                return hash
            }
        }
    }
}
