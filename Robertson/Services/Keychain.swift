import Foundation
import Security

/// Small wrapper so secrets (Oura client secret, tokens, Anthropic key) live in the iOS Keychain,
/// never in the source code or the repo.
enum Keychain {
    private static let service = "com.sideling.robertson"

    static func set(_ value: String?, for key: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(base as CFDictionary)
        guard let value, !value.isEmpty else { return }
        var item = base
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock // readable in background refresh
        SecItemAdd(item as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

enum SecretKey {
    static let ouraClientID = "oura.clientID"
    static let ouraClientSecret = "oura.clientSecret"
    static let ouraAccessToken = "oura.accessToken"
    static let ouraRefreshToken = "oura.refreshToken"
    static let ouraTokenExpiry = "oura.tokenExpiry"      // unix seconds, as a string
    static let anthropicAPIKey = "anthropic.apiKey"
}
