import GoatolaCalendar
import GoatolaLook
import SwiftUI

/// A plain stand-in. Stage 4 replaces it.
struct TodayScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            TimelineView(.everyMinute) { time in
                VStack(alignment: .leading, spacing: 28) {
                    ForEach(app.cutOff) { meeting in
                        HStack(spacing: 16) {
                            Text("Goatola closed while recording \(meeting.title). What it heard is saved.").textStyle(.body)
                            Button("Open it") {
                                app.dismissCutOff()
                                app.open(meeting)
                            }
                            .buttonStyle(.look(.quiet, size: .regular))
                        }
                    }
                    headline(time.date)
                    RecordButtons(now: time.date)
                    status(time.date)
                    Text("Recent meetings").textStyle(.label)
                    MeetingRows(limit: 10)
                }
            }
            .padding(56)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func headline(_ now: Date) -> some View {
        if let event = app.calendar.next(now) {
            TwoToneHeadline("\(event.title).", detail: event.when(now), style: .todayHeadline)
        } else {
            TwoToneHeadline("Today.", detail: app.calendar.day(now)?.message, style: .todayHeadline)
        }
    }

    @ViewBuilder private func status(_ now: Date) -> some View {
        let today = app.calendar.today(now)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(today) { event in
                Text("\(event.startsAt.formatted(date: .omitted, time: .shortened)) \(event.title)").textStyle(.body)
            }
            ForEach([app.calendar.problem, app.calendar.reminderProblem].compactMap(\.self), id: \.self) {
                Text($0).textStyle(.body).foregroundStyle(.look(.gray))
            }
            switch app.calendar.day(now) {
            case .notSetUp, .signedOut, .expired, .nothingWatched:
                Button("Set up Google Calendar") { app.page = .calendarSetup }.buttonStyle(.look(.quiet, size: .regular))
            case .noMeetings, .meetings, nil: EmptyView()
            }
            if !app.settings.hasFinishedSetup {
                Button("Finish setting up") { app.page = .setup }.buttonStyle(.look(.quiet, size: .regular))
            }
        }
    }
}
