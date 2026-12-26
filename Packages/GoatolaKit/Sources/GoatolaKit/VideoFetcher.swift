import Foundation

/// Words with a start and an end, counted from the start of the video. One caption, or several joined together.
public struct CaptionLine: Sendable, Hashable {
    public var startMs: Int
    public var endMs: Int
    public var text: String

    public init(startMs: Int, endMs: Int, text: String) {
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
    }
}

public struct VideoName: Sendable, Hashable {
    public var title: String
    public var channel: String

    public init(title: String, channel: String) {
        self.title = title
        self.channel = channel
    }

    /// For when YouTube gives no name.
    public static func unknown(_ videoID: String) -> VideoName {
        VideoName(title: "YouTube video \(videoID)", channel: "Unknown channel")
    }
}

/// What YouTube gave for one video, before it is saved.
public struct FetchedVideo: Sendable, Hashable {
    public var videoID: String
    public var title: String
    public var channel: String
    public var lengthMs: Int
    /// The language of the captions, such as `en`. Nil when nobody said.
    public var lang: String?
    /// About 15 to 25 seconds each, in order.
    public var passages: [CaptionLine]

    public init(
        videoID: String, title: String, channel: String, lengthMs: Int, lang: String?, passages: [CaptionLine]
    ) {
        self.videoID = videoID
        self.title = title
        self.channel = channel
        self.lengthMs = lengthMs
        self.lang = lang
        self.passages = passages
    }
}

public enum VideoFetchError: Error, Sendable, Hashable {
    case notALink
    case isPrivate
    /// Removed, blocked in this country or never there. The reason is in YouTube's words.
    case unavailable(reason: String?)
    case captionsOff
    case noCaptions
    case rateLimited
    case botCheck
    case tooSlow
    case offline
    /// YouTube answered with something Goatola can't read, most likely because YouTube changed.
    case unreadable
    /// Nothing in a pasted transcript looked like a time.
    case noTimes

    /// For the screen.
    public var message: String {
        switch self {
        case .notALink:
            "That is not a link to a YouTube video. Paste one such as https://youtu.be/arj7oStGLkU."
        case .isPrivate: "This video is private, so Goatola can’t read its captions."
        case .unavailable(let reason):
            "YouTube says this video is not available."
                + (reason.map { " Its reason was “\($0)”." } ?? " It may be removed or blocked in your country.")
        case .captionsOff: "This video has captions turned off, so there is no transcript to get."
        case .noCaptions: "YouTube has no captions for this video. A new video can take a while to get automatic ones."
        case .rateLimited: "YouTube is limiting requests from this Mac right now. Wait a few minutes, then try again."
        case .botCheck:
            "YouTube wants proof that this Mac is not a bot, so it did not send the captions. This usually clears by itself, so try again later."
        case .tooSlow: "YouTube took too long to answer. Try again."
        case .offline: "YouTube could not be reached. Check your connection, then try again."
        case .unreadable: "YouTube did not answer as expected. Try again later, or paste the transcript instead."
        case .noTimes:
            "There are no times in that text. Copy the transcript that YouTube shows under the video, with its times."
        }
    }
}

/// YouTube has no official way to read captions, so everything that talks to it stays behind this.
public protocol VideoFetcher: Sendable {
    /// Throws a `VideoFetchError`. YouTube learns the video ID and nothing else.
    func video(_ videoID: String) async throws -> FetchedVideo
    /// The title and channel alone, for a transcript pasted by hand. Nil when YouTube does not say.
    func name(of videoID: String) async -> VideoName?
}
