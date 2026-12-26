import Foundation

public struct NoteRequest: Sendable, Hashable {
    public var title: String
    public var startedAt: Date
    public var guests: [Guest]
    public var raw: RawNotes
    public var segments: [Segment]
    public var screens: [Screen]
    public var template: TemplateVersion
    public var files: [TemplateFile]
    public var myPart: MyPart?
    /// Set when the note is about a video.
    public var video: Video?
    /// Background only. A note never cites these.
    public var contextVideos: [ContextVideo]

    public init(
        title: String, startedAt: Date, guests: [Guest], raw: RawNotes, segments: [Segment],
        screens: [Screen], template: TemplateVersion, files: [TemplateFile] = [], myPart: MyPart? = nil,
        video: Video? = nil, contextVideos: [ContextVideo] = []
    ) {
        self.title = title
        self.startedAt = startedAt
        self.guests = guests
        self.raw = raw
        self.segments = segments
        self.screens = screens
        self.template = template
        self.files = files
        self.myPart = myPart
        self.video = video
        self.contextVideos = contextVideos
    }
}

public enum NoteWriterError: Error, Sendable, Hashable {
    case missingKey
    case refusedKey
    case noCredit
    case rateLimited
    case offline
    /// The model took too long to answer.
    case timedOut
    /// The reply broke a rule twice. The reason must not contain any note or transcript text.
    case badReply(reason: String)
    case server(status: Int)
}

public protocol NoteWriter: Sendable {
    var provider: ModelProvider { get }
    func models() async throws -> [ModelInfo]
    /// Returns only a reply that kept every typed line and cites things that exist.
    func write(_ request: NoteRequest, model: String) async throws -> NoteDocument
}
