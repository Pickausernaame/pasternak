import Foundation
import Testing
@testable import PasternakCore

final class FakeReader: PasteboardReading {
    var changeCount = 0
    var current = PasteboardSnapshot(items: [])
    var snapshotCalls = 0
    func snapshot() -> PasteboardSnapshot { snapshotCalls += 1; return current }
    func copy(_ s: PasteboardSnapshot) { current = s; changeCount += 1 }
}

struct FakeApps: FrontmostAppProviding {
    var app = Fx.safari
    func current() -> SourceApp { app }
}

@MainActor
struct ClipboardMonitorTests {
    @Test func existingClipboardIgnoredThenChangeAddedWithSource() {
        let reader = FakeReader()
        reader.copy(Fx.text("already there"))
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
        let monitor = ClipboardMonitor(reader: reader, apps: FakeApps(), store: store)
        monitor.poll()
        #expect(store.items.isEmpty)

        reader.copy(Fx.text("new"))
        monitor.poll()
        monitor.poll()
        #expect(store.items.map(\.plainText) == ["new"])
        #expect(store.items.first?.source.name == "Safari")
    }
}
