import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Screen capture and drawing live in the app; the service only asks for them.
@MainActor
public protocol ImageTools: AnyObject {
    /// Captures and returns a PNG (the app shows its usual thumbnail). Throws `AIError` with a reason.
    func screenshot(app: String?) async throws -> Data
    /// Burns `marks` (in the PNG's own pixels) into the image.
    func annotate(png: Data, marks: [ImageMark]) throws -> Data
    /// A new image item was stored (runs OCR).
    func didAddImage()
    /// Starts recording (shows the usual indicator); throws `AIError` if not allowed or already recording.
    func startRecording(app: String?) async throws
    /// Stops the agent's recording, stores it in history and returns the MP4.
    func stopRecording() async throws -> URL
}

public extension ImageTools {
    func startRecording(app: String?) async throws { throw AIError("Recording is not available") }
    func stopRecording() async throws -> URL { throw AIError("Recording is not available") }
}

public struct AIError: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}

/// Answers CLI/MCP requests against the history. Secret values leave only through `.reveal`.
@MainActor
public final class AIService {
    public nonisolated static let maxAddBytes = 1024 * 1024
    static let aiSource = SourceApp(bundleID: nil, name: "AI", isAgent: true)
    static func source(_ agent: String?) -> SourceApp {
        guard let agent = agent?.trimmingCharacters(in: .whitespacesAndNewlines), !agent.isEmpty else { return aiSource }
        return SourceApp(bundleID: nil, name: String(agent.prefix(60)), isAgent: true)
    }

    private let store: HistoryStore
    private let writeToPasteboard: (String) -> Void
    private let authorizeReveal: (ClipItem) async -> Bool
    private let iso = ISO8601DateFormatter()
    public weak var imageTools: ImageTools?
    /// Summary for the last N days; nil while the user has statistics turned off.
    public var usageStats: ((Int) -> UsageSummary?)?
    /// Pictures sent to agents are scaled down to this long side (what vision models use anyway).
    public nonisolated static let maxImageSide = 1568

    public init(store: HistoryStore, writeToPasteboard: @escaping (String) -> Void,
                authorizeReveal: @escaping (ClipItem) async -> Bool) {
        self.store = store
        self.writeToPasteboard = writeToPasteboard
        self.authorizeReveal = authorizeReveal
    }

    public func handle(_ request: AIRequest) async -> AIResponse {
        switch request {
        case .list(let limit):
            return .items(store.items.prefix(clamp(limit)).map(summary))
        case .search(let query, let limit):
            return .items(store.search(query).prefix(clamp(limit)).map(summary))
        case .getItem(let id):
            guard let item = store.item(shortID: id) else { return .error("No item with id \(id)") }
            if item.isSecret {
                return .item(summary(item), text: nil, useInShell: "$(pasternak get \(item.shortID))")
            }
            return .item(summary(item), text: value(of: item), useInShell: nil)
        case .addText(let text, let agent):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .error("Text is empty") }
            guard text.utf8.count <= Self.maxAddBytes else { return .error("Text is larger than 1 MB") }
            let snapshot = PasteboardSnapshot(items: [[PBType.plainText: Data(text.utf8)]])
            guard let item = Classifier.classify(snapshot, source: Self.source(agent), now: Date()) else {
                return .error("Text is empty")
            }
            store.add(item)
            writeToPasteboard(text)
            return .item(summary(store.items[0]), text: nil, useInShell: nil)
        case .reveal(let id):
            guard let item = store.item(shortID: id) else { return .error("No item with id \(id)") }
            guard let value = value(of: item) else { return .error("Item \(id) has no text value") }
            if item.isSecret, !(await authorizeReveal(item)) { return .error("Access denied") }
            return .value(value)
        case .getImage(let id):
            switch imageItem(id) {
            case .failure(let e): return .error(e.description)
            case .success(let (item, png)): return picture(item, png)
            }
        case .screenshot(let app):
            guard let imageTools else { return .error("Screenshots are not available") }
            do {
                let png = try await imageTools.screenshot(app: app)
                guard let item = Screenshot.historyItem(png: png, now: Date()) else { return .error("Empty screenshot") }
                return picture(add(item), png)
            } catch {
                return .error(String(describing: error))
            }
        case .startRecording(let app):
            guard let imageTools else { return .error("Recording is not available") }
            do {
                try await imageTools.startRecording(app: app)
                return .message("Recording started; the user sees a red outline and a Stop button. Call stop_recording when done (5 minutes at most).")
            } catch {
                return .error(String(describing: error))
            }
        case .usageStats(let days):
            guard let summary = usageStats?(min(max(days, 1), 3650)) else {
                return .error("The user has turned off usage statistics in Pasternak Settings › Stats.")
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            guard let data = try? encoder.encode(summary) else { return .error("No statistics") }
            return .message(String(decoding: data, as: UTF8.self))
        case .stopRecording:
            guard let imageTools else { return .error("Recording is not available") }
            do {
                return await recording(try await imageTools.stopRecording())
            } catch {
                return .error(String(describing: error))
            }
        case .annotate(let id, let marks, let agent):
            guard let imageTools else { return .error("Annotation is not available") }
            guard !marks.isEmpty else { return .error("No marks to draw") }
            if let problem = marks.lazy.compactMap(\.problem).first { return .error(problem) }
            switch imageItem(id) {
            case .failure(let e): return .error(e.description)
            case .success(let (_, png)):
                do {
                    let factor = Self.fitted(png)?.factor ?? 1  // marks are in the scaled picture's pixels
                    let out = try imageTools.annotate(png: png, marks: marks.map { $0.scaled(by: factor) })
                    let snapshot = PasteboardSnapshot(items: [[PBType.png: out]])
                    guard let item = Classifier.classify(snapshot, source: Self.source(agent), now: Date()) else {
                        return .error("Could not store the image")
                    }
                    return picture(add(item), out)
                } catch {
                    return .error(String(describing: error))
                }
            }
        }
    }

