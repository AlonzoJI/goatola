import GoatolaKit
import GoatolaLook
import SwiftUI

/// The calendars Goatola can read, with a checkbox for each one to watch.
struct CalendarChooser: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.connection.access == .allowed, !app.connection.calendars.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Calendars to watch").textStyle(.label).foregroundStyle(.look(.ink))
                ForEach(app.connection.calendars) { calendar in
                    Toggle(isOn: isWatched(calendar)) { Text(calendar.name).textStyle(.control) }
                        .toggleStyle(.lookCheckbox())
                }
            }
        }
    }

    private func isWatched(_ calendar: WatchedCalendar) -> Binding<Bool> {
        Binding {
            app.calendar.watched.contains { $0.id == calendar.id }
        } set: { isOn in
            let ids = Set(app.calendar.watched.map(\.id))
            let new = isOn ? ids.union([calendar.id]) : ids.subtracting([calendar.id])
            Task { await app.calendar.setWatched(app.connection.calendars.filter { new.contains($0.id) }) }
        }
    }
}
