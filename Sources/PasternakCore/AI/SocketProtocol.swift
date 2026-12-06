import Foundation

/// Requests sent by the `pasternak` CLI to the app over the Unix socket (one JSON line each).
public enum AIRequest: Codable, Equatable, Sendable {
    case list(limit: Int)
    case search(query: String, limit: Int)
    case getItem(id: String)
    case addText(String)
    /// Returns the raw value; only `pasternak get` uses this, never the MCP server.
    case reveal(id: String)
}

/// A history item as AI clients see it. Never contains a secret's value.
public struct ItemSummary: Codable, Equatable, Sendable {
    public var id: String
    public var kind: String
    public var source: String
    public var createdAt: String
    public var preview: String
    public var isSecret: Bool
    public var size: Int
    public var files: [String]?
    public var pinned: Bool = false
    public var sourceURL: String?

    enum CodingKeys: String, CodingKey {
        case id, kind, source, preview, size, files, pinned
        case sourceURL = "source_url"
        case createdAt = "created_at"
        case isSecret = "is_secret"
    }
}

public enum AIResponse: Codable, Equatable, Sendable {
    case items([ItemSummary])
    case item(ItemSummary, text: String?, useInShell: String?)
    case value(String)
    case error(String)
}

public enum SocketPaths {
    public static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Pasternak", isDirectory: true)
    }
    public static var socket: URL { directory.appendingPathComponent("pasternak.sock") }
}
