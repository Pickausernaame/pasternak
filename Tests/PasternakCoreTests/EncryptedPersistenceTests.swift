import CryptoKit
import Foundation
import Testing
@testable import PasternakCore

struct EncryptedPersistenceTests {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pasternak-test-\(UUID())")
    let key = StaticKeyProvider(SymmetricKey(size: .bits256))
    var historyFile: URL { dir.appendingPathComponent("history.sealed") }

    @Test func roundTripIsEncryptedOnDisk() throws {
        let items = [Fx.item("Intel N100")]
        let p = EncryptedPersistence(directory: dir, keys: key)
        try p.save(HistoryFile(items: items))
        #expect(try Data(contentsOf: historyFile).range(of: Data("Intel N100".utf8)) == nil)
        #expect(p.load() == .loaded(HistoryFile(items: items)))
    }

    @Test func corruptedHistoryIsMovedAsideAndStartsEmpty() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("garbage".utf8).write(to: historyFile)
        guard case .recoveredFromCorruption(let movedTo) = EncryptedPersistence(directory: dir, keys: key).load() else {
            Issue.record("expected recovery")
            return
        }
        #expect(FileManager.default.fileExists(atPath: movedTo.path))
        #expect(!FileManager.default.fileExists(atPath: historyFile.path))
    }

    @Test func wrongKeyIsTreatedAsCorruption() throws {
        try EncryptedPersistence(directory: dir, keys: key).save(HistoryFile(items: [Fx.item("x")]))
        let other = StaticKeyProvider(SymmetricKey(size: .bits256))
        guard case .recoveredFromCorruption = EncryptedPersistence(directory: dir, keys: other).load() else {
            Issue.record("expected recovery")
            return
        }
    }
}
