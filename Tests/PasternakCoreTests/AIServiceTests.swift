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

    @Test func addTextGoesToTopAsAI() async {
        var pasted: String?
        let ai = service(pasteboard: { pasted = $0 })
        store.add(Fx.item("older"))
        _ = await ai.handle(.addText("from the model"))
        #expect(store.items[0].plainText == "from the model")
        #expect(store.items[0].source.name == "AI")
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
}
