import Foundation
import GoatolaCalendar
import GoatolaKit
import GoatolaLook

/// The one sentence on Today and in the menu bar, and what can be done about it.
struct TodaySentence: Equatable {
    enum Action: Equatable {
        case showRecording
        case openCutOff(Meeting)
        case record(CalendarEvent)
        case recordAnything
        /// Goes to calendar setup.
        case fixCalendar(button: String)
    }

    var fact: String
    var detail: String?
    var action: Action
    /// The event the sentence is about, drawn in marigold on the day line.
    var eventID: String?

    init(_ fact: String, _ detail: String?, _ action: Action, eventID: String? = nil) {
        self.fact = fact
        self.detail = detail
        self.action = action
        self.eventID = eventID
    }
}

extension TodaySentence {
    @MainActor
    init(_ app: AppModel, now: Date, recorded: Set<String>) {
        if let recording = app.recording {
            let meeting = recording.meeting
            let title = Self.short(meeting.title)
            self.init(
                recording.isPaused ? "\(title) is paused." : "Recording \(title).",
                "Started at \(meeting.startedAt.clockTime).", .showRecording, eventID: meeting.calendarEventID)
        } else if let meeting = app.cutOff.first {
            self.init(
                "Goatola closed while recording \(Self.short(meeting.title)).", "What it heard is saved.",
                .openCutOff(meeting))
        } else {
            self.init(
                day: app.calendar.day(now), events: app.calendar.events, problem: app.calendar.problem, now: now,
                recorded: recorded)
        }
    }

    /// - Parameter recorded: Events that already have a finished recording, which are never next.
    init(
        day: CalendarDay?, events: [CalendarEvent], problem: String?, now: Date, recorded: Set<String>,
        calendar: Calendar = .current
    ) {
        let next = events.first { !$0.isAllDay && $0.endsAt > now && !recorded.contains($0.id) }
        if let next, next.startsAt <= now || calendar.isDate(next.startsAt, inSameDayAs: now) {
            self.init(
                "\(Self.short(next.title)) \(Self.start(of: next, now))", Self.ready(next),
                next.isSoon(now) ? .record(next) : .recordAnything, eventID: next.id)
            return
        }
        switch day {
        case .notSetUp, .signedOut:
            self.init(
                "Google Calendar is not connected.", "Connect it to see your next meeting here.",
                .fixCalendar(button: "Connect Google Calendar"))
        case .expired:
            self.init(
                "Google ended the sign-in.", "Connect again to see your meetings.", .fixCalendar(button: "Connect again"))
        case .nothingWatched:
            self.init(
                "No calendars are being watched.", "Choose at least one to see your next meeting here.",
                .fixCalendar(button: "Choose calendars"))
        case .noMeetings, .meetings:
            let hadMeetings = events.contains { !$0.isAllDay && calendar.isDate($0.startsAt, inSameDayAs: now) }
            self.init(
                hadMeetings ? "No more meetings today." : "No meetings today.",
                next.map { "\(Self.short($0.title)) is \(Self.day(of: $0, now, calendar)) at \($0.startsAt.clockTime)." },
                .recordAnything)
        case nil:
            self.init(problem == nil ? "Today." : "Your calendar could not be read.", problem, .recordAnything)
        }
    }

    private static func start(of event: CalendarEvent, _ now: Date) -> String {
        let seconds = event.startsAt.timeIntervalSince(now)
        if seconds <= -60 { return "started \(LookFormat.length(minutes: Int(-seconds / 60))) ago." }
        if seconds <= 0 { return "is starting now." }
        let minutes = Int((seconds / 60).rounded(.up))
        return minutes <= 60 ? "starts in \(LookFormat.length(minutes: minutes))." : "starts at \(event.startsAt.clockTime)."
    }

    private static func ready(_ event: CalendarEvent) -> String {
        event.guests.isEmpty
            ? "The title and the template are ready from your calendar."
            : "The title, the guest list and the template are ready from your calendar."
    }

    private static func day(of event: CalendarEvent, _ now: Date, _ calendar: Calendar) -> String {
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
            calendar.isDate(event.startsAt, inSameDayAs: tomorrow)
        {
            return "tomorrow"
        }
        return event.startsAt.formatted(.dateTime.weekday(.wide))
    }

    /// A title can be a whole paragraph. The sentence still has to say when it starts.
    static func short(_ title: String) -> String {
        let title = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard title.count > 60 else { return title }
        let cut = title.prefix(60)
        let words = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return words.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) + "…"
    }
}

extension Date {
    /// 3:45, or 15:45 on a Mac set to 24-hour time.
    var clockTime: String {
        // Asking for no AM or PM turns 3:45 into 03:45, so it is taken out afterwards.
        let time = formatted(.dateTime.hour().minute().attributedStyle)
        let digits = time.runs.filter { $0.dateField != .amPM }.map { String(time[$0.range].characters) }.joined()
        return digits.trimmingCharacters(in: .whitespaces)
    }
}
