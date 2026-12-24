import CryptoKit
import Foundation
import GoatolaKit
import Synchronization
import Testing

@testable import GoatolaCalendar

private final class FakeSecrets: SecretStore {
    private let saved = Mutex<[Secret: Data]>([:])
    func secret(_ name: Secret) -> Data? { saved.withLock { $0[name] } }
    func setSecret(_ value: Data, for name: Secret) { saved.withLock { $0[name] = value } }
    func removeSecret(_ name: Secret) { saved.withLock { $0[name] = nil } }
    var all: String { saved.withLock { $0.values.map { String(decoding: $0, as: UTF8.self) }.joined() } }
}

/// Answers like Google and remembers what it was asked.
private actor FakeGoogle {
    struct Asked: Sendable {
        var method: String
        var path: String
        var fields: [String: String]
        var bearer: String?
    }

    private(set) var asked: [Asked] = []
    private var answers: [String: [(Int, String)]] = [:]
    var isOffline = false

    /// The last answer for a path stays.
    func answer(_ path: String, status: Int = 200, _ body: String) { answers[path, default: []].append((status, body)) }
    func replace(_ path: String, status: Int = 200, _ body: String) { answers[path] = [(status, body)] }
    func goOffline() { isOffline = true }
    func count(_ path: String) -> Int { asked.count { $0.path == path } }

    func fetch(_ request: URLRequest) throws -> (Data, Int) {
        if isOffline { throw GoogleCalendarError.offline }
        let address = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        let body = request.httpBody.map { String(decoding: $0, as: UTF8.self) }
        let form = body.map { text in URLComponents(string: "http://x/?\(text)")! } ?? address
        let path = address.percentEncodedPath
        asked.append(Asked(
            method: request.httpMethod ?? "", path: path,
            fields: Dictionary((form.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { $1 },
            bearer: request.value(forHTTPHeaderField: "Authorization")))
        guard var list = answers[path], let first = list.first else { return (Data(), 404) }
        if list.count > 1 { list.removeFirst() }
        answers[path] = list
        return (Data(first.1.utf8), first.0)
    }
}

private let clientID = "123-abc.apps.googleusercontent.com"
private let tokenPath = "/token"
private let listPath = "/calendar/v3/users/me/calendarList"

private func tokens(_ access: String, refresh: String? = "refresh-1", scopes: [String] = GoogleSignIn.scopes) -> String {
    let refresh = refresh.map { #","refresh_token":"\#($0)""# } ?? ""
    return #"{"access_token":"\#(access)","expires_in":3599,"scope":"\#(scopes.joined(separator: " "))"\#(refresh)}"#
}

@Suite struct GoogleSignInTests {
    fileprivate let google = FakeGoogle()
    fileprivate let secrets = FakeSecrets()
    let clock = Clock(time(21, 9))

    /// - Parameter browser: Gets the address Google was opened with, and the one it would send the browser back to.
    private func signIn(
        patience: Duration = .seconds(20), _ browser: @escaping @Sendable (_ page: [String: String]) async -> String? = { page in
            "code=4%2F0abc&state=\(page["state"]!)"
        }
    ) -> GoogleSignIn {
        GoogleSignIn(
            secrets: secrets, fetch: { [google] in try await google.fetch($0) },
            openPage: { url in
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
                let page = Dictionary(items.map { ($0.name, $0.value ?? "") }) { $1 }
                Task {
                    guard let query = await browser(page) else { return }
                    _ = try? await URLSession.shared.data(from: URL(string: "\(page["redirect_uri"]!)/?\(query)")!)
                }
                return true
            }, now: { [clock] in clock.now }, patience: patience)
    }

    private func connected() async throws -> GoogleSignIn {
        await google.answer(tokenPath, tokens("access-1"))
        let signIn = signIn()
        try await signIn.setClient(id: clientID, secret: "made-up")
        try await signIn.connect()
        return signIn
    }

    @Test func signsInThroughTheBrowser() async throws {
        let page = Mutex<[String: String]>([:])
        await google.answer(tokenPath, tokens("access-1"))
        let signIn = signIn { opened in
            page.withLock { $0 = opened }
            return "code=4%2F0abc&state=\(opened["state"]!)"
        }
        #expect(try await signIn.access() == .notSetUp)
        await #expect(throws: GoogleCalendarError.notSetUp) { try await signIn.connect() }
        try await signIn.setClient(id: " \(clientID)\n", secret: " made-up ")
        #expect(try await signIn.access() == .signedOut)
        try await signIn.connect()
        #expect(try await signIn.access() == .allowed)
        #expect(try await signIn.accessToken() == "access-1")

        let opened = page.withLock { $0 }
        #expect(opened["client_id"] == clientID)
        #expect(opened["scope"]?.split(separator: " ").allSatisfy { $0.hasSuffix(".readonly") } == true)
        #expect(opened["redirect_uri"]?.hasPrefix("http://127.0.0.1:") == true)
        #expect(opened["client_secret"] == nil)
        let sent = try #require(await google.asked.first?.fields)
        #expect(sent["code"] == "4/0abc")
        #expect(sent["client_secret"] == "made-up")
        #expect(sent["redirect_uri"] == opened["redirect_uri"])
        let verifier = try #require(sent["code_verifier"])
        #expect(verifier.count == 43)
        let hash = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
        #expect(opened["code_challenge"] == hash.replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: ""))

        // The next launch finds it all in the Keychain.
        #expect(try await self.signIn().accessToken() == "access-1")
    }

    @Test func aVisitWithoutTheRightStateIsIgnored() {
        func result(_ line: String) -> Result<String, GoogleCalendarError>? {
            BrowserAnswer.result(of: "\(line) HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n", state: "right")
        }
        #expect(result("GET /?state=right&code=a") == .success("a"))
        #expect(result("GET /?state=right&error=access_denied") == .failure(.refused))
        #expect(result("GET /?state=wrong&code=a") == nil)
        #expect(result("GET /?code=a") == nil)
        #expect(result("GET /favicon.ico") == nil)
        #expect(result("POST /?state=right&code=a") == nil)
        #expect(result("nonsense") == nil)
    }

    @Test func failedSignInsSaveNothing() async throws {
        let refused = signIn { "error=access_denied&state=\($0["state"]!)" }
        try await refused.setClient(id: clientID, secret: "made-up")
        await #expect(throws: GoogleCalendarError.refused) { try await refused.connect() }

        let slow = signIn(patience: .milliseconds(50)) { _ in nil }
        await #expect(throws: GoogleCalendarError.timedOut) { try await slow.connect() }

        await google.replace(tokenPath, tokens("a", scopes: [GoogleSignIn.scopes[0]]))
        let partial = signIn()
        await #expect(throws: GoogleCalendarError.missingPermission) { try await partial.connect() }

        await google.replace(tokenPath, status: 401, #"{"error":"invalid_client","error_description":"x"}"#)
        await #expect(throws: GoogleCalendarError.clientRejected) { try await partial.connect() }
        #expect(secrets.secret(.googleTokens) == nil)
        #expect(try await partial.access() == .signedOut)
    }

    @Test func cancellingStopsWaitingForTheBrowser() async throws {
        let signIn = signIn { _ in nil }
        try await signIn.setClient(id: clientID, secret: "made-up")
        let task = Task { try await signIn.connect() }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func refusesWhatIsNotAClient() async throws {
        let signIn = signIn()
        for id in ["", "goatola", "https://\(clientID)", "\(clientID).example.com"] {
            await #expect(throws: GoogleCalendarError.badClientID) { try await signIn.setClient(id: id, secret: "x") }
        }
        await #expect(throws: GoogleCalendarError.missingSecret) { try await signIn.setClient(id: clientID, secret: " ") }
        #expect(secrets.all.isEmpty)
    }

    @Test func renewsOnceForEveryoneWhoAsks() async throws {
        let signIn = try await connected()
        await google.replace(tokenPath, tokens("access-2", refresh: nil))
        clock.now = clock.now.addingTimeInterval(3_590)
        async let one = signIn.accessToken()
        async let two = signIn.accessToken()
        #expect(try await [one, two] == ["access-2", "access-2"])
        #expect(await google.count(tokenPath) == 2)
        #expect(await google.asked.last?.fields["refresh_token"] == "refresh-1")
        // Google leaves out a refresh token that did not change.
        clock.now = clock.now.addingTimeInterval(3_590)
        _ = try await signIn.accessToken()
        #expect(await google.asked.last?.fields["refresh_token"] == "refresh-1")
    }

    @Test func anEndedSignInStaysEndedUntilHeConnectsAgain() async throws {
        let signIn = try await connected()
        await google.replace(tokenPath, status: 400, #"{"error":"invalid_grant"}"#)
        clock.now = clock.now.addingTimeInterval(4_000)
        await #expect(throws: GoogleCalendarError.expired) { try await signIn.accessToken() }
        #expect(try await signIn.access() == .expired)
        #expect(try await self.signIn().access() == .expired)
        #expect(!secrets.all.contains("refresh-1"))
        await google.replace(tokenPath, tokens("access-3", refresh: "refresh-3"))
        try await signIn.connect()
        #expect(try await signIn.accessToken() == "access-3")
    }

    @Test func aLostConnectionDoesNotSignOut() async throws {
        let signIn = try await connected()
        await google.goOffline()
        clock.now = clock.now.addingTimeInterval(4_000)
        await #expect(throws: GoogleCalendarError.offline) { try await signIn.accessToken() }
        #expect(try await signIn.access() == .allowed)
    }

    @Test func disconnectingForgetsEvenWithoutAConnection() async throws {
        let signIn = try await connected()
        await google.answer("/revoke", "{}")
        #expect(try await signIn.disconnect())
        #expect(await google.asked.last?.fields["token"] == "refresh-1")
        #expect(try await signIn.access() == .signedOut)

        try await signIn.connect()
        await google.goOffline()
        #expect(try await signIn.disconnect() == false)
        #expect(secrets.secret(.googleTokens) == nil)
        try await signIn.removeClient()
        #expect(secrets.all.isEmpty)
        #expect(try await signIn.access() == .notSetUp)
    }

    @Test func anotherClientSignsOutAndANewSecretDoesNot() async throws {
        let signIn = try await connected()
        try await signIn.setClient(id: clientID, secret: "newer")
        #expect(try await signIn.access() == .allowed)
        try await signIn.setClient(id: "456.apps.googleusercontent.com", secret: "other")
        #expect(try await signIn.access() == .signedOut)
    }

    // MARK: Reading

    private func source() async throws -> GoogleSource {
        let source = GoogleSource(signIn: try await connected(), fetch: { [google] in try await google.fetch($0) })
        await google.answer(
            listPath,
            #"{"nextPageToken":"p 2","items":[{"id":"Me@example.com","summary":"Me@example.com","summaryOverride":"Personal","primary":true}]}"#)
        await google.answer(listPath, ##"{"items":[{"id":"team#x@group.calendar.google.com","summary":"Team"}]}"##)
        return source
    }

    private let mainEvents = "/calendar/v3/calendars/Me%40example.com/events"
    private let teamEvents = "/calendar/v3/calendars/team%23x%40group.calendar.google.com/events"

    @Test func readsEveryPageAndOnlyReads() async throws {
        let source = try await source()
        #expect(try await source.calendars().map(\.name) == ["Personal", "Team"])
        #expect(await google.asked.last?.fields["pageToken"] == "p 2")
        await google.answer(
            mainEvents,
            """
            {"items":[
              {"id":"a_20261221T150000Z","iCalUID":"a@google.com","status":"confirmed","eventType":"default","summary":"Weekly",
               "start":{"dateTime":"2026-12-21T11:00:00-05:00"},"end":{"dateTime":"2026-12-21T16:30:00Z"},
               "recurringEventId":"a","originalStartTime":{"dateTime":"2026-12-21T10:00:00-05:00"},
               "organizer":{"email":"alex@example.com","displayName":"Alex Kim"},
               "attendees":[{"email":"alias@example.com","self":true,"responseStatus":"declined"},
                            {"email":"room@resource.calendar.google.com","resource":true}]},
              {"id":"w","eventType":"workingLocation","start":{"date":"2026-12-21"},"end":{"date":"2026-12-22"}},
              {"id":"h","iCalUID":"h","start":{"date":"2026-12-21"},"end":{"date":"2026-12-22"}}
            ]}
            """)
        // Here "self" is the owner of the shared calendar, not Jared.
        await google.answer(
            teamEvents,
            """
            {"items":[{"id":"t","iCalUID":"t","summary":"Shared","start":{"dateTime":"2026-12-21T17:00:00Z"},
              "end":{"dateTime":"2026-12-21T18:00:00Z"},
              "attendees":[{"email":"sam@example.com","self":true,"responseStatus":"declined"},{"email":"me@example.com"}]}]}
            """)
        let filter = EventFilter(
            calendarIDs: ["Me@example.com", "team#x@group.calendar.google.com", "gone"], includeAllDay: true,
            includeDeclined: true, includeWithoutGuests: true)
        let reader = GoogleCalendarReader(source: source, center: FakeCenter(clock: clock))
        let today = Calendar.current.wholeDay(time(21, 12))
        let events = try await reader.events(in: today, filter)
        let weekly = try #require(events.first { $0.title == "Weekly" })
        #expect(weekly.id == "a@google.com/\(Int(time(21, 10).timeIntervalSince1970))")
        #expect(weekly.startsAt == time(21, 11))
        #expect(weekly.seriesID == "a@google.com")
        #expect(weekly.isDeclined)
        #expect(weekly.guests == [Guest(name: "Alex Kim", email: "alex@example.com")])
        let shared = try #require(events.first { $0.title == "Shared" })
        #expect(!shared.isDeclined)
        #expect(shared.guests == [Guest(name: nil, email: "sam@example.com")])
        let holiday = try #require(events.first { $0.id == "h" })
        #expect(holiday.isAllDay)
        #expect(holiday.startsAt == today.lowerBound)
        #expect(events.count == 3)

        let reads = await google.asked.filter { $0.path.hasPrefix("/calendar/") }
        #expect(reads.allSatisfy { $0.method == "GET" && $0.bearer == "Bearer access-1" })
    }

    @Test func aRefusedTokenIsRenewedOnce() async throws {
        let source = try await source()
        await google.replace(listPath, status: 401, "{}")
        await google.answer(listPath, #"{"items":[]}"#)
        await google.replace(tokenPath, tokens("access-2"))
        #expect(try await source.calendars().isEmpty)
        #expect(await google.asked.last?.bearer == "Bearer access-2")
    }

    @Test func eachRefusalSaysWhatToDo() async throws {
        let source = try await source()
        let refusals: [(Int, String, GoogleCalendarError)] = [
            (403, #"{"error":{"errors":[{"reason":"accessNotConfigured"}]}}"#, .apiOff),
            (403, #"{"error":{"details":[{"reason":"SERVICE_DISABLED"}]}}"#, .apiOff),
            (403, #"{"error":{"errors":[{"reason":"rateLimitExceeded"}]}}"#, .busy),
            (429, "", .busy), (500, "", .failed(status: 500)),
        ]
        for (status, body, expected) in refusals {
            await google.replace(listPath, status: status, body)
            await #expect(throws: expected) { try await source.calendars() }
        }
    }
}
