import Foundation
import Security
import os

/// One string per key, kept where only this app on this device can read it (docs/app-ios.md §2: the
/// session token and the install id live nowhere else).
protocol SecretStore: Sendable {
    func read(_ key: String) throws -> String?
    func write(_ value: String, key: String) throws
    func delete(_ key: String) throws
}

/// A Keychain call failed. Carries the status only, never the value.
struct KeychainError: Error, Equatable {
    let status: OSStatus
}

/// Generic-password items in the app's Keychain: readable after the first unlock, never migrated to another device.
struct KeychainStore: SecretStore {
    let service: String

    func read(_ key: String) throws -> String? {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data, let value = String(data: data, encoding: .utf8) else {
                throw KeychainError(status: errSecDecode)
            }
            return value
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError(status: status)
        }
    }

    func write(_ value: String, key: String) throws {
        try delete(key)
        var attributes = baseQuery(key)
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func delete(_ key: String) throws {
        let status = SecItemDelete(baseQuery(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    private func baseQuery(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }
}

/// Test double, and the store behind `-uiTesting`: nothing survives the process.
final class InMemorySecretStore: SecretStore, Sendable {
    private let values: OSAllocatedUnfairLock<[String: String]>

    init(_ initial: [String: String] = [:]) {
        values = OSAllocatedUnfairLock(initialState: initial)
    }

    func read(_ key: String) throws -> String? {
        values.withLock { $0[key] }
    }

    func write(_ value: String, key: String) throws {
        values.withLock { $0[key] = value }
    }

    func delete(_ key: String) throws {
        values.withLock { $0[key] = nil }
    }

    var snapshot: [String: String] {
        values.withLock { $0 }
    }
}
