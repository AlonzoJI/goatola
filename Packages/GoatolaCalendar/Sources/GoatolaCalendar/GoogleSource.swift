import AppKit
import Foundation
import GoatolaKit

/// Reads calendars and events from the Google Calendar API. Every request is a GET.
actor GoogleSource: CalendarSource {
    /// How often to look for changes. Google can only push them to a public web server.
    private static let every = 30.0
    /// The most hours a calendar's own time zone can be ahead of or behind this Mac's.
    private static let zoneRoom = 26.0 * 3_600

    private let signIn: GoogleSignIn
    private let fetch: Fetch
    /// Jared's own address, which is the ID of his main calendar.
    private var myEmail: String?
    private var timesBusy = 0

    init(signIn: GoogleSignIn, fetch: @escaping Fetch = Web.fetch) {
        self.signIn = signIn
        self.fetch = fetch
    }

    func access() async throws -> CalendarAccess { try await signIn.access() }
    func connect() async throws {
        try await signIn.connect()
        myEmail = nil
    }

    func calendars() async throws -> [WatchedCalendar] {
        let list: [GoogleCalendar] = try await all(
            "users/me/calendarList",
            [
                "maxResults": "250", "minAccessRole": "reader",
                "fields": "nextPageToken,items(id,summary,summaryOverride,primary)",
            ])
        myEmail = list.first { $0.primary == true }?.id.lowercased()
        return list.map { WatchedCalendar(id: $0.id, name: $0.summaryOverride ?? $0.summary ?? $0.id) }
    }

    func events(in dates: Range<Date>, calendarIDs: Set<String>) async throws -> [SourceEvent] {
        guard !calendarIDs.isEmpty else { return [] }
        if myEmail == nil { _ = try await calendars() }
        let mine = myEmail
        return try await withThrowingTaskGroup(of: [SourceEvent].self) { group in
            for id in calendarIDs {
                group.addTask {
                    do {
                        return try await self.events(in: dates, calendarID: id)
                            .compactMap { SourceEvent($0, calendarID: id, myEmail: mine) }
                    } catch GoogleCalendarError.failed(status: 404) {
                        // Jared left or deleted this calendar. The others still count.
                        return []
                    }
                }
            }
            var found: [SourceEvent] = []
            for try await events in group { found += events }
            return found
        }
    }

    private func events(in dates: Range<Date>, calendarID: String) async throws -> [GoogleEvent] {
        try await all(
            "calendars/\(Web.encode(calendarID))/events",
            [
                "singleEvents": "true", "maxResults": "2500",
                // Google places an all-day event in the calendar's time zone. The reader trims what is extra.
                "timeMin": dates.lowerBound.addingTimeInterval(-Self.zoneRoom).ISO8601Format(),
                "timeMax": dates.upperBound.addingTimeInterval(Self.zoneRoom).ISO8601Format(),
                // Descriptions and links never leave Google.
                "fields": "nextPageToken,items(id,iCalUID,status,eventType,summary,start,end,recurringEventId,"
                    + "originalStartTime,organizer(email,displayName,self),"
                    + "attendees(email,displayName,self,resource,responseStatus))",
            ])
    }

    // MARK: Changes

    func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let tasks = [
                Task { [weak self] in
                    while let wait = await self?.wait {
                        do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                        continuation.yield()
                    }
                },
                Self.listen(.default, .NSSystemTimeZoneDidChange) { continuation.yield() },
                Self.listen(.default, NSApplication.didBecomeActiveNotification) { continuation.yield() },
                Self.listen(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) {
                    continuation.yield()
                },
            ]
            continuation.onTermination = { _ in tasks.forEach { $0.cancel() } }
        }
    }

    /// Longer each time Google asks to slow down, up to 8 minutes.
    private var wait: Double { Self.every * pow(2, Double(min(timesBusy, 4))) }

    private static func listen(
        _ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @Sendable () -> Void
    ) -> Task<Void, Never> {
        let arrivals = AsyncStream<Void>(bufferingPolicy: .bufferingNewest(1)) { continuation in
            nonisolated(unsafe) let observer = center.addObserver(forName: name, object: nil, queue: nil) { _ in
                continuation.yield()
            }
            continuation.onTermination = { _ in center.removeObserver(observer) }
        }
        return Task { for await _ in arrivals { action() } }
    }

    // MARK: Requests

    private func all<Item: Decodable & Sendable>(
        _ path: String, _ query: KeyValuePairs<String, String>
    ) async throws -> [Item] {
        var items: [Item] = []
        var next: String?
        repeat {
            var address = "https://www.googleapis.com/calendar/v3/\(path)?\(Web.form(query))"
            if let next { address += "&pageToken=\(Web.encode(next))" }
            let data = try await get(address)
            guard let page = try? JSONDecoder().decode(GooglePage<Item>.self, from: data) else {
                throw GoogleCalendarError.failed(status: 200)
            }
            items += page.items ?? []
            next = page.nextPageToken
        } while next != nil
        return items
    }

    private func get(_ address: String) async throws -> Data {
        var token = try await signIn.accessToken()
        var (data, status) = try await fetch(Self.request(address, token))
        if status == 401 {
            token = try await signIn.accessToken(rejected: token)
            (data, status) = try await fetch(Self.request(address, token))
        }
        if status == 200 {
            timesBusy = 0
            return data
        }
        let reasons = (try? JSONDecoder().decode(GoogleFailure.self, from: data))?.reasons ?? []
        if status == 429 || !reasons.isDisjoint(with: ["rateLimitExceeded", "userRateLimitExceeded", "quotaExceeded"]) {
            timesBusy += 1
            throw GoogleCalendarError.busy
        }
        if !reasons.isDisjoint(with: ["accessNotConfigured", "SERVICE_DISABLED"]) { throw GoogleCalendarError.apiOff }
        throw GoogleCalendarError.failed(status: status)
    }

    private static func request(_ address: String, _ token: String) -> URLRequest {
        var request = URLRequest(url: URL(string: address)!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }
}

