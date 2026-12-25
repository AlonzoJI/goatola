import GoatolaKit
import GoatolaLook
import SwiftUI

struct SettingsScreen: View {
    @Environment(AppModel.self) private var app
    @LookScale private var scale
    @State private var width: CGFloat = 1_160
    @State private var sampleKeepDays = RecordingSettings.usualDays
    @State private var sampleOffersToWatch = true

    /// AppSettings has no place for these two yet. Until it does, only the sample can change them.
    private var isSample: Bool {
        #if DEBUG
        app.services.store is FakeMeetingStore
        #else
        false
        #endif
    }
    private var keepDays: Binding<Int>? { isSample ? $sampleKeepDays : nil }
    private var offersToWatch: Binding<Bool>? { isSample ? $sampleOffersToWatch : nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 42) {
                TwoToneHeadline(
                    "Settings.",
                    detail: "Audio stays on this Mac.\nThe transcript and any saved screens go only to the model you pick."
                )
                .frame(maxWidth: 660 * scale, alignment: .leading)
                columns
            }
            .toggleStyle(.lookCheckbox(spacing: 14))
            .padding(EdgeInsets(top: 52, leading: 56, bottom: 40, trailing: 56))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .foregroundStyle(.look(.ink))
        .frame(minWidth: 640, idealWidth: 1_160, minHeight: 480, idealHeight: 757)
        .background(.look(.ground))
        .onChange(of: [app.settings.showsWithoutGuests, app.settings.showsAllDay, app.settings.showsDeclined]) {
            app.calendar.restart()
        }
    }

    private var columns: some View {
        let isWide = width >= 1_000 * scale
        let layout =
            isWide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 72)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 44))
        return layout {
            VStack(alignment: .leading, spacing: 44) {
                section("Who writes your notes") { ModelSettings() }
                section("Google Calendar") { calendar }
            }
            .frame(maxWidth: isWide ? 488 : 640, alignment: .leading)
            .accessibilityElement(children: .contain)
            VStack(alignment: .leading, spacing: 44) {
                section("Obsidian") { obsidian }
                section("Appearance") { appearance }
                section("Screen") { screen }
                RecordingSettings(keepDays: keepDays)
                section("Permissions") { PermissionSettings() }
            }
            .frame(maxWidth: isWide ? 488 : 640, alignment: .leading)
            .accessibilityElement(children: .contain)
        }
    }

    private func section(_ name: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(name).textStyle(.row).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    // MARK: Sections

    private var obsidian: some View {
        @Bindable var settings = app.settings
        return VStack(alignment: .leading, spacing: 18) {
            Toggle(isOn: $settings.savesEveryMeeting) { Text("Save every meeting as a Markdown file").textStyle(.control) }
            Toggle(isOn: $settings.includesTranscript) { Text("Include the transcript").textStyle(.control) }
            HStack(spacing: 18) {
                Button("Choose folder") { if let folder = FolderPicker.pick() { settings.obsidianFolder = folder } }
                    .buttonStyle(.look(.quiet, size: .regular)).fixedSize()
                Text(verbatim: folderWords).textStyle(.detail).foregroundStyle(.look(.gray)).lineLimit(2)
                    .help(settings.obsidianFolder?.path(percentEncoded: false) ?? "")
            }
            if settings.savesEveryMeeting, settings.obsidianFolder == nil {
                Text("Choose a folder first. Nothing is saved until then.").textStyle(.body)
            }
        }
    }

    private var folderWords: String {
        guard let folder = app.settings.obsidianFolder else { return "No folder chosen" }
        return "Saving to " + folder.pathComponents.filter { $0 != "/" }.suffix(2).joined(separator: "/")
    }

    private var appearance: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 28) { appearances }
            VStack(alignment: .leading, spacing: 14) { appearances }
        }
    }

    private var appearances: some View {
        ForEach(Appearance.allCases, id: \.self) { choice in
            RadioButton(isSelected: app.settings.appearance == choice) { app.settings.appearance = choice } label: {
                Text(choice.name).textStyle(.control).fixedSize()
            }
        }
    }

    private var screen: some View {
        Toggle(isOn: offersToWatch ?? .constant(true)) { Text("Offer to watch a window when I record").textStyle(.control) }
            .disabled(offersToWatch == nil)
    }

    private var calendar: some View {
        @Bindable var settings = app.settings
        return VStack(alignment: .leading, spacing: 18) {
            GoogleCalendarPanel(connection: app.connection)
            CalendarChooser()
            Text("Also show").textStyle(.label)
            Toggle(isOn: $settings.showsWithoutGuests) { Text("Events with no other guests").textStyle(.control) }
            Toggle(isOn: $settings.showsAllDay) { Text("All-day events").textStyle(.control) }
            Toggle(isOn: $settings.showsDeclined) { Text("Events you declined").textStyle(.control) }
        }
    }
}
