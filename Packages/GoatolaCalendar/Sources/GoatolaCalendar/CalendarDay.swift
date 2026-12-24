import Foundation
import GoatolaKit

/// What one day of the calendar can look like, including the reasons it can be empty.
public enum CalendarDay: Sendable, Hashable {
    case notAsked
    case noAccess
    case noAccount
    /// No calendar is chosen, or the chosen ones are gone from this Mac.
    case nothingWatched
    case noMeetings
    case meetings([CalendarEvent])

    public var message: String {
        switch self {
        case .notAsked: "Goatola has not asked to read your calendar yet."
        case .noAccess:
            "Goatola cannot read your calendar. Turn it on in System Settings, under Privacy & Security, then Calendars."
        case .noAccount:
            "There is no Google account on this Mac. Add one in System Settings, under Internet Accounts, and turn on Calendars."
        case .nothingWatched: "Goatola is not watching any calendars. Choose at least one."
        case .noMeetings: "No meetings today."
        case .meetings(let events): events.count == 1 ? "1 meeting today." : "\(events.count) meetings today."
        }
    }
}

extension CalendarReader {
    public func day(
        _ date: Date, _ filter: EventFilter, in calendar: Calendar = .current
    ) async throws -> CalendarDay {
        switch await access() {
        case .notAsked: return .notAsked
        case .denied: return .noAccess
        case .noAccount: return .noAccount
        case .allowed: break
        }
        guard try await calendars().contains(where: { filter.calendarIDs.contains($0.id) }) else {
            return .nothingWatched
        }
        let events = try await events(in: calendar.wholeDay(date), filter)
        return events.isEmpty ? .noMeetings : .meetings(events)
    }
}

extension Calendar {
    /// Midnight to midnight, which is 23 or 25 hours when the clocks change.
    public func wholeDay(_ date: Date) -> Range<Date> {
        let start = startOfDay(for: date)
        guard let end = self.date(byAdding: .day, value: 1, to: start) else { return start..<start }
        return start..<end
    }
}

extension MeetingStore {
    /// The folder and template from the last time this repeating event was recorded.
    /// Nil for an event that does not repeat or was never recorded.
    public func lastChoice(for event: CalendarEvent) async throws -> LastChoice? {
        guard let seriesID = event.seriesID else { return nil }
        return try await lastChoice(seriesID: seriesID)
    }
}
