import Foundation
import CryptoKit

/// Manages the device's Ed25519 signing key for OpenClaw protocol.
/// Private key persisted in macOS Keychain. Device ID = SHA-256(publicKey).
/// Signature is over structured message: v2|deviceId|clientId|mode|role|scopes|signedAt|token|nonce
enum DeviceKeyManager {
    private static let keychainService = "com.openclaw.manager.device-key"
    private static let keychainAccount = "signing-key"

    /// Cached signing key — loaded once from keychain then reused
    private static let cachedKey: Curve25519.Signing.PrivateKey = {
        if let data = loadKeyData(),
           let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) {
            return key
        }
        let key = Curve25519.Signing.PrivateKey()
        saveKeyData(key.rawRepresentation)
        return key
    }()

    /// Pre-computed device ID (SHA-256 hex digest of public key)
    static let deviceId: String = {
        let pubBytes = cachedKey.publicKey.rawRepresentation
        let hash = SHA256.hash(data: pubBytes)
        return hash.map { String(format: "%02x", $0) }.joined()
    }()

    /// Pre-computed public key as base64url-encoded string (no padding)
    static let publicKeyBase64URL: String = {
        base64URLEncode(cachedKey.publicKey.rawRepresentation)
    }()

    /// Sign the structured connect message per OpenClaw v2 protocol
    static func signConnect(
        nonce: String,
        clientId: String,
        clientMode: String,
        role: String,
        scopes: [String],
        token: String?,
        signedAt: Int
    ) throws -> String {
        let scopeStr = scopes.joined(separator: ",")
        let tokenStr = token ?? ""

        // v2 structured message: version|deviceId|clientId|mode|role|scopes|signedAt|token|nonce
        let message = "v2|\(deviceId)|\(clientId)|\(clientMode)|\(role)|\(scopeStr)|\(signedAt)|\(tokenStr)|\(nonce)"

        let sig = try cachedKey.signature(for: Data(message.utf8))
        return base64URLEncode(Data(sig))
    }

    // MARK: - Private

    /// Base64url encoding (RFC 4648) without padding
    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func loadKeyData() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecUseDataProtectionKeychain as String: false,
        ]
        var result: AnyObject?
        return SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess
            ? result as? Data : nil
    }

    private static func saveKeyData(_ data: Data) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecUseDataProtectionKeychain as String: false,
        ]
        SecItemDelete(query as CFDictionary)
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecValueData as String: data,
            kSecUseDataProtectionKeychain as String: false,
        ]
        SecItemAdd(addQuery as CFDictionary, nil)
    }
}
