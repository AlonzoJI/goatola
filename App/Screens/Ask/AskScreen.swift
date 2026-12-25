import GoatolaAsk
import GoatolaKit
import GoatolaLook
import SwiftUI

/// The transcript with its corrections beside Ask, during a meeting or after it.
struct AskScreen: View {
    let meetingID: String
    @Environment(AppModel.self) private var app
    @State private var sessions: Sessions?

    private struct Sessions {
        let ask: AskSession
        let corrections: CorrectionSession
    }

    var body: some View {
        // A task on an empty view never starts, so the stack is always there.
        VStack(alignment: .leading, spacing: 0) {
            if let sessions {
                if let detail = sessions.ask.detail {
                    AskPage(
                        detail: detail, recording: recording, ask: sessions.ask, corrections: sessions.corrections)
                } else if sessions.ask.hasLoaded {
                    Text("This meeting is not in the library.").textStyle(.body).padding(56)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task {
            let store = app.services.store
            let sessions = Sessions(
                ask: AskSession(meetingID: meetingID, store: store) { [app] in try app.askAgent() },
                corrections: CorrectionSession(meetingID: meetingID, store: store) { [app] in try app.corrector() })
            self.sessions = sessions
            await sessions.ask.watch()
        }
    }

    private var recording: Recording? { app.recording?.id == meetingID ? app.recording : nil }
}

private struct AskPage: View {
    let detail: MeetingDetail
    let recording: Recording?
    let ask: AskSession
    let corrections: CorrectionSession
    /// The line an answer came from.
    @State private var source: Segment.ID?
    @LookScale private var scale

    var body: some View {
        VStack(spacing: 0) {
            MeetingBar(detail: detail, recording: recording)
            AskColumns(scale: scale) {
                TranscriptColumn(
                    segments: detail.segments, recording: recording, corrections: corrections, source: $source)
                AskColumn(detail: detail, recording: recording, ask: ask) { atMs, id in
                    corrections.clear()
                    // A transcript written again from the audio has new IDs, but the time still holds.
                    source = detail.segments.first { $0.id == id }?.id
                        ?? detail.segments.last { $0.startMs <= atMs }?.id ?? detail.segments.first?.id
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The design's two columns. They stack when the text is too large to sit side by side.
private struct AskColumns: Layout {
    let scale: CGFloat
    private let gap = CGSize(width: 72, height: 32)
    private let margins = EdgeInsets(top: 34, leading: 56, bottom: 36, trailing: 56)

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    // Without these, SwiftUI places both columns again each time it asks about alignment.
    func explicitAlignment(
        of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? { nil }
    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? { nil }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let area = CGRect(
            x: bounds.minX + margins.leading, y: bounds.minY + margins.top,
            width: max(0, bounds.width - margins.leading - margins.trailing),
            height: max(0, bounds.height - margins.top - margins.bottom))
        if area.width < 700 * scale {
            let height = max(0, area.height - gap.height) / 2
            for (index, view) in subviews.enumerated() {
                view.place(
                    at: CGPoint(x: area.minX, y: area.minY + CGFloat(index) * (height + gap.height)),
                    proposal: ProposedViewSize(width: area.width, height: height))
            }
        } else {
            // 480 and 380 points in the design, which share what is left over or missing.
            let room = area.width - gap.width
            let spare = room - 860
            let first = spare >= 0 ? 480 + spare / 2 : room * 480 / 860
            subviews[0].place(at: area.origin, proposal: ProposedViewSize(width: first, height: area.height))
            subviews[1].place(
                at: CGPoint(x: area.minX + first + gap.width, y: area.minY),
                proposal: ProposedViewSize(width: room - first, height: area.height))
        }
    }
}
