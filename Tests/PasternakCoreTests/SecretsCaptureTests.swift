import CryptoKit
import Foundation
import Testing
@testable import PasternakCore

@MainActor
struct SecretsCaptureTests {
    let key = "ghp_aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3zA5"

    @Test func concealedWithTransientSavedAsSecret() {
        let snap = PasteboardSnapshot(items: [[
            "public.utf8-plain-text": Data("hunter2".utf8),
            "org.nspasteboard.ConcealedType": Data(),
            "org.nspasteboard.TransientType": Data(),
        ]])
        #expect(CaptureFilter().decide(snap, source: Fx.safari) == .accept(secret: .concealedMarker))
    }

    @Test func passwordManagerSourceSavedAsSecret() {
        let src = SourceApp(bundleID: "com.bitwarden.desktop", name: "Bitwarden")
        #expect(CaptureFilter().decide(Fx.text("hunter2"), source: src) == .accept(secret: .passwordManager))
    }

    @Test func duplicateKeepsID() {
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
        store.add(Fx.item("same"))
        let id = store.items[0].id
        store.add(Fx.item("other"))
        store.add(Fx.item("same"))
        #expect(store.items[0].id == id)
        #expect(store.items.count == 2)
    }

    @Test func detectedSecretHiddenFromSearchText() {
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
        store.add(Fx.item(key))
        let item = store.items[0]
        #expect(item.isSecret)
        #expect(item.secretReason == .detected("github-pat"))
        #expect(!item.searchText.contains("ghp_"))
        #expect(store.search("aB3dE5").isEmpty)
    }

    @Test func recopyWithoutMarkerStaysSecret() {
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
        var fromManager = Fx.item("hunter2")
        fromManager.secretReason = .passwordManager
        store.add(fromManager)
        store.add(Fx.item("hunter2"))
        #expect(store.items.count == 1)
        #expect(store.items[0].secretReason == .passwordManager)
    }

    @Test func manualOverrideWins() {
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
        store.add(Fx.item(key))
        store.setSecret(id: store.items[0].id, false)
        #expect(!store.items[0].isSecret)
        store.add(Fx.item("x"))
        store.add(Fx.item(key))
        #expect(!store.items[0].isSecret)

        store.add(Fx.item("plain words"))
        store.setSecret(id: store.items[0].id, true)
        #expect(store.items[0].secretReason == .manual)
    }

    @Test func loadsLegacyArrayFormat() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pasternak-test-\(UUID())")
        let keys = StaticKeyProvider(SymmetricKey(size: .bits256))
        let legacy = try JSONEncoder().encode([Fx.item("old")])
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try AES.GCM.seal(legacy, using: keys.key()).combined!.write(to: dir.appendingPathComponent("history.sealed"))
        guard case .loaded(let file) = EncryptedPersistence(directory: dir, keys: keys).load() else {
            Issue.record("expected loaded")
            return
        }
        #expect(file.items.map(\.plainText) == ["old"])
        #expect(!file.didRescan)
    }
}
