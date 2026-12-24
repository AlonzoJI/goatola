import Foundation
import GoatolaKit
import Testing

@testable import GoatolaCalendar

@Suite struct ReaderTests {
    @Test func movedEventKeepsItsID() async throws {
        let source = FakeSource([meeting("a", time(21, 10))])
        var updates = reader(source).watchEvents(in: week, watched).makeAsyncIterator()
        let before = try #require(try await updates.next()?.first)
        await source.set([meeting("a", time(22, 15))])
        let after = try #require(try await updates.next()?.first)
        #expect(after.id == before.id)
        #expect(after.startsAt == time(22, 15))
    }

    @Test func cancelledEventGoesAway() async throws {
        let source = FakeSource([meeting("a", time(21, 10)), meeting("b", time(21, 11))])
        var updates = reader(source).watchEvents(in: monday, watched).makeAsyncIterator()
        #expect(try await updates.next()?.map(\.id) == ["a", "b"])
        var cancelled = meeting("a", time(21, 10))
        cancelled.isCancelled = true
        await source.set([cancelled, meeting("b", time(21, 11))])
        #expect(try await updates.next()?.map(\.id) == ["b"])
        await source.set([])
        #expect(try await updates.next() == [])
    }

    @Test func skipsAllDayDeclinedAndSoloUnlessTurnedOn() async {
        var allDay = meeting("all-day", time(21, 0), minutes: 24 * 60)
        allDay.isAllDay = true
        var me = jared
        me.hasDeclined = true
        let declined = meeting("declined", time(21, 9), people: [me, alex])
        let solo = meeting("solo", time(21, 10), people: [jared])
        let reader = reader(FakeSource([allDay, declined, solo, meeting("kept", time(21, 11))]))

        #expect(await reader.events(in: monday, watched).map(\.id) == ["kept"])
        var filter = watched
        filter.includeAllDay = true
        #expect(await reader.events(in: monday, filter).map(\.id) == ["all-day", "kept"])
        filter = watched
        filter.includeDeclined = true
        #expect(await reader.events(in: monday, filter).map(\.id) == ["declined", "kept"])
        filter = watched
        filter.includeWithoutGuests = true
        #expect(await reader.events(in: monday, filter).map(\.id) == ["solo", "kept"])
    }

    @Test func aGuestDecliningIsNotJaredDeclining() async {
        var guest = alex
        guest.hasDeclined = true
        let events = await reader(FakeSource([meeting("a", time(21, 10), people: [jared, guest])]))
            .events(in: monday, watched)
        #expect(events.map(\.isDeclined) == [false])
    }

    @Test func readsOnlyChosenCalendars() async {
        let source = FakeSource([
            meeting("a", time(21, 10)), meeting("b", time(21, 11), calendar: "calendar-classes"),
        ])
        #expect(await reader(source).events(in: monday, watched).map(\.id) == ["a"])
        #expect(await reader(source).events(in: monday, EventFilter(calendarIDs: [])).isEmpty)
    }

    @Test func leavesOutEventsThatStartedBeforeTheRange() async {
        let source = FakeSource([meeting("late", time(20, 23, 30), minutes: 90)])
        #expect(await reader(source).events(in: monday, watched).isEmpty)
    }

    // MARK: Repeating events

    @Test func movingOneOccurrenceKeepsItsIDAndSeries() async {
        let source = FakeSource([repeating("weekly", time(21, 10)), repeating("weekly", time(22, 10))])
        let before = await reader(source).events(in: week, watched)
        #expect(Set(before.map(\.id)).count == 2)
        #expect(before.map(\.seriesID) == ["weekly", "weekly"])

        await source.set([
            repeating("weekly", time(21, 10)),
            repeating("weekly/RID=803574000", time(23, 16), original: time(22, 10)),
        ])
        let after = await reader(source).events(in: week, watched)
        #expect(after.map(\.id) == before.map(\.id))
        #expect(after.map(\.seriesID) == ["weekly", "weekly"])
        #expect(after[1].startsAt == time(23, 16))
    }

    @Test func seriesSurvivesChangingThisAndFollowing() {
        #expect(SourceEvent.seriesID("abc_R20261221T150000@google.com") == "abc@google.com")
        #expect(SourceEvent.seriesID("abc_R20261221@google.com/RID=1") == "abc@google.com")
        #expect(SourceEvent.seriesID("abc_Rest@google.com") == "abc_Rest@google.com")
    }

    @Test func repeatingEventRemembersFolderAndTemplate() async throws {
        let store = FakeMeetingStore()
        let old = Meeting(
            title: "Weekly", startedAt: time(14, 10), folderID: "folder", templateID: "lecture", seriesID: "weekly",
            status: .finished)
        await store.save(old, guests: nil)
        let events = await reader(
            FakeSource([repeating("weekly", time(21, 10)), meeting("once", time(21, 12))])
        ).events(in: monday, watched)
        #expect(try await store.lastChoice(for: events[0]) == LastChoice(folderID: "folder", templateID: "lecture"))
        #expect(try await store.lastChoice(for: events[1]) == nil)
    }

    // MARK: Time zones and overlaps

