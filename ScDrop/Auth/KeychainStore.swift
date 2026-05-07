import Foundation
import Security

/// Minimal keychain wrapper for a single OAuth account. Stores the token
/// triple (access, refresh, expiry) as a single JSON-encoded blob keyed by
/// the app's bundle identifier so multiple installs don't collide.
enum KeychainStore {
    struct TokenSet: Codable, Equatable {
        var accessToken: String
        var refreshToken: String?
        var expiresAt: Date

        var isExpired: Bool {
            Date() >= expiresAt.addingTimeInterval(-30)
        }
    }

    enum KeychainError: Error {
        case unexpectedStatus(OSStatus)
        case decodingFailed
    }

    private static let service: String = {
        Bundle.main.bundleIdentifier ?? "com.scdrop.ScDrop"
    }()

    private static let account = "soundcloud.oauth"

    static func saveTokens(_ tokens: TokenSet) throws {
        let data = try JSONEncoder().encode(tokens)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainError.unexpectedStatus(addStatus)
            }
        default:
            throw KeychainError.unexpectedStatus(status)
        }
    }

    static func loadTokens() throws -> TokenSet? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { throw KeychainError.decodingFailed }
            return try JSONDecoder().decode(TokenSet.self, from: data)
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError.unexpectedStatus(status)
        }
    }

    static func clearTokens() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}
