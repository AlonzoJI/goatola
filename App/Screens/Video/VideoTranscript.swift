import GoatolaKit
import GoatolaLook
import SwiftUI

/// What the video says. Each time opens YouTube at that second.
struct VideoTranscript: View {
    let segments: [Segment]
    let video: Video
    @Environment(AppModel.self) private var app
    @LookScale private var scale

    var body: some View {
        // Room for the hour once there is one, so the words line up all the way down.
        let timeWidth: CGFloat = (segments.last?.startMs ?? 0) >= 3_600_000 ? 62 : 46
        // Beside very large text there is no room left for a column of times.
        let layout =
            scale > 1.4
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 14))
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(segments) { segment in
                    layout {
                        time(segment.startMs).frame(width: timeWidth * scale, alignment: .leading)
                        Text(verbatim: segment.bestText).textStyle(.transcript).foregroundStyle(.look(.ink))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.trailing, 14).padding(.bottom, 20)
            // Leaves room for the keyboard focus ring.
            .padding(.leading, 4)
        }
        .scrollIndicators(.automatic)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Transcript")
    }

    private func time(_ ms: Int) -> some View {
        Button { app.watch(video.url(atMs: ms)) } label: {
            Text(LookFormat.clock(ms)).textStyle(.detail).monospacedDigit().underline()
                .foregroundStyle(.look(.gray)).lineLimit(1).fixedSize()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Opens YouTube at \(LookFormat.clock(ms))")
        .accessibilityLabel("Watch from \(LookFormat.clock(ms))")
        .accessibilityHint("Opens YouTube in your browser")
    }
}
