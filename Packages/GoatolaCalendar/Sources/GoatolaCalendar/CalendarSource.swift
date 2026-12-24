import Foundation
import GoatolaKit

/// The reading half of a calendar store. Tests use a fake one and the app uses `EventKitSource`.
/// It has no way to write, so nothing built on it can change an event.
protocol CalendarSource: Sendable {
    func permission() async -> CalendarPermission
    func requestPermission() async throws
    func accounts() async -> [CalendarAccount]
    /// Every event that overlaps these dates in these calendars.
    func events(in dates: Range<Date>, calendarIDs: Set<String>) async -> [SourceEvent]
    /// Yields after anything that could change what the other calls return.
    func changes() async -> AsyncStream<Void>
}

enum CalendarPermission: Sendable {
    case notAsked, denied, allowed
}

struct CalendarAccount: Sendable, Hashable {
    enum Kind: Sendable { case calDAV, other }

    var name: String
    var kind: Kind
    var calendars: [WatchedCalendar]

    /// EventKit does not say which company runs an account, and Jared can rename one.
    /// Google syncs over CalDAV, and so does iCloud, so any other CalDAV account counts.
    var mayBeGoogle: Bool {
        kind == .calDAV && name.caseInsensitiveCompare("iCloud") != .orderedSame && !calendars.isEmpty
    }
}

/// An event as the calendar store holds it, before Goatola works out guests and IDs.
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
