import GoatolaCalendar
import GoatolaKit
import GoatolaLook
import SwiftUI

/// One sentence about the next meeting, the day on one line and recent meetings.
struct TodayScreen: View {
    /// Set only to look at another time of day.
    var fixedNow: Date?
    @Environment(AppModel.self) private var app

    var body: some View {
        WithRecentMeetings { meetings in
            ScrollView {
                TimelineView(.everyMinute) { time in
                    page(meetings, fixedNow ?? time.date)
                }
                .padding(EdgeInsets(top: 34, leading: 56, bottom: 40, trailing: 56))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func page(_ meetings: RecentMeetings, _ now: Date) -> some View {
        let recorded = meetings.recordedEventIDs
        let sentence = TodaySentence(app, now: now, recorded: recorded)
        let today = app.calendar.today(now)
        return VStack(alignment: .leading, spacing: 36) {
            VStack(alignment: .leading, spacing: 26) {
                TwoToneHeadline(sentence.fact, detail: sentence.detail, style: .todayHeadline, isBalanced: true)
                    .frame(maxWidth: 900, alignment: .leading)
                SentenceButtons(action: sentence.action)
            }
            problems(sentence)
            if !today.isEmpty { DayLine(events: today, now: now, nextID: sentence.eventID, recorded: recorded) }
            recent(meetings, now)
        }
    }

    /// Only what the sentence has not already said.
    @ViewBuilder private func problems(_ sentence: TodaySentence) -> some View {
        let isExpired = app.calendar.access == .expired && sentence.action != .fixCalendar(button: "Connect again")
        let words = [app.calendar.problem == sentence.detail ? nil : app.calendar.problem, app.calendar.reminderProblem]
            .compactMap(\.self)
        if isExpired || !words.isEmpty || !app.settings.hasFinishedSetup {
            VStack(alignment: .leading, spacing: 12) {
                if isExpired {
                    problem("Google ended the sign-in, so new meetings will not show up.")
                    Button("Connect again") { app.page = .calendarSetup }
                } else {
                    ForEach(words, id: \.self) { problem($0) }
                }
                if !app.settings.hasFinishedSetup { Button("Finish setting up") { app.page = .setup } }
            }
            .buttonStyle(.look(.quiet, size: .regular))
        }
    }

    private func problem(_ words: String) -> some View {
        Text(words).textStyle(.body).foregroundStyle(.look(.gray)).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func recent(_ meetings: RecentMeetings, _ now: Date) -> some View {
        switch meetings {
        case .loading: EmptyView()
        case .failed: problem(RecentMeetings.failure)
        case .ready(let rows) where rows.isEmpty: problem("Meetings you record show up here.")
        case .ready(let rows):
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    MeetingLine(row.withStatus, now: now) { app.open(row.meeting) }.lineLimit(2)
                }
            }
        }
    }
}
