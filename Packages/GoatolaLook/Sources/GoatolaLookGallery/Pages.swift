import GoatolaKit
import GoatolaLook
import SwiftUI

/// Each page puts the shared pieces where a design picture has them, so the two can be compared.
enum GalleryPage: String, CaseIterable, Identifiable {
    case today = "Main"
    case live = "Live"
    case note = "Note"
    case ask = "Ask"
    case popover = "Popover"
    case pieces = "Pieces"
    case horns = "Horns"

    var id: Self { self }

    var title: String {
        switch self {
        case .today: "Today"
        case .live: "Live"
        case .note: "Note"
        case .ask: "Transcript and corrections"
        case .popover: "Popover"
        case .pieces: "Buttons, type and colors"
        case .horns: "Horns"
        }
    }

    /// The size of the matching design picture in points.
    var size: CGSize {
        switch self {
        case .today: CGSize(width: 1160, height: 804)
        case .popover: CGSize(width: 520, height: 780)
        case .pieces: CGSize(width: 1160, height: 1180)
        default: CGSize(width: 1160, height: 780)
        }
    }

    /// - Parameter isMoving: False draws the live page at 18:42, as pictured.
    @MainActor @ViewBuilder func content(isMoving: Bool) -> some View {
        switch self {
        case .today: TodayPage()
        case .live: LivePage(isMoving: isMoving)
        case .note: NotePage()
        case .ask: AskPage()
        case .popover: PopoverPage()
        case .pieces: PiecesPage()
        case .horns: HornsPage()
        }
    }
}

extension MeetingDetail {
    var row: MeetingRow { MeetingRow(meeting: meeting, summary: notes?.best?.summary, segments: segments) }
}

private struct TodayPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 36) {
            VStack(alignment: .leading, spacing: 26) {
                TwoToneHeadline(
                    "Weekly casing starts in 12 minutes",
                    detail: "The title, the guest list and the template are ready from your calendar.",
                    style: .todayHeadline, isBalanced: true
                )
                .frame(maxWidth: 900, alignment: .leading)
                HStack(spacing: 8) {
                    Button("Record when it starts") {}.buttonStyle(.look(.main))
                    Button("Record something else") {}.buttonStyle(.look(.quiet))
                }
            }
            // The day line belongs to the Today screen.
            Color.clear.frame(height: 88)
            VStack(spacing: 0) {
                ForEach(Sample.library.map(\.row)) { row in
                    MeetingLine(row, now: Sample.now) {}
                }
            }
        }
        .padding(EdgeInsets(top: 90, leading: 56, bottom: 40, trailing: 56))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct LivePage: View {
    let isMoving: Bool
    @State private var clockMs = Sample.liveClockMs

    /// The whole sample meeting as heard by `clockMs`.
    private var heard: (segments: [Segment], draft: HeardSegment?) {
        let all = Sample.meeting.segments
        guard isMoving else { return (Sample.live.segments, Sample.liveDraft) }
        let draft = all.first { $0.startMs < clockMs && $0.endMs > clockMs }.map { segment in
            var draft = HeardSegment(segment)
            draft.endMs = clockMs
            return draft
        }
        return (all.filter { $0.endMs <= clockMs }, draft)
    }

    var body: some View {
        let heard = heard
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 34) {
                TwoToneHeadline(
                    "Weekly casing", detail: "Started at 3:45 with one guest, using mock interview feedback."
                )
                .frame(maxWidth: 600, alignment: .leading)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Sample.rawNotes.lines) { line in
                        Text(verbatim: line.text)
                            .textStyle(.roughNote)
                            .padding(.leading, CGFloat(line.indent) * 28)
                            .padding(.top, line.text == "pricing" ? 16 : 0)
                    }
                }
                .foregroundStyle(.look(.ink))
            }
            .padding(EdgeInsets(top: 80, leading: 56, bottom: 36, trailing: 56))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            VStack(spacing: 20) {
                HStack {
                    Text(LookFormat.clock(clockMs)).textStyle(.clock)
                    Spacer()
                    Button("Stop recording") {}.buttonStyle(.look(.recording))
                }
                Spacer(minLength: 0)
                LiveHorn(segments: heard.segments, drafts: heard.draft.map { [$0] } ?? [])
                    .frame(maxWidth: 400)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: isMoving ? heard.draft?.text ?? "" : "The bigger question for me is whether they come back in week two")
                        .textStyle(.lastSaid)
                        .frame(maxWidth: .infinity, minHeight: 75, alignment: .topLeading)
                    HornKey(talking: heard.draft?.source)
                }
            }
            .foregroundStyle(.look(.ink))
            .padding(EdgeInsets(top: 28, leading: 32, bottom: 32, trailing: 32))
            .frame(width: 400)
            .frame(maxHeight: .infinity)
            .background(.look(.recordingPanel))
        }
        .task {
            guard isMoving else { return }
            clockMs = 0
            while !Task.isCancelled, clockMs < 3_120_000 {
                try? await Task.sleep(for: .seconds(1))
                clockMs += 4_000
            }
        }
    }
}

