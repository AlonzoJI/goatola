import Foundation
import GoatolaKit
import GoatolaVideos

extension AppModel {
    static let videoTemplateID = "video-notes"

    /// Adds a video and opens it, or opens the one already there. Nothing is added unless all of it worked.
    ///
    /// Pass what Jared pasted when YouTube would not give the captions. Its times are needed, and YouTube is then only
    /// asked for the title and channel. Use `videoWords` to show what went wrong.
    func addVideo(_ link: String, pasted: String? = nil) async throws {
        let opened = page
        guard let videoID = VideoLink.videoID(in: link) else { throw VideoFetchError.notALink }
        let id = Video.meetingID(for: videoID)
        let store = services.store
        if let known = try await store.detail(id) { return open(known.meeting) }

        let fetched: FetchedVideo
        if let pasted {
            let passages = PastedTranscript.passages(in: pasted)
            guard let last = passages.last else { throw VideoFetchError.noTimes }
            let name = await services.videos.name(of: videoID) ?? .unknown(videoID)
            fetched = FetchedVideo(
                videoID: videoID, title: name.title, channel: name.channel, lengthMs: last.endMs, lang: nil,
                passages: passages)
        } else {
            fetched = try await services.videos.video(videoID)
        }
        try Task.checkCancellation()

        let template = try await store.templateVersions(Self.videoTemplateID).first
        let addedAt = Date.now
        let meeting = Meeting(
            id: id, title: fetched.title, startedAt: addedAt,
            endedAt: addedAt.addingTimeInterval(Double(fetched.lengthMs) / 1_000), templateID: template?.templateID,
            templateVersion: template?.version, status: .transcribed)
        try await store.addVideo(
            Video(videoID: videoID, channel: fetched.channel, lang: fetched.lang), as: meeting, passages: fetched.passages)
        // Getting captions can take a while. Jared may be somewhere else by now, so leave that page alone.
        if page == opened { page = .video(meetingID: id) }
    }

    static func videoWords(for error: any Error) -> String {
        (error as? VideoFetchError)?.message
            ?? "The video could not be saved. Check that this Mac has free space, then try again."
    }
}
