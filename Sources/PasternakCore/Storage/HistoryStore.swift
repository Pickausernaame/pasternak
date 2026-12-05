import Foundation
import Observation

@Observable
@MainActor
public final class HistoryStore {
    public static let inlineLimit = 256 * 1024

    public private(set) var items: [ClipItem]
    @ObservationIgnored public var onChange: (() -> Void)?

    @ObservationIgnored private let blobs: BlobStore
    @ObservationIgnored private let maxItems: Int
    @ObservationIgnored private let maxAge: TimeInterval
    @ObservationIgnored private let now: () -> Date

    public init(items: [ClipItem], blobs: BlobStore, maxItems: Int = 1000,
                maxAge: TimeInterval = 30 * 24 * 3600, now: @escaping () -> Date = Date.init) {
        self.items = items.sorted { $0.createdAt > $1.createdAt }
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
        if let dup = items.firstIndex(where: { $0.contentHash == item.contentHash }) {
            discard(items.remove(at: dup))
        }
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

    public func delete(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        discard(items.remove(at: index))
        onChange?()
    }

    public func clear() {
        for item in items { discard(item) }
        items.removeAll()
        onChange?()
    }

    public func prune() {
        if enforceLimits() { onChange?() }
    }

    public func search(_ query: String) -> [ClipItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return items }
        return items.filter { $0.searchText.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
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
        var removed = items.filter { $0.createdAt < cutoff }
        items.removeAll { $0.createdAt < cutoff }
        if items.count > maxItems {
            removed += items[maxItems...]
            items.removeLast(items.count - maxItems)
        }
        for item in removed { discard(item) }
        return !removed.isEmpty
    }

    private func discard(_ item: ClipItem) {
        for id in item.representations.compactMap(\.blobID) { blobs.remove(id) }
    }
}
