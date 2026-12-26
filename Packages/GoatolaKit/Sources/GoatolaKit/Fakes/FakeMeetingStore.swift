import Foundation

/// Keeps everything in memory. Starts with the sample library unless told otherwise.
public actor FakeMeetingStore: MeetingStore {
    private var details: [String: MeetingDetail]
    /// The videos attached to each meeting, by the ID they are saved under.
    private var attached: [String: [String]]
    private var words: [String: WordFix] = [:]
    private var folderList: [Folder]
    private var templateList: [Template]
    private var versions: [TemplateVersion]
    private var files: [TemplateFile]
    private var suggestionList: [TemplateSuggestion]
    private var calendars: [WatchedCalendar]
    private var nextID: Int64 = 1_000_000
    private var listeners: [UUID: AsyncStream<Void>.Continuation] = [:]

    public init(meetings: [MeetingDetail] = Sample.library) {
        details = Dictionary(uniqueKeysWithValues: meetings.map { ($0.id, $0) })
        attached = Dictionary(uniqueKeysWithValues: meetings.map { ($0.id, $0.contextVideos.map(\.meetingID)) })
        for video in meetings.flatMap(\.contextVideos) where details[video.meetingID] == nil {
            details[video.meetingID] = MeetingDetail(
                meeting: Meeting(id: video.meetingID, title: video.title, startedAt: Sample.now, status: .transcribed),
                segments: video.segments, video: video.video)
        }
        folderList = Sample.folders
        templateList = Sample.templates
        versions = Sample.templateVersions
        files = Sample.templateFiles
        suggestionList = Sample.suggestions
        calendars = Sample.watchedCalendars
    }

    // MARK: Meetings

    public func meetings(_ filter: MeetingFilter) -> [MeetingRow] {
        let rows = details.values
            .filter { detail in
                (filter.folderID == nil || detail.meeting.folderID == filter.folderID)
                    && (filter.templateID == nil || detail.meeting.templateID == filter.templateID)
                    && (filter.dates?.contains(detail.meeting.startedAt) ?? true)
                    && (filter.kind == nil || (filter.kind == .videos) == (detail.video != nil))
            }
            .sorted { $0.meeting.startedAt > $1.meeting.startedAt }
            .map {
                MeetingRow(
                    meeting: $0.meeting, summary: $0.notes?.best?.summary, segments: $0.segments, video: $0.video)
            }
        return filter.limit.map { Array(rows.prefix($0)) } ?? rows
    }

    public func detail(_ meetingID: String) -> MeetingDetail? {
        guard var detail = details[meetingID] else { return nil }
        detail.folder = folderList.first { $0.id == detail.meeting.folderID }
        detail.template = versions.first {
            $0.templateID == detail.meeting.templateID && $0.version == detail.meeting.templateVersion
        }
        detail.contextVideos = attached[meetingID, default: []].compactMap { details[$0]?.asContextVideo }
        return detail
    }

    public func save(_ meeting: Meeting, guests: [Guest]?) {
        var detail = details[meeting.id] ?? MeetingDetail(meeting: meeting)
        detail.meeting = meeting
        if let guests { detail.guests = guests }
        details[meeting.id] = detail
        changed()
    }

    public func deleteMeeting(_ meetingID: String) {
        details[meetingID] = nil
        attached[meetingID] = nil
        for id in attached.keys { attached[id]?.removeAll { $0 == meetingID } }
        changed()
    }

    public nonisolated func watchMeetings(_ filter: MeetingFilter) -> AsyncThrowingStream<[MeetingRow], any Error> {
        watch { await $0.meetings(filter) }
    }

    public nonisolated func watchDetail(_ meetingID: String) -> AsyncThrowingStream<MeetingDetail?, any Error> {
        watch { await $0.detail(meetingID) }
    }

    public func isRecordingWithAskClosed() -> Bool {
        details.values.contains { $0.meeting.status == .recording && !$0.isAskOpen }
    }

    public nonisolated func watchRecordingWithAskClosed() -> AsyncThrowingStream<Bool, any Error> {
        watch { await $0.isRecordingWithAskClosed() }
    }

    private nonisolated func watch<Value: Sendable>(
        _ read: @escaping @Sendable (FakeMeetingStore) async -> Value
    ) -> AsyncThrowingStream<Value, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                for await _ in await changes() { continuation.yield(await read(self)) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func changes() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        listeners[id] = continuation
        continuation.onTermination = { _ in Task { await self.removeListener(id) } }
        continuation.yield()
        return stream
    }

    private func removeListener(_ id: UUID) { listeners[id] = nil }

    private func changed() {
        for listener in listeners.values { listener.yield() }
    }

    private func update(_ meetingID: String, _ change: (inout MeetingDetail) -> Void) throws {
        guard var detail = details[meetingID] else { throw StoreError.notFound(meetingID) }
        change(&detail)
        details[meetingID] = detail
        changed()
    }

    private func newID() -> Int64 {
        nextID += 1
        return nextID
    }

    // MARK: Videos

    public func addVideo(_ video: Video, as meeting: Meeting, passages: [CaptionLine]) {
        guard details[meeting.id] == nil else { return }
        details[meeting.id] = MeetingDetail(
            meeting: meeting, segments: passages.map { makeSegment(HeardSegment(caption: $0), meeting.id) }, video: video)
        changed()
    }

    public func attachVideo(_ videoMeetingID: String, to meetingID: String) throws {
        guard details[videoMeetingID]?.video != nil else { throw StoreError.notFound(videoMeetingID) }
        guard let meeting = details[meetingID], meeting.video == nil else { throw StoreError.notFound(meetingID) }
        let videos = attached[meetingID, default: []]
        guard !videos.contains(videoMeetingID) else { return }
        guard videos.count < ContextVideo.most else { throw StoreError.tooManyVideos }
        attached[meetingID] = videos + [videoMeetingID]
        changed()
    }

    public func detachVideo(_ videoMeetingID: String, from meetingID: String) {
        attached[meetingID]?.removeAll { $0 == videoMeetingID }
        changed()
    }

    // MARK: Transcript

    public func append(_ heard: HeardSegment, to meetingID: String) throws -> Segment {
        let segment = makeSegment(heard, meetingID)
        try update(meetingID) { detail in
            detail.segments.append(segment)
            detail.segments.sort { $0.startMs < $1.startMs }
        }
        return segment
    }

    public func replaceSegments(_ heard: [HeardSegment], in meetingID: String) throws {
        let segments = heard.map { makeSegment($0, meetingID) }.sorted { $0.startMs < $1.startMs }
        try update(meetingID) { $0.segments = segments }
    }

    private func makeSegment(_ heard: HeardSegment, _ meetingID: String) -> Segment {
        Segment(
            id: newID(), meetingID: meetingID, source: heard.source, startMs: heard.startMs,
            endMs: heard.endMs, text: heard.text, rms: heard.rms)
    }

    public func setCorrections(_ corrections: [Int64: String?]) {
        for (meetingID, var detail) in details {
            for index in detail.segments.indices {
                if let corrected = corrections[detail.segments[index].id] {
                    detail.segments[index].correctedText = corrected
                }
            }
            details[meetingID] = detail
        }
        changed()
    }

    public func wordList() -> [WordFix] { words.values.sorted { $0.heard < $1.heard } }
    public func saveWord(_ word: WordFix) { words[word.heard] = word }
    public func removeWord(heard: String) { words[heard] = nil }

    // MARK: Notes

    public func saveRawNotes(_ raw: RawNotes, for meetingID: String) throws {
        try update(meetingID) { detail in
            var notes = detail.notes ?? MeetingNotes(meetingID: meetingID, raw: raw, updatedAt: .now)
            notes.raw = raw
            notes.updatedAt = .now
            detail.notes = notes
        }
    }

    public func saveEnhancedNote(_ note: NoteDocument, provider: ModelProvider?, model: String, for meetingID: String) throws {
        if note.blocks.isEmpty, details[meetingID]?.notes?.best?.blocks.isEmpty == false { throw StoreError.emptyNote }
        try update(meetingID) { detail in
            let raw = detail.notes?.raw ?? RawNotes()
            detail.notes = MeetingNotes(
                meetingID: meetingID, raw: raw, enhanced: note, provider: provider, model: model, updatedAt: .now)
        }
    }

    public func saveEditedNote(_ note: NoteDocument, for meetingID: String) throws {
        guard details[meetingID]?.notes != nil else { throw StoreError.notFound(meetingID) }
        try update(meetingID) { detail in
            detail.notes?.edited = note
            detail.notes?.updatedAt = .now
        }
    }

    // MARK: Screens and questions

    public func addScreen(_ screen: CapturedScreen, to meetingID: String) throws -> Screen {
        let saved = Screen(
            id: newID(), meetingID: meetingID, atMs: screen.atMs, imagePath: screen.imagePath, text: screen.text)
        try update(meetingID) { $0.screens.append(saved) }
        return saved
    }

    public func deleteScreen(_ screenID: Int64) {
        for meetingID in details.keys { details[meetingID]?.screens.removeAll { $0.id == screenID } }
        changed()
    }

    public func addQuestion(_ question: String, atMs: Int?, answer: Answer?, to meetingID: String) throws -> Question {
        let saved = Question(
            id: newID(), meetingID: meetingID, atMs: atMs, question: question, answer: answer?.text,
            sources: answer?.sources ?? [])
        try update(meetingID) { $0.questions.append(saved) }
        return saved
    }

    public func addToNotes(questionID: Int64) throws {
        for (meetingID, detail) in details {
            guard let index = detail.questions.firstIndex(where: { $0.id == questionID }) else { continue }
            try update(meetingID) { $0.questions[index].isInNotes = true }
        }
    }

    // MARK: Folders

    public func folders() -> [Folder] { folderList.sorted { $0.name < $1.name } }

    public func saveFolder(_ folder: Folder) {
        folderList.removeAll { $0.id == folder.id }
        folderList.append(folder)
        changed()
    }

    public func deleteFolder(_ folderID: String) {
        folderList.removeAll { $0.id == folderID }
        for (meetingID, detail) in details where detail.meeting.folderID == folderID {
            details[meetingID]?.meeting.folderID = nil
        }
        changed()
    }

    // MARK: Templates

    public func templates() -> [Template] { templateList }

    public func templateVersions(_ templateID: String) -> [TemplateVersion] {
        versions.filter { $0.templateID == templateID }.sorted { $0.version > $1.version }
    }

    public func saveTemplate(named name: String, _ version: TemplateVersion) -> Template {
        var version = version
        version.version = (templateVersions(version.templateID).first?.version ?? 0) + 1
        versions.append(version)
        let template = Template(id: version.templateID, name: name, currentVersion: version.version)
        if let index = templateList.firstIndex(where: { $0.id == template.id }) {
            templateList[index] = template
        } else {
            templateList.append(template)
        }
        changed()
        return template
    }

    public func templateFiles(_ templateID: String) -> [TemplateFile] { files.filter { $0.templateID == templateID } }

    public func setTemplateFiles(_ newFiles: [TemplateFile], for templateID: String) {
        files.removeAll { $0.templateID == templateID }
        files += newFiles
    }

    public func suggestions(_ templateID: String) -> [TemplateSuggestion] {
        suggestionList.filter { $0.templateID == templateID }
    }

    public func saveSuggestion(_ suggestion: TemplateSuggestion) {
        if let index = suggestionList.firstIndex(where: { $0.id == suggestion.id }) {
            suggestionList[index] = suggestion
        } else {
            suggestionList.append(suggestion)
        }
    }

    // MARK: Calendar

    public func watchedCalendars() -> [WatchedCalendar] { calendars }
    public func setWatchedCalendars(_ newCalendars: [WatchedCalendar]) { calendars = newCalendars }

    public func lastChoice(seriesID: String) -> LastChoice? {
        details.values.map(\.meeting)
            .filter { $0.seriesID == seriesID }
            .max { $0.startedAt < $1.startedAt }
            .map { LastChoice(folderID: $0.folderID, templateID: $0.templateID) }
    }

    // MARK: Search and upkeep

    public func search(_ text: String, folderID: String?, dates: Range<Date>?, kind: MeetingKind?) -> [SearchHit] {
        meetings(MeetingFilter(folderID: folderID, dates: dates, kind: kind)).flatMap { row -> [SearchHit] in
            guard let detail = details[row.id] else { return [] }
            let title = detail.meeting.title
            let notes = (detail.notes?.best?.blocks.map(\.text) ?? detail.notes?.raw.lines.map(\.text) ?? [])
            var found = ([title] + notes).map { SearchHit(meetingID: row.id, title: title, snippet: $0) }
            found += detail.segments.map {
                SearchHit(meetingID: row.id, title: title, snippet: $0.bestText, atMs: $0.startMs)
            }
            found += detail.screens.map {
                SearchHit(meetingID: row.id, title: title, snippet: $0.text ?? "", atMs: $0.atMs)
            }
            return found.filter { $0.snippet.localizedCaseInsensitiveContains(text) }
        }
    }

    public func markInterrupted() -> [Meeting] {
        let left = details.values.map(\.meeting).filter { $0.status == .recording }
        for meeting in left { details[meeting.id]?.meeting.status = .interrupted }
        changed()
        return left.compactMap { details[$0.id]?.meeting }
    }

    public func cleanUp(now: Date, keepDays: Int) -> [String] {
        let cutoff = now.addingTimeInterval(-Double(keepDays) * 86_400)
        let old = details.values.filter { detail in
            detail.meeting.status.hasFinishedTranscript
                && (detail.meeting.endedAt ?? detail.meeting.startedAt) <= cutoff
                && (detail.meeting.audioPath != nil || detail.screens.contains { $0.imagePath != nil })
        }
        for var detail in old {
            detail.meeting.audioPath = nil
            for index in detail.screens.indices { detail.screens[index].imagePath = nil }
            details[detail.id] = detail
        }
        changed()
        return old.map(\.id)
    }
}
