import Foundation
import Testing

@testable import GoatolaKit

@Suite struct VideoTests {
    @Test func linksOpenTheRightSecond() {
        let video = Video(videoID: "arj7oStGLkU", channel: "TED")
        #expect(video.url.absoluteString == "https://www.youtube.com/watch?v=arj7oStGLkU")
        #expect(video.url(atMs: 75_900).absoluteString == "https://www.youtube.com/watch?v=arj7oStGLkU&t=75s")
        #expect(video.url(atMs: -5).absoluteString.hasSuffix("t=0s"))
    }

    @Test func aVideoIsNeverMeThemOrAGuest() {
        for style in [SpeakerStyle.written, .onScreen] {
            for source in AudioSource.allCases {
                #expect(Speaker.name(source, meetingID: Video.meetingID(for: "arj7oStGLkU"), style) == "Video")
            }
        }
        #expect(Sample.video.segments.allSatisfy { $0.speaker(.onScreen) == "Video" })
        #expect(Set(Sample.meeting.segments.map { $0.speaker(.written) }) == ["Me", "Them"])
        #expect(Set(Sample.meeting.segments.map { $0.speaker(.onScreen) }) == ["You", "Guest"])
    }

    @Test func theSampleVideoHoldsTogether() throws {
        let video = Sample.video
        #expect(video.meeting.isVideo && !Sample.meeting.meeting.isVideo)
        #expect(video.meeting.audioPath == nil && video.guests.isEmpty)
        #expect(video.id == video.video.map { Video.meetingID(for: $0.videoID) })
        #expect(video.video?.videoID.count == 11)
        for (one, next) in zip(video.segments, video.segments.dropFirst()) {
            #expect(one.startMs < one.endMs && one.endMs <= next.startMs)
        }
        let everyID = Sample.library.flatMap(\.segments).map(\.id)
        #expect(Set(everyID).count == everyID.count)
        let cited = try #require(video.notes?.enhanced).blocks.flatMap(\.segmentIDs)
        #expect(!cited.isEmpty && Set(video.segments.map(\.id)).isSuperset(of: cited))
        let data = try JSONEncoder().encode(video)
        #expect(try JSONDecoder().decode(MeetingDetail.self, from: data) == video)
    }

    @Test func theFakeStoreAddsAttachesAndDeletes() async throws {
        let store = FakeMeetingStore()
        let id = Sample.video.id
        #expect(await store.meetings(MeetingFilter(kind: .videos)).map(\.id) == [id])
        #expect(await store.meetings(MeetingFilter(kind: .meetings)).count == Sample.library.count - 1)
        #expect(await store.search("workaround", folderID: nil, dates: nil, kind: .meetings).isEmpty)
        #expect(await store.search("workaround", folderID: nil, dates: nil, kind: .videos).isEmpty == false)

        try await store.attachVideo(id, to: Sample.meeting.id)
        try await store.attachVideo(id, to: Sample.meeting.id)
        #expect(await store.detail(Sample.meeting.id)?.contextVideos == [try #require(Sample.video.asContextVideo)])
        await #expect(throws: StoreError.notFound(id)) { try await store.attachVideo(id, to: id) }
        for letter in ["a", "b", "c"] {
            let videoID = String(repeating: letter, count: 11)
            let meeting = Meeting(id: Video.meetingID(for: videoID), title: letter, startedAt: .now, status: .transcribed)
            await store.addVideo(Video(videoID: videoID, channel: "x"), as: meeting, passages: [])
        }
        try await store.attachVideo("youtube-aaaaaaaaaaa", to: Sample.meeting.id)
        try await store.attachVideo("youtube-bbbbbbbbbbb", to: Sample.meeting.id)
        await #expect(throws: StoreError.tooManyVideos) {
            try await store.attachVideo("youtube-ccccccccccc", to: Sample.meeting.id)
        }
        await store.deleteMeeting(id)
        #expect(await store.detail(Sample.meeting.id)?.contextVideos.map(\.title) == ["a", "b"])
        await store.detachVideo("youtube-aaaaaaaaaaa", from: Sample.meeting.id)
        #expect(await store.detail(Sample.meeting.id)?.contextVideos.map(\.title) == ["b"])
    }

    @Test func theFakeStoreKeepsVideosItStartsWith() async {
        var meeting = Sample.meeting
        meeting.contextVideos = [Sample.video.asContextVideo].compactMap(\.self)
        let store = FakeMeetingStore(meetings: [meeting])
        #expect(await store.detail(meeting.id)?.contextVideos == meeting.contextVideos)
    }

    @Test func aTemplatesCopyOfAVideoIsKnown() throws {
        let video = try #require(Sample.video.asContextVideo)
        #expect(TemplateFile(templateID: "t", name: video.title, text: video.copy).isVideo)
        #expect(video.copy.contains(video.segments[3].text))
        #expect(!TemplateFile(templateID: "t", name: "Rubric", text: "A video helps.").isVideo)
    }

    @Test func theFakeFetcherAnswersOrFails() async throws {
        let video = try await FakeVideoFetcher().video("arj7oStGLkU")
        #expect(video.videoID == "arj7oStGLkU" && !video.passages.isEmpty)
        await #expect(throws: VideoFetchError.captionsOff) { try await FakeVideoFetcher(error: .captionsOff).video("x") }
    }
}
