import Foundation
import Testing
@testable import PasternakCore

struct SourceURLTests {
    private func classify(_ extra: [String: Data]) -> ClipItem? {
        var item: [String: Data] = ["public.utf8-plain-text": Data("hello".utf8)]
        item.merge(extra) { $1 }
        return Classifier.classify(PasteboardSnapshot(items: [item]), source: Fx.safari, now: Fx.now)
    }

    @Test func browserPageBecomesSourceURL() {
        let chrome = classify(["org.chromium.source-url": Data("https://github.com/p0deje/Maccy".utf8)])
        #expect(chrome?.sourceURL?.host() == "github.com")
        #expect(chrome?.representations.map(\.type) == ["public.utf8-plain-text"])  // not stored or pasted back
        #expect(chrome?.searchText.contains("github.com") == true)

        let firefox = classify(["text/x-moz-url-priv": "https://ru.wikipedia.org/wiki/Пастернак\nПастернак"
            .data(using: .utf16LittleEndian)!])
        #expect(firefox?.sourceURL?.host() == "ru.wikipedia.org")

        #expect(classify(["org.chromium.source-url": Data("file:///etc/passwd".utf8)])?.sourceURL == nil)
    }
}
