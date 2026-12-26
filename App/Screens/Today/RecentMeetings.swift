import GoatolaKit
import SwiftUI

/// The newest meetings, kept up to date.
enum RecentMeetings: Equatable {
    case loading
    case failed
    case ready([MeetingRow])

    static let failure = "Your meetings could not be read. Quit Goatola and open it again."

    var rows: [MeetingRow] { if case .ready(let rows) = self { rows } else { [] } }

    /// Calendar events that already have a recording that ended.
    var recordedEventIDs: Set<String> {
        Set(rows.compactMap(\.meeting.calendarEventID))
    }
}

/// Reads the newest meetings once for everything inside it.
struct WithRecentMeetings<Content: View>: View {
    @ViewBuilder let content: (RecentMeetings) -> Content
    @Environment(AppModel.self) private var app
    @State private var meetings = RecentMeetings.loading

    var body: some View {
        content(meetings).task {
            do {
                for try await rows in app.services.store.watchMeetings(MeetingFilter(limit: 10, kind: .meetings)) {
                    // The sentence is already about the one being recorded.
                    meetings = .ready(rows.filter { $0.meeting.status != .recording })
                }
            } catch { if !(error is CancellationError) { meetings = .failed } }
        }
    }
}
