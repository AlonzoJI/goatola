import AppKit
import GoatolaCalendar
import GoatolaKit
import GoatolaStore

/// A test tool that prints today's events. macOS only shows notifications from a real app, so it runs as one.
/// It uses the sign-in from Goatola's Settings and never starts one itself.
@main
enum Main {
    static let usage = """
        usage: goatola-calendar [--watch | --status | --test-reminder]

          (nothing)        print today's events and why Goatola would skip any of them
          --watch          print them again after each change, until Control-C
          --status         print whether Google Calendar is connected
          --test-reminder  show a reminder for a pretend meeting and wait for Record
        """

    @MainActor
    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard arguments.count < 2, ["", "--watch", "--status", "--test-reminder"].contains(arguments.first ?? "") else {
            print(usage)
            // The open command reports an error when an app quits before it starts to wait.
            Thread.sleep(forTimeInterval: 0.5)
            exit(2)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let reader = GoogleCalendarReader(signIn: GoogleSignIn(secrets: KeychainKeyStore()))
        Task {
            do {
                switch arguments.first {
                case "--status": print(await status(reader))
                case "--test-reminder": try await testReminder(reader)
                case "--watch": try await printEvents(reader, watch: true)
                default: try await printEvents(reader, watch: false)
                }
                exit(0)
            } catch ReminderError.notAllowed {
                print("Notifications are turned off. Turn them on in System Settings, under Notifications.")
            } catch {
                print(error.localizedDescription)
            }
            exit(1)
        }
        app.run()
    }

    static func status(_ reader: GoogleCalendarReader) async -> String {
        switch await reader.access() {
        case .notSetUp: CalendarDay.notSetUp.message
        case .signedOut: CalendarDay.signedOut.message
        case .expired: CalendarDay.expired.message
        case .allowed: "Google Calendar is connected."
        }
    }

    @MainActor
    static func printEvents(_ reader: GoogleCalendarReader, watch: Bool) async throws {
        NSApplication.shared.activate()
        guard await reader.access() == .allowed else { return print(await status(reader)) }
        let calendars = try await reader.calendars()
        let names = Dictionary(uniqueKeysWithValues: calendars.map { ($0.id, $0.name) })
        print("Calendars: \(calendars.map(\.name).joined(separator: ", "))")
        let everything = EventFilter(
            calendarIDs: Set(names.keys), includeAllDay: true, includeDeclined: true, includeWithoutGuests: true)
        let usual = EventFilter(calendarIDs: everything.calendarIDs)
        for try await events in reader.watchEvents(in: Calendar.current.wholeDay(Date()), everything) {
            print("\nToday at \(Date().formatted(date: .omitted, time: .standard))")
            if events.isEmpty { print("  \(CalendarDay.noMeetings.message)") }
            for event in events { print("  " + line(event, calendar: names[event.calendarID] ?? "", usual)) }
            if !watch { return }
        }
    }

    static func line(_ event: CalendarEvent, calendar: String, _ usual: EventFilter) -> String {
        let time = event.isAllDay ? "All day" : event.startsAt.formatted(date: .omitted, time: .shortened)
        var details = [calendar, event.guests.count == 1 ? "1 guest" : "\(event.guests.count) guests"]
        if event.seriesID != nil { details.append("repeats") }
        if !usual.allows(event) {
            let reason = event.isAllDay ? "all day" : event.isDeclined ? "declined" : "no other guests"
            details.append("skipped, \(reason)")
        }
        return "\(time)  \(event.title)  (\(details.joined(separator: ", ")))"
    }

    @MainActor
    static func testReminder(_ reader: GoogleCalendarReader) async throws {
        NSApplication.shared.activate()
        let start = Date().addingTimeInterval(70)
        let event = CalendarEvent(
            id: "test-reminder", calendarID: "test", title: "Pretend meeting", startsAt: start,
            endsAt: start.addingTimeInterval(120))
        try await reader.scheduleReminders(for: [event])
        print("A reminder will show in about 10 seconds. Press Record on it.")
        let giveUp = Task {
            try await Task.sleep(for: .seconds(90))
            print("Record was not pressed.")
            exit(1)
        }
        for await _ in reader.recordTaps() {
            giveUp.cancel()
            return print("Record was pressed. This tool records nothing.")
        }
    }
}
