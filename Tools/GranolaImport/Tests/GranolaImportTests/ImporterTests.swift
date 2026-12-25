import Foundation
import GoatolaKit
import GoatolaStore
import Testing

@testable import GranolaImport

/// A made-up export folder and library, gone when the test ends.
final class Place {
    let root = URL.temporaryDirectory.appending(path: "granola-import-\(UUID().uuidString)", directoryHint: .isDirectory)
    var export: URL { root.appending(path: "export", directoryHint: .isDirectory) }
    var library: StoreFolder { StoreFolder(root: root.appending(path: "library", directoryHint: .isDirectory)) }

    init() throws { try FileManager.default.createDirectory(at: export, withIntermediateDirectories: true) }

    deinit { try? FileManager.default.removeItem(at: root) }

    func write(_ name: String, _ text: String) throws {
        try Data(text.utf8).write(to: export.appending(path: name))
    }

    func write(
        _ id: String, title: String = "Weekly", notes: String? = nil, summary: String? = nil, words: [String]? = nil
    ) throws {
        var meeting: [String: Any] = ["id": id, "title": title, "start": "2026-09-14T15:00:00-04:00"]
        meeting["guests"] = [["name": "Ana", "email": "ana@example.com"]]
        meeting["privateNotes"] = notes ?? NSNull()
        meeting["summary"] = summary ?? NSNull()
        meeting["transcript"] = words.map { $0.map { ["speaker": "them", "text": $0] } } ?? NSNull()
        try JSONSerialization.data(withJSONObject: meeting).write(to: export.appending(path: "\(id).json"))
    }

