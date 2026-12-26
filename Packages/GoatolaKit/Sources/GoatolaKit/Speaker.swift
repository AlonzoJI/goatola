/// Which words to use for the two sides of a call.
public enum SpeakerStyle: Sendable {
    /// Me and Them, for prompts and files.
    case written
    /// You and Guest, for screens.
    case onScreen
}

public enum Speaker {
    /// The one place that decides who a line belongs to. In a video nobody is Me, Them or a guest.
    public static func name(_ source: AudioSource, meetingID: String, _ style: SpeakerStyle) -> String {
        if Video.isVideo(meetingID: meetingID) { return "Video" }
        return switch (style, source) {
        case (.written, .mic): "Me"
        case (.written, .system): "Them"
        case (.onScreen, .mic): "You"
        case (.onScreen, .system): "Guest"
        }
    }
}

extension Segment {
    public func speaker(_ style: SpeakerStyle) -> String { Speaker.name(source, meetingID: meetingID, style) }
}
