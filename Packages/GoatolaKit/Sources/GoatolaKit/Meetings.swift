import Foundation

public struct Folder: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String = UUID().uuidString, name: String) {
        self.id = id
        self.name = name
    }
}

public struct Guest: Codable, Sendable, Hashable {
    public var name: String?
    public var email: String?

    public init(name: String?, email: String? = nil) {
        self.name = name
        self.email = email
    }
}

public enum MeetingStatus: String, Codable, Sendable, CaseIterable {
    case recording
    /// The app quit while recording. Everything saved so far is still there.
    case interrupted
    /// Recording has stopped and the transcript is still being finished.
    case transcribing
    /// The transcript is complete and no note has been written yet.
    case transcribed
    case writing
    case finished
    /// The model request failed. The raw notes and transcript are safe, so offer to try again.
    case noteFailed

    /// Cleanup must keep the audio while this is false.
    public var hasFinishedTranscript: Bool {
        switch self {
        case .recording, .interrupted, .transcribing: false
        case .transcribed, .writing, .finished, .noteFailed: true
        }
    }
}

public struct Meeting: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var startedAt: Date
    public var endedAt: Date?
    public var folderID: String?
    public var templateID: String?
    public var templateVersion: Int?
    public var myPart: MyPart?
    public var calendarEventID: String?
    /// Shared by every occurrence of a repeating event.
    public var seriesID: String?
    public var status: MeetingStatus
    /// A folder holding the files named in `RecordingFiles`. Nil once the audio is deleted.
    public var audioPath: String?
    public var exportPath: String?
    /// Hash of the file as Goatola last wrote it, used to notice edits made in Obsidian.
    public var exportHash: String?
    /// Set for good once a recording has used a template that keeps Ask closed, so switching templates can't open it.
    public var askStaysClosed: Bool

    public init(
        id: String = UUID().uuidString, title: String, startedAt: Date, endedAt: Date? = nil,
        folderID: String? = nil, templateID: String? = nil, templateVersion: Int? = nil,
        myPart: MyPart? = nil, calendarEventID: String? = nil, seriesID: String? = nil,
        status: MeetingStatus, audioPath: String? = nil, exportPath: String? = nil,
        exportHash: String? = nil, askStaysClosed: Bool = false
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.folderID = folderID
        self.templateID = templateID
        self.templateVersion = templateVersion
        self.myPart = myPart
        self.calendarEventID = calendarEventID
        self.seriesID = seriesID
        self.status = status
        self.audioPath = audioPath
        self.exportPath = exportPath
        self.exportHash = exportHash
        self.askStaysClosed = askStaysClosed
    }
}

/// The file names inside a meeting's `audioPath` folder.
public enum RecordingFiles {
    public static func url(for source: AudioSource, in folder: URL) -> URL {
        folder.appending(path: "\(source.rawValue).caf")
    }
}

/// Everything one meeting page needs.
public struct MeetingDetail: Codable, Sendable, Hashable, Identifiable {
    public var meeting: Meeting
    public var guests: [Guest]
    public var folder: Folder?
    /// The exact template version this meeting used.
    public var template: TemplateVersion?
    /// Ordered by start time.
    public var segments: [Segment]
    public var notes: MeetingNotes?
    public var screens: [Screen]
    public var questions: [Question]
    /// Set when this is a video and not a meeting.
    public var video: Video?
    /// Videos attached as background, in the order they were added.
    public var contextVideos: [ContextVideo]

    public var id: String { meeting.id }

    public init(
        meeting: Meeting, guests: [Guest] = [], folder: Folder? = nil,
        template: TemplateVersion? = nil, segments: [Segment] = [], notes: MeetingNotes? = nil,
        screens: [Screen] = [], questions: [Question] = [], video: Video? = nil, contextVideos: [ContextVideo] = []
    ) {
        self.meeting = meeting
        self.guests = guests
        self.folder = folder
        self.template = template
        self.segments = segments
        self.notes = notes
        self.screens = screens
        self.questions = questions
        self.video = video
        self.contextVideos = contextVideos
    }

    /// False while a meeting records with a template that keeps Ask closed, such as a real interview.
    /// The call can go on after a crash, so it is also closed until the interrupted recording is dealt with.
    public var isAskOpen: Bool {
        switch meeting.status {
        case .recording, .interrupted: !meeting.askStaysClosed && template?.askLive != false
        case .transcribing, .transcribed, .writing, .finished, .noteFailed: true
        }
    }
}
