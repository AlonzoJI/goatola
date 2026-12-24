import GoatolaLook
import SwiftUI

/// A plain stand-in. Stage 4 replaces it.
struct CalendarSetupScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                TwoToneHeadline("Google Calendar.", detail: "Goatola only reads it. It never changes an event.")
                GoogleCalendarPanel(connection: app.connection)
                CalendarChooser()
                Button("Done") { app.page = app.settings.hasFinishedSetup ? .today : .setup }
                    .buttonStyle(.look(.quiet, size: .regular))
            }
            .padding(56)
            .frame(maxWidth: 760, alignment: .leading)
        }
    }
}
