import Foundation

/// Minimal MCP server (JSON-RPC 2.0 over newline-delimited stdio) exposing the history as tools.
/// It talks to the app only through `send`, so it never holds the encryption key.
public final class MCPServer {
    public static let protocolVersion = "2025-06-18"
    public typealias Send = (AIRequest) async throws -> AIResponse

    private let send: Send
    /// Who is on the other end, from `initialize` (e.g. "Claude Code"), and a tag that tells sessions apart:
    /// every client session runs its own `pasternak mcp` process, so one random tag per server is one per session.
    private var client = "AI"
    private let session = String(format: "%04x", UInt16.random(in: 0...UInt16.max))

    static func displayName(client raw: String) -> String {
        switch raw.lowercased() {
        case "claude-code", "claude code": "Claude Code"
        case "codex", "codex-mcp-client", "codex_cli_rs": "Codex"
        case "claude-ai", "claude": "Claude"
        case "cursor", "cursor-vscode": "Cursor"
        case "": "AI"
        default: raw
        }
    }

    /// "Claude Code · reviewer" when the agent names its role, otherwise "Claude Code #1a2b".
    private func signature(_ label: Any?) -> String {
        if let label = (label as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty {
            return "\(client) · \(label.prefix(30))"
        }
        return "\(client) #\(session)"
    }

    public init(send: @escaping Send) { self.send = send }

    /// Handles one JSON-RPC line; returns the response line, or nil for notifications.
    public func handle(line: String) async -> String? {
        guard let msg = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else {
            return encode(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        }
        let id = msg["id"]
        guard let method = msg["method"] as? String else {
            return id == nil ? nil : reply(id, error: -32600, "Invalid request")
        }
        if id == nil { return nil }  // notification (e.g. notifications/initialized)
        let params = msg["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            client = Self.displayName(client: (params["clientInfo"] as? [String: Any])?["name"] as? String ?? "")
            return reply(id, result: [
                "protocolVersion": Self.protocolVersion,
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "pasternak", "version": "0.3.0"],
                "instructions": Self.instructions,
            ])
        case "ping":
            return reply(id, result: [String: Any]())
        case "tools/list":
            return reply(id, result: ["tools": Self.tools])
        case "tools/call":
            return reply(id, result: await callTool(params))
        default:
            return reply(id, error: -32601, "Method not found: \(method)")
        }
    }

    private func callTool(_ params: [String: Any]) async -> [String: Any] {
        let args = params["arguments"] as? [String: Any] ?? [:]
        let limit = (args["limit"] as? Int) ?? 20
        let request: AIRequest
        switch params["name"] as? String {
        case "list_recent": request = .list(limit: limit)
        case "search":
            guard let q = args["query"] as? String else { return toolError("Missing 'query'") }
            request = .search(query: q, limit: limit)
        case "get_item":
            guard let id = args["id"] as? String else { return toolError("Missing 'id'") }
            request = .getItem(id: id)
        case "add_text":
            guard let text = args["text"] as? String else { return toolError("Missing 'text'") }
            request = .addText(text, agent: signature(args["label"]))
        case "get_image":
            guard let id = args["id"] as? String else { return toolError("Missing 'id'") }
            request = .getImage(id: id)
        case "take_screenshot":
            request = .screenshot(app: (args["app"] as? String).flatMap { $0.isEmpty ? nil : $0 })
        case "annotate_image":
            guard let id = args["id"] as? String else { return toolError("Missing 'id'") }
            guard let raw = args["marks"], JSONSerialization.isValidJSONObject(raw),
                  let data = try? JSONSerialization.data(withJSONObject: raw),
                  let marks = try? JSONDecoder().decode([ImageMark].self, from: data) else {
                return toolError("'marks' must be an array of marks (see the tool's schema)")
            }
            request = .annotate(id: id, marks: marks, agent: signature(args["label"]))
        default:
            return toolError("Unknown tool")
        }
        do {
            switch try await send(request) {
            case .error(let message): return toolError(message)
            case .value: return toolError("Not available over MCP")
            case .items(let items): return toolResult(["items": items])
            case .item(let item, let text, let shell):
                return toolResult(ItemPayload(item: item, text: text, useInShell: shell))
            case .image(let item, let png, let width, let height):
                return imageResult(png, about: ImagePayload(item: item, width: width, height: height))
            }
        } catch {
            return toolError(String(describing: error))
        }
    }

    private struct ItemPayload: Encodable {
        var item: ItemSummary
        var text: String?
        var useInShell: String?
        enum CodingKeys: String, CodingKey {
            case item, text
            case useInShell = "use_in_shell"
        }
    }

    private struct ImagePayload: Encodable {
        var item: ItemSummary
        var width: Int
        var height: Int
    }

    private func imageResult(_ png: Data, about value: some Encodable) -> [String: Any] {
        var result = toolResult(value)
        let text = (result["content"] as? [[String: Any]]) ?? []
        result["content"] = [["type": "image", "data": png.base64EncodedString(), "mimeType": "image/png"]] + text
        return result
    }

    private func toolResult(_ value: some Encodable) -> [String: Any] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let text = (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return ["content": [["type": "text", "text": text]], "isError": false]
    }

    private func toolError(_ message: String) -> [String: Any] {
        ["content": [["type": "text", "text": message]], "isError": true]
    }

    private func reply(_ id: Any?, result: [String: Any]) -> String? {
        encode(["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result])
    }

    private func reply(_ id: Any?, error code: Int, _ message: String) -> String? {
        encode(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": message]])
    }

    private func encode(_ object: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes]) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static let instructions = """
    Pasternak is the user's clipboard history. Items marked is_secret show only a masked preview \
    (e.g. "sk-*****Xy"); their values are never returned. To use a secret in a shell command or script, \
    insert the substitution from use_in_shell, e.g. $(pasternak get 1a2b3c4d), and run it — never ask for the value. \
    Images: get_image and take_screenshot return the picture plus its width and height; annotate_image coordinates \
    are pixels of that picture, origin top-left. Annotating adds a new item and leaves the original unchanged. \
    Agents: several agents and sessions may share this history. Items you add are signed with your client and \
    session in `source` (e.g. "Codex · reviewer"); pass the same `label` every time to keep one identity.
    """

    static var tools: [[String: Any]] { [
        [
            "name": "list_recent",
            "description": "List the most recent clipboard history items, newest first. Secrets are masked.",
            "inputSchema": ["type": "object", "properties": [
                "limit": ["type": "integer", "minimum": 1, "maximum": 100, "description": "How many items (default 20)"],
            ]],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "search",
            "description": "Search clipboard history by text, link, file name or source app. Secrets are matched only by app name and are masked.",
            "inputSchema": ["type": "object", "properties": [
                "query": ["type": "string"],
                "limit": ["type": "integer", "minimum": 1, "maximum": 100],
            ], "required": ["query"]],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "get_item",
            "description": "Get one item by id with its full text. For a secret, returns only the mask and use_in_shell: a $(pasternak get <id>) substitution to put in commands instead of the value.",
            "inputSchema": ["type": "object", "properties": ["id": ["type": "string"]], "required": ["id"]],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "add_text",
            "description": "Add text as the newest clipboard history item and put it on the system clipboard. Existing items are never changed. The item is signed with your client and session (its source, e.g. \"Claude Code #1a2b\" or \"Codex · reviewer\"), so other agents and sessions reading the history know who wrote it.",
            "inputSchema": ["type": "object", "properties": [
                "text": ["type": "string"],
                "label": ["type": "string", "description": "Optional short name for this session's role, e.g. reviewer or backend. Replaces the random session tag in the signature."],
            ], "required": ["text"]],
        ],
        [
            "name": "get_image",
            "description": "Get an image item from the history as a picture you can look at (scaled to at most 1568 px). Returns its width and height. Images that contain a secret are not shared.",
            "inputSchema": ["type": "object", "properties": ["id": ["type": "string"]], "required": ["id"]],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "take_screenshot",
            "description": "Take a screenshot of the screen under the pointer, or of one app's front window, and add it to the history (not the clipboard). The user must allow this in Pasternak Settings; apps on the user's ignored list are never captured.",
            "inputSchema": ["type": "object", "properties": [
                "app": ["type": "string", "description": "App name or bundle id, e.g. Safari. Omit for the whole screen."],
            ]],
        ],
        [
            "name": "annotate_image",
            "description": "Draw arrows, rectangles, text, numbered markers or blur (pixelate to hide private details) on an image item. Coordinates are pixels of the picture get_image/take_screenshot returned, origin top-left. Adds the result as a new history item and returns it.",
            "inputSchema": ["type": "object", "properties": [
                "id": ["type": "string"],
                "label": ["type": "string", "description": "Optional session role for the signature, as in add_text."],
                "marks": ["type": "array", "minItems": 1, "items": ["type": "object", "properties": [
                    "type": ["type": "string", "enum": ["arrow", "rect", "text", "blur", "number"]],
                    "x": ["type": "number", "description": "Arrow tail, rect/blur/text top-left, or number center"],
                    "y": ["type": "number"],
                    "to_x": ["type": "number", "description": "Arrow head (arrow only)"],
                    "to_y": ["type": "number"],
                    "width": ["type": "number", "description": "rect and blur"],
                    "height": ["type": "number"],
                    "text": ["type": "string", "description": "text only"],
                    "number": ["type": "integer", "description": "number only; default 1, 2, 3… in order"],
                    "color": ["type": "string", "description": "Hex like FF3B30 (default red)"],
                ], "required": ["type", "x", "y"]]],
            ], "required": ["id", "marks"]],
        ],
    ] }
}
