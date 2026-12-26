import GoatolaKit
import GoatolaLook
import SwiftUI

/// Search results as the usual rows, with the lines that matched under each one.
struct LibrarySearch: View {
    let words: String
    let folderID: String?
    let kind: MeetingKind?
    let now: Date

    private struct Query: Hashable {
        var words: String
        var folderID: String?
        var kind: MeetingKind?
        var attempt: Int
    }

    private enum Results {
        case searching
        case failed
        case found([FoundMeeting])
    }

    @Environment(AppModel.self) private var app
    @State private var results = Results.searching
    @State private var attempt = 0

    var body: some View {
        // A task on an empty view never starts, so the stack is always there.
        VStack(alignment: .leading, spacing: 0) { content }.task(id: Query(words: words, folderID: folderID, kind: kind, attempt: attempt)) {
            // Waits for a pause in typing.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            do {
                let hits = try await app.services.store.search(words, folderID: folderID, dates: nil, kind: kind)
                if !Task.isCancelled { results = .found(FoundMeeting.group(hits)) }
            } catch {
                if !Task.isCancelled { results = .failed }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch results {
        case .searching: EmptyView()
        case .failed:
            VStack(alignment: .leading, spacing: 12) {
                Text("The search did not work.").textStyle(.body).foregroundStyle(.look(.gray))
                Button("Try again") { attempt += 1 }.buttonStyle(.look(.quiet, size: .regular))
            }
        case .found(let meetings) where meetings.isEmpty:
            Text("Nothing matches “\(words)”.").textStyle(.body).foregroundStyle(.look(.gray))
        case .found(let meetings):
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(meetings) { FoundMeetingView(found: $0, words: words, now: now) }
            }
        }
    }
}

struct FoundMeeting: Identifiable, Equatable {
    var id: String
    var title: String
    /// The title is on the row already, so a match in it is not repeated here.
    var hits: [SearchHit]

    /// Keeps the order the store gave.
    static func group(_ hits: [SearchHit]) -> [FoundMeeting] {
        var found: [FoundMeeting] = []
        var places: [String: Int] = [:]
        for hit in hits {
            let place = places[hit.meetingID] ?? found.count
            if place == found.count {
                places[hit.meetingID] = place
                found.append(FoundMeeting(id: hit.meetingID, title: hit.title, hits: []))
            }
            if hit.atMs != nil || hit.snippet != hit.title { found[place].hits.append(hit) }
        }
        return found
    }
}

private struct FoundMeetingView: View {
    let found: FoundMeeting
    let words: String
    let now: Date

    private static let few = 3

    @Environment(AppModel.self) private var app
    @State private var detail: MeetingDetail?
    @State private var showsAll = false
    /// Which hit has its moment showing.
    @State private var open: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let detail {
                MeetingLine(
                    MeetingRow(
                        meeting: detail.meeting, summary: detail.notes?.best?.summary, segments: detail.segments,
                        video: detail.video
                    ).withChannel, now: now
                ) { app.open(detail.meeting) }
                .lineLimit(2)
            } else {
                Text(verbatim: found.title).textStyle(.row).padding(.leading, 72).frame(minHeight: 70)
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(shown.enumerated()), id: \.offset) { index, hit in
                    line(index, hit)
                    if open == index, let detail, let atMs = hit.atMs {
                        MomentView(detail: detail, hit: hit, atMs: atMs).padding(.vertical, 12)
                    }
                }
                if found.hits.count > Self.few, !showsAll {
                    Button { showsAll = true } label: {
                        Text("Show \(found.hits.count - Self.few) more").textStyle(.navigation).foregroundStyle(.look(.ink))
                    }
                    .buttonStyle(.plain).padding(.top, 4)
                }
            }
            .padding(.leading, 72)
        }
        .onChange(of: found) {
            open = nil
            showsAll = false
        }
        .task(id: found.id) { detail = try? await app.services.store.detail(found.id) }
    }

    private var shown: ArraySlice<SearchHit> { showsAll ? found.hits[...] : found.hits.prefix(Self.few) }

    private func line(_ index: Int, _ hit: SearchHit) -> some View {
        Button {
            if hit.atMs != nil {
                open = open == index ? nil : index
            } else if let detail {
                app.open(detail.meeting)
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(hit.atMs.map(LookFormat.clock) ?? "Note")
                    .textStyle(.detail).foregroundStyle(.look(.gray)).monospacedDigit()
                    .frame(minWidth: 52, alignment: .leading)
                SearchMatch.text(hit.snippet, words).textStyle(.body)
                    .multilineTextAlignment(.leading).lineLimit(2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(hit.atMs == nil ? "Opens the note" : "Shows this moment")
        .accessibilityAddTraits(open == index ? .isSelected : [])
    }
}

enum SearchMatch {
    /// The words that were searched for in ink and the rest in gray.
    static func text(_ line: String, _ words: String) -> Text {
        var styled = AttributedString(line)
        styled.foregroundColor = .look(.gray)
        for word in words.split(whereSeparator: \.isWhitespace) {
            var rest = line.startIndex..<line.endIndex
            while let match = line.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: rest) {
                if let range = Range(match, in: styled) { styled[range].foregroundColor = .look(.ink) }
                rest = match.upperBound..<line.endIndex
            }
        }
        return Text(styled)
    }
}
