import Foundation

public enum MeetingKind: String, Sendable, Hashable, CaseIterable {
    case meetings
    case videos
}

public struct MeetingFilter: Sendable, Hashable {
    public var folderID: String?
    public var templateID: String?
    public var dates: Range<Date>?
    /// Set this for lists on screen. Each row carries its segments, so loading every meeting is slow.
    public var limit: Int?
    /// Nil for both.
    public var kind: MeetingKind?

    public init(
        folderID: String? = nil, templateID: String? = nil, dates: Range<Date>? = nil, limit: Int? = nil,
        kind: MeetingKind? = nil
    ) {
        self.folderID = folderID
        self.templateID = templateID
        self.dates = dates
        self.limit = limit
        self.kind = kind
    }
}

/// One row on Today, in Library or in the menu bar.
public struct MeetingRow: Sendable, Hashable, Identifiable {
    public var meeting: Meeting
    public var summary: String?
    /// Enough to draw the small horn.
    public var segments: [Segment]
    /// Set when this is a video and not a meeting.
    public var video: Video?

    public var id: String { meeting.id }

    public init(meeting: Meeting, summary: String?, segments: [Segment], video: Video? = nil) {
        self.meeting = meeting
        self.summary = summary
        self.segments = segments
        self.video = video
    }
}

public struct SearchHit: Sendable, Hashable {
    public var meetingID: String
    public var title: String
    public var snippet: String
    /// Set when the match is in the transcript or on a screen, so a click can open that moment.
    public var atMs: Int?

    public init(meetingID: String, title: String, snippet: String, atMs: Int? = nil) {
        self.meetingID = meetingID
        self.title = title
        self.snippet = snippet
        self.atMs = atMs
    }
}

/// The folder and template used the last time a repeating event was recorded.
public struct LastChoice: Sendable, Hashable {
    public var folderID: String?
    public var templateID: String?

    public init(folderID: String?, templateID: String?) {
        self.folderID = folderID
        self.templateID = templateID
    }
}

public struct WatchedCalendar: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public enum StoreError: Error, Sendable, Hashable {
    case notFound(String)
    /// An empty note can't take the place of one with words in it.
    case emptyNote
    /// A meeting can have `ContextVideo.most` videos.
    case tooManyVideos
}

public protocol MeetingStore: Sendable {
    // Meetings
    /// Newest first.
    func meetings(_ filter: MeetingFilter) async throws -> [MeetingRow]
    func detail(_ meetingID: String) async throws -> MeetingDetail?
    /// Adds or replaces the meeting. Pass nil to leave its guests alone.
    func save(_ meeting: Meeting, guests: [Guest]?) async throws
    func deleteMeeting(_ meetingID: String) async throws
    /// Yields the current value at once, then again after each change.
    func watchMeetings(_ filter: MeetingFilter) -> AsyncThrowingStream<[MeetingRow], any Error>
    func watchDetail(_ meetingID: String) -> AsyncThrowingStream<MeetingDetail?, any Error>
    /// True while any meeting records with a template that keeps Ask closed. Ask is then closed for every meeting.
    func isRecordingWithAskClosed() async throws -> Bool
    func watchRecordingWithAskClosed() -> AsyncThrowingStream<Bool, any Error>

    // Videos
    /// Saves a video and its captions, all or nothing. Changes nothing when the video is already in the library.
    /// The meeting's ID must be `Video.meetingID(for:)`.
    func addVideo(_ video: Video, as meeting: Meeting, passages: [CaptionLine]) async throws
    /// Attaches a video from the library to a meeting as background. Attaching it twice changes nothing.
    /// Throws `tooManyVideos` when the meeting is full, and `notFound` unless one is a video and the other is not.
    func attachVideo(_ videoMeetingID: String, to meetingID: String) async throws
    func detachVideo(_ videoMeetingID: String, from meetingID: String) async throws

    // Transcript
    /// Saves a final segment. Drafts are never stored.
    @discardableResult
    func append(_ heard: HeardSegment, to meetingID: String) async throws -> Segment
    /// Swaps in a transcript finished later from the audio files.
    func replaceSegments(_ heard: [HeardSegment], in meetingID: String) async throws
    /// Sets the corrected text by segment ID. Nil goes back to the words first heard.
    func setCorrections(_ corrections: [Int64: String?]) async throws
    func wordList() async throws -> [WordFix]
    func saveWord(_ word: WordFix) async throws
    func removeWord(heard: String) async throws

    // Notes
    func saveRawNotes(_ raw: RawNotes, for meetingID: String) async throws
    /// Saves what the model wrote. Clears `edited`, because it belonged to the earlier version.
    /// Throws `emptyNote` instead of replacing a note that has blocks with one that has none.
    /// Pass no provider for a note that came from another app, and that app's name as the model.
    func saveEnhancedNote(_ note: NoteDocument, provider: ModelProvider?, model: String, for meetingID: String) async throws
    func saveEditedNote(_ note: NoteDocument, for meetingID: String) async throws

    // Screens and questions
    @discardableResult
    func addScreen(_ screen: CapturedScreen, to meetingID: String) async throws -> Screen
    /// Removes the picture and the text read from it.
    func deleteScreen(_ screenID: Int64) async throws
    @discardableResult
    func addQuestion(_ question: String, atMs: Int?, answer: Answer?, to meetingID: String) async throws -> Question
    /// Marks an answer for the finished note, including one written later.
    func addToNotes(questionID: Int64) async throws

    // Folders
    func folders() async throws -> [Folder]
    func saveFolder(_ folder: Folder) async throws
    /// Keeps the meetings and takes them out of the folder.
    func deleteFolder(_ folderID: String) async throws

    // Templates
    func templates() async throws -> [Template]
    /// Newest first.
    func templateVersions(_ templateID: String) async throws -> [TemplateVersion]
    /// Always adds a version and makes it current. The number in `version` is ignored.
    @discardableResult
    func saveTemplate(named name: String, _ version: TemplateVersion) async throws -> Template
    func templateFiles(_ templateID: String) async throws -> [TemplateFile]
    func setTemplateFiles(_ files: [TemplateFile], for templateID: String) async throws
    func suggestions(_ templateID: String) async throws -> [TemplateSuggestion]
    func saveSuggestion(_ suggestion: TemplateSuggestion) async throws

    // Calendar
    func watchedCalendars() async throws -> [WatchedCalendar]
    func setWatchedCalendars(_ calendars: [WatchedCalendar]) async throws
    func lastChoice(seriesID: String) async throws -> LastChoice?

    // Search and upkeep
    /// May return only the best hits for each meeting. The SQLite store returns up to 20.
    func search(_ text: String, folderID: String?, dates: Range<Date>?, kind: MeetingKind?) async throws -> [SearchHit]
    /// Call at launch. Marks meetings left in `recording` as `interrupted` and returns them.
    func markInterrupted() async throws -> [Meeting]
    /// Deletes old audio and pictures and returns the IDs of the meetings it changed.
    @discardableResult
    func cleanUp(now: Date, keepDays: Int) async throws -> [String]
}

extension MeetingStore {
    /// Searches meetings and videos.
    public func search(_ text: String, folderID: String?, dates: Range<Date>?) async throws -> [SearchHit] {
        try await search(text, folderID: folderID, dates: dates, kind: nil)
    }
}
