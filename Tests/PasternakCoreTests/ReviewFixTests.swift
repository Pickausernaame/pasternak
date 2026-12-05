import AppKit
import CryptoKit
import Testing
@testable import PasternakCore

struct FailingKeys: KeyProvider {
    struct Denied: Error {}
    func key() throws -> SymmetricKey { throw Denied() }
}

final class CountingKeys: KeyProvider, @unchecked Sendable {
    let value = SymmetricKey(size: .bits256)
    var calls = 0
    func key() throws -> SymmetricKey { calls += 1; return value }
}

@MainActor
struct ReviewFixTests {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pasternak-test-\(UUID())")

    @Test func keychainFailureKeepsHistoryFile() throws {
        let good = StaticKeyProvider(SymmetricKey(size: .bits256))
        try EncryptedPersistence(directory: dir, keys: good).save([Fx.item("x")])
        #expect(EncryptedPersistence(directory: dir, keys: FailingKeys()).load() == .keyUnavailable)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("history.sealed").path))
    }

    @Test func cachedKeyProviderAsksOnce() throws {
        let inner = CountingKeys()
        let cached = CachedKeyProvider(inner)
        _ = try cached.key()
        _ = try cached.key()
        #expect(inner.calls == 1)
    }

    @Test func deniedSourceIsNotRead() {
        let reader = FakeReader()
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
        let monitor = ClipboardMonitor(reader: reader, apps: FakeApps(app: SourceApp(bundleID: "com.bitwarden.desktop", name: "Bitwarden")), store: store)
        reader.copy(Fx.text("hunter2"))
        monitor.poll()
        #expect(reader.snapshotCalls == 0)
        #expect(store.items.isEmpty)
    }

    @Test func pasteWithMissingBlobFails() async {
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
        var item = Fx.item("x")
        item.representations[0].inline = nil
        item.representations[0].blobID = UUID()
        let paster = Paster(pasteboard: NSPasteboard(name: .init("pasternak-test-\(UUID())")), store: store,
                            ax: FakeAX(trusted: true), keys: FakeKeys())
        #expect(await paster.paste(item, plainText: false) == .failed)
    }

    @Test func orphanBlobsAreRemoved() throws {
        let blobs = EncryptedBlobStore(directory: dir, keys: StaticKeyProvider(SymmetricKey(size: .bits256)))
        let keep = try blobs.put(Data("keep".utf8))
        let orphan = try blobs.put(Data("orphan".utf8))
        blobs.removeAll(except: [keep])
        #expect(try blobs.get(keep) == Data("keep".utf8))
        #expect((try? blobs.get(orphan)) == nil)
    }
}
