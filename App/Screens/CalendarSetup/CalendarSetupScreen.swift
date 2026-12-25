import GoatolaKit
import GoatolaLook
import SwiftUI

/// Three steps to Google Calendar. Each one shows where it really stands.
struct CalendarSetupScreen: View {
    /// Set only to look at another time of day.
    var fixedNow: Date?
    @Environment(AppModel.self) private var app
    /// The checked calendars. Nil until one is changed, so the saved choice shows first.
    @State private var changed: Set<String>?
    @State private var isChangingClient = false
    @State private var isSaving = false
    @LookScale private var scale

    private var connection: CalendarConnection { app.connection }
    private var watched: Set<String> { Set(app.calendar.watched.map(\.id)) }
    /// Only calendars that still exist count.
    private var chosen: [WatchedCalendar] {
        connection.calendars.filter { (changed ?? watched).contains($0.id) }
    }

    /// The step to do now. Nil while Goatola is still looking.
    private var step: Int? {
        if isChangingClient { return 1 }
        return switch connection.access {
        case nil: nil
        case .notSetUp: 1
        case .signedOut, .expired: 2
        case .allowed: 3
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 48) {
                TwoToneHeadline(
                    "Connect Google Calendar.",
                    detail: "Goatola names each meeting, fills in the guests and offers to record when it starts. It never changes your calendar.",
                    style: .todayHeadline, isBalanced: true
                )
                .frame(maxWidth: 900, alignment: .leading)
                let columns = scale < 1.3
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 52)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 40))
                columns {
                    clientStep
                    connectStep
                    chooseStep
                }
                bottom
            }
            .padding(EdgeInsets(top: 30, leading: 56, bottom: 40, trailing: 56))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { await connection.refresh() }
    }

    // MARK: The steps

    private var clientStep: some View {
        column(1, "Save your Google client") {
            if step == 1 {
                detail("Copy both from your Desktop app client in Google Cloud. They stay in this Mac’s Keychain.")
                GoogleClientForm(
                    connection: connection, cancel: isChangingClient ? { isChangingClient = false } : nil,
                    saved: { isChangingClient = false })
                problem
            } else {
                detail("The ID and secret of your Desktop app client stay in this Mac’s Keychain.")
                if step != nil {
                    done("Saved")
                    link("Change client") { isChangingClient = true }
                } else {
                    problem
                }
            }
        }
    }

    private var connectStep: some View {
        column(2, "Connect Google") {
            if step == 2, connection.work == .connecting {
                detail("Finish signing in to Google in your browser.")
                Button("Cancel") { connection.cancelConnecting() }.buttonStyle(.look(.quiet, size: .regular))
            } else {
                detail(
                    step == 2 && connection.access == .expired
                        ? "Google ended the sign-in. Connect again to keep seeing your meetings."
                        : "Google asks in your browser. Goatola can only read your events.")
                if step == 3 { done("Connected") }
                if step == 2 {
                    Button(connection.access == .expired ? "Connect again" : "Connect Google") { connection.connect() }
                        .buttonStyle(.look(.main, size: .regular)).disabled(connection.work != nil)
                    problem
                }
            }
        }
    }

    private var chooseStep: some View {
        column(3, "Choose what to watch") {
            if step != 3 {
                detail("Your calendars show up here once Google is connected.")
            } else if connection.problem != nil {
                problem
            } else if connection.calendars.isEmpty {
                detail("This Google account has no calendars.")
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(connection.calendars) { calendar in
                        let isOn = isChosen(calendar)
                        Toggle(isOn: isOn) {
                            Text(verbatim: calendar.name).textStyle(.control)
                                .foregroundStyle(.look(isOn.wrappedValue ? .ink : .gray))
                                .lineLimit(2)
                        }
                        .toggleStyle(.lookCheckbox())
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    // MARK: Pieces

    private func column(_ number: Int, _ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: "\(number)").textStyle(.headline)
                    .foregroundStyle(.look(step == number ? .ink : .headlineGray))
                    .accessibilityHidden(true)
                Text(title).textStyle(.row).foregroundStyle(.look(.ink))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Step \(number). \(title)")
                    .accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
    }

    private func detail(_ words: String) -> some View {
        Text(words).textStyle(.body).foregroundStyle(.look(.gray)).fixedSize(horizontal: false, vertical: true)
    }

    private func done(_ word: String) -> some View {
        HStack(spacing: 10) {
            Checkmark().stroke(.look(.ink), lineWidth: 2).frame(width: 16 * scale, height: 13 * scale)
                .accessibilityHidden(true)
            Text(word).textStyle(.label).foregroundStyle(.look(.ink))
        }
    }

    private func link(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(name).textStyle(.detail).foregroundStyle(.look(.gray)).underline() }
            .buttonStyle(.plain).disabled(connection.work != nil)
    }

    /// What went wrong, under the step it belongs to.
    @ViewBuilder private var problem: some View {
        if let words = connection.problem {
            Text(words).textStyle(.body).foregroundStyle(.look(.ink)).fixedSize(horizontal: false, vertical: true)
            if step == nil || step == 3 {
                Button("Try again") { Task { await connection.refresh() } }.buttonStyle(.look(.quiet, size: .regular))
            }
        }
    }

    // MARK: Finishing

    @ViewBuilder private var bottom: some View {
        if step == 3, !connection.calendars.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 20) {
                    Button(chosen.count == 1 ? "Watch 1 calendar" : "Watch \(chosen.count) calendars") { watch() }
                        .buttonStyle(.look(.main)).disabled(chosen.isEmpty || isSaving)
                    if let next { detail(next) }
                }
                if let words = app.calendar.problem { detail(words) }
            }
        } else {
            Button("Not now", action: leave).buttonStyle(.look(.quiet))
        }
    }

    /// Only said when it comes from the calendars that are checked.
    private var next: String? {
        guard Set(chosen.map(\.id)) == watched, let event = app.calendar.next(fixedNow ?? .now) else { return nil }
        let title = TodaySentence.short(event.title)
        let isToday = Calendar.current.isDate(event.startsAt, inSameDayAs: fixedNow ?? .now)
        let day = isToday ? "" : " on \(event.startsAt.formatted(.dateTime.weekday(.wide)))"
        return "Next up is \(title)\(day) at \(event.startsAt.clockTime)."
    }

    private func isChosen(_ calendar: WatchedCalendar) -> Binding<Bool> {
        Binding {
            (changed ?? watched).contains(calendar.id)
        } set: { isOn in
            var ids = changed ?? watched
            if isOn { ids.insert(calendar.id) } else { ids.remove(calendar.id) }
            changed = ids
        }
    }

    private func watch() {
        let choice = chosen
        isSaving = true
        Task {
            await app.calendar.setWatched(choice)
            isSaving = false
            // The old choice comes back when saving fails, and the reason shows beside the button.
            guard watched == Set(choice.map(\.id)) else { return }
            leave()
        }
    }

    private func leave() { app.page = app.settings.hasFinishedSetup ? .today : .setup }
}
