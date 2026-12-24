import Foundation
import GoatolaCalendar
import GoatolaKit
import Observation

/// The next week of meetings, kept up to date, with a reminder for each one.
@MainActor @Observable
final class CalendarWatch {
    private(set) var access: CalendarAccess?
    private(set) var watched: [WatchedCalendar] = []
    /// Ordered by start time. The last ones stay when the connection is lost.
    private(set) var events: [CalendarEvent] = []
    private(set) var hasRead = false
    private(set) var problem: String?
    /// Set when macOS does not let Goatola send reminders.
    private(set) var reminderProblem: String?

    private let services: Services
    private let settings: AppSettings
    private var task: Task<Void, Never>?

    init(services: Services, settings: AppSettings) {
        self.services = services
        self.settings = settings
    }

    /// Call after anything that changes which events count.
    func restart() {
        task?.cancel()
        task = Task { await run() }
    }

    func setWatched(_ calendars: [WatchedCalendar]) async {
        // Set at once, so a second click builds on the first.
        let before = watched
        watched = calendars
        do {
            try await services.store.setWatchedCalendars(calendars)
            restart()
        } catch {
            watched = before
            problem = "Your choice of calendars could not be saved. Try again."
        }
    }

    func today(_ now: Date) -> [CalendarEvent] {
        let day = Calendar.current.wholeDay(now)
        return events.filter { $0.startsAt < day.upperBound && $0.endsAt > day.lowerBound }
    }

    /// The meeting happening now, or the one after that.
    func next(_ now: Date) -> CalendarEvent? { events.first { !$0.isAllDay && $0.endsAt > now } }

    /// What Today can say when there is no meeting to show.
    func day(_ now: Date) -> CalendarDay? {
        switch access {
        case nil: return nil
        case .notSetUp: return .notSetUp
        case .signedOut: return .signedOut
        case .expired: return .expired
        case .allowed: break
        }
        if watched.isEmpty { return .nothingWatched }
        guard hasRead else { return nil }
        let today = today(now)
        return today.isEmpty ? .noMeetings : .meetings(today)
    }

    /// Looks up one event by asking Google, for a Record press that came before the first read.
    func find(_ eventID: String) async -> CalendarEvent? {
        if let event = events.first(where: { $0.id == eventID }) { return event }
        guard let watched = try? await services.store.watchedCalendars() else { return nil }
        let found = try? await services.calendar.events(
            in: Date.now.addingTimeInterval(-86_400)..<Date.now.addingTimeInterval(86_400),
            settings.eventFilter(watching: watched))
        return found?.first { $0.id == eventID }
    }

    private func run() async {
        var wait = 30.0
        while !Task.isCancelled {
            let access = await services.calendar.access()
            let watched = (try? await services.store.watchedCalendars()) ?? []
            if Task.isCancelled { return }
            self.access = access
            self.watched = watched
            // Google ending the sign-in does not cancel today's meetings, so those reminders stay.
            if access == .expired { return }
            guard access == .allowed, !watched.isEmpty else {
                events = []
                hasRead = false
                problem = nil
                await remind([])
                return
            }
            do {
                for try await events in services.calendar.watchEvents(in: week(), settings.eventFilter(watching: watched)) {
                    if Task.isCancelled { return }
                    self.events = events
                    hasRead = true
                    problem = nil
                    wait = 30
                    await remind(events)
                }
            } catch {
                if Task.isCancelled { return }
                problem = error.localizedDescription
                self.access = await services.calendar.access()
                if self.access == .expired { return }
            }
            try? await Task.sleep(for: .seconds(wait))
            wait = min(wait * 2, 600)
        }
    }

    private func week() -> Range<Date> {
        let today = Calendar.current.wholeDay(.now)
        return today.lowerBound..<(Calendar.current.date(byAdding: .day, value: 7, to: today.lowerBound) ?? today.upperBound)
    }

    private func remind(_ events: [CalendarEvent]) async {
        do {
            try await services.calendar.scheduleReminders(for: events)
            reminderProblem = nil
        } catch {
            reminderProblem = "Goatola can’t remind you about meetings. Turn on its notifications in System Settings."
        }
    }
}
