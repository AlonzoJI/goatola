import Foundation
import GoatolaKit

/// What one day of the calendar can look like, including the reasons it can be empty.
public enum CalendarDay: Sendable, Hashable {
    case notSetUp
    case signedOut
    case expired
    /// No calendar is chosen, or the chosen ones are gone from the Google account.
    case nothingWatched
    case noMeetings
    case meetings([CalendarEvent])

    public var message: String {
        switch self {
        case .notSetUp: "Google Calendar is not set up yet. Enter your client ID and secret in Settings."
        case .signedOut: "Google Calendar is not connected. Connect it in Settings."
        case .expired: "Google ended the sign-in. Connect again in Settings."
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
        case .notSetUp: return .notSetUp
        case .signedOut: return .signedOut
        case .expired: return .expired
        case .allowed: break
        }
        do {
            guard try await calendars().contains(where: { filter.calendarIDs.contains($0.id) }) else {
                return .nothingWatched
            }
            let events = try await events(in: calendar.wholeDay(date), filter)
            return events.isEmpty ? .noMeetings : .meetings(events)
        } catch GoogleCalendarError.expired {
            // Google only says so when it is asked.
            return .expired
        }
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
