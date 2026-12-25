import GoatolaKit
import GoatolaLook
import SwiftUI

/// The menu bar item: the next meeting on marigold, two buttons and the last three meetings.
struct PopoverScreen: View {
    /// Set only to look at another time of day.
    var fixedNow: Date?
    @Environment(AppModel.self) private var app

    var body: some View {
        WithRecentMeetings { meetings in
            TimelineView(.everyMinute) { time in
                let now = fixedNow ?? time.date
                VStack(spacing: 0) {
                    top(TodaySentence(app, now: now, recorded: meetings.recordedEventIDs))
                    VStack(alignment: .leading, spacing: 0) {
                        if let notice = app.notice { line(notice).foregroundStyle(.look(.ink)) }
                        recent(meetings, now)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(EdgeInsets(top: 14, leading: 22, bottom: 14, trailing: 22))
                    links.padding(EdgeInsets(top: 0, leading: 22, bottom: 22, trailing: 22))
                }
            }
        }
        .frame(width: 368)
        .background(.look(.ground))
    }

    private func top(_ sentence: TodaySentence) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(verbatim: sentence.fact)
                .textRenderer(WholeDescenders())
                .textStyle(.popoverHeadline)
                .foregroundStyle(.look(.onMarigold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            SentenceButtons(action: sentence.action, place: .popover)
        }
        .padding(EdgeInsets(top: 22, leading: 22, bottom: 24, trailing: 22))
        .background(.look(.marigold))
    }

    @ViewBuilder private func recent(_ meetings: RecentMeetings, _ now: Date) -> some View {
        switch meetings {
        case .loading: EmptyView()
        case .failed: line(RecentMeetings.failure)
        case .ready(let rows) where rows.isEmpty: line("Meetings you record show up here.")
        case .ready(let rows):
            ForEach(rows.prefix(3)) { row in
                MeetingLine(row, layout: .popover, now: now) {
                    app.open(row.meeting)
                    app.openMainWindow()
                }
                .lineLimit(1)
            }
        }
    }

    private func line(_ words: String) -> some View {
        Text(words).textStyle(.popoverDetail).foregroundStyle(.look(.gray))
            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 8)
    }

    private var links: some View {
        HStack {
            Button("Open Goatola") { app.openMainWindow() }.foregroundStyle(.look(.ink))
            Spacer()
            SettingsLink { Text("Settings").foregroundStyle(.look(.gray)) }
        }
        .buttonStyle(.plain)
        .textStyle(.navigation)
    }
}

/// The tight line height cuts the bottom off letters such as g. Room at the sides would make lines too long.
private struct WholeDescenders: TextRenderer {
    var displayPadding: EdgeInsets { EdgeInsets(top: 0, leading: 0, bottom: 16, trailing: 0) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout { context.draw(line) }
    }
}
