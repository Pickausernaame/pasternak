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
    public init(bundleID: String?, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

public enum ClipKind: String, Codable, Sendable {
    case text, link, image, files, other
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
    /// True when this is a file item and at least one referenced file no longer exists.
    public var missingFiles: Bool {
        kind == .files && fileURLs.contains { !FileManager.default.fileExists(atPath: $0.path) }
    }
}
