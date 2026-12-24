import Foundation
import Security

public enum LookupCredentialKey: String, Sendable {
    case acoustID = "acoustid_api_key"
    case discogs = "discogs_personal_token"

    var environmentVariableName: String {
        switch self {
        case .acoustID: return "TRANSCODE_ACOUSTID_KEY"
        case .discogs: return "TRANSCODE_DISCOGS_TOKEN"
        }
    }
}

public final class KeychainStore: Sendable {
    public static let shared = KeychainStore()
    private let serviceName = "com.transcodestudio.app.credentials"

    public init() {}

    public func readCredential(for key: LookupCredentialKey) -> String? {
        if let envVal = ProcessInfo.processInfo.environment[key.environmentVariableName],
           !envVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return envVal.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return readFromKeychain(account: key.rawValue)
    }

    public func readKeychainOnly(for key: LookupCredentialKey) -> String? {
        readFromKeychain(account: key.rawValue)
    }

    public func saveCredential(_ value: String, for key: LookupCredentialKey) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            deleteCredential(for: key)
            return
        }
        guard let data = trimmed.data(using: .utf8) else { return }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key.rawValue
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var newItem = query
            newItem[kSecValueData as String] = data
            let addStatus = SecItemAdd(newItem as CFDictionary, nil)
            if addStatus != errSecSuccess {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(addStatus))
            }
        } else if status != errSecSuccess {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    public func deleteCredential(for key: LookupCredentialKey) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key.rawValue
        ]
        SecItemDelete(query as CFDictionary)
    }

    private func readFromKeychain(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
