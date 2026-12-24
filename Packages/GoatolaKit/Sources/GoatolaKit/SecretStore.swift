import Foundation

/// What the Google Calendar sign-in keeps in the Keychain.
public enum Secret: String, Sendable, CaseIterable {
    case googleClient = "google-calendar-client"
    case googleTokens = "google-calendar-tokens"
}

/// Never log a secret and never show a saved one again.
public protocol SecretStore: Sendable {
    func secret(_ name: Secret) throws -> Data?
    func setSecret(_ value: Data, for name: Secret) throws
    func removeSecret(_ name: Secret) throws
}
