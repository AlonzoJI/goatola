import Foundation
import GoatolaKit
import Testing

@testable import GoatolaStore

@Suite struct StoreTests {
    @Test func aWholeMeetingComesBackTheSame() async throws {
        let store = try makeStore()
        let saved = try await store.add(Sample.meeting)
        #expect(saved.meeting == Sample.meeting.meeting)
        #expect(saved.guests == Sample.meeting.guests)
        #expect(saved.folder == Sample.meeting.folder)
        #expect(saved.template?.templateID == "mock-interview" && saved.template?.version == 1)
        #expect(saved.segments.map(\.text) == Sample.meeting.segments.map(\.text))
        #expect(saved.segments.map(\.rms) == Sample.meeting.segments.map(\.rms))
        #expect(saved.screens.map(\.text) == Sample.meeting.screens.map(\.text))
        #expect(saved.notes?.raw == Sample.rawNotes)
        #expect(saved.notes?.enhanced == Sample.note)
        #expect(saved.notes?.provider == .openAI)

        let row = try #require(try await store.meetings(MeetingFilter()).first)
        #expect(row.summary == Sample.note.summary)
        #expect(row.segments == saved.segments)
    }

    @Test func timesDoNotDrift() throws {
        for index in 0..<2_000 {
            let text = Timestamp.text(Date(timeIntervalSince1970: 1_800_000_000 + Double(index) * 0.001))
            #expect(Timestamp.text(try Timestamp.date(text)) == text)
            #expect(text.hasSuffix(String(format: "%03dZ", index % 1_000)))
        }
    }

    @Test func filtersAndSortsMeetings() async throws {
        let store = try makeStore()
        for detail in Sample.library { try await store.add(detail) }
        #expect(try await store.meetings(MeetingFilter()).map(\.id) == Sample.library.map(\.id))
        #expect(try await store.meetings(MeetingFilter(folderID: "career")).map(\.id) == ["coffee-chat", "resume-review"])
        #expect(try await store.meetings(MeetingFilter(templateID: "mock-interview")).map(\.id) == ["mock-product-case"])
        #expect(try await store.meetings(MeetingFilter(limit: 1)).map(\.id) == ["coffee-chat"])
        let start = Sample.meeting.meeting.startedAt
        #expect(try await store.meetings(MeetingFilter(dates: start..<start.addingTimeInterval(1))).map(\.id) == ["mock-product-case"])
        #expect(try await store.meetings(MeetingFilter(dates: start.addingTimeInterval(-9)..<start)).isEmpty)
    }

    @Test func watchersSeeEachChange() async throws {
        let store = try makeStore()
        var rows = store.watchMeetings(MeetingFilter()).makeAsyncIterator()
        #expect(try await rows.next()?.isEmpty == true)
        try await store.save(Meeting(id: "a", title: "Call", startedAt: .now, status: .recording), guests: nil)
        #expect(try await rows.next()?.map(\.id) == ["a"])

        var details = store.watchDetail("a").makeAsyncIterator()
        #expect(try await details.next()??.segments.isEmpty == true)
        let segment = try await store.append(heard("hello"), to: "a")
        #expect(try await details.next()??.segments == [segment])
        try await store.deleteMeeting("a")
        let last = try #require(try await details.next())
        #expect(last == nil)
    }

    @Test func savingAMeetingLeavesGuestsAloneUnlessGiven() async throws {
        let store = try makeStore()
        var meeting = Meeting(id: "a", title: "Call", startedAt: .now, status: .recording)
        try await store.save(meeting, guests: [Sample.guest])
        meeting.title = "Renamed"
        try await store.save(meeting, guests: nil)
        #expect(try await store.detail("a")?.guests == [Sample.guest])
        try await store.save(meeting, guests: [])
        #expect(try await store.detail("a")?.guests.isEmpty == true)
    }

