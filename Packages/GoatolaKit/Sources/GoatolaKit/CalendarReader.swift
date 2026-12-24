import Foundation

public enum CalendarAccess: Sendable, Hashable {
    /// Jared has not entered his Google client ID and secret yet.
    case notSetUp
    case signedOut
    /// Google ended the sign-in, so Jared has to sign in again.
    case expired
    case allowed
}

public struct CalendarEvent: Codable, Sendable, Hashable, Identifiable {
    /// Unique to one occurrence and unchanged when the event moves.
    public var id: String
    public var seriesID: String?
    public var calendarID: String
    public var title: String
    public var startsAt: Date
    public var endsAt: Date
    /// Everyone except Jared.
    public var guests: [Guest]
    public var isAllDay: Bool
    public var isDeclined: Bool

    public init(
        id: String, seriesID: String? = nil, calendarID: String, title: String, startsAt: Date,
        endsAt: Date, guests: [Guest] = [], isAllDay: Bool = false, isDeclined: Bool = false
    ) {
        self.id = id
        self.seriesID = seriesID
        self.calendarID = calendarID
        self.title = title
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.guests = guests
        self.isAllDay = isAllDay
        self.isDeclined = isDeclined
    }
}

public struct EventFilter: Sendable, Hashable {
    public var calendarIDs: Set<String>
    public var includeAllDay: Bool
    public var includeDeclined: Bool
    public var includeWithoutGuests: Bool

    public init(
        calendarIDs: Set<String>, includeAllDay: Bool = false, includeDeclined: Bool = false,
        includeWithoutGuests: Bool = false
    ) {
        self.calendarIDs = calendarIDs
        self.includeAllDay = includeAllDay
        self.includeDeclined = includeDeclined
        self.includeWithoutGuests = includeWithoutGuests
    }

    public func allows(_ event: CalendarEvent) -> Bool {
        calendarIDs.contains(event.calendarID)
            && (includeAllDay || !event.isAllDay)
            && (includeDeclined || !event.isDeclined)
            && (includeWithoutGuests || !event.guests.isEmpty)
    }
}

/// Reads Google Calendar. It has no way to create or change an event.
public protocol CalendarReader: Sendable {
    func access() async -> CalendarAccess
    /// Opens the Google sign-in when it is needed. Call it only when Jared asks.
    func requestAccess() async throws -> CalendarAccess
    func calendars() async throws -> [WatchedCalendar]
    /// Ordered by start time.
    func events(in dates: Range<Date>, _ filter: EventFilter) async throws -> [CalendarEvent]
    /// Yields the current events at once, then again after each change. A lost connection later on keeps the
    /// last events. It fails when the first read fails or the sign-in ends.
    func watchEvents(in dates: Range<Date>, _ filter: EventFilter) -> AsyncThrowingStream<[CalendarEvent], any Error>
    /// Replaces every earlier reminder with one a minute before each of these events.
    func scheduleReminders(for events: [CalendarEvent]) async throws
    /// Yields an event ID when Jared presses Record on a reminder. Nothing else may start a recording.
    func recordTaps() -> AsyncStream<String>
}
