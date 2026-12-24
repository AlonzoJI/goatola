import Foundation
import GoatolaKit

/// The reading half of a calendar service. Tests use a fake one and the app uses `GoogleSource`.
/// It has no way to write, so nothing built on it can change an event.
protocol CalendarSource: Sendable {
    func access() async throws -> CalendarAccess
    func connect() async throws
    func calendars() async throws -> [WatchedCalendar]
    /// Every event that overlaps these dates in these calendars. It can return a few more.
    func events(in dates: Range<Date>, calendarIDs: Set<String>) async throws -> [SourceEvent]
    /// Yields whenever it is time to read again.
    func changes() async -> AsyncStream<Void>
}

/// An event as Google holds it, before Goatola works out guests and IDs.
struct SourceEvent: Sendable, Hashable {
    /// The ID the calendar server gave the event. Every guest's copy shares it.
    var serverID: String
    var calendarID: String
    var title: String?
    var startsAt: Date
    var endsAt: Date
    var isAllDay = false
    var isCancelled = false
    var isRepeating = false
    /// When this occurrence was first meant to start. Moving one occurrence leaves it alone.
    var originalStart: Date?
    var organizer: Person?
    var people: [Person] = []

    struct Person: Sendable, Hashable {
        var name: String?
        var email: String?
        var isMe = false
        var hasDeclined = false
        var isRoom = false
    }
}
