import CryptoKit
import Foundation

enum Sealing {
    static func seal(_ data: Data, with keys: KeyProvider) throws -> Data {
        try AES.GCM.seal(data, using: keys.key()).combined!
    }

    static func open(_ data: Data, with keys: KeyProvider) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: keys.key())
    }

    /// Writes via a temporary file and an atomic replace.
    static func writeAtomically(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

public enum LoadResult: Equatable, Sendable {
    case loaded([ClipItem])
    case empty
    case recoveredFromCorruption(movedTo: URL)
    /// The keychain key could not be obtained (e.g. access denied). The file is left untouched.
    case keyUnavailable
}

/// Stores the history list as one AES-GCM sealed JSON file.
public final class EncryptedPersistence: Sendable {
    private let directory: URL
    private let keys: KeyProvider
    private var file: URL { directory.appendingPathComponent("history.sealed") }

    public init(directory: URL, keys: KeyProvider) {
        self.directory = directory
        self.keys = keys
    }

    public func load() -> LoadResult {
        guard FileManager.default.fileExists(atPath: file.path) else { return .empty }
        guard (try? keys.key()) != nil else { return .keyUnavailable }
        do {
            let json = try Sealing.open(try Data(contentsOf: file), with: keys)
            return .loaded(try JSONDecoder().decode([ClipItem].self, from: json))
        } catch {
            let aside = directory.appendingPathComponent("history.corrupt-\(Int(Date().timeIntervalSince1970)).sealed")
            try? FileManager.default.moveItem(at: file, to: aside)
            return .recoveredFromCorruption(movedTo: aside)
        }
    }

    public func save(_ items: [ClipItem]) throws {
        let json = try JSONEncoder().encode(items)
        try Sealing.writeAtomically(try Sealing.seal(json, with: keys), to: file)
    }
}

/// Serializes saves on one queue so an older snapshot can never overwrite a newer one.
public final class HistorySaver: @unchecked Sendable {
    private let persistence: EncryptedPersistence
    private let queue = DispatchQueue(label: "local.pasternak.save", qos: .utility)
    private let onError: @Sendable (Error) -> Void

    public init(persistence: EncryptedPersistence, onError: @escaping @Sendable (Error) -> Void) {
        self.persistence = persistence
        self.onError = onError
    }

    public func save(_ items: [ClipItem]) {
        queue.async { [persistence, onError] in
            do { try persistence.save(items) } catch { onError(error) }
        }
    }

    /// Waits for pending saves, then writes `items` (used at quit).
    public func saveAndWait(_ items: [ClipItem]) {
        queue.sync {
            do { try persistence.save(items) } catch { onError(error) }
        }
    }
}

/// Blob store keeping each payload in its own sealed file under `blobs/`.
public final class EncryptedBlobStore: BlobStore {
    private let directory: URL
    private let keys: KeyProvider

    public init(directory: URL, keys: KeyProvider) {
        self.directory = directory.appendingPathComponent("blobs")
        self.keys = keys
    }

    private func url(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).sealed") }

    public func put(_ data: Data) throws -> UUID {
        let id = UUID()
        try Sealing.writeAtomically(try Sealing.seal(data, with: keys), to: url(id))
        return id
    }

    public func get(_ id: UUID) throws -> Data {
        try Sealing.open(try Data(contentsOf: url(id)), with: keys)
    }

    public func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: url(id))
    }

    /// Deletes blob files not referenced by the loaded history (left over after a crash or recovery).
    public func removeAll(except keep: Set<UUID>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent)
            if id.map({ !keep.contains($0) }) ?? true { try? FileManager.default.removeItem(at: file) }
        }
    }
}
