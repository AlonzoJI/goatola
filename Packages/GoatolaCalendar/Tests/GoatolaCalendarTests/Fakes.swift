import Foundation
import GoatolaKit
import Synchronization

@testable import GoatolaCalendar

/// A calendar service made of plain values.
actor FakeSource: CalendarSource {
    var state: CalendarAccess
    var eventList: [SourceEvent]
    private var failure: GoogleCalendarError?
    private var listeners: [AsyncStream<Void>.Continuation] = []

    init(_ events: [SourceEvent] = [], state: CalendarAccess = .allowed) {
        eventList = events
        self.state = state
    }

    func set(_ events: [SourceEvent]) {
        eventList = events
        failure = nil
        for listener in listeners { listener.yield() }
    }

    func fail(_ error: GoogleCalendarError) {
        failure = error
        for listener in listeners { listener.yield() }
    }

    func access() -> CalendarAccess { state }
    func connect() { state = .allowed }
    func calendars() throws -> [WatchedCalendar] {
        if let failure { throw failure }
        return Sample.calendars
    }

    func events(in dates: Range<Date>, calendarIDs: Set<String>) throws -> [SourceEvent] {
        if let failure { throw failure }
        return eventList.filter {
            calendarIDs.contains($0.calendarID) && $0.startsAt < dates.upperBound && $0.endsAt > dates.lowerBound
        }
    }

    func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        listeners.append(continuation)
        return stream
    }
}

/// Notifications that wait until a test moves the clock.
actor FakeCenter: ReminderCenter {
    private(set) var waitingList: [String: Reminder] = [:]
    private(set) var shownList: [String: Reminder] = [:]
    private(set) var addCount = 0
    private(set) var askCount = 0
    var allowed = true
    private let clock: Clock

    init(clock: Clock) { self.clock = clock }

    func setAllowed(_ value: Bool) { allowed = value }

    /// Shows whatever has come due.
    func tick() {
        for reminder in waitingList.values where reminder.fireAt <= clock.now {
            waitingList[reminder.eventID] = nil
            shownList[reminder.eventID] = reminder
        }
    }

    func dismissAll() { shownList = [:] }

    func allow() -> Bool {
        askCount += 1
        return allowed
    }

    func waiting() -> [Reminder] { Array(waitingList.values) }
    func shown() -> [Reminder] { Array(shownList.values) }

    func add(_ reminder: Reminder) async {
        // Gives an overlapping call the chance to interleave.
        await Task.yield()
        addCount += 1
        waitingList[reminder.eventID] = reminder
        tick()
    }

    func removeWaiting(_ eventIDs: [String]) { for id in eventIDs { waitingList[id] = nil } }
    func removeShown(_ eventIDs: [String]) { for id in eventIDs { shownList[id] = nil } }
}

final class Clock: Sendable {
    private let time: Mutex<Date>
    init(_ date: Date) { time = Mutex(date) }
    var now: Date {
        get { time.withLock { $0 } }
        set { time.withLock { $0 = newValue } }
    }
}

let newYork = TimeZone(identifier: "America/New_York")!
let losAngeles = TimeZone(identifier: "America/Los_Angeles")!

func calendar(_ zone: TimeZone) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    return calendar
}

func time(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 12, in zone: TimeZone = newYork) -> Date {
    calendar(zone).date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
}

let jared = SourceEvent.Person(name: "Me", email: "me@example.com", isMe: true)
let alex = SourceEvent.Person(name: "Alex Kim", email: "alex@example.com")

func meeting(
    _ id: String, _ start: Date, minutes: Double = 30, calendar: String = "calendar-personal",
    people: [SourceEvent.Person] = [jared, alex]
) -> SourceEvent {
    SourceEvent(
        serverID: id, calendarID: calendar, title: id, startsAt: start,
        endsAt: start.addingTimeInterval(minutes * 60), organizer: jared, people: people)
}

func repeating(_ id: String, _ start: Date, original: Date? = nil) -> SourceEvent {
    var event = meeting(id, start)
    event.isRepeating = true
    event.originalStart = original ?? start
    return event
}

let watched = EventFilter(calendarIDs: ["calendar-personal", "calendar-interviews"])
let monday = calendar(newYork).wholeDay(time(21, 12))
let week = time(21, 0)..<time(28, 0)

func reader(_ source: FakeSource) -> GoogleCalendarReader {
    GoogleCalendarReader(source: source, center: FakeCenter(clock: Clock(time(21, 9))))
}
