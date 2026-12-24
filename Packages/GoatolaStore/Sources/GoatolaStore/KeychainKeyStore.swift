import Foundation
import GoatolaKit
import Security

/// Holds only the status code, never the key.
public struct KeychainError: Error, Sendable, Hashable {
    public let status: OSStatus
}

/// Keeps API keys in the Mac's login Keychain.
public struct KeychainKeyStore: KeyStore {
    private let service: String

    public init() {
        self.init(service: "com.jaredalonzo.goatola")
    }

    init(service: String) {
        self.service = service
    }

    public func key(for provider: ModelProvider) throws -> String? {
        var query = item(provider)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return (result as? Data).map { String(decoding: $0, as: UTF8.self) }
    }

    public func setKey(_ key: String, for provider: ModelProvider) throws {
        // A copied key often brings a line break, which would break every request.
        let data = Data(key.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        let status = SecItemUpdate(item(provider) as CFDictionary, [kSecValueData: data] as CFDictionary)
        guard status == errSecItemNotFound else { return try check(status) }
        var new = item(provider)
        new[kSecValueData] = data
        new[kSecAttrLabel] = "Goatola"
        try check(SecItemAdd(new as CFDictionary, nil))
    }

    public func removeKey(for provider: ModelProvider) throws {
        let status = SecItemDelete(item(provider) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func item(_ provider: ModelProvider) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: provider.rawValue]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }
}