private struct NotePage: View {
    @State private var selectedID: String? = "ai-4"
    @State private var note = Sample.meeting.notes?.best ?? NoteDocument(summary: "", blocks: [])

    private var selected: NoteBlock? { note.blocks.first { $0.id == selectedID } }

    private var sources: [Segment] {
        Sample.meeting.segments.filter { selected?.segmentIDs.contains($0.id) == true }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 64) {
            VStack(alignment: .leading, spacing: 0) {
                TwoToneHeadline(Sample.meeting.meeting.title, detail: note.summary)
                    .frame(maxWidth: 640, alignment: .leading)
                    .padding(.bottom, 26)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(NoteLineContent.lines(in: note)) { line in
                        NoteLine(line, selectedBlockID: selectedID) { selectedID = $0.id } onToggle: { block, isDone in
                            guard let index = note.blocks.firstIndex(where: { $0.id == block.id }) else { return }
                            note.blocks[index].isDone = isDone
                        }
                        .padding(.top, line.kind == .heading ? 16 : 0)
                    }
                }
                .frame(maxWidth: 660, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 22) {
                Horn(segments: Sample.meeting.segments, highlighted: Set(selected?.segmentIDs ?? []))
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(sources) { segment in
                        Text(verbatim: segment.bestText)
                            .textStyle(segment.source == .mic ? .quote : .quote.weight(.medium))
                            .foregroundStyle(.look(segment.source == .mic ? .gray : .ink))
                    }
                }
                if let first = sources.first {
                    Button("Play from \(LookFormat.clock(first.startMs))") {}
                        .buttonStyle(.look(.marigold, size: .regular))
                }
            }
            .frame(width: 280)
        }
        .padding(EdgeInsets(top: 86, leading: 56, bottom: 40, trailing: 56))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct AskPage: View {
    @State private var chosen = Set(Sample.corrections.map(\.id))
    @State private var searchesWeb = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 26) {
                LiveHorn(segments: Sample.live.segments, drafts: [Sample.liveDraft], size: .small)
                    .frame(width: 50, height: 50)
                Text(LookFormat.clock(Sample.liveClockMs)).textStyle(.barClock)
                Spacer()
                Button("Stop recording") {}.buttonStyle(.look(.recording))
            }
            .foregroundStyle(.look(.ink))
            .padding(EdgeInsets(top: 14, leading: 98, bottom: 14, trailing: 32))
            .background(.look(.recordingPanel))
            HStack(alignment: .top, spacing: 72) {
                VStack(alignment: .leading, spacing: 16) {
                    said("You", "What are people using today?")
                    said(
                        "Guest",
                        "Mostly supper lee, but nobody opens it after wick two. I would score both ideas with rice first.",
                        isHighlighted: true)
                    CorrectionsList(Sample.corrections, chosen: $chosen) { _, _ in }
                        .padding(.leading, 72)
                }
                .frame(width: 526, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 30) {
                    ForEach(Sample.liveQuestions) { question in
                        TwoToneHeadline(question.question, detail: question.answer, style: .answer)
                    }
                    Toggle(isOn: $searchesWeb) { Text("Search the web too").textStyle(.body) }
                        .toggleStyle(.lookCheckbox())
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .foregroundStyle(.look(.ink))
            .padding(EdgeInsets(top: 34, leading: 56, bottom: 36, trailing: 56))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func said(_ who: String, _ words: String, isHighlighted: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(who)
                .textStyle(.transcript.weight(.medium))
                .foregroundStyle(.look(who == "You" ? .ink : .gray))
                .frame(width: 58, alignment: .leading)
            if isHighlighted { HighlightedText(words) } else { Text(verbatim: words).textStyle(.transcript) }
        }
    }
}

