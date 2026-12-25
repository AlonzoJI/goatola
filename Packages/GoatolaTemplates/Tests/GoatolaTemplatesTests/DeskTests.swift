import AppKit
import Foundation
import GoatolaKit
import Testing

@testable import GoatolaTemplates

private let start = Date(timeIntervalSince1970: 1_800_000_000)

/// A library with these notes in it and nothing else, newest first.
private func library(
    _ notes: [MadeUpNote], templateID: String = "mock-interview", folder: Folder? = Sample.folders[0]
) -> FakeMeetingStore {
    FakeMeetingStore(
        meetings: notes.enumerated().map { index, note in
            MeetingDetail(
                meeting: Meeting(
                    id: note.id, title: note.id, startedAt: start.addingTimeInterval(Double(-index) * 3_600),
                    folderID: folder?.id, templateID: templateID, templateVersion: 1, myPart: note.part, status: .finished),
                notes: MeetingNotes(
                    meetingID: note.id, raw: RawNotes(), enhanced: note.written,
                    edited: note.kept == note.written ? nil : note.kept, updatedAt: start))
        })
}

private func withSignal(_ count: Int, of total: Int) -> [MadeUpNote] {
    notes(total).enumerated().map { $0.offset < count ? $0.element.typing("Hire signal") : $0.element }
}

/// The sample library comes with two open suggestions. Taking them out leaves only what is learned.
private func desk(_ notes: [MadeUpNote]) async throws -> (TemplateDesk, FakeMeetingStore) {
    let store = library(notes)
    for var suggestion in Sample.suggestions {
        suggestion.templateID = "gone"
        await store.saveSuggestion(suggestion)
    }
    return (TemplateDesk(store: store), store)
}

@Suite struct DeskTests {
    private let id = "mock-interview"

    @Test func showsWhichMeetingsLedToASuggestion() async throws {
        let (desk, store) = try await desk(withSignal(4, of: 6))
        let page = try await desk.page(for: id)
        #expect(page.noteCount == 6)
        #expect(page.folderName == "Mock interviews")
        let change = try #require(page.changes.first)
        #expect(page.changes.count == 1)
        #expect(change.meetings.map(\.id) == ["m1", "m2", "m3", "m4"])
        #expect(change.accept == "Add hire signal")
        #expect(change.refuse == "Leave it out")
        // Looking changes nothing, and looking twice does not suggest it twice.
        #expect(try await desk.page(for: id) == page)
        #expect(await store.templateVersions(id).count == 1)
    }

