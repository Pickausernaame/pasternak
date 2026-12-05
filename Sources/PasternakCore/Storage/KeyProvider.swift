import CryptoKit
import Foundation
import Security

public protocol KeyProvider: Sendable {
    func key() throws -> SymmetricKey
}

public struct StaticKeyProvider: KeyProvider {
    private let bytes: Data
    public init(_ key: SymmetricKey) { bytes = key.withUnsafeBytes { Data($0) } }
    public func key() throws -> SymmetricKey { SymmetricKey(data: bytes) }
}

/// Fetches the key once and keeps it in memory, so the keychain is not queried on every save.
public final class CachedKeyProvider: KeyProvider, @unchecked Sendable {
    private let inner: KeyProvider
    private let lock = NSLock()
    private var cached: Data?

    public init(_ inner: KeyProvider) { self.inner = inner }

    public func key() throws -> SymmetricKey {
        try lock.withLock {
            if let cached { return SymmetricKey(data: cached) }
            let key = try inner.key()
            cached = key.withUnsafeBytes { Data($0) }
            return key
        }
    }
}

/// 256-bit key stored as a generic password in the login keychain; created on first use.
public struct KeychainKeyProvider: KeyProvider {
    public struct KeychainError: Error { public let status: OSStatus }

    public static let service = "local.pasternak.app"
    public static let account = "history-key"

    public init() {}

    public func key() throws -> SymmetricKey {
        let base: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Self.service,
            kSecAttrAccount: Self.account,
        ]
        var query = base
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data {
            return SymmetricKey(data: data)
        }
        guard status == errSecItemNotFound else { throw KeychainError(status: status) }

        let key = SymmetricKey(size: .bits256)
        var add = base
        add[kSecValueData] = key.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        add[kSecAttrSynchronizable] = false
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        return key
    }
}
