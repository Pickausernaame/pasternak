import AppKit
import Testing
@testable import PasternakCore

struct FakeAX: AccessibilityChecking {
    var trusted: Bool
    func isTrusted(prompt: Bool) -> Bool { trusted }
}

final class FakeKeys: KeystrokeSending {
    var sent = 0
    func sendCommandV() { sent += 1 }
}

@MainActor
struct PasterTests {
    let pb = NSPasteboard(name: .init("pasternak-test-\(UUID())"))
    let store = HistoryStore(items: [], blobs: InMemoryBlobStore())

    func richItem() -> ClipItem {
        let snap = PasteboardSnapshot(items: [[
            "public.rtf": Data("{\\rtf1 hi}".utf8),
            "public.utf8-plain-text": Data("hi".utf8),
        ]])
        return Classifier.classify(snap, source: Fx.safari, now: Fx.now)!
    }

    @Test func writeRestoresAllRepresentationsWithMarker() throws {
        let paster = Paster(pasteboard: pb, store: store, ax: FakeAX(trusted: true), keys: FakeKeys())
        try paster.write(richItem(), plainText: false)
        let types = Set(pb.types?.map(\.rawValue) ?? [])
        #expect(types.isSuperset(of: ["public.rtf", "public.utf8-plain-text", "local.pasternak.own"]))
    }

    @Test func secretIsWrittenConcealed() throws {
        let paster = Paster(pasteboard: pb, store: store, ax: FakeAX(trusted: true), keys: FakeKeys())
        var item = richItem()
        item.secretReason = .manual
        try paster.write(item, plainText: true)
        #expect(pb.types?.map(\.rawValue).contains(CaptureFilter.concealedType) == true)
    }

    @Test func pasteWithoutAccessibilityCopiesOnly() async {
        let keys = FakeKeys()
        let paster = Paster(pasteboard: pb, store: store, ax: FakeAX(trusted: false), keys: keys)
        let result = await paster.paste(richItem(), plainText: true)
        #expect(result == .copiedOnly)
        #expect(keys.sent == 0)
        #expect(pb.string(forType: .string) == "hi")
        #expect(pb.data(forType: .rtf) == nil)
    }
}

/// A secret survives one paste: after ⌘V the clipboard is cleared, unless something else was copied meanwhile.
@MainActor @Test func secretIsClearedFromClipboardAfterOnePaste() async {
    let pb = NSPasteboard(name: .init("pasternak-test-\(UUID())"))
    let guardian = SecretPasteGuard(pasteboard: pb)
    pb.clearContents(); pb.setString("ghp_secret", forType: .string)
    guardian.secretWasCopied()
    await guardian.didPaste(after: .zero)
    #expect(pb.string(forType: .string) == nil)

    pb.clearContents(); pb.setString("ghp_secret", forType: .string)
    guardian.secretWasCopied()
    pb.clearContents(); pb.setString("something else", forType: .string)
    await guardian.didPaste(after: .zero)
    #expect(pb.string(forType: .string) == "something else")
}
