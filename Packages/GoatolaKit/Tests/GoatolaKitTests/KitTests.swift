import Foundation
import Testing

@testable import GoatolaKit

@Suite struct RecorderEventTests {
    @Test(arguments: [
        #"{"type":"level","source":"system","rms":0.04}"#,
        #"{"type":"segment","source":"mic","startMs":81200,"endMs":84650,"text":"Who is the target user?","final":true}"#,
        #"{"type":"error","code":"system_audio_silent"}"#,
    ])
    func matchesTheSpec(line: String) throws {
        let event = try JSONDecoder().decode(RecorderEvent.self, from: Data(line.utf8))
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as? NSDictionary
        let expected = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? NSDictionary
        #expect(encoded == expected)
    }
}

@Suite struct SampleTests {
    @Test(arguments: [Sample.meeting, Sample.live])
    func segmentsAreInOrderAndDoNotOverlap(detail: MeetingDetail) {
        for (earlier, later) in zip(detail.segments, detail.segments.dropFirst()) {
            #expect(earlier.startMs < earlier.endMs)
            #expect(earlier.endMs <= later.startMs)
        }
    }

    @Test func hasAboutAHundredSegmentsIn52Minutes() {
        #expect((95...110).contains(Sample.meeting.segments.count))
        #expect(Sample.meeting.segments.allSatisfy { $0.endMs <= 52 * 60_000 })
    }

    @Test func everyTypedLineSurvivesInOrder() {
        let typed = Sample.note.blocks.filter { $0.author == .user }
        #expect(typed.map(\.text) == Sample.rawNotes.lines.map(\.text))
        #expect(typed.map(\.rawLineID) == Sample.rawNotes.lines.map(\.id))
    }

    @Test func everyAddedLineCitesSomethingThatExists() {
        let segmentIDs = Set(Sample.meeting.segments.map(\.id))
        let screenIDs = Set(Sample.meeting.screens.map(\.id))
        let blockIDs = Set(Sample.note.blocks.map(\.id))
        for block in Sample.note.blocks where block.author == .ai {
            #expect(block.kind == .heading || !block.segmentIDs.isEmpty)
            #expect(segmentIDs.isSuperset(of: block.segmentIDs))
            #expect(screenIDs.isSuperset(of: block.screenIDs))
            #expect(block.extendsBlockID.map(blockIDs.contains) ?? true)
        }
    }

    @Test func pricingAnswerIsAt3407() {
        let answer = Sample.meeting.segments.first { $0.startMs == (34 * 60 + 7) * 1_000 }
        #expect(answer?.text == "Probably a monthly price. I would want to test a couple of options first.")
    }

    @Test func liveMeetingStopsAt1842() {
        #expect(Sample.live.segments.allSatisfy { $0.endMs <= Sample.liveClockMs })
        #expect(Sample.live.segments.contains { $0.id == Sample.misheardSegmentID })
        #expect(Sample.live.screens.allSatisfy { $0.atMs <= Sample.liveClockMs })
    }

    @Test func detailSurvivesJSON() throws {
        let data = try JSONEncoder().encode(Sample.live)
        #expect(try JSONDecoder().decode(MeetingDetail.self, from: data) == Sample.live)
    }
}

