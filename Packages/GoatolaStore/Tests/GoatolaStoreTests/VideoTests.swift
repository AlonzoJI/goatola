import Foundation
import GRDB
import GoatolaKit
import Testing

@testable import GoatolaStore

@Suite struct VideoTests {
    private let store: SQLiteMeetingStore

    init() throws { store = try makeStore() }

    private func addVideo(_ videoID: String, _ words: String = "design the goal first") async throws -> String {
        let id = Video.meetingID(for: videoID)
        try await store.addVideo(
            Video(videoID: videoID, channel: "Example"),
            as: Meeting(id: id, title: "Video \(videoID)", startedAt: .now, status: .transcribed),
            passages: [CaptionLine(startMs: 0, endMs: 20_000, text: words)])
        return id
    }

    private func addMeeting(_ id: String = "a") async throws {
        try await store.save(Meeting(id: id, title: "Call", startedAt: .now, status: .finished), guests: nil)
        try await store.append(heard("we talked about the goal"), to: id)
    }

    private func count(_ table: String) async throws -> Int? {
        try await store.pool.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM \(table)") }
    }

    @Test func aWholeVideoComesBackTheSame() async throws {
        let saved = try await store.add(Sample.video)
        #expect(saved.meeting == Sample.video.meeting)
        #expect(saved.video == Sample.video.video)
        #expect(saved.segments.map(\.text) == Sample.video.segments.map(\.text))
        #expect(saved.segments.allSatisfy { $0.source == .system && $0.speaker(.written) == "Video" })
        #expect(try await store.meetings(MeetingFilter()).first?.video == saved.video)
        #expect(try await store.search("workaround", folderID: nil, dates: nil).contains { $0.atMs == 184_000 })
    }

    @Test func addingAVideoTwiceKeepsTheFirst() async throws {
        let id = try await addVideo("aaaaaaaaaaa")
        try await store.saveRawNotes(RawNotes(lines: [RawLine(text: "mine")]), for: id)
        _ = try await addVideo("aaaaaaaaaaa", "something else")
        let detail = try #require(try await store.detail(id))
        #expect(detail.segments.map(\.text) == ["design the goal first"])
        #expect(detail.notes?.raw.lines.map(\.text) == ["mine"])
    }

    @Test func listsAndSearchTellVideosFromMeetings() async throws {
        let video = try await addVideo("aaaaaaaaaaa")
        try await addMeeting()
        #expect(try await store.meetings(MeetingFilter(kind: .videos)).map(\.id) == [video])
        #expect(try await store.meetings(MeetingFilter(kind: .meetings)).map(\.id) == ["a"])
        #expect(try await store.meetings(MeetingFilter()).count == 2)
        #expect(try await store.search("goal", folderID: nil, dates: nil, kind: .videos).map(\.meetingID) == [video])
        #expect(try await store.search("goal", folderID: nil, dates: nil, kind: .meetings).map(\.meetingID) == ["a"])
        #expect(try await store.search("goal", folderID: nil, dates: nil).count == 2)
        #expect(try await store.search("goal", folderID: "f", dates: nil, kind: .videos).isEmpty)
    }

    @Test func attachesUpToThreeInOrderAndTakesThemOff() async throws {
        try await addMeeting()
        var ids: [String] = []
        for letter in ["d", "b", "c", "a"] { ids.append(try await addVideo(String(repeating: letter, count: 11))) }
        for id in ids.prefix(3) { try await store.attachVideo(id, to: "a") }
        try await store.attachVideo(ids[0], to: "a")
        await #expect(throws: StoreError.tooManyVideos) { try await store.attachVideo(ids[3], to: "a") }
        let attached = try #require(try await store.detail("a")).contextVideos
        #expect(attached.map(\.meetingID) == Array(ids.prefix(3)))
        #expect(attached[0].segments.map(\.text) == ["design the goal first"])
        #expect(attached[0].title == "Video ddddddddddd")
        try await store.detachVideo(ids[1], from: "a")
        try await store.attachVideo(ids[3], to: "a")
        #expect(try await store.detail("a")?.contextVideos.map(\.meetingID) == [ids[0], ids[2], ids[3]])
        #expect(try await store.detail(ids[1]) != nil)
    }

    @Test func onlyAVideoGoesOnOnlyAMeeting() async throws {
        try await addMeeting()
        let video = try await addVideo("aaaaaaaaaaa")
        let other = try await addVideo("bbbbbbbbbbb")
        await #expect(throws: StoreError.notFound("a")) { try await store.attachVideo("a", to: "a") }
        await #expect(throws: StoreError.notFound(video)) { try await store.attachVideo(other, to: video) }
        await #expect(throws: StoreError.notFound("gone")) { try await store.attachVideo(video, to: "gone") }
    }

    @Test func deletingEitherSideRemovesItsRows() async throws {
        try await addMeeting("a")
        try await addMeeting("b")
        let video = try await addVideo("aaaaaaaaaaa")
        try await store.attachVideo(video, to: "a")
        try await store.attachVideo(video, to: "b")
        try await store.deleteMeeting("a")
        #expect(try await count("context_videos") == 1)
        #expect(try await store.detail(video)?.video != nil)
        try await store.deleteMeeting(video)
        #expect(try await count("context_videos") == 0)
        #expect(try await count("videos") == 0)
        #expect(try await store.detail("b")?.contextVideos.isEmpty == true)
    }

    @Test func watchersSeeAVideoComeAndGo() async throws {
        try await addMeeting()
        let video = try await addVideo("aaaaaaaaaaa")
        var details = store.watchDetail("a").makeAsyncIterator()
        #expect(try await details.next()??.contextVideos.isEmpty == true)
        try await store.attachVideo(video, to: "a")
        #expect(try await details.next()??.contextVideos.map(\.meetingID) == [video])
        try await store.detachVideo(video, from: "a")
        #expect(try await details.next()??.contextVideos.isEmpty == true)
    }

    @Test func cleanupLeavesVideosAlone() async throws {
        let saved = try await store.add(Sample.video)
        #expect(try await store.cleanUp(now: saved.meeting.startedAt.addingTimeInterval(86_400 * 90), keepDays: 7).isEmpty)
        #expect(try await store.detail(saved.id) == saved)
    }

    @Test func aVideoAnswerKeepsItsSource() async throws {
        try await addMeeting()
        let source = AnswerSource.video(videoID: "aaaaaaaaaaa", title: "Video", atMs: 90_000)
        try await store.addQuestion("What is RICE?", atMs: nil, answer: Answer(text: "A score.", sources: [source]), to: "a")
        #expect(try await store.detail("a")?.questions.first?.sources == [source])
    }
}
