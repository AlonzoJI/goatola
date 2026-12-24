import GoatolaKit
import Synchronization

/// The recording's event stream. It keeps the promise that a level after `track_lost` means the track is back.
final class EventOutlet: Sendable {
    private let continuation: AsyncStream<RecorderEvent>.Continuation
    private struct State {
        /// Sources that have worked at least once. A level before that would claim too much.
        var opened: Set<AudioSource> = []
        var lost: [AudioSource: RecorderErrorCode] = [:]
    }
    private let state = Mutex(State())

    init(_ continuation: AsyncStream<RecorderEvent>.Continuation) {
        self.continuation = continuation
    }

    /// Reports an outage once, however often it is retried.
    func reportLost(_ source: AudioSource, _ code: RecorderErrorCode) {
        state.withLock {
            guard $0.lost[source] != code else { return }
            $0.lost[source] = code
            continuation.yield(.error(code, source: source))
        }
    }

    func reportBack(_ source: AudioSource) {
        state.withLock {
            $0.opened.insert(source)
            $0.lost[source] = nil
        }
    }

    func reportLevel(_ source: AudioSource, _ rms: Double) {
        state.withLock {
            guard $0.opened.contains(source), $0.lost[source] == nil else { return }
            continuation.yield(.level(source: source, rms: rms))
        }
    }

    func reportWriteError(_ code: RecorderErrorCode, source: AudioSource?) {
        continuation.yield(.error(code, source: source))
    }

    func reportHeard(_ segment: HeardSegment) {
        continuation.yield(.segment(segment))
    }

    /// Live transcription is not possible. The recording itself goes on.
    func reportNoTranscript() {
        continuation.yield(.error(.modelUnavailable))
    }

    func finish() {
        continuation.finish()
    }
}
