import Foundation
import Observation

@Observable
@MainActor
public final class HistoryStore {
    public static let inlineLimit = 256 * 1024

    public private(set) var items: [ClipItem]
    /// The user's own secret decisions (⌘S), by content hash; they win over detection.
    @ObservationIgnored public private(set) var secretOverrides: [String: Bool]
    @ObservationIgnored public var onChange: (() -> Void)?

    @ObservationIgnored private let blobs: BlobStore
    /// Limits for unpinned items (Settings › History); call `prune()` after changing them.
    @ObservationIgnored public var maxItems: Int
    @ObservationIgnored public var maxAge: TimeInterval
    @ObservationIgnored private let now: () -> Date

    public init(items: [ClipItem], secretOverrides: [String: Bool] = [:], blobs: BlobStore, maxItems: Int = 1000,
                maxAge: TimeInterval = 30 * 24 * 3600, now: @escaping () -> Date = Date.init) {
        self.items = items.sorted { $0.createdAt > $1.createdAt }
        self.secretOverrides = secretOverrides
        self.blobs = blobs
        self.maxItems = maxItems
        self.maxAge = maxAge
        self.now = now
    }

    public func add(_ item: ClipItem) {
        var item = item
        for i in item.representations.indices {
            guard let data = item.representations[i].inline, data.count > Self.inlineLimit,
                  let id = try? blobs.put(data) else { continue }
            item.representations[i].inline = nil
            item.representations[i].blobID = id
        }
        item.secretReason = resolvedSecret(for: item)
        if let dup = items.firstIndex(where: { $0.contentHash == item.contentHash }) {
            let old = items.remove(at: dup)
            item.id = old.id  // stable id: `pasternak get <id>` in scripts keeps working
            item.pinnedAt = old.pinnedAt
            item.ocrText = item.ocrText ?? old.ocrText
            // A password re-copied from a text field has no marker any more; it is still a secret
            // unless the user unmarked it (an override would have been applied above).
            if item.secretReason == nil, secretOverrides[item.contentHash] == nil {
                item.secretReason = old.secretReason
            }
            discard(old)
        }
        item = item.withSearchText()
        items.insert(item, at: 0)
        enforceLimits()
        onChange?()
    }

    /// Moves an existing item to the top with a fresh timestamp (used after pasting it).
    public func touch(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: index)
        item.createdAt = now()
        items.insert(item, at: 0)
        onChange?()
    }

    public func item(shortID: String) -> ClipItem? {
        let key = shortID.lowercased()
        return items.first { $0.shortID == key || $0.id.uuidString.lowercased() == key }
    }

    /// Marks or unmarks an item as secret; remembered for future copies of the same content.
    public func setSecret(id: UUID, _ secret: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        secretOverrides[items[index].contentHash] = secret
        items[index].secretReason = secret ? .manual : nil
        items[index] = items[index].withSearchText()
        onChange?()
    }

    /// One-time pass marking secrets in history recorded before secret detection existed.
    public func rescanForSecrets() {
        var changed = false
        for i in items.indices where !items[i].isSecret {
            if let reason = resolvedSecret(for: items[i]) {
                items[i].secretReason = reason
                items[i] = items[i].withSearchText()
                changed = true
            }
        }
        if changed { onChange?() }
    }

    private func resolvedSecret(for item: ClipItem) -> SecretReason? {
        if let manual = secretOverrides[item.contentHash] { return manual ? .manual : nil }
        if let given = item.secretReason { return given }
        guard item.kind == .text || item.kind == .link, let text = item.plainText,
              let match = SecretDetector.detect(text) else { return nil }
        return .detected(match.rule)
    }

    public func delete(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        discard(items.remove(at: index))
        pruneOverrides()
        onChange?()
    }

    public func clear() {
        for item in items { discard(item) }
        items.removeAll()
        secretOverrides.removeAll()
        onChange?()
    }

    public func prune() {
        if enforceLimits() { onChange?() }
    }

    /// All query words in any order; if nothing matches, a fuzzy match (letters in order, gaps allowed)
    /// for queries of 3+ characters, best matches first.
    public func search(_ query: String) -> [ClipItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return items }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let words = q.split(whereSeparator: \.isWhitespace).map(String.init)
        let exact = items.filter { item in words.allSatisfy { item.searchText.range(of: $0, options: options) != nil } }
        guard exact.isEmpty, q.count >= 3 else { return exact }
        let needle = Array(q.filter { !$0.isWhitespace }.folding(options: options, locale: nil))
        return items.compactMap { item in
            FuzzyMatch.score(needle, in: item.searchText.folding(options: options, locale: nil)).map { (item, $0) }
        }
        .sorted { $0.1 > $1.1 }
        .map(\.0)
    }

    public func setPinned(id: UUID, _ pinned: Bool) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].pinnedAt = pinned ? now() : nil
        items[i] = items[i].withSearchText()
        onChange?()
    }

    /// Stores OCR text of an image; a key found on it makes the image a secret (unless the user said otherwise).
    public func setRecognizedText(id: UUID, _ text: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].ocrText = text
        if !items[i].isSecret, secretOverrides[items[i].contentHash] == nil, let match = SecretDetector.detect(text) {
            items[i].secretReason = .detected(match.rule)
        }
        items[i] = items[i].withSearchText()
        onChange?()
    }

    public func data(for rep: StoredRepresentation) throws -> Data {
        if let inline = rep.inline { return inline }
        guard let id = rep.blobID else { return Data() }
        return try blobs.get(id)
    }

    /// Drops items over the age and count limits. Returns true if anything was removed.
    @discardableResult
    private func enforceLimits() -> Bool {
        let cutoff = now().addingTimeInterval(-maxAge)
        var removed = items.filter { !$0.isPinned && $0.createdAt < cutoff }
        items.removeAll { !$0.isPinned && $0.createdAt < cutoff }
        var unpinned = 0
        items.removeAll { item in  // newest first, so the oldest unpinned items go
            guard !item.isPinned else { return false }
            unpinned += 1
            if unpinned > maxItems { removed.append(item); return true }
            return false
        }
        for item in removed { discard(item) }
        if !removed.isEmpty { pruneOverrides() }
        return !removed.isEmpty
    }

    private func pruneOverrides() {
        guard !secretOverrides.isEmpty else { return }
        let live = Set(items.map(\.contentHash))
        secretOverrides = secretOverrides.filter { live.contains($0.key) }
    }

    private func discard(_ item: ClipItem) {
        for id in item.representations.compactMap(\.blobID) { blobs.remove(id) }
    }
}
