import Foundation
import Testing
@testable import PasternakCore

@MainActor
struct HistoryStoreTests {
    let blobs = InMemoryBlobStore()
    var clock = Fx.now

    func makeStore(_ items: [ClipItem] = [], maxItems: Int = 1000) -> HistoryStore {
        let now = clock
        return HistoryStore(items: items, blobs: blobs, maxItems: maxItems, now: { now })
    }

    @Test func addPutsNewestFirst() {
        let store = makeStore()
        store.add(Fx.item("a"))
        store.add(Fx.item("b"))
        #expect(store.items.map(\.plainText) == ["b", "a"])
    }

    @Test func duplicateMovesToTopWithNewSource() {
        let store = makeStore()
        store.add(Fx.item("A", at: Fx.now.addingTimeInterval(-100)))
        store.add(Fx.item("B", at: Fx.now.addingTimeInterval(-50)))
        let terminal = SourceApp(bundleID: "com.apple.Terminal", name: "Terminal")
        store.add(Fx.item("A", source: terminal, at: Fx.now))
        #expect(store.items.count == 2)
        #expect(store.items[0].source.name == "Terminal")
        #expect(store.items[0].createdAt == Fx.now)
        #expect(store.items[1].plainText == "B")
    }

    @Test func keepsAtMost1000() {
        let store = makeStore()
        for i in 0...1000 {
            store.add(Fx.item("item \(i)", at: Fx.now.addingTimeInterval(Double(i - 2000))))
        }
        #expect(store.items.count == 1000)
        #expect(!store.items.contains { $0.plainText == "item 0" })
        #expect(store.items[0].plainText == "item 1000")
    }

    @Test func prunesOlderThan30Days() {
        let day: TimeInterval = 24 * 3600
        let old = Fx.item("old", at: Fx.now.addingTimeInterval(-31 * day))
        let recent = Fx.item("recent", at: Fx.now.addingTimeInterval(-29 * day))
        let store = makeStore([old, recent])
        store.prune()
        #expect(store.items.map(\.plainText) == ["recent"])
    }

    @Test func largeRepresentationGoesToBlob() throws {
        let store = makeStore()
        let big = String(repeating: "x", count: 300 * 1024)
        store.add(Fx.item(big))
        let rep = try #require(store.items.first?.representations.first)
        #expect(rep.inline == nil)
        #expect(rep.blobID != nil)
        #expect(try store.data(for: rep) == Data(big.utf8))
    }

    @Test func smallRepresentationStaysInline() throws {
        let store = makeStore()
        store.add(Fx.item("small"))
        let rep = try #require(store.items.first?.representations.first)
        #expect(rep.inline == Data("small".utf8))
        #expect(blobs.count == 0)
    }

    @Test func deleteRemovesBlobs() throws {
        let store = makeStore()
        store.add(Fx.item(String(repeating: "y", count: 300 * 1024)))
        #expect(blobs.count == 1)
        store.delete(id: try #require(store.items.first?.id))
        #expect(store.items.isEmpty)
        #expect(blobs.count == 0)
    }

    @Test func duplicateAndEvictionRemoveBlobs() {
        let store = makeStore(maxItems: 1)
        store.add(Fx.item(String(repeating: "a", count: 300 * 1024)))
        store.add(Fx.item(String(repeating: "a", count: 300 * 1024)))
        #expect(blobs.count == 1)
        store.add(Fx.item("tiny"))
        #expect(blobs.count == 0)
    }

    @Test func clearRemovesEverything() {
        let store = makeStore()
        store.add(Fx.item(String(repeating: "z", count: 300 * 1024)))
        store.add(Fx.item("b"))
        store.clear()
        #expect(store.items.isEmpty)
        #expect(blobs.count == 0)
    }

    @Test func searchIsCaseAndDiacriticInsensitive() {
        let store = makeStore()
        store.add(Fx.item("открыть графана"))
        store.add(Fx.item("Café menu"))
        store.add(Fx.item("unrelated"))
        #expect(store.search("ГРАФАНА").map(\.plainText) == ["открыть графана"])
        #expect(store.search("cafe").map(\.plainText) == ["Café menu"])
    }

    @Test func searchMatchesSourceAppName() {
        let store = makeStore()
        store.add(Fx.item("x", source: SourceApp(bundleID: nil, name: "Grafana")))
        store.add(Fx.item("y"))
        #expect(store.search("grafana").map(\.plainText) == ["x"])
    }

    @Test func emptyQueryReturnsAll() {
        let store = makeStore()
        store.add(Fx.item("a"))
        store.add(Fx.item("b"))
        #expect(store.search("").count == 2)
        #expect(store.search("   ").count == 2)
    }

    @Test func onChangeCalledOnAdd() {
        let store = makeStore()
        var calls = 0
        store.onChange = { calls += 1 }
        store.add(Fx.item("a"))
        #expect(calls == 1)
    }
}

@MainActor
struct HistoryStoreTouchTests {
    @Test func touchMovesItemToTopKeepingBlobs() throws {
        let blobs = InMemoryBlobStore()
        let store = HistoryStore(items: [], blobs: blobs, now: { Fx.now })
        store.add(Fx.item(String(repeating: "a", count: 300 * 1024), at: Fx.now.addingTimeInterval(-60)))
        store.add(Fx.item("b", at: Fx.now.addingTimeInterval(-30)))
        let big = store.items[1]
        store.touch(id: big.id)
        #expect(store.items[0].id == big.id)
        #expect(store.items[0].createdAt == Fx.now)
        #expect(blobs.count == 1)
        #expect(try store.data(for: store.items[0].representations[0]).count == 300 * 1024)
    }
}
