import GoatolaKit
import GoatolaLook
import SwiftUI

/// The recording controls above the transcript, or the title once the meeting is over.
struct MeetingBar: View {
    let detail: MeetingDetail
    let recording: Recording?
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let recording { live(recording) } else { finished }
        }
        .foregroundStyle(.look(.ink))
        .padding(.horizontal, 56).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.look(recording == nil ? .ground : .recordingPanel))
    }

    @ViewBuilder private func live(_ recording: Recording) -> some View {
        HStack(spacing: 26) {
            LiveHorn(segments: recording.segments, drafts: Array(recording.drafts.values), size: .small)
                .frame(width: 50, height: 50)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(LookFormat.clock(recording.time.ms)).textStyle(.barClock)
                    .accessibilityLabel("Recorded \(LookFormat.clock(recording.time.ms))")
            }
            .fixedSize()
            views(notes: "My notes") { app.page = .live }
            Spacer(minLength: 0)
            if recording.isPaused {
                Button("Resume") { Task { await recording.resume() } }.buttonStyle(.look(.recording)).fixedSize()
            }
            Button("Stop recording") { Task { await app.stopRecording() } }
                .buttonStyle(.look(.recording)).fixedSize()
        }
        .disabled(recording.isStopping)
        if !recording.lostTracks.isEmpty || !recording.problems.isEmpty {
            Text("Something is wrong with this recording. My notes says what.").textStyle(.body)
        }
    }

    private var finished: some View {
        HStack(spacing: 26) {
            Horn(segments: detail.segments, size: .small).frame(width: 50, height: 50)
            Text(verbatim: detail.meeting.title).textStyle(.row).lineLimit(1).help(detail.meeting.title)
                .accessibilityAddTraits(.isHeader)
            views(notes: "Note") { app.page = .note(meetingID: detail.id) }
            Spacer(minLength: 0)
        }
    }

    private func views(notes: String, open: @escaping () -> Void) -> some View {
        HStack(spacing: 22) {
            Button(notes, action: open).buttonStyle(.plain)
            Text("Transcript and Ask")
                .overlay(alignment: .bottom) { Rectangle().frame(height: 2).offset(y: 3) }
                .accessibilityAddTraits(.isSelected)
        }
        .textStyle(.label)
        .fixedSize()
    }
}