    private func recording(_ url: URL) async -> AIResponse {
        let seconds = await GIFEncoder.duration(ofVideo: url)
        let frames = await GIFEncoder.stills(fromVideo: url, count: 4, maxSide: 1024)
        let gifURL = url.deletingPathExtension().appendingPathExtension("gif")
        let gif = try? await GIFEncoder.gif(fromVideo: url)
        let gifPath = (try? gif?.write(to: gifURL)) != nil ? gifURL.path : nil
        return .recording(video: url.path, gif: gifPath, seconds: seconds, frames: frames)
    }

    private func add(_ item: ClipItem) -> ClipItem {
        store.add(item)
        imageTools?.didAddImage()
        return store.items.first { $0.id == item.id } ?? store.items[0]
    }

    private func imageItem(_ id: String) -> Result<(ClipItem, Data), AIError> {
        guard let item = store.item(shortID: id) else { return .failure(AIError("No item with id \(id)")) }
        guard item.kind == .image else { return .failure(AIError("Item \(id) is not an image")) }
        guard !item.isSecret else { return .failure(AIError("Item \(id) contains a secret; its image is not shared")) }
        guard let rep = item.representations.first(where: { $0.type == PBType.png }),
              let png = try? store.data(for: rep) else { return .failure(AIError("Item \(id) has no PNG data")) }
        return .success((item, png))
    }

    private func picture(_ item: ClipItem, _ png: Data) -> AIResponse {
        guard let fit = Self.fitted(png) else { return .error("Could not read the image") }
        return .image(summary(item), png: fit.png, width: fit.width, height: fit.height)
    }

    /// The PNG scaled to fit `maxImageSide`, its size, and how many original pixels one returned pixel covers.
    nonisolated static func fitted(_ png: Data) -> (png: Data, width: Int, height: Int, factor: Double)? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else { return nil }
        if max(w, h) <= maxImageSide { return (png, w, h, 1) }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: maxImageSide,
                                        kCGImageSourceCreateThumbnailWithTransform: true]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, thumb, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return (out as Data, thumb.width, thumb.height, Double(max(w, h)) / Double(max(thumb.width, thumb.height)))
    }

    private func clamp(_ limit: Int) -> Int { min(max(limit, 1), 100) }

    private func value(of item: ClipItem) -> String? {
        switch item.kind {
        case .text: item.plainText
        case .link: item.url?.absoluteString ?? item.plainText
        case .files: item.fileURLs.map(\.path).joined(separator: "\n")
        case .image: item.ocrText.flatMap { $0.isEmpty ? nil : $0 }
        case .other: nil
        }
    }

    func summary(_ item: ClipItem) -> ItemSummary {
        let preview: String
        if item.isSecret {
            preview = SecretDetector.mask(value(of: item) ?? "", reason: item.secretReason)
        } else {
            switch item.kind {
            case .text: preview = String((item.plainText ?? "").prefix(200))
            case .link: preview = item.url?.absoluteString ?? ""
            case .files: preview = item.fileURLs.map(\.lastPathComponent).joined(separator: ", ")
            case .image:
                let text = item.ocrText ?? ""
                preview = text.isEmpty ? "Image" : "Image with text: " + String(text.prefix(200))
            case .other: preview = "\(item.source.name) data"
            }
        }
        return ItemSummary(id: item.shortID, kind: item.kind.rawValue, source: item.source.name,
                           createdAt: iso.string(from: item.createdAt), preview: preview, isSecret: item.isSecret,
                           size: item.byteSize, files: item.kind == .files && !item.isSecret ? item.fileURLs.map(\.path) : nil,
                           pinned: item.isPinned, sourceURL: item.sourceURL?.absoluteString)
    }
}
