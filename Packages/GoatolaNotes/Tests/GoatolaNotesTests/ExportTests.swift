import Foundation
import GoatolaKit
import Testing

@testable import GoatolaNotes

@Suite final class ExportTests {
    private let exporter = ObsidianExporter()
    private let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func save(_ detail: MeetingDetail, replace: Bool = false) async throws -> ExportResult {
        try await exporter.save(detail, to: folder, includeTranscript: false, replaceEdited: replace)
    }

    /// Saves and records the result on the meeting, as the store would.
    private func saved(_ detail: MeetingDetail) async throws -> MeetingDetail {
        guard case .saved(let path, let hash) = try await save(detail) else { throw CocoaError(.fileWriteUnknown) }
        var detail = detail
        detail.meeting.exportPath = path
        detail.meeting.exportHash = hash
        return detail
    }

    @Test func sampleMatchesTheSpec() throws {
        #expect(try exporter.markdown(for: Sample.meeting, includeTranscript: false) == Fixture.text("spec-sample.md"))
        #expect(exporter.fileName(for: Sample.meeting) == "2026-12-20 Mock product case.md")
    }

    @Test func awkwardTextStaysSafe() throws {
        let detail = MeetingDetail(
            meeting: Meeting(
                id: "123", title: "Q&A: \"fast\" [draft] / #2", startedAt: Sample.meeting.meeting.startedAt,
                status: .noteFailed),
            guests: [Guest(name: "Ana \"AJ\" [Diaz]"), Guest(name: nil, email: "lee@example.com")],
            segments: [
                Segment(id: 1, meetingID: "123", source: .mic, startMs: 4_000, endMs: 5_000, text: "See ![x](http://example.com/a.png)\nand <b>"),
                Segment(id: 2, meetingID: "123", source: .system, startMs: 3_661_000, endMs: 3_662_000, text: "wrong", correctedText: "The fixed words"),
            ],
            notes: MeetingNotes(
                meetingID: "123",
                raw: RawNotes(lines: [RawLine(text: "typed only"), RawLine(text: "under it", indent: 3), RawLine(text: " "), RawLine(text: "last")]),
                updatedAt: .now))
        #expect(try exporter.markdown(for: detail, includeTranscript: true) == Fixture.text("awkward.md"))
        #expect(exporter.fileName(for: detail) == "2026-12-20 Q&A fast draft 2.md")
    }

    @Test func editedNoteOwnersAndDoneStepsAreExported() {
        var detail = Sample.meeting
        detail.notes?.edited = NoteDocument(
            summary: "",
            blocks: [NoteBlock(author: .ai, kind: .nextStep, text: "Send it", owner: "Sam", isDone: true)])
        #expect(exporter.markdown(for: detail, includeTranscript: false).hasSuffix("---\n\n- [x] Send it (Sam)\n"))
    }

    @Test(arguments: [("", "2026-12-20 Meeting.md"), ("../..", "2026-12-20 Meeting.md"), ("a\n\tb  c. ", "2026-12-20 a b c.md")])
    func fileNamesAreClean(title: String, expected: String) {
        var detail = Sample.meeting
        detail.meeting.title = title
        #expect(exporter.fileName(for: detail) == expected)
        detail.meeting.title = String(repeating: "\u{1F410}", count: 300)
        #expect(exporter.fileName(for: detail).utf8.count <= 255)
    }

    @Test func asksBeforeReplacingAnEditedFile() async throws {
        var detail = try await saved(Sample.meeting)
        let url = URL(filePath: try #require(detail.meeting.exportPath))
        detail.meeting.title = "A new title"
        detail = try await saved(detail)
        #expect(detail.meeting.exportPath == url.path(percentEncoded: false))
        #expect(try String(contentsOf: url, encoding: .utf8).contains("title: A new title"))

        try "edited in Obsidian".write(to: url, atomically: true, encoding: .utf8)
        #expect(try await save(detail) == .editedElsewhere(path: url.path(percentEncoded: false)))
        #expect(try String(contentsOf: url, encoding: .utf8) == "edited in Obsidian")
        guard case .saved = try await save(detail, replace: true) else { return #expect(Bool(false)) }
        #expect(try String(contentsOf: url, encoding: .utf8).contains("title: A new title"))
    }

    @Test func neverReplacesAnotherMeetingWithTheSameName() async throws {
        let first = try await saved(Sample.meeting)
        var second = Sample.meeting
        second.meeting.id = "another"
        second = try await saved(second)
        #expect(second.meeting.exportPath?.hasSuffix("2026-12-20 Mock product case 2.md") == true)
        #expect(try await save(first) == .saved(path: first.meeting.exportPath!, hash: first.meeting.exportHash!))
    }

    @Test func asksAboutAFileGoatolaDidNotWrite() async throws {
        let url = folder.appending(path: "2026-12-20 Mock product case.md")
        try "mine".write(to: url, atomically: true, encoding: .utf8)
        #expect(try await save(Sample.meeting) == .editedElsewhere(path: url.path(percentEncoded: false)))
    }

    @Test func missingFolderFails() async throws {
        await #expect(throws: (any Error).self) {
            try await exporter.save(
                Sample.meeting, to: folder.appending(path: "gone"), includeTranscript: false, replaceEdited: false)
        }
    }
}
