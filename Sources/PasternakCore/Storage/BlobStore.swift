import Foundation

/// Storage for large representation payloads kept outside the main history file.
public protocol BlobStore: AnyObject {
    func put(_ data: Data) throws -> UUID
    func get(_ id: UUID) throws -> Data
    func remove(_ id: UUID)
}

public enum BlobStoreError: Error { case notFound(UUID) }

public final class InMemoryBlobStore: BlobStore {
    private var blobs: [UUID: Data] = [:]
    public init() {}
    public var count: Int { blobs.count }
    public func put(_ data: Data) throws -> UUID {
        let id = UUID()
        blobs[id] = data
        return id
    }
    public func get(_ id: UUID) throws -> Data {
        guard let data = blobs[id] else { throw BlobStoreError.notFound(id) }
        return data
    }
    public func remove(_ id: UUID) { blobs[id] = nil }
}
