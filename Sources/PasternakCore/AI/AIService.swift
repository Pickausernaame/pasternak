import Foundation

/// Answers CLI/MCP requests against the history. Secret values leave only through `.reveal`.
@MainActor
public final class AIService {
    public nonisolated static let maxAddBytes = 1024 * 1024
    static let aiSource = SourceApp(bundleID: nil, name: "AI")

    private let store: HistoryStore
    private let writeToPasteboard: (String) -> Void
    private let authorizeReveal: (ClipItem) async -> Bool
    private let iso = ISO8601DateFormatter()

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
        case .addText(let text):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .error("Text is empty") }
            guard text.utf8.count <= Self.maxAddBytes else { return .error("Text is larger than 1 MB") }
            let snapshot = PasteboardSnapshot(items: [[PBType.plainText: Data(text.utf8)]])
            guard let item = Classifier.classify(snapshot, source: Self.aiSource, now: Date()) else {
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
        }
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