@Suite struct FakeTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "goatola-kit-tests-\(UUID().uuidString)")

    @Test func recorderSendsLevelsDraftsAndFinalWords() async throws {
        let recorder = FakeMeetingRecorder(incidents: [3: .error(.trackLost, source: .system)], speed: 1_000)
        let events = try await recorder.start(RecordingRequest(meetingID: "a", folder: folder))
        await #expect(throws: RecorderFailure.alreadyRecording) {
            try await recorder.start(RecordingRequest(meetingID: "b", folder: folder))
        }
        var drafts = 0
        var finals: [HeardSegment] = []
        var sawError = false
        var sawLevel = false
        for await event in events {
            switch event {
            case .level: sawLevel = true
            case .error: sawError = true
            case .segment(let heard):
                if heard.isFinal { finals.append(heard) } else { drafts += 1 }
                if finals.count == 3 { _ = try? await recorder.stop() }
            }
        }
        #expect(sawLevel && sawError && drafts > 0)
        #expect(finals.first?.text == Sample.meeting.segments[0].text)
        await #expect(throws: RecorderFailure.notRecording) { try await recorder.stop() }
    }

    @Test func recorderKeepsToTheMicWhenAsked() async throws {
        let recorder = FakeMeetingRecorder(speed: 1_000)
        let events = try await recorder.start(RecordingRequest(meetingID: "a", folder: folder, sources: [.mic]))
        var count = 0
        for await event in events {
            if case .segment(let heard) = event { #expect(heard.source == .mic) }
            if case .level(let source, _) = event { #expect(source == .mic) }
            count += 1
            if count == 40 { try await recorder.stop() }
        }
    }

    @Test func storeWatchesAndSavesSegments() async throws {
        let store = FakeMeetingStore(meetings: [])
        await store.save(Meeting(id: "a", title: "Test", startedAt: .now, status: .recording), guests: nil)
        var updates = store.watchDetail("a").makeAsyncIterator()
        #expect(try await updates.next()??.segments.isEmpty == true)
        let segment = try await store.append(
            HeardSegment(source: .mic, startMs: 0, endMs: 900, text: "wick two", isFinal: true), to: "a")
        #expect(try await updates.next()??.segments == [segment])

        await store.setCorrections([segment.id: "week two"])
        #expect(try await store.search("week two", folderID: nil, dates: nil).first?.atMs == 0)
        #expect(try await store.search("wick two", folderID: nil, dates: nil).isEmpty)
        await store.setCorrections([segment.id: nil])
        #expect(await store.detail("a")?.segments.first?.correctedText == nil)
        #expect(await store.markInterrupted().map(\.status) == [.interrupted])
    }

    @Test func storeKeepsRawNotesWhenTheModelWrites() async throws {
        let store = FakeMeetingStore()
        let id = Sample.meeting.id
        try await store.saveEditedNote(NoteDocument(summary: "Mine", blocks: []), for: id)
        #expect(await store.detail(id)?.notes?.best?.summary == "Mine")
        try await store.saveEnhancedNote(Sample.note, provider: .claude, model: "m", for: id)
        #expect(await store.detail(id)?.notes?.raw == Sample.rawNotes)
        #expect(await store.detail(id)?.notes?.edited == nil)
    }

    @Test func storeRefusesToReplaceANoteWithAnEmptyOne() async throws {
        let store = FakeMeetingStore()
        let empty = NoteDocument(summary: "", blocks: [])
        await #expect(throws: StoreError.emptyNote) {
            try await store.saveEnhancedNote(empty, provider: .claude, model: "m", for: Sample.meeting.id)
        }
        #expect(await store.detail(Sample.meeting.id)?.notes == Sample.meeting.notes)
    }

    @Test func storeCleansUpOnlyOldFinishedMeetings() async throws {
        var unfinished = Sample.live
        unfinished.meeting.status = .transcribing
        let store = FakeMeetingStore(meetings: [Sample.meeting, unfinished])
        let ended = try #require(Sample.meeting.meeting.endedAt)
        #expect(await store.cleanUp(now: ended.addingTimeInterval(6 * 86_400), keepDays: 7).isEmpty)
        #expect(await store.cleanUp(now: ended.addingTimeInterval(9 * 86_400), keepDays: 7) == [Sample.meeting.id])
        #expect(await store.detail(Sample.meeting.id)?.screens.first?.text != nil)
    }

    @Test func storeAddsTemplateVersions() async {
        let store = FakeMeetingStore()
        let saved = await store.saveTemplate(named: "Mock interview feedback", Sample.templateVersions[0])
        #expect(saved.currentVersion == 2)
        #expect(await store.templateVersions(saved.id).map(\.version) == [2, 1])
    }

    @Test func calendarFiltersAndReportsChanges() async throws {
        let calendar = FakeCalendarReader()
        let day = Sample.date(21, 0, 0)..<Sample.date(22, 0, 0)
        let filter = EventFilter(calendarIDs: ["calendar-interviews"])
        var updates = calendar.watchEvents(in: day, filter).makeAsyncIterator()
        #expect(try await updates.next()?.map(\.title) == ["Weekly casing"])
        await calendar.setEvents([])
        #expect(try await updates.next()?.isEmpty == true)

        var taps = calendar.recordTaps().makeAsyncIterator()
        calendar.tapRecord("event-casing")
        #expect(await taps.next() == "event-casing")
    }

    @Test func writerKeepsTypedLinesAndCanFail() async throws {
        let raw = RawNotes(lines: [RawLine(text: "one"), RawLine(text: "two", indent: 1)])
        let request = NoteRequest(
            title: "Test", startedAt: .now, guests: [], raw: raw, segments: Sample.meeting.segments,
            screens: [], template: Sample.templateVersions[0])
        let note = try await FakeNoteWriter().write(request, model: "m")
        #expect(note.blocks.filter { $0.author == .user }.map(\.text) == ["one", "two"])
        await #expect(throws: NoteWriterError.missingKey) {
            try await FakeNoteWriter(error: .missingKey).write(request, model: "m")
        }
    }

    @Test func exporterAsksBeforeReplacingAnEditedFile() async throws {
        let exporter = FakeMarkdownExporter()
        var detail = Sample.meeting
        guard case .saved(let path, let hash) = try await exporter.save(
            detail, to: folder, includeTranscript: false, replaceEdited: false)
        else { throw StoreError.notFound("export") }
        #expect(path.hasSuffix("2026-12-20 Mock product case.md"))
        detail.meeting.exportHash = hash
        exporter.editElsewhere(path, to: "changed")
        #expect(
            try await exporter.save(detail, to: folder, includeTranscript: false, replaceEdited: false)
                == .editedElsewhere(path: path))
        _ = try await exporter.save(detail, to: folder, includeTranscript: false, replaceEdited: true)
        #expect(exporter.contents(of: path) != "changed")
    }

    @Test func watcherSavesPicturesThenStops() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let watcher = FakeWindowWatcher(interval: .milliseconds(1))
        #expect(try await watcher.pickWindow() != nil)
        var saved = 0
        var last: WatchEvent?
        for await event in try await watcher.start(saveTo: folder, clock: { 5_000 }) {
            last = event
            guard case .saved(let screen) = event else { continue }
            #expect(FileManager.default.fileExists(atPath: screen.imagePath))
            saved += 1
            if saved == 3 {
                try await watcher.deleteScreen(at: screen.imagePath)
                #expect(!FileManager.default.fileExists(atPath: screen.imagePath))
                await watcher.stop()
            }
        }
        #expect(saved == 3 && last == .stopped(.asked))
    }

    @Test func correctionsApplyHereOrEverywhereAndUndo() async throws {
        let corrector = FakeTranscriptCorrector()
        let segments = Sample.live.segments
        let selected = segments.filter { $0.id == Sample.misheardSegmentID }
        let corrections = try await corrector.suggest(for: selected, context: CorrectionContext())
        #expect(corrections.map(\.suggested) == ["Supperly", "week two", "RICE"])

        let edits = corrector.edits(for: corrections, scope: .onlyHere, in: segments)
        #expect(edits.count == 1)
        #expect(edits.first?.before == nil)
        #expect(edits.first?.after == "Mostly Supperly, but nobody opens it after week two. I would score both ideas with RICE first.")

        var copy = selected[0]
        copy.id = 9_999
        #expect(corrector.edits(for: corrections, scope: .everywhere, in: segments + [copy]).count == 2)
        #expect(corrector.edits(for: corrections, scope: .onlyHere, in: segments + [copy]).count == 1)
    }

    @Test func askStaysClosedDuringARealInterview() async throws {
        var interview = Sample.live
        interview.template = Sample.templateVersions[1]
        let ask = FakeAskAgent()
        await #expect(throws: AskError.closedWhileRecording) {
            try await ask.answer(AskRequest(question: "What is RICE?", meeting: interview, searchWeb: true))
        }
        interview.meeting.status = .transcribed
        #expect(try await !ask.answer(AskRequest(question: "What is RICE?", meeting: interview, searchWeb: true)).foundNothing)
        #expect(try await ask.answer(AskRequest(question: "What is RICE?", meeting: interview, searchWeb: false)).foundNothing)
        #expect(try await ask.heardQuestions(in: interview.segments).isEmpty == false)
    }

    @Test func learnerSkipsRefusedAndAppliesChanges() async throws {
        let learner = FakeTemplateLearner()
        let version = Sample.templateVersions[0]
        let pairs = (1...3).map { NotePair(meetingID: "m\($0)", myPart: .interviewer, written: Sample.note, kept: Sample.note) }
        let left = try await learner.suggestions(for: version, from: pairs, refused: [Sample.suggestions[0]])
        #expect(left.map(\.id) == ["suggest-metrics"])
        let changed = learner.apply(Sample.suggestions[0].change, to: version)
        #expect(changed.sections.map(\.title).contains("Hire signal"))
        #expect(changed.sections.count == version.sections.count + 1)
        #expect(try await learner.makeTemplate(from: [Sample.note]).sections.isEmpty == false)
    }

    @Test func keysCanBeSetAndRemoved() {
        let keys = FakeKeyStore()
        keys.setKey("not-a-real-key", for: .claude)
        #expect(keys.key(for: .claude) != nil)
        keys.removeKey(for: .claude)
        #expect(keys.key(for: .claude) == nil)
    }
}
