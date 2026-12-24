import Foundation
import GoatolaKit

/// Reads Google Calendar and offers to record each meeting.
///
/// Make one when the app starts, before it finishes launching. Otherwise a press on Record that
/// opens the app is lost.
public final class GoogleCalendarReader: CalendarReader {
    private let source: any CalendarSource
    private let reminders: ReminderKeeper
    private let taps: RecordTaps

    /// Needs to run inside an app. macOS stops a bare program that asks for notifications.
    public convenience init(signIn: GoogleSignIn) {
        let taps = RecordTaps()
        self.init(source: GoogleSource(signIn: signIn), center: MacReminderCenter(taps: taps), taps: taps)
    }

    init(
        source: any CalendarSource, center: any ReminderCenter, taps: RecordTaps = RecordTaps(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.source = source
        self.taps = taps
        reminders = ReminderKeeper(center: center, now: now)
    }

    /// A Keychain that cannot be read counts as signed out. `requestAccess` then says what is wrong.
    public func access() async -> CalendarAccess { (try? await source.access()) ?? .signedOut }

    public func requestAccess() async throws -> CalendarAccess {
        switch try await source.access() {
        case .signedOut, .expired: try await source.connect()
        case .notSetUp, .allowed: break
        }
        return try await source.access()
    }

    public func calendars() async throws -> [WatchedCalendar] {
        try await source.calendars().sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    public func events(in dates: Range<Date>, _ filter: EventFilter) async throws -> [CalendarEvent] {
        guard !dates.isEmpty else { return [] }
        return try await source.events(in: dates, calendarIDs: filter.calendarIDs).calendarEvents(in: dates, filter)
    }

    /// Looks every 30 seconds, and at once when the Mac wakes, the time zone changes or Jared opens the app.
    public func watchEvents(
        in dates: Range<Date>, _ filter: EventFilter
    ) -> AsyncThrowingStream<[CalendarEvent], any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                // Listening starts before the first read, so a change in between is not missed.
                let changes = await source.changes()
                do {
                    var last = try await events(in: dates, filter)
                    continuation.yield(last)
                    for await _ in changes {
                        do {
                            let new = try await events(in: dates, filter)
                            if new != last { continuation.yield(new) }
                            last = new
                        } catch let error as GoogleCalendarError where !error.endsWatching {
                            // An empty list here would take down every reminder.
                            continue
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Asks to send notifications the first time there is something to remind about.
    /// Throws `ReminderError.notAllowed` when Jared has turned them off.
    public func scheduleReminders(for events: [CalendarEvent]) async throws {
        try await reminders.replace(with: events)
    }

    public func recordTaps() -> AsyncStream<String> { taps.stream() }
}
