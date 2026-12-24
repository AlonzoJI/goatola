import Foundation
import GoatolaKit
import Testing

@testable import GoatolaStore

@Suite struct CleanupTests {
    private let ended = Date(timeIntervalSince1970: 1_800_000_000)

    /// A meeting with both tracks and one picture on disk.
    private func add(_ status: MeetingStatus, to store: SQLiteMeetingStore) async throws -> (audio: URL, picture: URL) {
        let id = status.rawValue
        let audio = store.folder.recording(for: id)
        let picture = store.folder.screens(for: id).appending(path: "1.png")
        for source in AudioSource.allCases { try write("sound", to: RecordingFiles.url(for: source, in: audio)) }
        try write("picture", to: picture)
        try await store.save(
            Meeting(
                id: id, title: "Call", startedAt: ended.addingTimeInterval(-3_600), endedAt: ended, status: status,
                audioPath: audio.path), guests: nil)
        try await store.append(heard("spoken words"), to: id)
        try await store.saveRawNotes(Sample.rawNotes, for: id)
        try await store.addScreen(CapturedScreen(atMs: 0, imagePath: picture.path, text: "Read from it"), to: id)
        return (audio, picture)
    }

    @Test(arguments: [(6, false), (7, true), (8, true)])
    func deletesFilesAfterSevenDays(days: Int, isDeleted: Bool) async throws {
        let store = try makeStore()
        let files = try await add(.finished, to: store)
        let changed = try await store.cleanUp(now: ended.addingTimeInterval(Double(days) * 86_400), keepDays: 7)
        #expect(changed == (isDeleted ? ["finished"] : []))
        #expect(exists(files.audio) == !isDeleted)
        #expect(exists(files.picture) == !isDeleted)

        let detail = try #require(try await store.detail("finished"))
        #expect((detail.meeting.audioPath == nil) == isDeleted)
        #expect((detail.screens.first?.imagePath == nil) == isDeleted)
        #expect(detail.screens.first?.text == "Read from it")
        #expect(detail.segments.map(\.text) == ["spoken words"])
        #expect(detail.notes?.raw == Sample.rawNotes)
        #expect(try await !store.search("spoken", folderID: nil, dates: nil).isEmpty)
    }

    @Test(arguments: [6, 7, 8, 400])
    func keepsARecordingWithoutAFinishedTranscript(days: Int) async throws {
        let store = try makeStore()
        for status in MeetingStatus.allCases where !status.hasFinishedTranscript {
            let files = try await add(status, to: store)
            let changed = try await store.cleanUp(now: ended.addingTimeInterval(Double(days) * 86_400), keepDays: 7)
            #expect(changed.isEmpty)
            #expect(exists(RecordingFiles.url(for: .mic, in: files.audio)) && exists(files.picture))
            #expect(try await store.detail(status.rawValue)?.meeting.audioPath == files.audio.path)
        }
    }

    @Test func carriesOnWhenFilesAreAlreadyGone() async throws {
        let store = try makeStore()
        let files = try await add(.finished, to: store)
        try FileManager.default.removeItem(at: files.audio)
        let later = ended.addingTimeInterval(8 * 86_400)
        #expect(try await store.cleanUp(now: later, keepDays: 7) == ["finished"])
        #expect(try await store.cleanUp(now: later, keepDays: 7).isEmpty)
    }

    @Test func takesOnlyTheAudioFromAFolderElsewhere() async throws {
        let store = try makeStore()
        let elsewhere = temporaryFolder().root
        for source in AudioSource.allCases { try write("sound", to: RecordingFiles.url(for: source, in: elsewhere)) }
        try write("keep", to: elsewhere.appending(path: "other.txt"))
        try await store.save(
            Meeting(id: "a", title: "", startedAt: ended, status: .finished, audioPath: elsewhere.path), guests: nil)
        try await store.cleanUp(now: ended.addingTimeInterval(8 * 86_400), keepDays: 7)
        #expect(!exists(RecordingFiles.url(for: .mic, in: elsewhere)))
        #expect(exists(elsewhere.appending(path: "other.txt")))
    }

    @Test func aBadPathCannotDeleteTheLibrary() async throws {
        let store = try makeStore()
        _ = try await add(.transcribing, to: store)
        for path in [store.folder.root.path, store.folder.recordings.path, store.folder.recordings.path + "/x/../.."] {
            try store.folder.removeAudio(at: path)
        }
        #expect(exists(store.folder.database))
        #expect(exists(store.folder.recording(for: "transcribing")))
    }

    @Test func deletingAMeetingOrAScreenDeletesItsFiles() async throws {
        let store = try makeStore()
        let files = try await add(.finished, to: store)
        let screen = try #require(try await store.detail("finished")?.screens.first)
        try await store.deleteScreen(screen.id)
        #expect(!exists(files.picture))
        #expect(try await store.search("read from it", folderID: nil, dates: nil).isEmpty)
        try await store.deleteMeeting("finished")
        #expect(!exists(files.audio))
        #expect(try await store.detail("finished") == nil)
    }

    @Test func dailyCleanupRunsAtOnceAndStops() async throws {
        let store = try makeStore()
        let files = try await add(.finished, to: store)
        let task = Task { await store.cleanUpDaily(keepDays: { -100_000 }) }
        for _ in 0..<200 where exists(files.audio) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!exists(files.audio))
        task.cancel()
        await task.value
    }
}
