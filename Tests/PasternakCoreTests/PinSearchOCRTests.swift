import Foundation
import Testing
@testable import PasternakCore

@MainActor
struct PinSearchOCRTests {
    @Test func pinnedItemSurvivesCleanup() {
        var clock = Fx.now
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore(), maxItems: 2, maxAge: 60, now: { clock })
        store.add(Fx.item("keep me", at: clock))
        store.setPinned(id: store.items[0].id, true)
        store.add(Fx.item("b", at: clock))
        store.add(Fx.item("c", at: clock))
        store.add(Fx.item("d", at: clock))
        #expect(store.items.map(\.plainText) == ["d", "c", "keep me"])  // count limit ignores pins
        clock = clock.addingTimeInterval(120)
        store.prune()
        #expect(store.items.map(\.plainText) == ["keep me"])  // age limit too
    }

    @Test func ignoredAppIsNotSaved() {
        var filter = CaptureFilter()
        filter.ignoredBundleIDs = ["com.example.bank"]
        let bank = SourceApp(bundleID: "com.example.bank", name: "Bank")
        #expect(filter.decide(Fx.text("IBAN 123"), source: bank) == .reject(.ignoredApp))
        #expect(filter.decide(Fx.text("IBAN 123"), source: Fx.safari) == .accept(secret: nil))
    }

    @Test func exactMatchesComeBeforeFuzzy() {
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
        store.add(Fx.item("open grafana dashboard"))
        store.add(Fx.item("grafana"))
        store.add(Fx.item("unrelated text"))
        #expect(store.search("dashboard grafana").map(\.plainText) == ["open grafana dashboard"])  // words in any order
        #expect(store.search("grfna").map(\.plainText) == ["grafana", "open grafana dashboard"])   // fuzzy, best first
        #expect(store.search("zq").isEmpty)  // short queries are never fuzzy
    }

    @Test func keyOnScreenshotMakesImageSecret() {
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
        store.add(Fx.item("plain"))
        let id = store.items[0].id
        store.setRecognizedText(id: id, "token: ghp_aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3zA5")
        #expect(store.items[0].secretReason == .detected("github-pat"))
        #expect(!store.items[0].searchText.contains("ghp_"))
    }
}
