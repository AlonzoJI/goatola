import Foundation
import GoatolaKit
import Security

/// Holds only the status code, never the key.
public struct KeychainError: LocalizedError, Sendable, Hashable {
    public let status: OSStatus

    public var errorDescription: String? {
        let reason = SecCopyErrorMessageString(status, nil) as String? ?? "Code \(status)."
        return "The Keychain did not work. \(reason)"
    }
}

/// Keeps API keys and the Google sign-in in the Mac's login Keychain.
public struct KeychainKeyStore: KeyStore, SecretStore {
    private let service: String

    public init() {
        self.init(service: "com.jaredalonzo.goatola")
    }

    init(service: String) {
        self.service = service
    }

    public func key(for provider: ModelProvider) throws -> String? {
        try read(provider.rawValue).map { String(decoding: $0, as: UTF8.self) }
    }

    public func setKey(_ key: String, for provider: ModelProvider) throws {
        // A copied key often brings a line break, which would break every request.
        try write(Data(key.trimmingCharacters(in: .whitespacesAndNewlines).utf8), to: provider.rawValue)
    }

    public func removeKey(for provider: ModelProvider) throws { try remove(provider.rawValue) }

    public func secret(_ name: Secret) throws -> Data? { try read(name.rawValue) }
    public func setSecret(_ value: Data, for name: Secret) throws { try write(value, to: name.rawValue) }
    public func removeSecret(_ name: Secret) throws { try remove(name.rawValue) }

    private func read(_ account: String) throws -> Data? {
        var query = item(account)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return result as? Data
    }

    private func write(_ data: Data, to account: String) throws {
        let status = SecItemUpdate(item(account) as CFDictionary, [kSecValueData: data] as CFDictionary)
        guard status == errSecItemNotFound else { return try check(status) }
        var new = item(account)
        new[kSecValueData] = data
        new[kSecAttrLabel] = "Goatola"
        try check(SecItemAdd(new as CFDictionary, nil))
    }

    private func remove(_ account: String) throws {
        let status = SecItemDelete(item(account) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func item(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }
}
