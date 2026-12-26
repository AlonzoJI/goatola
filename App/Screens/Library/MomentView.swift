import AppKit
import GoatolaKit
import GoatolaLook
import SwiftUI

/// What was said around a search result, and the screen when the match was on it.
struct MomentView: View {
    let detail: MeetingDetail
    let hit: SearchHit
    let atMs: Int
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        let screen = Self.screen(in: detail, hit, atMs)
        let spoken = Self.spoken(in: detail.segments, atMs)
        VStack(alignment: .leading, spacing: 14) {
            if let screen {
                if let picture = screen.imagePath.flatMap(NSImage.init(contentsOfFile:)) {
                    Image(nsImage: picture).resizable().scaledToFit()
                        .frame(maxWidth: 420, maxHeight: 280, alignment: .leading)
                        .accessibilityLabel("The screen at \(LookFormat.clock(atMs))")
                }
                Text(verbatim: screen.text ?? "").textStyle(.body).foregroundStyle(.look(.ink))
                    .textSelection(.enabled)
            }
            ForEach(spoken) { segment in
                let isMatch = screen == nil && segment.id == Self.nearest(in: detail.segments, atMs)?.id
                line(segment, isMatch)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(isMatch ? Color.look(.highlight) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    .padding(.horizontal, -10)
            }
            HStack(spacing: 8) {
                if let video = detail.video {
                    Button("Watch from \(LookFormat.clock(atMs))") { openURL(video.url(atMs: atMs)) }
                        .accessibilityHint("Opens YouTube in your browser")
                }
                Button(openWords) { app.open(detail.meeting) }
            }
            .buttonStyle(.look(.quiet, size: .regular))
        }
        .frame(maxWidth: 640, alignment: .leading)
    }

    private var openWords: String {
        if detail.id == app.recording?.id { return "Open the meeting" }
        return detail.meeting.isVideo && detail.meeting.status != .finished ? "Open my notes" : "Open the note"
    }

    private func line(_ segment: Segment, _ isMatch: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(segment.speaker(.written)) \(LookFormat.clock(segment.startMs))").textStyle(.detail)
                .foregroundStyle(.look(isMatch ? .highlightText : .gray))
            Text(verbatim: segment.bestText).textStyle(.transcript).foregroundStyle(.look(.ink)).textSelection(.enabled)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    static func screen(in detail: MeetingDetail, _ hit: SearchHit, _ atMs: Int) -> Screen? {
        let words = hit.snippet.trimmingCharacters(in: CharacterSet(charactersIn: "…"))
        // The same second can also have a line of transcript, so the words decide.
        if detail.segments.contains(where: { $0.startMs == atMs && $0.bestText.contains(words) }) { return nil }
        return detail.screens.first { $0.atMs == atMs && $0.text?.contains(words) == true }
    }

    static func nearest(in segments: [Segment], _ atMs: Int) -> Segment? {
        segments.last { $0.startMs <= atMs } ?? segments.first
    }

    /// Two lines on each side.
    static func spoken(in segments: [Segment], _ atMs: Int) -> ArraySlice<Segment> {
        guard let middle = segments.lastIndex(where: { $0.startMs <= atMs }) ?? segments.indices.first else { return [] }
        return segments[max(0, middle - 2)..<min(segments.count, middle + 3)]
    }
}
