import AppKit
import Testing
@testable import PasternakCore

struct ClassifierTests {
    @Test func plainTextIsText() throws {
        let item = try #require(Classifier.classify(Fx.text("Intel N100"), source: Fx.safari, now: Fx.now))
        #expect(item.kind == .text)
        #expect(item.plainText == "Intel N100")
        #expect(item.byteSize == 10)
        #expect(item.createdAt == Fx.now)
        #expect(item.source == Fx.safari)
    }

    @Test func singleURLIsLink() throws {
        let item = try #require(Classifier.classify(Fx.text("https://grafana.example/d/x?from=now-6h"), source: Fx.safari, now: Fx.now))
        #expect(item.kind == .link)
        #expect(item.url?.host == "grafana.example")
    }

    @Test func textWithURLInsideIsText() throws {
        let item = try #require(Classifier.classify(Fx.text("see https://a.b"), source: Fx.safari, now: Fx.now))
        #expect(item.kind == .text)
    }

    @Test func pngIsImageWithThumbnail() throws {
        let snap = PasteboardSnapshot(items: [["public.png": Fx.png(width: 2000, height: 1000)]])
        let item = try #require(Classifier.classify(snap, source: Fx.safari, now: Fx.now))
        #expect(item.kind == .image)
        let thumb = try #require(item.thumbnailPNG)
        let rep = try #require(NSBitmapImageRep(data: thumb))
        #expect(rep.pixelsWide <= 400)
    }

    @Test func tiffIsConvertedToPNGRepresentation() throws {
        let snap = PasteboardSnapshot(items: [["public.tiff": Fx.tiff(width: 20, height: 10)]])
        let item = try #require(Classifier.classify(snap, source: Fx.safari, now: Fx.now))
        #expect(item.kind == .image)
        #expect(item.representations.contains { $0.type == "public.png" })
    }

    @Test func fileURLsAreFiles() throws {
        let a = URL(fileURLWithPath: "/tmp/report-a.pdf"), b = URL(fileURLWithPath: "/tmp/photo-b.png")
        let snap = PasteboardSnapshot(items: [
            ["public.file-url": Data(a.absoluteString.utf8)],
            ["public.file-url": Data(b.absoluteString.utf8)],
        ])
        let item = try #require(Classifier.classify(snap, source: Fx.safari, now: Fx.now))
        #expect(item.kind == .files)
        #expect(item.fileURLs.count == 2)
        #expect(item.searchText.contains("report-a.pdf"))
        #expect(item.searchText.contains("photo-b.png"))
    }

    @Test func unknownTypesAreOther() throws {
        let snap = PasteboardSnapshot(items: [["com.microsoft.excel.xls": Data([1, 2, 3])]])
        let item = try #require(Classifier.classify(snap, source: Fx.safari, now: Fx.now))
        #expect(item.kind == .other)
    }

    @Test func richTextKeepsAllRepresentations() throws {
        let snap = PasteboardSnapshot(items: [[
            "public.rtf": Data("{\\rtf1 hi}".utf8),
            "public.utf8-plain-text": Data("hi".utf8),
        ]])
        let item = try #require(Classifier.classify(snap, source: Fx.safari, now: Fx.now))
        #expect(item.kind == .text)
        let types = Set(item.representations.map(\.type))
        #expect(types == ["public.rtf", "public.utf8-plain-text"])
    }

    @Test func whitespaceOnlyTextIsNil() {
        #expect(Classifier.classify(Fx.text("  \n "), source: Fx.safari, now: Fx.now) == nil)
    }

    @Test func emptySnapshotIsNil() {
        #expect(Classifier.classify(PasteboardSnapshot(items: []), source: Fx.safari, now: Fx.now) == nil)
    }

    @Test func sameContentSameHash() {
        let a = Fx.item("same", source: Fx.safari)
        let b = Fx.item("same", source: SourceApp(bundleID: "com.apple.Terminal", name: "Terminal"))
        #expect(a.contentHash == b.contentHash)
        #expect(a.contentHash != Fx.item("other").contentHash)
    }

    @Test func searchTextIncludesSourceName() {
        let item = Fx.item("x", source: SourceApp(bundleID: nil, name: "Grafana"))
        #expect(item.searchText.contains("Grafana"))
    }

    @Test func missingFilesDetected() throws {
        let snap = PasteboardSnapshot(items: [["public.file-url": Data("file:///nonexistent/x.png".utf8)]])
        let item = try #require(Classifier.classify(snap, source: Fx.safari, now: Fx.now))
        #expect(item.missingFiles)
    }
}

@Test func tiffDroppedWhenPNGPresent() throws {
    let snap = PasteboardSnapshot(items: [["public.png": Fx.png(width: 4, height: 4), "public.tiff": Fx.tiff(width: 4, height: 4)]])
    let item = try #require(Classifier.classify(snap, source: Fx.safari, now: Fx.now))
    #expect(item.representations.map(\.type) == ["public.png"])
}
