import GoatolaKit
import GoatolaLook
import SwiftUI

/// The videos attached to one meeting as background, with a way to add one from Library or take one off.
/// Attaching only changes the library. Shows nothing for a video.
struct VideoContext: View {
    let meetingID: String
    @Environment(AppModel.self) private var app
    @LookScale private var scale
    /// Nil until the library has answered.
    @State private var attached: [ContextVideo]?
    @State private var isChoosing = false
    @State private var isBusy = false
    @State private var problem: String?

    var body: some View {
        // A task on an empty view never starts, so the stack is always there.
        VStack(alignment: .leading, spacing: 8) {
            if !Video.isVideo(meetingID: meetingID) {
                Text("Videos").textStyle(.label).accessibilityAddTraits(.isHeader)
                if let attached { content(attached) }
                if let problem {
                    Text(verbatim: problem).textStyle(.detail).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .foregroundStyle(.look(.ink))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Videos")
        .task(id: meetingID) { await load() }
    }

    @ViewBuilder private func content(_ videos: [ContextVideo]) -> some View {
        ForEach(videos) { video in
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(verbatim: video.title).textStyle(.body).lineLimit(2).help(video.title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { change { try await $0.detachVideo(video.id, from: meetingID) } } label: {
                    Text("Remove").textStyle(.detail).underline().contentShape(Rectangle())
                }
                .buttonStyle(.plain).fixedSize()
                .accessibilityLabel(Text(verbatim: "Remove \(video.title)"))
            }
        }
        .disabled(isBusy)
        if videos.count >= ContextVideo.most {
            words("A meeting can have \(ContextVideo.most) videos. Remove one to add another.")
        } else {
            Button(isChoosing ? "Cancel" : "Add a video") { isChoosing.toggle() }
                .buttonStyle(.look(.quiet, size: .regular)).disabled(isBusy)
            if isChoosing {
                VideoChoices(leavingOut: Set(videos.map(\.id))) { row in
                    isChoosing = false
                    change { try await $0.attachVideo(row.id, to: meetingID) }
                }
                .disabled(isBusy)
            }
        }
        words(
            "Videos explain terms and what a good answer looks like. Your model gets them when it writes the note, and when the meeting can’t answer a question. That is about 3 cents each time for every hour of video."
        )
    }

    private func words(_ text: String) -> some View {
        Text(verbatim: text).textStyle(.detail).foregroundStyle(.look(.gray)).fixedSize(horizontal: false, vertical: true)
    }

    private func load() async {
        guard !Video.isVideo(meetingID: meetingID) else { return }
        do { attached = try await app.services.store.detail(meetingID)?.contextVideos ?? [] } catch {
            problem = "The videos could not be read. Quit Goatola and open it again."
        }
    }

    private func change(_ body: @escaping (any MeetingStore) async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true
        problem = nil
        Task {
            do { try await body(app.services.store) } catch {
                problem =
                    switch error {
                    case StoreError.tooManyVideos: "This meeting already has \(ContextVideo.most) videos."
                    case StoreError.notFound: "That video is not in your library anymore."
                    default: "The videos could not be changed. Check that this Mac has free space, then try again."
                    }
            }
            await load()
            isBusy = false
        }
    }
}

/// The videos in Library, newest first, to pick one from.
struct VideoChoices: View {
    var leavingOut: Set<String> = []
    let choose: (MeetingRow) -> Void
    @Environment(AppModel.self) private var app
    @LookScale private var scale
    @State private var rows: [MeetingRow]?
    @State private var hasFailed = false
    @State private var height: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasFailed {
                Text("The videos could not be read. Quit Goatola and open it again.").textStyle(.body)
            } else if let rows {
                let left = rows.filter { !leavingOut.contains($0.id) }
                if left.isEmpty {
                    Text(rows.isEmpty ? "There are no videos yet. Add one in Library first." : "Every video in Library is already here.")
                        .textStyle(.body).fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) { ForEach(left) { choice($0) } }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                    }
                    // As tall as the list until there is too much of it.
                    .frame(height: min(height, 210 * scale))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Videos in Library")
        .task {
            do { rows = try await app.services.store.meetings(MeetingFilter(kind: .videos)) } catch { hasFailed = true }
        }
    }

    private func choice(_ row: MeetingRow) -> some View {
        Button { choose(row) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: row.meeting.title).textStyle(.label).lineLimit(2).multilineTextAlignment(.leading)
                Text(verbatim: Self.about(row)).textStyle(.detail).foregroundStyle(.look(.gray)).lineLimit(1)
            }
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(row.meeting.title)
        .accessibilityLabel(Text(verbatim: "Add \(row.meeting.title), \(Self.about(row))"))
    }

    /// Such as "Example Product School, 9 minutes".
    private static func about(_ row: MeetingRow) -> String {
        let length = row.meeting.endedAt.map {
            LookFormat.length(minutes: max(1, Int(($0.timeIntervalSince(row.meeting.startedAt) / 60).rounded())))
        }
        return [row.video?.channel, length].compactMap(\.self).joined(separator: ", ")
    }
}
