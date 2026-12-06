import Foundation
import Testing
@testable import PasternakCore

@MainActor
struct AIServiceTests {
    let secret = "ghp_aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3zA5"
    let store = HistoryStore(items: [], blobs: InMemoryBlobStore())

    func service(pasteboard: @escaping (String) -> Void = { _ in }, allow: Bool = true) -> AIService {
        AIService(store: store, writeToPasteboard: pasteboard, authorizeReveal: { _ in allow })
    }

    func json(_ r: AIResponse) throws -> String {
        String(decoding: try JSONEncoder().encode(r), as: UTF8.self)
    }

    @Test func aiServiceNeverReturnsSecretValue() async throws {
        store.add(Fx.item(secret))
        store.add(Fx.item("hello"))
        let ai = service()
        let id = store.items[1].shortID
        for request in [AIRequest.list(limit: 10), .search(query: "github", limit: 10), .getItem(id: id)] {
            let out = try json(await ai.handle(request))
            #expect(!out.contains("aB3dE5fG7hJ9"))
        }
        guard case .item(let summary, let text, let shell) = await ai.handle(.getItem(id: id)) else {
            Issue.record("expected item")
            return
        }
        #expect(summary.isSecret && summary.preview == "ghp_*****A5")
        #expect(text == nil)
        #expect(shell == "$(pasternak get \(id))")
    }

    @Test func usageStatsAreSharedAsJSON() async throws {
        let ai = service()
        var stats = UsageStats()
        stats.recordCopy(from: "Safari")
        ai.usageStats = { stats.summary(days: $0) }
        guard case .message(let text) = await ai.handle(.usageStats(days: 2)) else {
            Issue.record("expected a message")
            return
        }
        let summary = try JSONDecoder().decode(UsageSummary.self, from: Data(text.utf8))
        #expect(summary.days.count == 2)
        #expect(summary.topSources == [.init(name: "Safari", count: 1)])
    }

    @Test func addTextGoesToTopAsAI() async {
        var pasted: String?
        let ai = service(pasteboard: { pasted = $0 })
        store.add(Fx.item("older"))
        _ = await ai.handle(.addText("from the model", agent: "Codex"))
        #expect(store.items[0].plainText == "from the model")
        #expect(store.items[0].source.name == "Codex")
        #expect(pasted == "from the model")
    }

    @Test func revealReturnsValueOnlyWhenAllowed() async {
        store.add(Fx.item(secret))
        let id = store.items[0].shortID
        #expect(await service().handle(.reveal(id: id)) == .value(secret))
        guard case .error = await service(allow: false).handle(.reveal(id: id)) else {
            Issue.record("expected denial")
            return
        }
    }

    /// Agents draw in the scaled picture's pixels; the app must get them in the original's pixels.
    @Test func annotateScalesMarksToOriginalAndAddsNewItem() async throws {
        final class Tools: ImageTools {
            var marks: [ImageMark] = []
            func screenshot(app: String?) async throws -> Data { Data() }
            func annotate(png: Data, marks: [ImageMark]) throws -> Data { self.marks = marks; return Fx.png(width: 9, height: 9) }
            func didAddImage() {}
        }
        let big = AIService.maxImageSide * 2
        store.add(try #require(Screenshot.historyItem(png: Fx.png(width: big, height: 10), now: Date())))
        let ai = service()
        let tools = Tools()
        ai.imageTools = tools
        let id = store.items[0].shortID
        guard case .image(_, _, let width, _) = await ai.handle(.annotate(id: id, marks: [ImageMark(type: .number, x: 100, y: 3)])) else {
            Issue.record("expected image")
            return
        }
        #expect(width == 9)
        #expect(tools.marks.first?.x == 200)
        #expect(store.items.count == 2)
        #expect(await ai.handle(.annotate(id: id, marks: [ImageMark(type: .arrow, x: 0, y: 0)])) == .error("arrow needs to_x and to_y"))
    }
}
