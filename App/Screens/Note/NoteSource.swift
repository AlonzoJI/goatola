import GoatolaKit
import GoatolaLook
import SwiftUI

/// Where a gray line came from.
struct NoteSource: Equatable {
    var segments: [Segment]
    var screen: Screen?
    /// Where to start listening.
    var startMs: Int?

    init(_ block: NoteBlock, in detail: MeetingDetail) {
        let ids = Set(block.segmentIDs)
        segments = detail.segments.filter { ids.contains($0.id) }
        let cited = detail.screens.filter { block.screenIDs.contains($0.id) }.min { $0.atMs < $1.atMs }
        startMs = segments.first?.startMs ?? cited?.atMs
        // A screen is saved only when it changes, so the last one saved was still showing.
        screen = cited ?? startMs.flatMap { start in detail.screens.filter { $0.atMs <= start }.max { $0.atMs < $1.atMs } }
    }
}

/// The horn, with the quote and the screen behind the chosen line.
struct NoteSourcePane: View {
    let detail: MeetingDetail
    let block: NoteBlock?
    let playback: Playback
    /// Playing during a recording would put this meeting into that one.
    let isRecording: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        let source = block.map { NoteSource($0, in: detail) }
        VStack(alignment: .leading, spacing: 22) {
            if !detail.segments.isEmpty {
                Horn(segments: detail.segments, highlighted: Set(source?.segments.map(\.id) ?? [])).frame(height: 280)
            }
            if let source {
                if !source.segments.isEmpty { quote(source.segments) }
                if let video = detail.video, let start = source.startMs {
                    watch(video, start)
                } else if let folder = detail.meeting.audioPath, let start = source.startMs {
                    play(URL(filePath: folder, directoryHint: .isDirectory), start)
                }
                if let screen = source.screen { ScreenThen(screen: screen).id(screen.id) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func quote(_ segments: [Segment]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(segments) { segment in
                Text(verbatim: segment.bestText)
                    .textStyle(segment.source == .mic ? .quote : .quote.weight(.medium))
                    .foregroundStyle(.look(segment.source == .mic ? .gray : .ink))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityLabel(Text(verbatim: "\(segment.speaker(.onScreen)): \(segment.bestText)"))
            }
        }
    }

    /// Takes the place of Play, because a video has no audio on this Mac.
    private func watch(_ video: Video, _ start: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button("Watch from \(LookFormat.clock(start))") { app.watch(video.url(atMs: start)) }
                .buttonStyle(.look(.marigold, size: .regular))
                .help("Opens YouTube in your browser")
                .accessibilityHint("Opens YouTube in your browser")
            if isRecording {
                Text("Its sound will be in your recording.").textStyle(.detail).foregroundStyle(.look(.gray))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func play(_ folder: URL, _ start: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(playback.isPlaying ? "Stop playing" : "Play from \(LookFormat.clock(start))") {
                if playback.isPlaying { playback.stop() } else { playback.play(folder, fromMs: start) }
            }
            .buttonStyle(.look(.marigold, size: .regular))
            .disabled(isRecording)
            if isRecording {
                Text("You can listen after you stop recording.").textStyle(.detail).foregroundStyle(.look(.gray))
            } else if let problem = playback.problem {
                Text(problem).textStyle(.detail).foregroundStyle(.look(.ink))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ScreenThen: View {
    let screen: Screen
    @State private var picture: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Group {
                if let picture {
                    Image(nsImage: picture).resizable().scaledToFit()
                } else {
                    MissingScreen()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            Text(verbatim: caption).textStyle(.detail).foregroundStyle(.look(.gray)).lineLimit(2)
        }
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(Text(verbatim: "On your screen then"))
        .accessibilityValue(Text(verbatim: screen.text ?? ""))
        .task { picture = screen.imagePath.flatMap(NSImage.init(contentsOfFile:)) }
    }

    private var caption: String {
        let first = screen.text?.split(whereSeparator: \.isNewline).first.map(String.init)
        return first.map { "On your screen then, \($0)" } ?? "On your screen then"
    }
}

/// Stands in for a picture that has been deleted. Its text is still in the library.
private struct MissingScreen: View {
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 7) {
                bar(118, 8, .gray)
                bar(97, 5, .faint)
                bar(113, 5, .faint)
                bar(82, 5, .gray)
                bar(102, 5, .faint)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 7) {
                bar(36, 5, .faint)
                bar(36, 5, .faint)
                bar(46, 5, .gray)
                bar(36, 5, .faint)
            }
            .padding(.top, 15)
        }
        .padding(12)
        .frame(height: 112, alignment: .top)
        .background(.look(.quietButton))
    }

    private func bar(_ width: CGFloat, _ height: CGFloat, _ color: Palette) -> some View {
        RoundedRectangle(cornerRadius: 2).fill(.look(color)).frame(width: width, height: height)
    }
}
