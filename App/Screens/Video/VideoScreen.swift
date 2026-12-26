import GoatolaKit
import GoatolaLook
import SwiftUI

/// Rough notes beside a video's transcript. The video itself plays in the browser.
struct VideoScreen: View {
    let meetingID: String
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @LookScale private var scale
    @State private var detail: MeetingDetail?
    @State private var draft: RoughDraft?
    @State private var hasLoaded = false
    @State private var hasFailed = false
    @State private var attempt = 0
    /// Writing waits for this, so the note never uses the template that was chosen before.
    @State private var choosing: Task<Void, Never>?

    private var isWriting: Bool {
        app.finisher.work[meetingID] != nil || NoteRewrites.shared.running[meetingID] != nil
    }

    var body: some View {
        // A task on an empty view never starts, so the stack is always there.
        VStack(alignment: .leading, spacing: 6) {
            if hasFailed {
                Text("This video could not be read.").textStyle(.body)
                Button("Try again") { attempt += 1 }.buttonStyle(.look(.quiet, size: .regular))
            } else if let detail, let video = detail.video, let draft, draft.isLoaded {
                actions(detail, video).frame(maxWidth: .infinity, alignment: .trailing)
                columns(detail, video, draft)
            } else if hasLoaded {
                Text("This video is not in the library.").textStyle(.body)
            }
        }
        .padding(.horizontal, 56)
        .task(id: attempt) { await watch() }
        .onDisappear { if let draft { Task { await draft.saveNow() } } }
    }

    private func watch() async {
        let draft = self.draft ?? app.roughDraft(for: meetingID)
        self.draft = draft
        hasFailed = false
        do {
            try await draft.load()
            for try await new in app.services.store.watchDetail(meetingID) {
                detail = new
                hasLoaded = true
            }
        } catch { hasFailed = !(error is CancellationError) }
    }

    // MARK: Buttons at the top

    private func actions(_ detail: MeetingDetail, _ video: Video) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 28) { links(detail, video) }
            VStack(alignment: .trailing, spacing: 4) { links(detail, video) }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func links(_ detail: MeetingDetail, _ video: Video) -> some View {
        FolderMenu(meetingID: meetingID, folder: detail.folder)
        TemplateMenu(chosenID: detail.meeting.templateID) { choose($0) }.disabled(isWriting)
        Button { app.page = .ask(meetingID: meetingID) } label: { link("Transcript and Ask", .gray) }
        Button { openURL(video.url) } label: { link("Watch on YouTube", .ink) }
            .help("Opens the video in your browser")
    }

    private func link(_ name: String, _ color: Palette) -> some View {
        Text(name).textStyle(.navigation).foregroundStyle(.look(color)).contentShape(Rectangle())
    }

    private func choose(_ template: Template) {
        choosing = Task { [choosing] in
            await choosing?.value
            await app.useTemplate(template, forVideo: meetingID)
        }
    }

    // MARK: The page

    private func columns(_ detail: MeetingDetail, _ video: Video, _ draft: RoughDraft) -> some View {
        GeometryReader { area in
            // Counts room in lines of text, so larger text and a smaller window are treated alike.
            let isShort = area.size.height / scale < 560
            HStack(alignment: .top, spacing: 44) {
                Group {
                    if area.size.height / scale < 330 {
                        // Very large text leaves no room for everything at once.
                        ScrollView { notes(detail, video, draft, isShort: true, height: 150 * scale) }
                    } else {
                        notes(detail, video, draft, isShort: isShort, height: nil)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                VideoTranscript(segments: detail.segments, video: video)
                    .frame(width: min(440 * min(scale, 1.4), area.size.width * 0.44))
            }
        }
        .padding(.top, 10).padding(.bottom, 28)
    }

    /// Pass no height to let the rough notes fill the page.
    private func notes(
        _ detail: MeetingDetail, _ video: Video, _ draft: RoughDraft, isShort: Bool, height: CGFloat?
    ) -> some View {
        VStack(alignment: .leading, spacing: isShort ? 18 : 30) {
            VideoHeadline(
                title: detail.meeting.title, detail: VideoWords.channelAndLength(video, detail.meeting), isShort: isShort
            )
            .frame(maxWidth: 600 * scale, alignment: .leading)
            VideoNotes(draft: draft)
                .frame(maxWidth: 580 * scale, minHeight: height ?? 60, maxHeight: height ?? .infinity)
                .layoutPriority(-1)
            VideoWriting(detail: detail, draft: draft, isWriting: isWriting) { await choosing?.value }
        }
    }
}

/// The title in ink, then the channel and length in gray. A long title gets smaller letters, so both still show.
private struct VideoHeadline: View {
    let title: String
    let detail: String
    let isShort: Bool

    var body: some View {
        let isLong = title.count + detail.count > (isShort ? 70 : 110)
        TwoToneHeadline(title, detail: detail, style: isLong ? (isShort ? .row : .popoverHeadline) : .headline)
            .lineLimit(6)
            .help(title)
    }
}

/// Has the text to itself, so typing never draws the transcript again.
private struct VideoNotes: View {
    @Bindable var draft: RoughDraft
    @LookScale private var scale

    var body: some View {
        RoughNotesEditor(text: $draft.text, scale: scale)
            // The editor keeps room for the cursor, so this lines the words up with the headline.
            .padding(.leading, -NotesTextView.cursorRoom)
    }
}

enum VideoWords {
    static func channelAndLength(_ video: Video, _ meeting: Meeting) -> String {
        guard let endedAt = meeting.endedAt else { return "\(video.channel)." }
        let minutes = Int((endedAt.timeIntervalSince(meeting.startedAt) / 60).rounded())
        let length = minutes < 1 ? "under a minute" : LookFormat.length(minutes: minutes)
        // Keeps the number and its word on one line.
        return "\(video.channel), \(length.replacing(" ", with: "\u{00A0}"))."
    }
}

extension AppModel {
    /// Uses the newest version of the template. Nobody in a video plays a part, so that is never asked.
    func useTemplate(_ template: Template, forVideo meetingID: String) async {
        do {
            guard let version = try await services.store.templateVersions(template.id).first else {
                throw StoreError.notFound(template.id)
            }
            try await MeetingEditor(store: services.store).change(meetingID) {
                $0.templateID = version.templateID
                $0.templateVersion = version.version
                $0.myPart = nil
            }
        } catch {
            notice = "The template could not be changed. Check that this Mac has free space, then try again."
        }
    }
}
