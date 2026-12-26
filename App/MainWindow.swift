import GoatolaLook
import SwiftUI

/// Links between pages, the page itself and anything that needs saying on all of them.
struct MainWindow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 24) {
                link("Today", .today)
                link("Library", .library)
                link("Templates", .templates)
                SettingsLink { Text("Settings").textStyle(.navigation).foregroundStyle(.look(.gray)) }
                Spacer()
                if let recording = app.recording, app.page != .live, app.page != .ask(meetingID: recording.id) {
                    Button("Recording \(recording.meeting.title)") { app.page = .live }
                        .buttonStyle(.look(.main, size: .regular)).lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 56).padding(.vertical, 16)
            if let notice = app.notice {
                HStack(spacing: 16) {
                    Text(notice).textStyle(.body)
                    Button("Dismiss") { app.notice = nil }.buttonStyle(.look(.quiet, size: .regular))
                }
                .padding(.horizontal, 56).padding(.bottom, 12)
            }
            page.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(.look(.ink))
        .background(.look(.ground))
        .modifier(AsksBeforeWatching(opener: app.videoOpener))
    }

    @ViewBuilder private var page: some View {
        switch app.page {
        case .setup: SetupScreen()
        case .today: TodayScreen()
        case .library: LibraryScreen()
        case .calendarSetup: CalendarSetupScreen()
        case .templates: TemplatesScreen()
        case .live:
            if let recording = app.recording { LiveScreen(recording: recording).id(recording.id) } else { TodayScreen() }
        case .note(let id): NoteScreen(meetingID: id).id(id)
        case .video(let id): VideoScreen(meetingID: id).id(id)
        case .ask(let id): AskScreen(meetingID: id).id(id)
        }
    }

    private func link(_ name: String, _ page: Page) -> some View {
        Button { app.page = page } label: {
            Text(name).textStyle(.navigation).foregroundStyle(.look(app.page == page ? .ink : .gray))
        }
        .accessibilityAddTraits(app.page == page ? .isSelected : [])
    }
}
