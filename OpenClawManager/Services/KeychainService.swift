import Foundation
import Security

struct KeychainService {
    private let service = AppConstants.keychainServiceName

    // MARK: - Auth Token

    func saveAuthToken(_ token: String, forHostID hostID: UUID) throws {
        print("[Keychain] Saving auth token for host \(hostID.uuidString.prefix(8))...")
        try save(value: token, account: "\(hostID.uuidString)-authToken")
        print("[Keychain] Auth token saved successfully")
    }

    func loadAuthToken(forHostID hostID: UUID) -> String? {
        let result = try? load(account: "\(hostID.uuidString)-authToken")
        print("[Keychain] Load auth token for host \(hostID.uuidString.prefix(8))...: \(result != nil ? "found" : "NOT FOUND")")
        return result
    }

    func deleteAuthToken(forHostID hostID: UUID) {
        try? delete(account: "\(hostID.uuidString)-authToken")
    }

    // MARK: - Device Token

    func saveDeviceToken(_ token: String, forHostID hostID: UUID) throws {
        try save(value: token, account: "\(hostID.uuidString)-deviceToken")
    }

    func loadDeviceToken(forHostID hostID: UUID) -> String? {
        try? load(account: "\(hostID.uuidString)-deviceToken")
    }

    // MARK: - Delete All for Host

    func deleteAll(forHostID hostID: UUID) {
        deleteAuthToken(forHostID: hostID)
        try? delete(account: "\(hostID.uuidString)-deviceToken")
    }

    // MARK: - Private

    private func save(value: String, account: String) throws {
        guard let data = value.data(using: .utf8) else { return }

        // Delete existing item first
        try? delete(account: account)

        // Use legacy macOS keychain (works without code signing/entitlements)
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecUseDataProtectionKeychain as String: false,
        ]

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.saveFailed(status)
        }
    }

    private func load(account: String) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseDataProtectionKeychain as String: false,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess, let data = result as? Data else {
            if status == errSecItemNotFound { return nil }
            throw KeychainError.loadFailed(status)
        }

        return String(data: data, encoding: .utf8)
    }

    private func delete(account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: false,
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed(status)
        }
    }
}

enum KeychainError: LocalizedError {
    case saveFailed(OSStatus)
    case loadFailed(OSStatus)
    case deleteFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .saveFailed(let s): "Keychain save failed (status: \(s))"
        case .loadFailed(let s): "Keychain load failed (status: \(s))"
        case .deleteFailed(let s): "Keychain delete failed (status: \(s))"
        }
    }
}