    /// Five good meetings with a broken file in the middle.
    func fill() throws {
        try write("a", notes: "ask about rent", summary: "### Rent\n- It went up", words: ["Hello", "Bye"])
        try write("b", summary: "- No transcript here")
        try write("c", words: ["Only words 🐐"])
        try write("d", title: "Weekly", notes: "- just\n  - notes")
        try write("cc-broken.json", #"{"id": "cc", "title": "Weekly", "sta"#)
        try write("e", title: "Émile’s \"café\" / 100% \u{1F410}")
        try write("readme.txt", "not a meeting")
    }

    func everything() async throws -> [MeetingDetail] {
        let store = try SQLiteMeetingStore(folder: library)
        var details: [MeetingDetail] = []
        for row in try await store.meetings(MeetingFilter()) { details.append(try #require(await store.detail(row.id))) }
        return details
    }

    func importAll() async throws -> ImportReport {
        try await Importer(store: SQLiteMeetingStore(folder: library)).run(ExportFolder.files(in: export))
    }
}

@Suite struct ImporterTests {
    @Test func addsEveryReadableMeeting() async throws {
        let place = try Place()
        try place.fill()
        let report = try await place.importAll()
        #expect(report.files == 6 && report.new == 5 && report.alreadyThere == 0 && report.filledIn == 0)
        #expect(report.newWithTranscript == 2 && report.newWithSummary == 2 && report.newWithNotes == 2)
        #expect(report.problems == [.init(file: "cc-broken.json", reason: "it is not complete JSON")])

        let meetings = Dictionary(uniqueKeysWithValues: try await place.everything().map { ($0.id, $0) })
        #expect(meetings.keys.sorted() == ["granola-a", "granola-b", "granola-c", "granola-d", "granola-e"])
        #expect(meetings.values.allSatisfy { $0.meeting.audioPath == nil })
        #expect(meetings.values.allSatisfy { $0.guests == [Guest(name: "Ana", email: "ana@example.com")] })
        let a = try #require(meetings["granola-a"])
        #expect(a.segments.map(\.text) == ["Hello", "Bye"])
        #expect(a.notes?.raw.lines.map(\.text) == ["ask about rent"])
        #expect(a.notes?.best?.blocks.map(\.text) == ["Rent", "It went up", "My notes", "ask about rent"])
        #expect(a.notes?.model == "Granola" && a.notes?.provider == nil)
        #expect(a.meeting.status == .finished && a.meeting.endedAt != nil)
        #expect(meetings["granola-b"]?.meeting.status == .finished)
        #expect(meetings["granola-c"]?.meeting.status == .transcribed)
        #expect(meetings["granola-d"]?.meeting.status == .finished)
        #expect(meetings["granola-d"]?.notes?.best == nil)
        #expect(meetings["granola-e"]?.meeting.title == "Émile’s \"café\" / 100% 🐐")
    }

    @Test func importedMeetingsCanBeSearched() async throws {
        let place = try Place()
        try place.fill()
        _ = try await place.importAll()
        let store = try SQLiteMeetingStore(folder: place.library)
        for (words, id) in [("rent", "granola-a"), ("Bye", "granola-a"), ("just", "granola-d"), ("Émile", "granola-e")] {
            #expect(try await store.search(words, folderID: nil, dates: nil).contains { $0.meetingID == id })
        }
    }

    @Test func secondRunChangesNothing() async throws {
        let place = try Place()
        try place.fill()
        _ = try await place.importAll()
        let before = try await place.everything()
        let report = try await place.importAll()
        #expect(!report.changesAnything && report.alreadyThere == 5 && report.problems.count == 1)
        #expect(try await place.everything() == before)
    }

    @Test func keepsChangesMadeInGoatola() async throws {
        let place = try Place()
        try place.write("a", notes: "mine", summary: "- Old", words: ["Hello"])
        _ = try await place.importAll()
        let store = try SQLiteMeetingStore(folder: place.library)
        var detail = try #require(await store.detail("granola-a"))
        detail.meeting.title = "Renamed"
        try await store.save(detail.meeting, guests: [])
        try await store.saveEditedNote(NoteDocument(summary: "Edited.", blocks: []), for: "granola-a")
        let before = try await place.everything()

        try place.write("a", title: "From Granola", notes: "other", summary: "- New", words: ["Other"])
        #expect(try await place.importAll().alreadyThere == 1)
        #expect(try await place.everything() == before)
    }

    @Test func fillsInWhatWasMissing() async throws {
        let place = try Place()
        try place.write("a", notes: "mine")
        _ = try await place.importAll()
        try place.write("a", notes: "mine", summary: "- Sum", words: ["Hello"])
        #expect(try await place.importAll().filledIn == 1)
        let detail = try #require(try await place.everything().first)
        #expect(detail.segments.count == 1 && detail.meeting.status == .finished && detail.meeting.endedAt != nil)
        // The user's line in the note still points at the line saved the first time.
        #expect(detail.notes?.best?.blocks.last?.rawLineID == detail.notes?.raw.lines.first?.id)
        #expect(try await place.importAll().alreadyThere == 1)
    }

    @Test func finishesARunThatWasStopped() async throws {
        let place = try Place()
        try place.write("a", words: ["Hello"])
        let store = try SQLiteMeetingStore(folder: place.library)
        // Stopped after the meeting was saved and before its transcript was.
        try await store.save(
            Meeting(id: "granola-a", title: "Weekly", startedAt: .now, status: .finished), guests: [])
        #expect(try await place.importAll().filledIn == 1)
        #expect(try await place.everything().first?.meeting.status == .transcribed)
    }

    @Test func leavesOutASecondFileForOneMeeting() async throws {
        let place = try Place()
        try place.write("a", words: ["First"])
        try place.write("b.json", #"{"id": "a", "start": "2026-09-14T15:00:00Z", "transcript": [{"text": "Second"}]}"#)
        let report = try await place.importAll()
        #expect(report.new == 1)
        #expect(report.problems == [.init(file: "b.json", reason: "it has the same id as a.json, so it was left out")])
        #expect(try await place.everything().first?.segments.map(\.text) == ["First"])
    }
}
