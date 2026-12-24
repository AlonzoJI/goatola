import Foundation

public actor FakeCalendarReader: CalendarReader {
    private var state: CalendarAccess
    private var allEvents: [CalendarEvent]
    private var listeners: [UUID: AsyncStream<Void>.Continuation] = [:]
    private nonisolated let taps = AsyncStream.makeStream(of: String.self)

    /// The events that would get a reminder.
    public private(set) var reminders: [CalendarEvent] = []

    public init(access: CalendarAccess = .allowed, events: [CalendarEvent] = Sample.events) {
        state = access
        allEvents = events
    }

    /// Acts like a change made in Google Calendar.
    public func setEvents(_ events: [CalendarEvent]) {
        allEvents = events
        for listener in listeners.values { listener.yield() }
    }

    /// Acts like pressing Record on a reminder.
    public nonisolated func tapRecord(_ eventID: String) { taps.continuation.yield(eventID) }

    public func access() -> CalendarAccess { state }

    public func requestAccess() -> CalendarAccess {
        if state == .signedOut || state == .expired { state = .allowed }
        return state
    }

    public func calendars() -> [WatchedCalendar] { state == .allowed ? Sample.calendars : [] }

    public func events(in dates: Range<Date>, _ filter: EventFilter) -> [CalendarEvent] {
        guard state == .allowed else { return [] }
        return allEvents
            .filter { dates.contains($0.startsAt) && filter.allows($0) }
            .sorted { $0.startsAt < $1.startsAt }
    }

    public nonisolated func watchEvents(
        in dates: Range<Date>, _ filter: EventFilter
    ) -> AsyncThrowingStream<[CalendarEvent], any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                for await _ in await changes() { continuation.yield(await events(in: dates, filter)) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func changes() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        listeners[id] = continuation
        continuation.onTermination = { _ in Task { await self.removeListener(id) } }
        continuation.yield()
        return stream
    }

    private func removeListener(_ id: UUID) { listeners[id] = nil }

    public func scheduleReminders(for events: [CalendarEvent]) { reminders = events }

    public nonisolated func recordTaps() -> AsyncStream<String> { taps.stream }
}
