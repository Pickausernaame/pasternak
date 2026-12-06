import Foundation
import Testing
@testable import PasternakCore

struct MCPServerTests {
    func object(_ line: String?) throws -> [String: Any] {
        let text = try #require(line)
        let parsed = try JSONSerialization.jsonObject(with: Data(text.utf8))
        return try #require(parsed as? [String: Any])
    }

    @Test func initializeAndToolsList() async throws {
        let server = MCPServer(send: { _ in .items([]) })
        let initLine = await server.handle(line: #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}"#)
        let initResult = try #require(try object(initLine)["result"] as? [String: Any])
        #expect(initResult["protocolVersion"] as? String == "2025-06-18")

        #expect(await server.handle(line: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)

        let list = try object(await server.handle(line: #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#))
        let tools = try #require((list["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        #expect(Set(tools.compactMap { $0["name"] as? String }) == ["list_recent", "search", "get_item", "add_text", "get_image", "take_screenshot", "annotate_image", "start_recording", "stop_recording", "usage_stats"])
    }

    @Test func toolsCallSearch() async throws {
        let summary = ItemSummary(id: "abcd1234", kind: "text", source: "Safari", createdAt: "2026-12-05T10:00:00Z",
                                  preview: "hello", isSecret: false, size: 5, files: nil)
        let server = MCPServer(send: { request in
            request == .search(query: "hel", limit: 5) ? .items([summary]) : .error("unexpected")
        })
        let out = try object(await server.handle(line: #"{"jsonrpc":"2.0","id":"x","method":"tools/call","params":{"name":"search","arguments":{"query":"hel","limit":5}}}"#))
        #expect(out["id"] as? String == "x")
        let result = try #require(out["result"] as? [String: Any])
        #expect(result["isError"] as? Bool == false)
        let text = try #require((result["content"] as? [[String: Any]])?.first?["text"] as? String)
        #expect(text.contains("abcd1234"))
    }

    @Test func imageToolsReturnPictureAndParseMarks() async throws {
        let summary = ItemSummary(id: "img1", kind: "image", source: "Screenshot", createdAt: "2026-12-05T10:00:00Z",
                                  preview: "Image", isSecret: false, size: 3, files: nil)
        let png = Data([1, 2, 3])
        let mark = ImageMark(type: .arrow, x: 1, y: 2, toX: 30, toY: 40, color: "00FF00")
        let server = MCPServer(send: { request in
            guard case .annotate("img1", [mark], _) = request else { return .error("unexpected") }
            return .image(summary, png: png, width: 10, height: 20)
        })
        let out = try object(await server.handle(line: #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"annotate_image","arguments":{"id":"img1","marks":[{"type":"arrow","x":1,"y":2,"to_x":30,"to_y":40,"color":"00FF00"}]}}}"#))
        let content = try #require((out["result"] as? [String: Any])?["content"] as? [[String: Any]])
        #expect(content.first?["type"] as? String == "image")
        #expect(content.first?["data"] as? String == png.base64EncodedString())
        #expect((content.last?["text"] as? String)?.contains("\"width\":10") == true)
    }

    /// Items an agent adds show which client added them, so the user can tell them apart from their own copies.
    @Test func addTextShowsClientName() async throws {
        var sent: [AIRequest] = []
        let server = MCPServer(send: { request in sent.append(request); return .error("ok") })
        _ = await server.handle(line: #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"claude-code","version":"2"}}}"#)
        _ = await server.handle(line: #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"add_text","arguments":{"text":"hi"}}}"#)
        _ = await server.handle(line: #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"add_text","arguments":{"text":"yo","label":"reviewer"}}}"#)
        guard case .addText(_, let plain?) = sent.first, case .addText(_, let labeled?) = sent.last else {
            Issue.record("expected signed add_text calls")
            return
        }
        #expect(plain.hasPrefix("Claude Code #") && plain.count == "Claude Code #".count + 4)  // same tag all session
        #expect(labeled == plain + " · reviewer")
    }

    /// Cards show the client on one line and the session tag and label on a second, so neither gets cut off.
    /// Clients spell their names in many ways ("Roo Code", "Roo-Code"); all map to one display name.
    @Test func knownClientsAreMatchedLoosely() {
        #expect(AgentClients.displayName(client: "Roo-Code") == "Roo Code")
        #expect(AgentClients.displayName(client: "Visual Studio Code - Insiders") == "VS Code")
        #expect(AgentClients.displayName(client: "JetBrains-IU-copilot-intellij") == "JetBrains AI")
        #expect(AgentClients.displayName(client: "claude-ai") == "Claude")
        #expect(AgentClients.displayName(client: "my-agent") == "my-agent")
    }

    @MainActor @Test func agentSourceSplitsClientFromTag() {
        let labeled = AIService.source("Claude Code #ccde · test")
        #expect(labeled.agentName == "Claude Code" && labeled.agentTag == "#ccde · test")
        #expect(AIService.aiSource.agentName == "AI" && AIService.aiSource.agentTag == nil)
    }

    /// Models can't watch video: stop_recording must hand back still frames plus the file paths.
    @Test func stopRecordingReturnsFramesAndPaths() async throws {
        let server = MCPServer(send: { request in
            request == .stopRecording ? .recording(video: "/tmp/r.mp4", gif: "/tmp/r.gif", seconds: 3.5, frames: [Data([1]), Data([2])]) : .error("unexpected")
        })
        let out = try object(await server.handle(line: #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"stop_recording","arguments":{}}}"#))
        let content = try #require((out["result"] as? [String: Any])?["content"] as? [[String: Any]])
        #expect(content.filter { $0["type"] as? String == "image" }.count == 2)
        #expect(content.first?["mimeType"] as? String == "image/jpeg")
        let text = try #require(content.last?["text"] as? String)
        #expect(text.contains("/tmp/r.mp4") && text.contains("/tmp/r.gif"))
    }
}
