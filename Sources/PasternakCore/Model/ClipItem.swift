import Foundation

/// Raw pasteboard contents: one dictionary (UTI → bytes) per pasteboard item.
public struct PasteboardSnapshot: Equatable, Sendable {
    public var items: [[String: Data]]
    public init(items: [[String: Data]]) { self.items = items }

    public var totalBytes: Int { items.reduce(0) { $0 + $1.values.reduce(0) { $0 + $1.count } } }
    public var allTypes: Set<String> { Set(items.flatMap(\.keys)) }
}

public struct SourceApp: Codable, Hashable, Sendable {
    public var bundleID: String?
    public var name: String
    /// Added by an AI agent over MCP (optional so older history files still decode).
    public var isAgent: Bool?
    public init(bundleID: String?, name: String, isAgent: Bool? = nil) {
        self.bundleID = bundleID
        self.name = name
        self.isAgent = isAgent
    }

    /// Items from before the flag existed were stored with the source name "AI".
    public var fromAgent: Bool { isAgent == true || (bundleID == nil && name == "AI") }

    /// An agent's signature is "Client #tag · label": `agentName` is the client, `agentTag` the rest ("#1a2b · reviewer").
    public var agentName: String { name.components(separatedBy: " #").first ?? name }
    public var agentTag: String? {
        guard let range = name.range(of: " #") else { return nil }
        return String(name[name.index(after: range.lowerBound)...])
    }
}

public enum ClipKind: String, Codable, Sendable {
    case text, link, image, files, other
}

public enum SecretReason: Codable, Equatable, Sendable {
    case concealedMarker, passwordManager, detected(String), manual

    public var label: String {
        switch self {
        case .concealedMarker, .passwordManager: "password"
        case .detected(let rule): rule
        case .manual: "marked"
        }
    }
}

/// One stored pasteboard representation. Exactly one of `inline` / `blobID` is set.
public struct StoredRepresentation: Codable, Equatable, Sendable {
    public var itemIndex: Int
    public var type: String
    public var inline: Data?
    public var blobID: UUID?
    public init(itemIndex: Int, type: String, inline: Data? = nil, blobID: UUID? = nil) {
        self.itemIndex = itemIndex
        self.type = type
        self.inline = inline
        self.blobID = blobID
    }
}

public struct ClipItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var kind: ClipKind
    public var createdAt: Date
    public var source: SourceApp
    public var representations: [StoredRepresentation]
    public var plainText: String?
    public var url: URL?
    public var fileURLs: [URL]
    public var thumbnailPNG: Data?
    public var byteSize: Int
    public var contentHash: String
    public var searchText: String
    /// Non-nil when the item is a secret. Optional so history files from v1 decode unchanged.
    public var secretReason: SecretReason?
    /// Set while the item is pinned: pinned items are never removed by the age/count limits.
    public var pinnedAt: Date?
    /// Text recognized on an image (OCR); "" once recognition ran and found nothing.
    public var ocrText: String?
    /// Web page a browser copy came from.
    public var sourceURL: URL?

    public init(id: UUID = UUID(), kind: ClipKind, createdAt: Date, source: SourceApp,
                representations: [StoredRepresentation], plainText: String? = nil, url: URL? = nil,
                fileURLs: [URL] = [], thumbnailPNG: Data? = nil, byteSize: Int,
                contentHash: String, searchText: String) {
        self.id = id
        self.kind = kind
        self.createdAt = createdAt
        self.source = source
        self.representations = representations
        self.plainText = plainText
        self.url = url
        self.fileURLs = fileURLs
        self.thumbnailPNG = thumbnailPNG
        self.byteSize = byteSize
        self.contentHash = contentHash
        self.searchText = searchText
    }
}

extension ClipItem {
    public var isSecret: Bool { secretReason != nil }
    public var isPinned: Bool { pinnedAt != nil }

    /// First 8 hex characters of the id, used by the CLI and MCP.
    public var shortID: String { String(id.uuidString.lowercased().prefix(8)) }

    /// Searchable text of a non-secret item (content, URL, file names, source app).
    public var contentSearchText: String {
        ([plainText, url?.absoluteString, ocrText] + fileURLs.map(\.lastPathComponent)
            + [source.name, sourceURL?.host(), isPinned ? "pinned" : nil])
            .compactMap { $0 }
            .joined(separator: "\n")
    }

    /// Searchable text of a secret: never the value itself.
    public var secretSearchText: String {
        [source.name, "secret", secretReason?.label, isPinned ? "pinned" : nil].compactMap { $0 }.joined(separator: "\n")
    }

    func withSearchText() -> ClipItem {
        var copy = self
        copy.searchText = isSecret ? secretSearchText : contentSearchText
        return copy
    }

    /// True when this is a file item and at least one referenced file no longer exists.
    public var missingFiles: Bool {
        kind == .files && fileURLs.contains { !FileManager.default.fileExists(atPath: $0.path) }
    }
}
