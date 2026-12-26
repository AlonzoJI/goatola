#if DEBUG
import Foundation
import GoatolaCalendar
import GoatolaKit
import GoatolaStore
import Synchronization

extension Services {
    /// The sample meeting and made-up parts, for looking at screens. Nothing is recorded, sent or kept.
    /// Open the app with `--sample` to use it.
    static func sample() -> Services {
        let writer = FakeNoteWriter()
        return Services(
            store: FakeMeetingStore(), folder: StoreFolder(root: .temporaryDirectory.appending(path: "Goatola sample")),
            recorder: FakeMeetingRecorder(), watcher: FakeWindowWatcher(),
            calendar: FakeCalendarReader(events: Sample.events.map(\.movedToToday)),
            signIn: GoogleSignIn(secrets: SampleSecrets()), keys: FakeKeyStore(), videos: FakeVideoFetcher(delay: .seconds(1)),
            exporter: FakeMarkdownExporter(),
            writer: { _, _ in writer }, asker: { _, _, _ in FakeAskAgent() },
            corrector: { _, _, _ in FakeTranscriptCorrector() })
    }
}

extension Services {
    /// A real library in a temporary folder and a meeting that is already two hours long.
    /// Open the app with `--long` to see that it stays quick.
    static func long() throws -> Services {
        let root = URL.temporaryDirectory.appending(path: "Goatola long \(UUID().uuidString)", directoryHint: .isDirectory)
        var services = Services.sample()
        let store = try SQLiteMeetingStore(folder: StoreFolder(root: root))
        services.store = store
        services.folder = store.folder
        services.recorder = LongRecorder()
        return services
    }
}

/// Sends two hours of talking at once, then goes on at the usual speed.
private final class LongRecorder: MeetingRecorder {
    private let stream = Mutex<(AsyncStream<RecorderEvent>.Continuation, Task<Void, Never>)?>(nil)
    private static let lineMs = 4_500

    func prepareSpeechModel() -> AsyncThrowingStream<Double, any Error> { AsyncThrowingStream { $0.finish() } }
    func testMic() async throws -> Bool { true }
    func testSystemAudio() async throws -> Bool { true }
    func pause() async throws {}
    func resume() async throws {}

    func start(_ request: RecordingRequest) async throws -> AsyncStream<RecorderEvent> {
        let (events, continuation) = AsyncStream.makeStream(of: RecorderEvent.self)
        let lines = 7_200_000 / Self.lineMs
        let task = Task {
            for index in 0..<lines { continuation.yield(.segment(Self.line(index, words: 100))) }
            var index = lines
            while !Task.isCancelled {
                for second in 1...4 {
                    try? await Task.sleep(for: .seconds(1))
                    continuation.yield(.segment(Self.line(index, words: second * 3, isFinal: second == 4)))
                    for source in AudioSource.allCases { continuation.yield(.level(source: source, rms: 0.05)) }
                }
                index += 1
            }
        }
        stream.withLock { $0 = (continuation, task) }
        return events
    }

    func stop() async throws -> Int {
        stream.withLock {
            $0?.1.cancel()
            $0?.0.finish()
            $0 = nil
        }
        return 0
    }

    func finishTranscript(in folder: URL) -> AsyncThrowingStream<RecorderEvent, any Error> {
        AsyncThrowingStream { $0.finish() }
    }

    private static func line(_ index: Int, words: Int, isFinal: Bool = true) -> HeardSegment {
        let script = Sample.meeting.segments
        let sample = script[index % script.count]
        return HeardSegment(
            source: sample.source, startMs: index * lineMs, endMs: index * lineMs + lineMs - 300,
            text: sample.text.split(separator: " ").prefix(words).joined(separator: " "), isFinal: isFinal,
            rms: sample.rms)
    }
}

extension CalendarEvent {
    fileprivate var movedToToday: CalendarEvent {
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: startsAt), to: calendar.startOfDay(for: .now)).day ?? 0
        var event = self
        event.startsAt = calendar.date(byAdding: .day, value: days, to: startsAt) ?? startsAt
        event.endsAt = calendar.date(byAdding: .day, value: days, to: endsAt) ?? endsAt
        return event
    }
}

private final class SampleSecrets: SecretStore {
    private let values = Mutex<[Secret: Data]>([:])
    func secret(_ name: Secret) -> Data? { values.withLock { $0[name] } }
    func setSecret(_ value: Data, for name: Secret) { values.withLock { $0[name] = value } }
    func removeSecret(_ name: Secret) { values.withLock { $0[name] = nil } }
}
#endif