private struct PopoverPage: View {
    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 22) {
                Text("Weekly casing starts in 12 minutes.")
                    .textStyle(.popoverHeadline)
                    .foregroundStyle(.look(.onMarigold))
                VStack(spacing: 8) {
                    Button("Record when it starts") {}.buttonStyle(.look(.mainOnMarigold, fillsWidth: true))
                    Button("Record something else") {}.buttonStyle(.look(.quietOnMarigold, fillsWidth: true))
                }
            }
            .padding(EdgeInsets(top: 22, leading: 22, bottom: 24, trailing: 22))
            .background(.look(.marigold))
            VStack(spacing: 0) {
                ForEach(Sample.library.prefix(3).map(\.row)) { row in
                    MeetingLine(row, layout: .popover, now: Sample.now) {}
                }
            }
            .padding(EdgeInsets(top: 14, leading: 22, bottom: 4, trailing: 22))
        }
        .frame(width: 368)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PiecesPage: View {
    @State private var choice = 0
    @State private var isOn = false

    private static let sizes: [(String, LookTextStyle)] = [
        ("Today headline", .todayHeadline), ("Headline", .headline), ("Popover headline", .popoverHeadline),
        ("Rough note", .roughNote), ("Row", .row), ("Note", .note), ("Transcript", .transcript),
        ("Popover row", .popoverRow), ("Body", .body), ("Label", .label), ("Navigation", .navigation),
        ("Detail", .detail), ("Event", .event),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 36) {
            HStack(spacing: 8) {
                Button("Main") {}.buttonStyle(.look(.main))
                Button("Quiet") {}.buttonStyle(.look(.quiet))
                Button("Stop recording") {}.buttonStyle(.look(.recording))
                Button("Play from 34:07") {}.buttonStyle(.look(.marigold, size: .regular))
                Button("Turned off") {}.buttonStyle(.look(.main)).disabled(true)
            }
            HStack(spacing: 28) {
                ForEach(Array(["Match this Mac", "Light", "Dark"].enumerated()), id: \.offset) { index, name in
                    RadioButton(isSelected: choice == index) {
                        choice = index
                    } label: {
                        Text(name).textStyle(.control)
                    }
                }
                Toggle(isOn: $isOn) { Text("Include the transcript").textStyle(.control) }
                    .toggleStyle(.lookCheckbox(spacing: 14))
                HStack(spacing: 10) {
                    Checkmark().stroke(.look(.ink), lineWidth: 2).frame(width: 14, height: 11)
                    Text("Added").textStyle(.label)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Self.sizes, id: \.0) { name, style in Text(name).textStyle(style) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 5), spacing: 16) {
                ForEach(Palette.allCases, id: \.self) { color in
                    HStack(spacing: 10) {
                        Rectangle().fill(.look(color)).frame(width: 28, height: 28)
                            .border(.look(.controlBorder), width: 0.5)
                        Text(color.rawValue).textStyle(.event)
                    }
                }
            }
        }
        .foregroundStyle(.look(.ink))
        .padding(56)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct HornsPage: View {
    private static let minutes = [1, 5, 18, 45, 120]

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            row("While recording") { segments in
                LiveHorn(segments: segments, colors: .plain).frame(width: 190, height: 190)
            }
            row("Finished") { segments in Horn(segments: segments).frame(width: 190, height: 190) }
            row("In a list") { segments in
                Horn(segments: segments, size: .small).frame(width: 52, height: 52).frame(width: 190, alignment: .leading)
            }
        }
        .padding(56)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ title: String, @ViewBuilder horn: @escaping ([Segment]) -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).textStyle(.row).foregroundStyle(.look(.ink))
            HStack(spacing: 24) {
                ForEach(Self.minutes, id: \.self) { minutes in
                    VStack(alignment: .leading, spacing: 4) {
                        horn(LongMeeting.segments(minutes: minutes))
                        Text(LookFormat.length(minutes: minutes)).textStyle(.detail).foregroundStyle(.look(.gray))
                    }
                }
            }
        }
    }
}

/// Repeats the sample conversation to any length.
enum LongMeeting {
    static func segments(minutes: Int) -> [Segment] {
        let sample = Sample.meeting.segments
        let sampleMs = 52 * 60_000
        return (0...(minutes * 60_000 / sampleMs)).flatMap { lap in
            sample.map { segment in
                var copy = segment
                copy.id += Int64(lap * 1_000)
                copy.startMs += lap * sampleMs
                copy.endMs += lap * sampleMs
                return copy
            }
        }
        .filter { $0.endMs <= minutes * 60_000 }
    }
}
