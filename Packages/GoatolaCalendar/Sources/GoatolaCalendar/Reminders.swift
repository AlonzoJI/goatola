import Foundation
import GoatolaKit
import Synchronization

public enum ReminderError: Error, Sendable, Hashable {
    /// Notifications for Goatola are turned off in System Settings.
    case notAllowed
}

struct Reminder: Sendable, Hashable {
    var eventID: String
    var title: String
    var startsAt: Date
    var endsAt: Date

    var fireAt: Date { startsAt.addingTimeInterval(-60) }

    init(eventID: String, title: String, startsAt: Date, endsAt: Date) {
        self.eventID = eventID
        self.title = title
        self.startsAt = startsAt
        self.endsAt = endsAt
    }

    init(_ event: CalendarEvent) {
        self.init(eventID: event.id, title: event.title, startsAt: event.startsAt, endsAt: event.endsAt)
    }
}

/// Where notifications wait and show. Each event has at most one, so adding again replaces it.
protocol ReminderCenter: Sendable {
    /// Asks the first time and returns the earlier answer after that.
    func allow() async throws -> Bool
    func waiting() async -> [Reminder]
    func shown() async -> [Reminder]
    func add(_ reminder: Reminder) async throws
    func removeWaiting(_ eventIDs: [String]) async
    func removeShown(_ eventIDs: [String]) async
}

/// Makes the waiting notifications match a list of events.
actor ReminderKeeper {
    /// macOS may drop reminders past this many. The later ones are added on a later call.
    static let limit = 64

    private let center: any ReminderCenter
    private let now: @Sendable () -> Date
    private var lastCall: Task<Void, any Error>?
    /// The start time each event was last reminded about.
    private var added: [String: Date] = [:]

    init(center: any ReminderCenter, now: @escaping @Sendable () -> Date) {
        self.center = center
        self.now = now
    }

    /// Calls run one after another, so the newest list always wins.
    func replace(with events: [CalendarEvent]) async throws {
        let previous = lastCall
        let call = Task {
            _ = await previous?.result
            try await update(events)
        }
        lastCall = call
        try await call.value
    }

    private func update(_ events: [CalendarEvent]) async throws {
        let now = now()
        let starts = Dictionary(events.map { ($0.id, $0.startsAt) }, uniquingKeysWith: { first, _ in first })
        // An all-day event has no start worth a notification at 11:59 the night before.
        let wanted = events.filter { !$0.isAllDay && $0.startsAt > now }
            .sorted { $0.startsAt < $1.startsAt }.prefix(Self.limit).map(Reminder.init)
        let wantedStarts = Dictionary(wanted.map { ($0.eventID, $0.startsAt) }, uniquingKeysWith: { first, _ in first })

        let outdated = await center.waiting().filter { wantedStarts[$0.eventID] != $0.startsAt }
        await center.removeWaiting(outdated.map(\.eventID))

        let shown = await center.shown()
        // A meeting that has begun may be missing from the list, and Jared can still press Record late.
        let wrong = shown.filter { reminder in
            if let start = starts[reminder.eventID], start != reminder.startsAt { return true }
            return reminder.endsAt <= now || (starts[reminder.eventID] == nil && reminder.startsAt > now)
        }
        await center.removeShown(wrong.map(\.eventID))

        let shownStarts = Dictionary(shown.map { ($0.eventID, $0.startsAt) }, uniquingKeysWith: { first, _ in first })
        let due = wanted.filter { reminder in
            // In the last minute before a meeting, any calendar change would otherwise remind twice.
            let alreadyShown = [added[reminder.eventID], shownStarts[reminder.eventID]].contains(reminder.startsAt)
            return reminder.fireAt > now || !alreadyShown
        }
        added = added.filter { wantedStarts[$0.key] == $0.value }
        guard !due.isEmpty else { return }
        guard try await center.allow() else { throw ReminderError.notAllowed }
        for reminder in due {
            try await center.add(reminder)
            added[reminder.eventID] = reminder.startsAt
        }
    }
}

/// Carries presses on Record from macOS to the app.
final class RecordTaps: Sendable {
    private struct State {
        var listeners: [UUID: AsyncStream<String>.Continuation] = [:]
        var unheard: [String] = []
    }

    private let state = Mutex(State())

    /// A press that opens the app arrives before anything listens, so it waits.
    func send(_ eventID: String) {
        state.withLock { state in
            if state.listeners.isEmpty { state.unheard.append(eventID) }
            for listener in state.listeners.values { listener.yield(eventID) }
        }
    }

    func stream() -> AsyncStream<String> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: String.self)
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.listeners.removeValue(forKey: id) }
        }
        state.withLock { state in
            for eventID in state.unheard { continuation.yield(eventID) }
            state.unheard = []
            state.listeners[id] = continuation
        }
        return stream
    }
}