    @Test func segmentsStayInOrderAndRefuseDrafts() async throws {
        let store = try makeStore()
        try await store.save(Meeting(id: "a", title: "Call", startedAt: .now, status: .recording), guests: nil)
        try await store.append(heard("second", at: 2_000, source: .system), to: "a")
        try await store.append(heard("first", at: 1_000), to: "a")
        #expect(try await store.detail("a")?.segments.map(\.text) == ["first", "second"])
        let draft = HeardSegment(source: .mic, startMs: 0, endMs: 900, text: "maybe", isFinal: false)
        await #expect(throws: SQLiteStoreError.draftSegment) { try await store.append(draft, to: "a") }
        await #expect(throws: StoreError.notFound("b")) { try await store.append(heard("lost"), to: "b") }
    }

    @Test func aNewTranscriptNeverReusesOldSegmentIDs() async throws {
        let store = try makeStore()
        try await store.save(Meeting(id: "a", title: "Call", startedAt: .now, status: .transcribing), guests: nil)
        let old = try await store.append(heard("rough"), to: "a")
        try await store.replaceSegments([heard("clean")], in: "a")
        let segments = try #require(try await store.detail("a")?.segments)
        #expect(segments.map(\.text) == ["clean"])
        #expect(segments[0].id != old.id)
        #expect(try await store.search("rough", folderID: nil, dates: nil).isEmpty)
    }

    @Test func theModelNeverTouchesRawNotes() async throws {
        let store = try makeStore()
        let id = try await store.add(Sample.meeting).id
        try await store.saveEditedNote(NoteDocument(summary: "Mine", blocks: []), for: id)
        #expect(try await store.detail(id)?.notes?.best?.summary == "Mine")
        #expect(try await store.meetings(MeetingFilter()).first?.summary == "Mine")
        try await store.saveEnhancedNote(Sample.note, provider: .claude, model: "m", for: id)
        let notes = try await store.detail(id)?.notes
        #expect(notes?.raw == Sample.rawNotes)
        #expect(notes?.edited == nil && notes?.provider == .claude)
    }

