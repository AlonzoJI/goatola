import GoatolaKit
import GoatolaLook
import SwiftUI

/// A plain stand-in. Stage 4 replaces it.
struct SettingsScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var settings = app.settings
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                TwoToneHeadline(
                    "Settings.", detail: "Audio stays on this Mac. The transcript and any saved screens go only to the model you pick.")
                ModelSettings()
                section("Obsidian") {
                    Toggle(isOn: $settings.savesEveryMeeting) { Text("Save every meeting as a Markdown file").textStyle(.control) }
                    Toggle(isOn: $settings.includesTranscript) { Text("Include the transcript").textStyle(.control) }
                    HStack(spacing: 12) {
                        Button("Choose folder") { if let folder = FolderPicker.pick() { settings.obsidianFolder = folder } }
                            .buttonStyle(.look(.quiet, size: .regular))
                        Text(settings.obsidianFolder.map { "Saving to \($0.lastPathComponent)" } ?? "No folder chosen.")
                            .textStyle(.body).foregroundStyle(.look(.gray))
                    }
                }
                section("Appearance") {
                    HStack(spacing: 24) {
                        ForEach(Appearance.allCases, id: \.self) { choice in
                            RadioButton(isSelected: settings.appearance == choice) {
                                settings.appearance = choice
                            } label: {
                                Text(choice.name).textStyle(.control)
                            }
                        }
                    }
                }
                section("Google Calendar") {
                    GoogleCalendarPanel(connection: app.connection)
                    CalendarChooser()
                    Text("Also show").textStyle(.label)
                    Toggle(isOn: $settings.showsWithoutGuests) { Text("Events with no other guests").textStyle(.control) }
                    Toggle(isOn: $settings.showsAllDay) { Text("All-day events").textStyle(.control) }
                    Toggle(isOn: $settings.showsDeclined) { Text("Events you declined").textStyle(.control) }
                }
                section("Permissions") {
                    Button("Test the mic and sound") {
                        app.page = .setup
                        app.openMainWindow()
                    }
                    .buttonStyle(.look(.quiet, size: .regular))
                }
            }
            .toggleStyle(.lookCheckbox())
            .padding(56)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.look(.ink))
        .frame(width: 760, height: 720)
        .background(.look(.ground))
        .onChange(of: [settings.showsWithoutGuests, settings.showsAllDay, settings.showsDeclined]) {
            app.calendar.restart()
        }
    }

    private func section(_ name: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(name).textStyle(.row).accessibilityAddTraits(.isHeader)
            content()
        }
    }
}
