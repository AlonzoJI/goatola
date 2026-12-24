import Foundation
import GoatolaKit
import Testing
import UserNotifications

@testable import GoatolaCalendar

@Suite struct ReminderTests {
    let clock = Clock(time(21, 9))
    let center: FakeCenter
    let reader: GoogleCalendarReader

    init() {
        let clock = clock
        center = FakeCenter(clock: clock)
        reader = GoogleCalendarReader(source: FakeSource(), center: center, now: { clock.now })
    }

    private func event(_ id: String, _ start: Date, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(
            id: id, calendarID: "c", title: id, startsAt: start, endsAt: start.addingTimeInterval(1800),
            isAllDay: allDay)
    }

    private func fireTimes() async -> [String: Date] { await center.waitingList.mapValues(\.fireAt) }

    @Test func remindsOneMinuteBefore() async throws {
        try await reader.scheduleReminders(for: [event("a", time(21, 10)), event("past", time(21, 8))])
        #expect(await fireTimes() == ["a": time(21, 9, 59)])
    }

    @Test func movedAndCancelledEventsMoveAndDropTheirReminders() async throws {
        try await reader.scheduleReminders(for: [event("a", time(21, 10)), event("b", time(21, 11))])
        try await reader.scheduleReminders(for: [event("a", time(21, 14))])
        #expect(await fireTimes() == ["a": time(21, 13, 59)])
        try await reader.scheduleReminders(for: [])
        #expect(await fireTimes().isEmpty)
    }

    @Test func twoMeetingsAtOnceGetTwoReminders() async throws {
        try await reader.scheduleReminders(for: [event("a", time(21, 10)), event("b", time(21, 10))])
        #expect(await fireTimes() == ["a": time(21, 9, 59), "b": time(21, 9, 59)])
    }

    @Test func allDayEventsGetNone() async throws {
        try await reader.scheduleReminders(for: [event("a", time(22, 0), allDay: true)])
        #expect(await center.addCount == 0)
        #expect(await center.askCount == 0)
    }

    @Test func doesNotRemindTwiceInTheLastMinute() async throws {
        let meeting = event("a", time(21, 10))
        try await reader.scheduleReminders(for: [meeting])
        clock.now = time(21, 9, 59).addingTimeInterval(20)
        await center.tick()
        await center.dismissAll()
        try await reader.scheduleReminders(for: [meeting])
        #expect(await center.addCount == 1)
    }

    @Test func meetingAddedInTheLastMinuteRemindsNow() async throws {
        clock.now = time(21, 9, 59).addingTimeInterval(20)
        try await reader.scheduleReminders(for: [event("a", time(21, 10))])
        #expect(await center.shownList.keys.sorted() == ["a"])
    }

    @Test func shownReminderIsTakenDownWhenTheMeetingMovesButNotWhenItBegins() async throws {
        try await reader.scheduleReminders(for: [event("a", time(21, 10)), event("b", time(21, 10))])
        clock.now = time(21, 9, 59)
        await center.tick()
        try await reader.scheduleReminders(for: [event("a", time(21, 15)), event("b", time(21, 10))])
        #expect(await center.shownList.keys.sorted() == ["b"])
        #expect(await fireTimes() == ["a": time(21, 14, 59)])

        clock.now = time(21, 10, 5)
        try await reader.scheduleReminders(for: [event("a", time(21, 15))])
        #expect(await center.shownList.keys.sorted() == ["b"])
        clock.now = time(21, 10, 30)
        try await reader.scheduleReminders(for: [event("a", time(21, 15))])
        #expect(await center.shownList.isEmpty)
    }

    @Test func refusedNotificationsStillClearOldReminders() async throws {
        try await reader.scheduleReminders(for: [event("a", time(21, 10))])
        await center.setAllowed(false)
        await #expect(throws: ReminderError.notAllowed) {
            try await reader.scheduleReminders(for: [event("a", time(21, 11))])
        }
        #expect(await fireTimes().isEmpty)
    }

    @Test func overlappingCallsEndWithTheNewestList() async throws {
        let first = Task { try await reader.scheduleReminders(for: (0..<20).map { event("old\($0)", time(21, 10)) }) }
        while await center.addCount == 0 { await Task.yield() }
        try await reader.scheduleReminders(for: [event("new", time(21, 12))])
        try await first.value
        #expect(await fireTimes().keys.sorted() == ["new"])
    }

    // MARK: macOS notifications

    @Test func notificationFiresAtTheSameMomentInAnyTimeZone() throws {
        let start = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 + 7200).rounded())
        let reminder = Reminder(event("a", start))
        let request = MacReminderCenter.request(for: reminder, now: Date())
        let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
        #expect(trigger.dateComponents.timeZone == .gmt)
        #expect(trigger.nextTriggerDate() == reminder.fireAt)
        #expect(MacReminderCenter.reminder(from: request) == reminder)
    }

    @Test func onlyTheRecordButtonCounts() {
        let request = MacReminderCenter.request(for: Reminder(event("a", time(21, 10))), now: time(21, 9))
        #expect(MacReminderCenter.recordedEvent(action: MacReminderCenter.recordAction, request: request) == "a")
        #expect(MacReminderCenter.recordedEvent(action: UNNotificationDefaultActionIdentifier, request: request) == nil)
        #expect(MacReminderCenter.recordedEvent(action: UNNotificationDismissActionIdentifier, request: request) == nil)
        #expect(MacReminderCenter.meetingCategory.actions.map(\.title) == ["Record"])
        #expect(request.content.categoryIdentifier == MacReminderCenter.meetingCategory.identifier)
    }

    @Test func pressBeforeAnyoneListensIsKeptOnce() async {
        let taps = RecordTaps()
        taps.send("early")
        var first = taps.stream().makeAsyncIterator()
        #expect(await first.next() == "early")
        var second = taps.stream().makeAsyncIterator()
        taps.send("later")
        #expect(await first.next() == "later")
        #expect(await second.next() == "later")
    }
}
