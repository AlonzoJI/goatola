import Foundation

public struct RecordingRequest: Sendable, Hashable {
    public var meetingID: String
    /// Where the audio files go. See `RecordingFiles`.
    public var folder: URL
    /// Mic only for lectures and in-person talks.
    public var sources: Set<AudioSource>

    public init(meetingID: String, folder: URL, sources: Set<AudioSource> = [.mic, .system]) {
        self.meetingID = meetingID
        self.folder = folder
        self.sources = sources
    }
}

public enum RecorderFailure: Error, Sendable, Hashable {
    case alreadyRecording
    case notRecording
    case code(RecorderErrorCode)
}

/// Paused time is not counted in any `startMs`, `endMs` or the length `stop()` returns.
public protocol MeetingRecorder: Sendable {
    /// Downloads the speech model once. Yields progress from 0 to 1.
    /// The `localizedDescription` of an error it throws can be shown on screen as it is.
    func prepareSpeechModel() -> AsyncThrowingStream<Double, any Error>

    /// Asks for the mic if needed, then returns true when it hears anything at all. Throws `micDenied`.
    func testMic() async throws -> Bool

    /// Plays a sound and returns true when the system track hears it.
    func testSystemAudio() async throws -> Bool

    /// The stream ends after `stop()` once the last segment is final. One failed track never ends it.
    func start(_ request: RecordingRequest) async throws -> AsyncStream<RecorderEvent>
    func pause() async throws
    func resume() async throws

    /// Returns the length of the recording in milliseconds.
    @discardableResult
    func stop() async throws -> Int

    /// Transcribes saved files again from the start, for a meeting that was interrupted.
    /// Replace any segments saved earlier with these.
    func finishTranscript(in folder: URL) -> AsyncThrowingStream<RecorderEvent, any Error>
}
