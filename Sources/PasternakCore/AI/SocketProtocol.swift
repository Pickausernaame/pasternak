import Foundation

/// Requests sent by the `pasternak` CLI to the app over the Unix socket (one JSON line each).
public enum AIRequest: Codable, Equatable, Sendable {
    case list(limit: Int)
    case search(query: String, limit: Int)
    case getItem(id: String)
    /// `agent` names who wrote it ("Claude Code · reviewer"); shown as the item's source.
    case addText(String, agent: String? = nil)
    /// Returns the raw value; only `pasternak get` uses this, never the MCP server.
    case reveal(id: String)
    /// An image item as a picture (scaled to fit `AIService.maxImageSide`).
    case getImage(id: String)
    /// Full screen under the pointer, or the front window of `app` (name or bundle id).
    case screenshot(app: String?)
    /// Draws marks on an image item; coordinates are pixels of the picture `getImage` returned.
    case annotate(id: String, marks: [ImageMark], agent: String? = nil)
    /// Screen recording for agents: the screen under the pointer, or an app's front window.
    case startRecording(app: String?)
    case stopRecording
    /// Copy/paste counts for the last `days` days (no contents).
    case usageStats(days: Int)
}

/// One mark an agent asks to draw. Coordinates: top-left origin, pixels of the returned picture.
public struct ImageMark: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case arrow, rect, text, blur, number }
    public var type: Kind
    public var x: Double
    public var y: Double
    public var toX: Double?      // arrow: where the head points
    public var toY: Double?
    public var width: Double?    // rect, blur
    public var height: Double?
    public var text: String?     // text
    public var number: Int?      // number (default: 1, 2, 3… in order)
    public var color: String?    // hex, default FF3B30

    enum CodingKeys: String, CodingKey {
        case type, x, y, width, height, text, number, color
        case toX = "to_x", toY = "to_y"
    }

    public init(type: Kind, x: Double, y: Double, toX: Double? = nil, toY: Double? = nil, width: Double? = nil,
                height: Double? = nil, text: String? = nil, number: Int? = nil, color: String? = nil) {
        self.type = type; self.x = x; self.y = y; self.toX = toX; self.toY = toY
        self.width = width; self.height = height; self.text = text; self.number = number; self.color = color
    }

    /// Why this mark can't be drawn, or nil if it can.
    public var problem: String? {
        switch type {
        case .arrow where toX == nil || toY == nil: "arrow needs to_x and to_y"
        case .rect where (width ?? 0) <= 0 || (height ?? 0) <= 0,
             .blur where (width ?? 0) <= 0 || (height ?? 0) <= 0: "\(type.rawValue) needs positive width and height"
        case .text where (text ?? "").isEmpty: "text needs non-empty text"
        default: nil
        }
    }

    /// The same mark in a picture `factor` times larger.
    public func scaled(by factor: Double) -> ImageMark {
        var m = self
        m.x *= factor; m.y *= factor
        m.toX = toX.map { $0 * factor }; m.toY = toY.map { $0 * factor }
        m.width = width.map { $0 * factor }; m.height = height.map { $0 * factor }
        return m
    }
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
    /// A picture: PNG bytes and its pixel size (what annotate coordinates refer to).
    case image(ItemSummary, png: Data, width: Int, height: Int)
    /// A finished recording: file paths plus a few JPEG stills, since models read images, not video.
    case recording(video: String, gif: String?, seconds: Double, frames: [Data])
    case message(String)
}

public enum SocketPaths {
    public static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Pasternak", isDirectory: true)
    }
    public static var socket: URL { directory.appendingPathComponent("pasternak.sock") }
}