    @Test func timeZoneChangeKeepsIDsAndMovesTheDay() async {
        let event = repeating("late", time(21, 23, 30, in: losAngeles))
        let there = event.calendarEvent(myEmails: [], timeZone: losAngeles)
        let here = event.calendarEvent(myEmails: [], timeZone: newYork)
        #expect(there == here)

        let source = FakeSource([event])
        let west = calendar(losAngeles).wholeDay(time(21, 12))
        #expect(await reader(source).events(in: west, watched).count == 1)
        #expect(await reader(source).events(in: monday, watched).isEmpty)
    }

    @Test func allDayOccurrenceKeepsItsIDInAnotherTimeZone() {
        func holiday(_ zone: TimeZone) -> SourceEvent {
            var event = repeating("holiday", time(21, 0, in: zone))
            event.isAllDay = true
            return event
        }
        let ids = [newYork, losAngeles].map { holiday($0).calendarEvent(myEmails: [], timeZone: $0)?.id }
        #expect(ids[0] == ids[1])
        #expect(ids[0] == "holiday/2026-12-21")
    }

    @Test func dayIs23HoursWhenClocksChange() {
        let day = calendar(newYork).wholeDay(time(8, 12, month: 3))
        #expect(day.upperBound.timeIntervalSince(day.lowerBound) == 23 * 3600)
    }

    @Test func twoMeetingsAtOnceBothShow() async {
        let source = FakeSource([meeting("b", time(21, 10)), meeting("a", time(21, 10))])
        #expect(await reader(source).events(in: monday, watched).map(\.id) == ["a", "b"])
    }

    @Test func oneMeetingOnTwoCalendarsShowsOnce() async {
        var me = jared
        me.hasDeclined = true
        let source = FakeSource([
            meeting("a", time(21, 10), people: [me, alex]),
            meeting("a", time(21, 10), calendar: "calendar-interviews"),
        ])
        let events = await reader(source).events(in: monday, watched)
        #expect(events.map(\.calendarID) == ["calendar-interviews"])
    }

    // MARK: Guests

    @Test func guestsLeaveOutJaredRoomsAndCalendars() async {
        var unmarked = jared
        unmarked.isMe = false
        unmarked.email = "Me@Example.com"
        let room = SourceEvent.Person(name: "Room 4", email: "room@example.com", isRoom: true)
        let bare = SourceEvent.Person(name: "sam@example.com", email: "sam@example.com")
        var shared = meeting("shared", time(21, 11), people: [unmarked, room, bare, alex, alex])
        shared.organizer = .init(name: "Interviews", email: "x@group.calendar.google.com")
        var invited = meeting("invited", time(21, 12), people: [jared])
        invited.organizer = alex
        let source = FakeSource([meeting("mine", time(21, 10)), shared, invited])
        let events = await reader(source).events(in: monday, watched)
        let guest = Guest(name: "Alex Kim", email: "alex@example.com")
        #expect(events.map(\.guests) == [[guest], [Guest(name: nil, email: "sam@example.com"), guest], [guest]])
    }

    @Test func readsAddressesFromParticipantLinks() throws {
        let link = try #require(URL(string: "mailto:a%2Bb@example.com"))
        #expect(SourceEvent.Person.email(from: link) == "a+b@example.com")
        let other = try #require(URL(string: "https://example.com/principal"))
        #expect(SourceEvent.Person.email(from: other) == nil)
    }

    // MARK: Access

    @Test func accessStates() async throws {
        let iCloud = CalendarAccount(name: "iCloud", kind: .calDAV, calendars: Sample.calendars)
        #expect(await reader(FakeSource(state: .notAsked)).access() == .notAsked)
        #expect(await reader(FakeSource(state: .denied)).access() == .denied)
        #expect(await reader(FakeSource(accounts: [iCloud])).access() == .noAccount)
        #expect(await reader(FakeSource()).access() == .allowed)

        #expect(try await reader(FakeSource(state: .notAsked)).requestAccess() == .allowed)
        let refused = FakeSource(state: .notAsked)
        await refused.setAnswer(.denied)
        #expect(try await reader(refused).requestAccess() == .denied)
    }

    @Test func eachEmptyDaySaysWhy() async throws {
        let noon = time(21, 12)
        func day(_ source: FakeSource, _ filter: EventFilter = watched) async throws -> CalendarDay {
            try await reader(source).day(noon, filter, in: calendar(newYork))
        }
        #expect(try await day(FakeSource(state: .notAsked)) == .notAsked)
        #expect(try await day(FakeSource(state: .denied)) == .noAccess)
        #expect(try await day(FakeSource(accounts: [])) == .noAccount)
        #expect(try await day(FakeSource(), EventFilter(calendarIDs: ["gone"])) == .nothingWatched)
        #expect(try await day(FakeSource()) == .noMeetings)
        guard case .meetings(let events) = try await day(FakeSource([meeting("a", noon)])) else {
            Issue.record("Expected a meeting")
            return
        }
        #expect(events.map(\.id) == ["a"])
    }

    @Test func calendarsWithTheSameNameShowTheirAccount() async {
        let accounts = [
            CalendarAccount(name: "Google", kind: .calDAV, calendars: [.init(id: "1", name: "Home")]),
            CalendarAccount(
                name: "iCloud", kind: .calDAV, calendars: [.init(id: "2", name: "Home"), .init(id: "3", name: "Classes")]),
        ]
        let names = await reader(FakeSource(accounts: accounts)).calendars().map(\.name)
        #expect(names == ["Classes", "Home (Google)", "Home (iCloud)"])
    }
}
