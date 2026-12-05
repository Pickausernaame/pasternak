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
        #expect(Set(tools.compactMap { $0["name"] as? String }) == ["list_recent", "search", "get_item", "add_text"])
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
}
