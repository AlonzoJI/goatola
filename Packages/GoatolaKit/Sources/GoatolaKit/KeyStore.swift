import Foundation

/// API keys. Never log a key and never show a saved one again.
public protocol KeyStore: Sendable {
    func key(for provider: ModelProvider) throws -> String?
    func setKey(_ key: String, for provider: ModelProvider) throws
    func removeKey(for provider: ModelProvider) throws
}
