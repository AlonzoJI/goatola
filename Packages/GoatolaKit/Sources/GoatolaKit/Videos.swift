import Foundation

/// What makes a meeting a video. The title, length and captions are on the meeting like any other.
public struct Video: Codable, Sendable, Hashable {
    public var videoID: String
    public var url: URL
    public var channel: String
    /// The language of the captions, such as `en`. Nil when nobody said.
    public var lang: String?

    public init(videoID: String, channel: String, lang: String? = nil) {
        self.init(videoID: videoID, url: Self.link(to: videoID), channel: channel, lang: lang)
    }

    public init(videoID: String, url: URL, channel: String, lang: String?) {
        self.videoID = videoID
        self.url = url
        self.channel = channel
        self.lang = lang
    }

    /// Opens YouTube at that moment.
    public func url(atMs ms: Int) -> URL { Self.link(to: videoID, atMs: ms) }

    /// Pass a time to open the video at that second.
    public static func link(to videoID: String, atMs ms: Int? = nil) -> URL {
        var link = URL(string: "https://www.youtube.com/watch")!.appending(queryItems: [URLQueryItem(name: "v", value: videoID)])
        if let ms { link.append(queryItems: [URLQueryItem(name: "t", value: "\(max(0, ms) / 1_000)s")]) }
        return link
    }

    // MARK: The meeting a video is saved as

    private static let prefix = "youtube-"

    public static func meetingID(for videoID: String) -> String { prefix + videoID }

    public static func isVideo(meetingID: String) -> Bool { meetingID.hasPrefix(prefix) }
}

extension Meeting {
    public var isVideo: Bool { Video.isVideo(meetingID: id) }
}

/// A video attached to a meeting as background. It is never evidence of what was said there.
public struct ContextVideo: Codable, Sendable, Hashable, Identifiable {
    /// The most that one meeting can have.
    public static let most = 3

    /// The ID the video is saved under in the library.
    public var meetingID: String
    public var title: String
    public var video: Video
    public var segments: [Segment]

    public var id: String { meetingID }

    public init(meetingID: String, title: String, video: Video, segments: [Segment]) {
        self.meetingID = meetingID
        self.title = title
        self.video = video
        self.segments = segments
    }
}

extension MeetingDetail {
    /// This video as background for another meeting. Nil when it is not a video.
    public var asContextVideo: ContextVideo? {
        video.map { ContextVideo(meetingID: id, title: meeting.title, video: $0, segments: segments) }
    }
}

extension ContextVideo {
    /// Everything the video says, with its title and channel.
    public var words: [String] { [title, video.channel] + segments.flatMap { [$0.text, $0.bestText] } }

    private static let copyStart = "A video from the channel "

    /// The words a template keeps, without times because a template's file is never cited.
    public var copy: String {
        ([Self.copyStart + video.channel, ""] + segments.map(\.bestText)).joined(separator: "\n")
    }

    static func isCopy(_ text: String) -> Bool { text.hasPrefix(copyStart) }
}

extension TemplateFile {
    /// True for the copy of a video's transcript, which is background and not a rubric or a list of names.
    public var isVideo: Bool { ContextVideo.isCopy(text) }
}
