import GoatolaKit
import GoatolaLook
import SwiftUI

/// Marigold while recording, so it shows from across the room.
struct RecordingPanel: View {
    let recording: Recording
    let stop: () -> Void
    @Environment(AppModel.self) private var app
    @State private var dismissedNotice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    clock
                    Spacer(minLength: 0)
                    stopButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    clock
                    stopButton
                }
            }
            views.padding(.top, 10)
            messages
            Spacer(minLength: 12)
            LiveHorn(segments: recording.segments, drafts: Array(recording.drafts.values))
                .frame(maxWidth: 400, maxHeight: 400)
                .frame(maxWidth: .infinity)
                .layoutPriority(-1)
            Spacer(minLength: 12)
            // As tall as the row of views, so the horn sits in the middle of the panel.
            Color.clear.frame(minHeight: 0, maxHeight: 34).layoutPriority(-2)
            LastSaid(words: lastSaid)
            HornKey(talking: LiveWords.talking(in: recording), otherName: LiveWords.otherSide(of: recording))
                .padding(.top, 12)
        }
        .padding(EdgeInsets(top: 28, leading: 32, bottom: 32, trailing: 32))
        .frame(maxHeight: .infinity)
        .foregroundStyle(.look(.ink))
        .background(.look(.recordingPanel))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Recording")
        .onChange(of: recording.notice) { dismissedNotice = nil }
        .onChange(of: shownMessages) { old, new in
            // Spoken without moving VoiceOver or the cursor away from the notes.
            for message in new where !old.contains(message) {
                AccessibilityNotification.Announcement(message).post()
            }
        }
    }

    private var clock: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            Text(LookFormat.clock(recording.time.ms)).textStyle(.clock).fixedSize()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Time recorded")
        .accessibilityValue(LookFormat.clock(recording.time.ms))
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var stopButton: some View {
        Button("Stop recording", action: stop)
            .buttonStyle(.look(.recording))
            .fixedSize()
            .disabled(recording.isStopping)
    }

    /// The same two names the Transcript and Ask view uses.
    private var views: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) {
                viewLinks
                Spacer(minLength: 0)
                pauseButton
            }
            VStack(alignment: .leading, spacing: 2) {
                viewLinks
                pauseButton
            }
        }
    }

    @ViewBuilder private var viewLinks: some View {
        Text("My notes").textStyle(.navigation).fixedSize()
            .overlay(alignment: .bottom) { Rectangle().frame(height: 2).offset(y: 2) }
            .accessibilityAddTraits(.isSelected)
        Button { app.page = .ask(meetingID: recording.id) } label: {
            Text("Transcript and Ask").textStyle(.navigation).fixedSize().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var pauseButton: some View {
        Button {
            dismissedNotice = nil
            Task { recording.isPaused ? await recording.resume() : await recording.pause() }
        } label: {
            Text(recording.isPaused ? "Resume" : "Pause").fixedSize()
        }
        .buttonStyle(UnderlinedButtonStyle(style: .navigation))
        .disabled(recording.isStopping)
    }

    private var shownMessages: [String] {
        var messages = LiveWords.problems(of: recording)
        if let notice = shownNotice { messages.append(notice) }
        return messages
    }

    private var shownNotice: String? { recording.notice == dismissedNotice ? nil : recording.notice }

    @ViewBuilder private var messages: some View {
        let messages = shownMessages
        if !messages.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(messages, id: \.self) { message in
                    Text(message).textStyle(.label).fixedSize(horizontal: false, vertical: true)
                }
                if shownNotice != nil {
                    Button("Dismiss") { dismissedNotice = recording.notice }
                        .buttonStyle(UnderlinedButtonStyle(style: .navigation))
                }
            }
            .padding(.top, 14)
        }
    }

    private var lastSaid: String {
        if let words = LiveWords.lastSaid(in: recording) { return words }
        // The panel already says why no words will come.
        return recording.problems.contains(.modelUnavailable) ? "" : "Words show up here as people talk."
    }
}

/// Three lines. When there is more, the newest words stay in view.
private struct LastSaid: View {
    let words: String
    @LookScale private var scale

    var body: some View {
        ViewThatFits(in: .vertical) {
            text.frame(maxHeight: .infinity, alignment: .top)
            text.frame(height: height, alignment: .bottom).clipped()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: height)
        .accessibilityElement()
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("Last said. \(words)")
        .accessibilityHidden(words.isEmpty)
    }

    private var height: CGFloat { 75 * scale }

    private var text: some View {
        Text(verbatim: words).textStyle(.lastSaid).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
