import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum PBType {
    public static let plainText = "public.utf8-plain-text"
    public static let fileURL = "public.file-url"
    public static let png = "public.png"
    public static let tiff = "public.tiff"
    public static let chromiumSourceURL = "org.chromium.source-url"
    public static let firefoxSourceURL = "text/x-moz-url-priv"
    /// Set by the reader from Safari's web archive (main resource URL).
    public static let sourcePage = "local.pasternak.source-page"
}

public enum Classifier {
    static let thumbnailMaxPixels = 400

    public static func classify(_ snapshot: PasteboardSnapshot, source: SourceApp, now: Date) -> ClipItem? {
        var items = snapshot.items
        let sourceURL = takeSourcePage(from: &items)
        items = items.filter { !$0.isEmpty }
        guard !items.isEmpty else { return nil }
        let types = Set(items.flatMap(\.keys))

        let kind: ClipKind
        var plainText: String?
        var url: URL?
        var fileURLs: [URL] = []
        var thumbnail: Data?
        let primary: Data

        if types.contains(PBType.fileURL) {
            kind = .files
            fileURLs = items.compactMap { $0[PBType.fileURL] }
                .compactMap { String(data: $0, encoding: .utf8) }
                .compactMap { URL(string: $0) }
            guard !fileURLs.isEmpty else { return nil }
            primary = Data(fileURLs.map(\.path).sorted().joined(separator: "\n").utf8)
        } else if let png = imagePNG(in: &items) {
            kind = .image
            thumbnail = makeThumbnail(png)
            primary = png
        } else if let data = items.lazy.compactMap({ $0[PBType.plainText] }).first,
                  let text = String(data: data, encoding: .utf8) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            plainText = text
            if let link = singleWebURL(trimmed) {
                kind = .link
                url = link
                primary = Data(link.absoluteString.utf8)
            } else {
                kind = .text
                primary = data
            }
        } else {
            kind = .other
            var all = Data()
            for item in items {
                for type in item.keys.sorted() {
                    all.append(Data(type.utf8))
                    all.append(item[type]!)
                }
            }
            primary = all
        }

        var reps: [StoredRepresentation] = []
        for (index, item) in items.enumerated() {
            for type in item.keys.sorted() {
                reps.append(StoredRepresentation(itemIndex: index, type: type, inline: item[type]))
            }
        }

        var item = ClipItem(kind: kind, createdAt: now, source: source, representations: reps,
                            plainText: plainText, url: url, fileURLs: fileURLs, thumbnailPNG: thumbnail,
                            byteSize: reps.reduce(0) { $0 + ($1.inline?.count ?? 0) },
                            contentHash: sha256(primary), searchText: "")
        item.sourceURL = sourceURL
        return item.withSearchText()
    }

    /// The web page a browser copy came from. These types are removed: they are metadata, not content.
    /// Chromium browsers (Chrome, Arc, Edge, Brave…), Firefox, and Safari (via the reader, see `PBType.sourcePage`).
    static func takeSourcePage(from items: inout [[String: Data]]) -> URL? {
        var found: URL?
        for i in items.indices {
            for type in [PBType.chromiumSourceURL, PBType.sourcePage, PBType.firefoxSourceURL] {
                guard let data = items[i].removeValue(forKey: type), found == nil else { continue }
                let text = type == PBType.firefoxSourceURL
                    ? String(data: data, encoding: .utf16LittleEndian) : String(data: data, encoding: .utf8)
                let first = text?.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
                if let url = URL(string: first.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\0", with: "")),
                   ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                    found = url
                }
            }
        }
        return found
    }

    /// Returns PNG bytes of the first image in the snapshot. A TIFF without a PNG sibling is
    /// replaced by its PNG conversion in `items` (TIFF is large and PNG is lossless).
    private static func imagePNG(in items: inout [[String: Data]]) -> Data? {
        for i in items.indices {
            if let png = items[i][PBType.png] {
                items[i][PBType.tiff] = nil
                return png
            }
            if let tiff = items[i][PBType.tiff], let png = convertToPNG(tiff) {
                items[i][PBType.tiff] = nil
                items[i][PBType.png] = png
                return png
            }
        }
        return nil
    }

    private static func singleWebURL(_ s: String) -> URL? {
        guard !s.contains(where: \.isWhitespace),
              let url = URL(string: s),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host != nil else { return nil }
        return url
    }

    private static func convertToPNG(_ data: Data) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return encodePNG(image)
    }

    private static func makeThumbnail(_ png: Data) -> Data? {
        guard let src = CGImageSourceCreateWithData(png as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbnailMaxPixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return encodePNG(thumb)
    }

    private static func encodePNG(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
