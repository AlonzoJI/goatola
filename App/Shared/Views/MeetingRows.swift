import GoatolaKit
import GoatolaLook
import SwiftUI

/// Saved meetings, newest first, kept up to date.
struct MeetingRows: View {
    let limit: Int
    @Environment(AppModel.self) private var app
    @State private var rows: [MeetingRow]?
    @State private var hasFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasFailed {
                Text("Your meetings could not be read. Quit Goatola and open it again.").textStyle(.body)
            } else if rows?.isEmpty == true {
                Text("No meetings yet.").textStyle(.body).foregroundStyle(.look(.gray))
            }
            ForEach(rows ?? []) { row in
                MeetingLine(row.withStatus) { app.open(row.meeting) }
            }
        }
        .task {
            do {
                for try await new in app.services.store.watchMeetings(MeetingFilter(limit: limit)) { rows = new }
            } catch { hasFailed = !(error is CancellationError) }
        }
    }
}

extension MeetingRow {
    /// Says what is going on when there is no summary yet.
    var withStatus: MeetingRow {
        var row = self
        row.summary =
            switch meeting.status {
            case .recording: "Recording now."
            case .interrupted: "Goatola closed while recording."
            case .transcribing: "Finishing the transcript."
            case .transcribed: "No note yet."
            case .writing: "Writing the note."
            case .noteFailed: "The note was not written."
            case .finished: summary?.isEmpty == false ? summary : nil
            }
        return row
    }
}

extension AppModel {
    func open(_ meeting: Meeting) {
        page = meeting.id == recording?.id ? .live : .note(meetingID: meeting.id)
    }
}
