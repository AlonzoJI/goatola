import GoatolaCalendar
import GoatolaLook
import SwiftUI

/// The menu bar item. A plain stand-in that stage 4 replaces.
struct PopoverScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let recording = app.recording {
                TwoToneHeadline("\(recording.meeting.title).", detail: "Recording.", style: .popoverHeadline)
                HStack(spacing: 8) {
                    Button("Stop recording") { Task { await app.stopRecording() } }
                        .buttonStyle(.look(.main, size: .regular)).disabled(recording.isStopping)
                    Button("Show notes") {
                        app.page = .live
                        app.openMainWindow()
                    }
                    .buttonStyle(.look(.quiet, size: .regular))
                }
            } else {
                TimelineView(.everyMinute) { time in
                    VStack(alignment: .leading, spacing: 16) {
                        if let event = app.calendar.next(time.date) {
                            TwoToneHeadline("\(event.title).", detail: event.when(time.date), style: .popoverHeadline)
                        } else if let day = app.calendar.day(time.date) {
                            Text(day.message).textStyle(.body)
                        }
                        RecordButtons(now: time.date)
                    }
                }
            }
            if let notice = app.notice { Text(notice).textStyle(.body) }
            Divider()
            HStack(spacing: 20) {
                Button("Open Goatola") { app.openMainWindow() }
                SettingsLink { Text("Settings") }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.plain).textStyle(.navigation)
        }
        .foregroundStyle(.look(.ink))
        .padding(24)
        .frame(width: 470, alignment: .leading)
        .background(.look(.ground))
    }
}