private struct GooglePage<Item: Decodable>: Decodable {
    var items: [Item]?
    var nextPageToken: String?
}

private struct GoogleFailure: Decodable {
    struct Body: Decodable {
        var errors: [Part]?
        var details: [Part]?
    }
    struct Part: Decodable { var reason: String? }

    var error: Body
    var reasons: Set<String> {
        Set(((error.errors ?? []) + (error.details ?? [])).compactMap(\.reason))
    }
}

private struct GoogleCalendar: Decodable, Sendable {
    var id: String
    var summary: String?
    var summaryOverride: String?
    var primary: Bool?
}

struct GoogleEvent: Decodable, Sendable {
    /// `date` for an all-day event and `dateTime` for any other.
    struct Moment: Decodable, Sendable {
        var date: String?
        var dateTime: String?

        func moment(in timeZone: TimeZone) -> Date? {
            if let dateTime { return try? Date(dateTime, strategy: .iso8601) }
            return date.flatMap { try? Date($0, strategy: Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day()) }
        }
    }

    struct Person: Decodable, Sendable {
        var email: String?
        var displayName: String?
        var `self`: Bool?
        var resource: Bool?
        var responseStatus: String?
    }

    var id: String
    var iCalUID: String?
    var status: String?
    var eventType: String?
    var summary: String?
    var start: Moment?
    var end: Moment?
    var recurringEventId: String?
    var originalStartTime: Moment?
    var organizer: Person?
    var attendees: [Person]?
}

extension SourceEvent {
    /// Nil for things that are not meetings, such as a birthday or a working location.
    init?(_ event: GoogleEvent, calendarID: String, myEmail: String?, timeZone: TimeZone = .current) {
        guard [nil, "default", "fromGmail"].contains(event.eventType),
            let start = event.start?.moment(in: timeZone), let end = event.end?.moment(in: timeZone)
        else { return nil }
        // On someone else's calendar, "self" is that person.
        let isMine = calendarID.lowercased() == myEmail
        func person(_ person: GoogleEvent.Person) -> Person {
            Person(
                name: person.displayName, email: person.email,
                isMe: (isMine && person.`self` == true) || (myEmail != nil && person.email?.lowercased() == myEmail),
                hasDeclined: person.responseStatus == "declined", isRoom: person.resource == true)
        }
        self.init(
            serverID: event.iCalUID ?? event.id, calendarID: calendarID, title: event.summary, startsAt: start,
            endsAt: end, isAllDay: event.start?.date != nil, isCancelled: event.status == "cancelled",
            isRepeating: event.recurringEventId != nil,
            originalStart: event.originalStartTime?.moment(in: timeZone),
            organizer: event.organizer.map(person), people: (event.attendees ?? []).map(person))
    }
}