    @Test func anEmptyNoteNeverReplacesAFullOne() async throws {
        let store = try makeStore()
        let id = try await store.add(Sample.meeting).id
        let before = try await store.detail(id)?.notes
        await #expect(throws: StoreError.emptyNote) {
            try await store.saveEnhancedNote(NoteDocument(summary: "", blocks: []), provider: .openAI, model: "m", for: id)
        }
        #expect(try await store.detail(id)?.notes == before)
        try await store.saveEditedNote(NoteDocument(summary: "", blocks: []), for: id)
        try await store.saveEnhancedNote(NoteDocument(summary: "", blocks: []), provider: .openAI, model: "m", for: id)
    }

    @Test func correctionsSurviveATranscriptWrittenAgain() async throws {
        let store = try makeStore()
        try await store.save(Meeting(id: "a", title: "Call", startedAt: .now, status: .recording), guests: nil)
        func heard(_ text: String, _ start: Int, _ end: Int, _ source: AudioSource = .system) -> HeardSegment {
            HeardSegment(source: source, startMs: start, endMs: end, text: text, isFinal: true)
        }
        let same = try await store.append(heard("we tried supper lee", 0, 2_000), to: "a")
        let split = try await store.append(heard("it stopped after wick two and we moved on", 5_000, 9_000), to: "a")
        try await store.append(heard("we tried supper lee", 60_000, 62_000), to: "a")
        try await store.setCorrections([
            same.id: "we tried Supperly", split.id: "it stopped after week two and we moved on",
        ])
        let source = AnswerSource.transcript(segmentID: split.id, atMs: 5_000)
        try await store.addQuestion("When?", atMs: nil, answer: Answer(text: "Week two.", sources: [source]), to: "a")
        let note = NoteDocument(summary: "", blocks: [NoteBlock(author: .ai, text: "Tried it.", segmentIDs: [same.id])])
        try await store.saveEnhancedNote(note, provider: .openAI, model: "m", for: "a")

        try await store.replaceSegments(
            [
                heard("we tried supper lee", 100, 2_100), heard("it stopped after wick two", 5_000, 7_000),
                heard("and we moved on", 7_000, 9_000), heard("we tried supper lee", 60_000, 62_000),
                heard("we tried supper lee", 200, 2_000, .mic),
            ], in: "a")
        let detail = try #require(try await store.detail("a"))
        #expect(detail.segments.map(\.bestText) == [
            "we tried Supperly", "we tried supper lee", "it stopped after week two", "and we moved on", "we tried supper lee",
        ])
        #expect(detail.segments[0].text == "we tried supper lee")
        #expect(detail.notes?.enhanced?.blocks[0].segmentIDs == [detail.segments[0].id])
        #expect(detail.questions[0].sources == [.transcript(segmentID: detail.segments[2].id, atMs: 5_000)])
    }

    @Test func knowsWhenARealInterviewIsRecording() async throws {
        let store = try makeStore()
        var meeting = Meeting(
            id: "a", title: "Call", startedAt: .now, templateID: "real-interview", templateVersion: 1, status: .recording)
        #expect(try await !store.isRecordingWithAskClosed())
        try await store.save(meeting, guests: nil)
        #expect(try await store.isRecordingWithAskClosed())
        meeting.templateID = "general-meeting"
        try await store.save(meeting, guests: nil)
        #expect(try await !store.isRecordingWithAskClosed())
        meeting.askStaysClosed = true
        try await store.save(meeting, guests: nil)
        #expect(try await store.isRecordingWithAskClosed())
        #expect(try await store.detail("a")?.isAskOpen == false)
        meeting.status = .transcribing
        try await store.save(meeting, guests: nil)
        #expect(try await !store.isRecordingWithAskClosed())
    }

    @Test func anEditNeedsANote() async throws {
        let store = try makeStore()
        try await store.save(Meeting(id: "a", title: "Call", startedAt: .now, status: .transcribed), guests: nil)
        await #expect(throws: StoreError.notFound("a")) { try await store.saveEditedNote(Sample.note, for: "a") }
        try await store.saveEnhancedNote(Sample.note, provider: .openAI, model: "m", for: "a")
        #expect(try await store.detail("a")?.notes?.raw == RawNotes())
    }

    @Test func aNoteFromAnotherAppHasNoProvider() async throws {
        let store = try makeStore()
        let id = try await store.add(Sample.meeting).id
        try await store.saveEnhancedNote(Sample.note, provider: nil, model: "Other app", for: id)
        let notes = try await store.detail(id)?.notes
        #expect(notes?.enhanced == Sample.note)
        #expect(notes?.provider == nil && notes?.model == "Other app")
    }

    @Test func questionsKeepTheirSources() async throws {
        let store = try makeStore()
        try await store.save(Meeting(id: "a", title: "Call", startedAt: .now, status: .recording), guests: nil)
        for question in Sample.liveQuestions {
            let answer = Answer(text: question.answer ?? "", sources: question.sources)
            try await store.addQuestion(question.question, atMs: question.atMs, answer: answer, to: "a")
        }
        try await store.addQuestion("Waiting?", atMs: nil, answer: nil, to: "a")
        let saved = try #require(try await store.detail("a")?.questions)
        #expect(saved.map(\.sources) == Sample.liveQuestions.map(\.sources) + [[]])
        #expect(saved.map(\.atMs) == [nil, 1_084_000, nil])
        #expect(saved.last?.answer == nil)
    }

    @Test func deletingAFolderKeepsItsMeetings() async throws {
        let store = try makeStore()
        let id = try await store.add(Sample.meeting).id
        try await store.saveFolder(Folder(id: "mock-interviews", name: "Practice"))
        #expect(try await store.detail(id)?.folder?.name == "Practice")
        try await store.deleteFolder("mock-interviews")
        #expect(try await store.folders().isEmpty)
        #expect(try await store.detail(id)?.meeting.folderID == nil)
    }

    @Test func templateFilesSuggestionsWordsAndCalendarsAreKept() async throws {
        let store = try makeStore()
        try await store.setTemplateFiles(Sample.templateFiles, for: "mock-interview")
        #expect(try await store.templateFiles("mock-interview") == Sample.templateFiles)

        for suggestion in Sample.suggestions { try await store.saveSuggestion(suggestion) }
        var refused = Sample.suggestions[0]
        refused.status = .refused
        try await store.saveSuggestion(refused)
        #expect(try await store.suggestions("mock-interview") == [refused, Sample.suggestions[1]])

        try await store.saveWord(WordFix(heard: "supper lee", correct: "Superly"))
        try await store.saveWord(WordFix(heard: "supper lee", correct: "Supperly"))
        #expect(try await store.wordList() == [WordFix(heard: "supper lee", correct: "Supperly")])
        try await store.removeWord(heard: "supper lee")
        #expect(try await store.wordList().isEmpty)

        try await store.setWatchedCalendars(Sample.calendars)
        try await store.setWatchedCalendars(Sample.watchedCalendars)
        #expect(try await store.watchedCalendars() == Sample.watchedCalendars)
    }

    @Test func aRepeatingEventRemembersTheLastChoice() async throws {
        let store = try makeStore()
        #expect(try await store.lastChoice(seriesID: "s") == nil)
        for (day, template) in [(1, "lecture"), (3, "real-interview"), (2, "general-meeting")] {
            try await store.save(
                Meeting(
                    title: "Weekly", startedAt: Date(timeIntervalSince1970: Double(day) * 86_400),
                    templateID: template, seriesID: "s", status: .finished), guests: nil)
        }
        #expect(try await store.lastChoice(seriesID: "s") == LastChoice(folderID: nil, templateID: "real-interview"))
    }

    @Test func onlyRecordingMeetingsBecomeInterrupted() async throws {
        let store = try makeStore()
        for status in MeetingStatus.allCases {
            try await store.save(Meeting(id: status.rawValue, title: "", startedAt: .now, status: status), guests: nil)
        }
        #expect(try await store.markInterrupted().map(\.id) == ["recording"])
        #expect(try await store.markInterrupted().isEmpty)
        #expect(try await store.detail("transcribing")?.meeting.status == .transcribing)
    }

    @Test func keychainKeepsReplacesAndRemoves() throws {
        // A throwaway service name, so this never touches a real key.
        let keys = KeychainKeyStore(service: "com.jaredalonzo.goatola.tests.\(UUID().uuidString)")
        defer { for provider in ModelProvider.allCases { try? keys.removeKey(for: provider) } }
        #expect(try keys.key(for: .claude) == nil)
        try keys.setKey("made-up-1", for: .claude)
        try keys.setKey(" made-up-2\n", for: .claude)
        #expect(try keys.key(for: .claude) == "made-up-2")
        #expect(try keys.key(for: .openAI) == nil)
        try keys.removeKey(for: .claude)
        try keys.removeKey(for: .claude)
        #expect(try keys.key(for: .claude) == nil)
    }

    @Test func googleSecretsStayApartFromKeys() throws {
        let keys = KeychainKeyStore(service: "com.jaredalonzo.goatola.tests.\(UUID().uuidString)")
        defer {
            try? keys.removeKey(for: .gemini)
            for name in Secret.allCases { try? keys.removeSecret(name) }
        }
        try keys.setKey("made-up", for: .gemini)
        try keys.setSecret(Data("one".utf8), for: .googleClient)
        try keys.setSecret(Data("two".utf8), for: .googleClient)
        #expect(try keys.secret(.googleClient) == Data("two".utf8))
        #expect(try keys.secret(.googleTokens) == nil)
        try keys.removeSecret(.googleClient)
        #expect(try keys.secret(.googleClient) == nil)
        #expect(try keys.key(for: .gemini) == "made-up")
    }
}
