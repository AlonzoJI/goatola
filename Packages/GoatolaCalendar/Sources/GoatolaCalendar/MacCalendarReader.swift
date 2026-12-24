import Foundation
import GoatolaKit

/// Reads Google Calendar through the Mac's own calendar store and offers to record each meeting.
///
/// Make one when the app starts, before it finishes launching. Otherwise a press on Record that
/// opens the app is lost.
public final class MacCalendarReader: CalendarReader {
    private let source: any CalendarSource
    private let reminders: ReminderKeeper
    private let taps: RecordTaps

    /// Needs to run inside an app. macOS stops a bare program that asks for notifications.
    public convenience init() {
        let taps = RecordTaps()
        self.init(source: EventKitSource(), center: MacReminderCenter(taps: taps), taps: taps)
    }

    init(
        source: any CalendarSource, center: any ReminderCenter, taps: RecordTaps = RecordTaps(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.source = source
        self.taps = taps
        reminders = ReminderKeeper(center: center, now: now)
    }

    public func access() async -> CalendarAccess {
        switch await source.permission() {
        case .notAsked: .notAsked
        case .denied: .denied
        case .allowed: await source.accounts().contains(where: \.mayBeGoogle) ? .allowed : .noAccount
        }
    }

    public func requestAccess() async throws -> CalendarAccess {
        if await source.permission() == .notAsked { try await source.requestPermission() }
        return await access()
    }

    /// Two calendars with the same name also carry the name of their account.
    public func calendars() async -> [WatchedCalendar] {
        guard await access() == .allowed else { return [] }
        let accounts = await source.accounts()
        let uses = Dictionary(grouping: accounts.flatMap(\.calendars), by: \.name).mapValues(\.count)
        return accounts.flatMap { account in
            account.calendars.map { calendar in
                uses[calendar.name, default: 0] > 1 && !account.name.isEmpty
                    ? WatchedCalendar(id: calendar.id, name: "\(calendar.name) (\(account.name))") : calendar
            }
        }
        .sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    public func events(in dates: Range<Date>, _ filter: EventFilter) async -> [CalendarEvent] {
        guard !dates.isEmpty, await access() == .allowed else { return [] }
        return await source.events(in: dates, calendarIDs: filter.calendarIDs).calendarEvents(in: dates, filter)
    }

    /// Also yields when the time zone changes or Jared comes back to the app, so the reader can
    /// notice access that was just turned on.
    public func watchEvents(
        in dates: Range<Date>, _ filter: EventFilter
    ) -> AsyncThrowingStream<[CalendarEvent], any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                // Listening starts before the first read, so a change in between is not missed.
                let changes = await source.changes()
                continuation.yield(await events(in: dates, filter))
                for await _ in changes { continuation.yield(await events(in: dates, filter)) }
                continuation.finish()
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
