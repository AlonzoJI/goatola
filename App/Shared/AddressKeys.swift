import Foundation
import GoatolaKit

/// Gives out the key for another model only at the address it was saved for, so changing the address never sends an
/// old key to a new host. The other providers have fixed addresses.
struct AddressKeys: KeyStore {
    let keys: any KeyStore
    let address: URL?
    /// The origin the key was saved for.
    let savedFor: String?

    func key(for provider: ModelProvider) throws -> String? {
        guard provider != .compatible || (address?.origin != nil && address?.origin == savedFor) else { return nil }
        return try keys.key(for: provider)
    }

    func setKey(_ key: String, for provider: ModelProvider) throws { try keys.setKey(key, for: provider) }
    func removeKey(for provider: ModelProvider) throws { try keys.removeKey(for: provider) }
}

extension URL {
    /// The scheme, host and port, such as `https://example.com:443`.
    var origin: String? {
        guard let scheme = scheme?.lowercased(), let host = host()?.lowercased(), !host.isEmpty else { return nil }
        return "\(scheme)://\(host):\(port ?? (scheme == "https" ? 443 : 80))"
    }
}

enum KeyProblem: LocalizedError {
    case noAddress
    var errorDescription: String? { "Enter the address first, so Goatola knows where this key belongs." }
}

extension AppModel {
    /// The ones that have what they need to be called.
    func readyProviders() throws -> Set<ModelProvider> {
        var ready = try savedKeys()
        ready.remove(.compatible)
        if settings.compatibleURL != nil { ready.insert(.compatible) }
        return ready
    }

    func savedKeys() throws -> Set<ModelProvider> {
        let keys = AddressKeys(keys: services.keys, address: settings.compatibleURL, savedFor: settings.compatibleKeyOrigin)
        return Set(try ModelProvider.allCases.filter { try keys.key(for: $0)?.isEmpty == false })
    }

    /// The host another model's key was saved for, when that is not the address in use now.
    func otherKeyHost() throws -> String? {
        guard try services.keys.key(for: .compatible)?.isEmpty == false, try !savedKeys().contains(.compatible) else { return nil }
        return URL(string: settings.compatibleKeyOrigin)?.host() ?? "another address"
    }

    func saveKey(_ key: String, for provider: ModelProvider) throws {
        if provider == .compatible {
            guard let origin = settings.compatibleURL?.origin else { throw KeyProblem.noAddress }
            // Until the new key is in, neither one may be sent.
            settings.compatibleKeyOrigin = ""
            try services.keys.setKey(key, for: provider)
            settings.compatibleKeyOrigin = origin
        } else {
            try services.keys.setKey(key, for: provider)
        }
    }
}
