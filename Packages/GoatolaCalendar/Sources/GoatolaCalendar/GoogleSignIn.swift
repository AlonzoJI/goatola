import AppKit
import CryptoKit
import Foundation
import GoatolaKit

/// Signs in to Google in the browser and keeps the sign-in alive. The app makes one and shares it.
///
/// The client ID, the secret and the tokens are only ever in the Keychain and in memory.
public actor GoogleSignIn {
    private struct Client: Codable, Equatable {
        var id: String
        var secret: String
    }

    private struct Tokens: Codable {
        var refresh: String
        var access: String
        var expiresAt: Date
        /// Google ended the sign-in. Both tokens are empty.
        var hasEnded = false
    }

    private struct Answer: Decodable {
        var access_token: String
        var expires_in: Double
        var refresh_token: String?
        var scope: String?
    }

    private struct Refusal: Decodable { var error: String }

    /// The narrowest pair that can list calendars and read events. Neither can change anything.
    static let scopes = [
        "https://www.googleapis.com/auth/calendar.calendarlist.readonly",
        "https://www.googleapis.com/auth/calendar.events.readonly",
    ]

    private let secrets: any SecretStore
    private let fetch: Fetch
    private let openPage: @Sendable (URL) async -> Bool
    private let now: @Sendable () -> Date
    private let patience: Duration
    private var client: Client?
    private var tokens: Tokens?
    private var hasLoaded = false
    private var renewing: Task<String, any Error>?
    /// Goes up whenever Jared changes something, so an answer that was on its way is not saved over it.
    private var version = 0

    public init(secrets: any SecretStore) {
        self.init(secrets: secrets, fetch: Web.fetch, openPage: { url in await MainActor.run { NSWorkspace.shared.open(url) } })
    }

    init(
        secrets: any SecretStore, fetch: @escaping Fetch, openPage: @escaping @Sendable (URL) async -> Bool,
        now: @escaping @Sendable () -> Date = { Date() }, patience: Duration = .seconds(300)
    ) {
        self.secrets = secrets
        self.fetch = fetch
        self.openPage = openPage
        self.now = now
        self.patience = patience
    }

    public func access() throws -> CalendarAccess {
        try load()
        guard client != nil else { return .notSetUp }
        guard let tokens else { return .signedOut }
        return tokens.hasEnded ? .expired : .allowed
    }

    /// Saves the client from Google Cloud. A different client also signs out, because tokens belong to one client.
    public func setClient(id: String, secret: String) throws {
        let new = Client(
            id: id.trimmingCharacters(in: .whitespacesAndNewlines),
            secret: secret.trimmingCharacters(in: .whitespacesAndNewlines))
        guard new.id.wholeMatch(of: /[A-Za-z0-9_-]+\.apps\.googleusercontent\.com/) != nil else {
            throw GoogleCalendarError.badClientID
        }
        guard !new.secret.isEmpty else { throw GoogleCalendarError.missingSecret }
        try load()
        if client?.id != new.id { try forgetTokens() }
        try secrets.setSecret(JSONEncoder().encode(new), for: .googleClient)
        client = new
        version += 1
    }

    /// Removes the client and the sign-in from this Mac.
    public func removeClient() async throws {
        try await disconnect()
        try secrets.removeSecret(.googleClient)
        client = nil
        version += 1
    }

    /// Opens Google in the browser and waits for Jared to finish there.
    public func connect() async throws {
        try load()
        guard let client else { throw GoogleCalendarError.notSetUp }
        let started = version
        let verifier = Self.randomText()
        let state = Self.randomText()
        let browser = try BrowserAnswer(state: state)
        defer { browser.stop() }
        let address = try await browser.start()
        let challenge = Self.text(Data(SHA256.hash(data: Data(verifier.utf8))))
        let query = Web.form([
            "client_id": client.id, "redirect_uri": address, "response_type": "code",
            "scope": Self.scopes.joined(separator: " "), "state": state, "code_challenge": challenge,
            "code_challenge_method": "S256", "access_type": "offline",
            // Without this, Google only sends a refresh token the first time.
            "prompt": "consent",
        ])
        guard let page = URL(string: "https://accounts.google.com/o/oauth2/v2/auth?\(query)"), await openPage(page)
        else { throw GoogleCalendarError.browserDidNotOpen }
        let code = try await browser.code(within: patience)

        let answer = try await ask([
            "client_id": client.id, "client_secret": client.secret, "code": code, "code_verifier": verifier,
            "grant_type": "authorization_code", "redirect_uri": address,
        ])
        guard version == started else { throw CancellationError() }
        let given = Set((answer.scope ?? "").split(separator: " ").map(String.init))
        guard given.isSuperset(of: Self.scopes) else { throw GoogleCalendarError.missingPermission }
        guard let refresh = answer.refresh_token else { throw GoogleCalendarError.signedOut }
        try save(Tokens(
            refresh: refresh, access: answer.access_token, expiresAt: now().addingTimeInterval(answer.expires_in)))
        version += 1
    }

    /// Signs out on this Mac and tells Google to end the access.
    /// - Returns: False when Google could not be told. The access then stays listed in the Google account.
    @discardableResult
    public func disconnect() async throws -> Bool {
        try load()
        let old = tokens
        // This Mac forgets first, so a lost connection cannot keep the sign-in here.
        try forgetTokens()
        guard let old, !old.hasEnded else { return true }
        let status = try? await fetch(Self.post("https://oauth2.googleapis.com/revoke", ["token": old.refresh])).1
        return status == 200
    }

    /// - Parameter rejected: A token Google just refused, so it is not used again.
    func accessToken(rejected: String? = nil) async throws -> String {
        switch try access() {
        case .notSetUp: throw GoogleCalendarError.notSetUp
        case .signedOut: throw GoogleCalendarError.signedOut
        case .expired: throw GoogleCalendarError.expired
        case .allowed: break
        }
        if let tokens, tokens.access != rejected, tokens.expiresAt > now().addingTimeInterval(60) { return tokens.access }
        if let renewing { return try await renewing.value }
        let task = Task {
            defer { renewing = nil }
            return try await renew()
        }
        renewing = task
        return try await task.value
    }

    private func renew() async throws -> String {
        guard let client, let old = tokens else { throw GoogleCalendarError.signedOut }
        let started = version
        do {
            let answer = try await ask([
                "client_id": client.id, "client_secret": client.secret, "refresh_token": old.refresh,
                "grant_type": "refresh_token",
            ])
            guard version == started else { return try newest() }
            try save(Tokens(
                refresh: answer.refresh_token ?? old.refresh, access: answer.access_token,
                expiresAt: now().addingTimeInterval(answer.expires_in)))
            return answer.access_token
        } catch GoogleCalendarError.expired {
            guard version == started else { return try newest() }
            try save(Tokens(refresh: "", access: "", expiresAt: now(), hasEnded: true))
            throw GoogleCalendarError.expired
        }
    }

    /// After Jared signed in again or out while a renewal was on its way.
    private func newest() throws -> String {
        guard let tokens, !tokens.hasEnded else { throw GoogleCalendarError.signedOut }
        return tokens.access
    }

    private func ask(_ fields: KeyValuePairs<String, String>) async throws -> Answer {
        let (data, status) = try await fetch(Self.post("https://oauth2.googleapis.com/token", fields))
        if status == 200, let answer = try? JSONDecoder().decode(Answer.self, from: data) { return answer }
        switch (try? JSONDecoder().decode(Refusal.self, from: data))?.error {
        case "invalid_grant": throw GoogleCalendarError.expired
        case "invalid_client", "unauthorized_client", "deleted_client": throw GoogleCalendarError.clientRejected
        default: throw status == 429 ? GoogleCalendarError.busy : .failed(status: status)
        }
    }

    // MARK: Keychain

    private func load() throws {
        guard !hasLoaded else { return }
        client = try secrets.secret(.googleClient).flatMap { try? JSONDecoder().decode(Client.self, from: $0) }
        tokens = try secrets.secret(.googleTokens).flatMap { try? JSONDecoder().decode(Tokens.self, from: $0) }
        hasLoaded = true
    }

    private func save(_ new: Tokens) throws {
        try secrets.setSecret(JSONEncoder().encode(new), for: .googleTokens)
        tokens = new
    }

    private func forgetTokens() throws {
        try secrets.removeSecret(.googleTokens)
        tokens = nil
        version += 1
    }

    // MARK: Requests

    private static func post(_ address: String, _ fields: KeyValuePairs<String, String>) -> URLRequest {
        var request = URLRequest(url: URL(string: address)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Web.form(fields).utf8)
        return request
    }

    /// 32 random bytes as 43 characters that need no escaping.
    private static func randomText() -> String { text(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }) }

    private static func text(_ data: Data) -> String {
        data.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }
}
