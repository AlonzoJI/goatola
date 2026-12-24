import Foundation
import GoatolaKit
import Synchronization

/// Follows a recording from its files and sends what it hears, until the recording has ended and every word is out.
final class LiveTranscript: Sendable {
    /// Seconds the transcript stays behind the recording, so both tracks have saved their part by then.
    private static let delay = 0.75

    private let length = Mutex<Int?>(nil)

    /// - Parameter position: Recorded seconds up to a moment this many seconds ago.
    init(
        folder: URL, outlet: EventOutlet, loadEngine: @escaping SpeechLoader,
        position: @escaping @Sendable (_ ago: Double) -> Double
    ) {
        Task.detached(priority: .userInitiated) { [self] in
            // A pause in macOS power saving would leave the last words unwritten.
            await withActivity("Writing a transcript") {
                do {
                    let engine = try await loadEngine()
                    var transcriber = Transcriber(reader: try RecordingReader(folder: folder), engine: engine) {
                        outlet.reportHeard($0)
                    }
                    try await transcriber.run(drafts: true) {
                        if let length = self.length.withLock({ $0 }) {
                            return Transcriber.Progress(ready: length, isComplete: true)
                        }
                        return Transcriber.Progress(ready: Speech.samples(position(Self.delay)), isComplete: false)
                    }
                } catch {
                    // The recording goes on, and `finishTranscript` can write the transcript later.
                    outlet.reportNoTranscript()
                }
            }
            // The stream stays open for levels until the recording ends.
            while self.length.withLock({ $0 }) == nil { try? await Task.sleep(for: .milliseconds(100)) }
            outlet.finish()
        }
    }

    /// The files are complete and hold this many seconds.
    func end(at seconds: Double) {
        length.withLock { $0 = Speech.samples(seconds) }
    }
}

typealias SpeechLoader = @Sendable () async throws -> any SpeechEngine

/// Transcribes a recording that has ended. Runs below other work, so the Mac stays quick.
func transcribe(_ folder: URL, loadEngine: @escaping SpeechLoader) -> AsyncThrowingStream<RecorderEvent, any Error> {
    AsyncThrowingStream { continuation in
        let task = Task.detached(priority: .utility) {
            await withActivity("Finishing a transcript") {
                do {
                    let reader = try RecordingReader(folder: folder)
                    var transcriber = Transcriber(reader: reader, engine: try await loadEngine()) {
                        continuation.yield(.segment($0))
                    }
                    try await transcriber.run()
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}

private func withActivity(_ reason: String, _ work: () async -> Void) async {
    let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: reason)
    await work()
    ProcessInfo.processInfo.endActivity(activity)
}
