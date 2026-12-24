import Foundation
import GoatolaKit

extension SourceEvent {
    /// Nil when the event was cancelled.
    /// `timeZone` is the Mac's own, which is the zone all-day events arrive in.
    func calendarEvent(myEmails: Set<String>, timeZone: TimeZone = .current) -> CalendarEvent? {
        guard !isCancelled else { return nil }
        let series = Self.seriesID(serverID)
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return CalendarEvent(
            id: isRepeating ? "\(series)/\(occurrenceKey(timeZone))" : serverID,
            seriesID: isRepeating ? series : nil,
            calendarID: calendarID,
            title: trimmedTitle.isEmpty ? "Untitled event" : trimmedTitle,
            startsAt: startsAt,
            endsAt: endsAt,
            guests: guests(myEmails: myEmails),
            isAllDay: isAllDay,
            isDeclined: people.contains { $0.hasDeclined && $0.isJared(myEmails) })
    }

    /// Changing one occurrence adds "/RID=" and a number. Choosing "This and following events" in
    /// Google adds "_R" and a date. Both still belong to the series Jared knows.
    static func seriesID(_ serverID: String) -> String {
        serverID
            .replacing(/\/RID=.*$/, with: "")
            .replacing(/_R\d{8}(T\d{6}Z?)?(?=@google\.com$)/, with: "")
    }

    /// An all-day event has a day and no moment, so its key must survive a change of time zone.
    private func occurrenceKey(_ timeZone: TimeZone) -> String {
        let start = originalStart ?? startsAt
        guard isAllDay else { return String(Int(start.timeIntervalSince1970)) }
        return start.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
    }

    private func guests(myEmails: Set<String>) -> [Guest] {
        var seen: Set<String> = []
        return (people + [organizer].compactMap(\.self)).compactMap { person in
            guard !person.isJared(myEmails), !person.isRoom, !person.isCalendar else { return nil }
            guard let key = person.email?.lowercased() ?? person.name, seen.insert(key).inserted else { return nil }
            // Google repeats the address as the name when it does not know the name.
            let name = person.name.flatMap { $0.isEmpty || $0.lowercased() == person.email?.lowercased() ? nil : $0 }
            return Guest(name: name, email: person.email)
        }
    }
}

extension SourceEvent.Person {
    func isJared(_ myEmails: Set<String>) -> Bool {
        isMe || email.map { myEmails.contains($0.lowercased()) } == true
    }

    /// Google lists a shared calendar as the organizer and a meeting room as a guest.
    fileprivate var isCalendar: Bool {
        guard let email = email?.lowercased() else { return false }
        return email.hasSuffix("calendar.google.com")
    }
}

extension [SourceEvent] {
    /// EventKit only marks Jared on calendars it knows are his. His address from those events
    /// also finds him on shared calendars.
    var myEmails: Set<String> {
        Set(flatMap { $0.people + [$0.organizer].compactMap(\.self) }
            .filter(\.isMe).compactMap { $0.email?.lowercased() })
    }

    /// Ordered by start time, with one entry for a meeting that sits on two calendars.
    func calendarEvents(in dates: Range<Date>, _ filter: EventFilter, timeZone: TimeZone = .current) -> [CalendarEvent] {
        let mine = myEmails
        var seen: Set<String> = []
        return compactMap { $0.calendarEvent(myEmails: mine, timeZone: timeZone) }
            .filter { dates.contains($0.startsAt) && filter.allows($0) }
            .sorted { ($0.startsAt, $0.title, $0.id, $0.calendarID) < ($1.startsAt, $1.title, $1.id, $1.calendarID) }
            .filter { seen.insert($0.id).inserted }
    }
}
