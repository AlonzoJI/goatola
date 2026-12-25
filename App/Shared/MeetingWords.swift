import Foundation
import GoatolaKit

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

extension CalendarEvent {
    /// Going on, or starting within 15 minutes.
    func isSoon(_ now: Date) -> Bool { startsAt.timeIntervalSince(now) <= 900 && endsAt > now }
}
