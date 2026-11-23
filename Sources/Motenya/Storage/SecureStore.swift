import Foundation
import os
import Security

/// A small key → bytes store for secrets. Production uses the Keychain; tests an in-memory fake.
protocol SecureStore: Sendable {
    func data(for key: String) throws -> Data?
    func set(_ data: Data, for key: String) throws
    func remove(_ key: String) throws
}

struct KeychainError: Error, Equatable {
    let status: OSStatus
}

/// Generic-password Keychain items under one service, readable after the first unlock and never
/// migrated to another device.
struct KeychainStore: SecureStore {
    let service: String

    init(service: String = "app.motenya.sdk") {
        self.service = service
    }

    func data(for key: String) throws -> Data? {
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        return result as? Data
    }

    func set(_ data: Data, for key: String) throws {
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(baseQuery(for: key) as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw KeychainError(status: status) }
        let added = SecItemAdd(baseQuery(for: key).merging(attributes) { $1 } as CFDictionary, nil)
        guard added == errSecSuccess else { throw KeychainError(status: added) }
    }

    func remove(_ key: String) throws {
        let status = SecItemDelete(baseQuery(for: key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    private func baseQuery(for key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            // The data-protection keychain on macOS too, so `swift test` behaves like iOS.
            kSecUseDataProtectionKeychain as String: true,
        ]
    }
}

/// For tests and previews.
final class InMemorySecureStore: SecureStore {
    private let values = OSAllocatedUnfairLock(initialState: [String: Data]())

    init(_ initial: [String: Data] = [:]) {
        values.withLock { $0 = initial }
    }

    var snapshot: [String: Data] { values.withLock { $0 } }

    func data(for key: String) throws -> Data? { values.withLock { $0[key] } }
    func set(_ data: Data, for key: String) throws { values.withLock { $0[key] = data } }
    func remove(_ key: String) throws { values.withLock { _ = $0.removeValue(forKey: key) } }
}
