import GoatolaKit
import GoatolaLook
import SwiftUI

/// Rough notes beside the recording. Everything lives in `Recording`, so closing the window loses nothing.
struct LiveScreen: View {
    @Bindable var recording: Recording
    @Environment(AppModel.self) private var app
    @LookScale private var scale
    @State private var title = ""
    @State private var templates: [Template] = []
    @State private var isShowingDetails = false

    var body: some View {
        GeometryReader { window in
            // Counts room in lines of text, so larger text and a smaller window are treated alike.
            let isShort = window.size.height / scale < 680
            HStack(spacing: 0) {
                notes(isShort: isShort)
                    .padding(EdgeInsets(top: isShort ? 20 : 44, leading: 56, bottom: isShort ? 24 : 36, trailing: 56))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                RecordingPanel(recording: recording, stop: stop)
                    .frame(width: panelWidth(in: window.size.width))
            }
        }
        .foregroundStyle(.look(.ink))
        .background(.look(.ground))
        .task {
            title = recording.meeting.title
            templates = (try? await app.services.store.templates()) ?? []
        }
        .onChange(of: recording.meeting.title) { title = recording.meeting.title }
    }

    private func notes(isShort: Bool) -> some View {
        VStack(alignment: .leading, spacing: isShort ? 20 : 34) {
            Button { isShowingDetails = true } label: {
                TwoToneHeadline("\(recording.meeting.title)", detail: LiveWords.detail(of: recording, templates: templates))
                    .lineLimit(isShort ? 2 : 4)
                    .multilineTextAlignment(.leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Change the title, template, your part or videos")
            .accessibilityHint("Changes the title, template, your part or videos")
            .frame(maxWidth: 600 * scale, alignment: .leading)
            .popover(isPresented: $isShowingDetails, arrowEdge: .bottom) {
                MeetingDetailsForm(recording: recording, title: $title, templates: templates)
            }
            if recording.template?.myPart == .askEachTime, recording.meeting.myPart == nil {
                PartQuestion(recording: recording)
            }
            RoughNotesEditor(text: $recording.notesText, scale: scale)
                .frame(maxWidth: 580 * scale, minHeight: 60, maxHeight: .infinity)
                // The editor keeps room for the cursor, so this lines the words up with the headline.
                .padding(.leading, -NotesTextView.cursorRoom)
                .layoutPriority(-1)
            WatchedScreens(recording: recording, isShort: isShort)
        }
    }

    private func panelWidth(in width: CGFloat) -> CGFloat {
        min(400 * min(scale, 1.4), max(340, width - 660))
    }

    private func stop() {
        Task {
            await recording.rename(title)
            await app.stopRecording()
        }
    }
}

/// Shown only when the template asks each time and there is no answer yet.
private struct PartQuestion: View {
    let recording: Recording

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { content }
            VStack(alignment: .leading, spacing: 8) { content }
        }
    }

    @ViewBuilder private var content: some View {
        Text("Which part are you playing?").textStyle(.body)
        HStack(spacing: 8) {
            Button("Interviewer") { Task { await recording.choose(.interviewer) } }
            Button("Candidate") { Task { await recording.choose(.candidate) } }
        }
        .buttonStyle(.look(.quiet, size: .regular))
    }
}

/// Text that acts, underlined as in the design.
struct UnderlinedButtonStyle: ButtonStyle {
    var style = LookTextStyle.body
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textStyle(style)
            .underline()
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
    }
}