    @Test func acceptingAddsAVersionThatCanBeUndone() async throws {
        let (desk, store) = try await desk(withSignal(4, of: 6))
        let first = try await desk.page(for: id)
        try await desk.accept(try #require(first.changes.first).suggestion)
        let second = try await desk.page(for: id)
        #expect(second.versions.map(\.version) == [2, 1])
        #expect(second.current.titles.contains("Hire signal"))
        #expect(second.changes.isEmpty)

        try await desk.restore(first.current)
        let third = try await desk.page(for: id)
        #expect(third.versions.map(\.version) == [3, 2, 1])
        #expect(third.current.sections == first.current.sections)
        #expect(third.template.currentVersion == 3)
        // The same four notes must not bring back what was just undone.
        #expect(third.changes.isEmpty)
        #expect(await store.suggestions(id).map(\.status) == [.accepted])
    }

    @Test func aRefusedSuggestionNeverComesBack() async throws {
        let (desk, store) = try await desk(withSignal(4, of: 6))
        try await desk.refuse(try #require(try await desk.page(for: id).changes.first).suggestion)
        #expect(try await desk.page(for: id).changes.isEmpty)
        for index in 0..<5 {
            let note = MadeUpNote("new\(index)", part: .interviewer).typing("Hire signal")
            await store.save(
                Meeting(id: note.id, title: "", startedAt: start.addingTimeInterval(60), templateID: id, myPart: .interviewer, status: .finished),
                guests: nil)
            try await store.saveEnhancedNote(note.written, provider: .openAI, model: "", for: note.id)
            try await store.saveEditedNote(note.kept, for: note.id)
        }
        #expect(try await desk.page(for: id).changes.isEmpty)
        #expect(await store.templateVersions(id).count == 1)
    }

    @Test func theSampleSuggestionsShow() async throws {
        let page = try await TemplateDesk(store: FakeMeetingStore()).page(for: id)
        #expect(page.changes.map(\.accept) == ["Add hire signal", "Only when discussed"])
        #expect(page.changes.map(\.refuse) == ["Leave it out", "Always keep it"])
    }

    @Test func savingWithoutAChangeAddsNoVersion() async throws {
        let (desk, store) = try await desk([])
        var version = try await desk.page(for: id).current
        version.persona += "  "
        version.sections.append(TemplateSection(title: " "))
        try await desk.save(version)
        #expect(await store.templateVersions(id).count == 1)
        version.persona = "A lead."
        version.myPart = .candidate
        try await desk.save(version)
        #expect(await store.templateVersions(id).map(\.persona) == ["A lead.", mock.persona])
    }

    @Test func filesKeepTheirNamesApart() async throws {
        let (desk, _) = try await desk([])
        try await desk.addFile(ContextFile(name: "Scoring rubric", text: "New"), to: id)
        #expect(try await desk.page(for: id).files.map(\.name) == ["Scoring rubric", "Job description", "Scoring rubric 2"])
        try await desk.removeFile(named: "Scoring rubric", from: id)
        #expect(try await desk.page(for: id).files.map(\.name) == ["Job description", "Scoring rubric 2"])
    }

    @Test func makesOneFromPickedMeetings() async throws {
        let (desk, store) = try await desk(notes(3))
        let draft = try await desk.draft(from: ["m1", "m2"])
        #expect(await store.templates().count == Sample.templates.count)
        #expect(draft.myPart == .interviewer)
        #expect(draft.askLive)
        let made = try await desk.create(draft, named: " Casing ")
        #expect(made.name == "Casing")
        #expect(try await desk.page(for: made.id).current.titles == ["Product sense", "Strategy", "Metrics", "Strengths", "Areas to improve", "Next steps"])
    }

    @Test func oneRealInterviewKeepsAskClosed() async throws {
        let store = library(notes(2), templateID: "real-interview")
        #expect(try await !TemplateDesk(store: store).draft(from: ["m1", "m2"]).askLive)
    }
}

@Suite struct Files {
    private func file(_ name: String, _ data: Data) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try data.write(to: url)
        return url
    }

    @Test func readsMarkdownAndWord() throws {
        #expect(try ContextFile(reading: file("Rubric.md", Data("# 4 is a yes\n".utf8))) == ContextFile(name: "Rubric", text: "# 4 is a yes"))
        let words = NSAttributedString(string: "Talks to customers")
        let docx = try words.data(
            from: NSRange(location: 0, length: words.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
        #expect(try ContextFile(reading: file("Job.docx", docx)).text == "Talks to customers")
    }

    @Test func refusesWhatItCannotUse() throws {
        #expect(throws: ContextFileError.noText) { try ContextFile(reading: file("a.txt", Data(" \n".utf8))) }
        #expect(throws: ContextFileError.unreadable) { try ContextFile(reading: file("a.txt", Data([0, 1, 2]))) }
        #expect(throws: ContextFileError.unreadable) { try ContextFile(reading: file("a.pdf", Data("no".utf8))) }
        #expect(throws: ContextFileError.unreadable) { try ContextFile(reading: URL(filePath: "/missing.txt")) }
        #expect(throws: ContextFileError.tooLong) {
            try ContextFile(reading: file("a.txt", Data(String(repeating: "a", count: 100_001).utf8)))
        }
    }
}
