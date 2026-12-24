import GoatolaKit
import GoatolaLook
import SwiftUI

/// The only buttons that start a recording, apart from a reminder's.
struct RecordButtons: View {
    var now = Date.now
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let event = app.calendar.next(now), event.isSoon(now) {
                Button("Record \(event.title)") { Task { await app.record(event) } }
                    .buttonStyle(.look(.main, size: .regular)).lineLimit(1)
            }
            HStack(spacing: 8) {
                Button("Record a new meeting") { Task { await app.record() } }
                Button("Record only the mic") { Task { await app.record(sources: [.mic]) } }
                    .help("For lectures and talks in the room")
            }
            .buttonStyle(.look(.quiet, size: .regular))
        }
        .disabled(app.isStarting || app.recording != nil)
    }
}

extension CalendarEvent {
    /// Going on, or starting within 15 minutes.
    func isSoon(_ now: Date) -> Bool { startsAt.timeIntervalSince(now) <= 900 && endsAt > now }

    func when(_ now: Date) -> String {
        if startsAt <= now { return "Happening now." }
        let time = startsAt.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDate(startsAt, inSameDayAs: now) { return "Next, at \(time)." }
        return "\(startsAt.formatted(.dateTime.weekday(.wide))) at \(time)."
    }
}
