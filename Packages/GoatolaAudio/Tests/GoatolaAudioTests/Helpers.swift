import AVFAudio
import Foundation
import GoatolaKit
import Synchronization

@testable import GoatolaAudio

/// Host time the test moves by hand.
final class ManualTime: Sendable {
    private let time: Mutex<Double>
    init(_ start: Double = 1_000) { time = Mutex(start) }
    var now: Double { time.withLock { $0 } }
    func advance(_ seconds: Double) { time.withLock { $0 += seconds } }
}

/// Devices the test switches, breaks and feeds by hand.
final class FakeDevices: AudioDevices {
    final class Device: OpenAudioDevice {
        private struct State {
            var isStale = false
            var isPlaying = false
            var isClosed = false
        }
        private let state = Mutex(State())
        let deliver: @Sendable (AudioChunk) -> Void
        let source: AudioSource

        init(_ source: AudioSource, _ deliver: @escaping @Sendable (AudioChunk) -> Void) {
            self.source = source
            self.deliver = deliver
        }

        var isClosed: Bool { state.withLock { $0.isClosed } }
        func goStale() { state.withLock { $0.isStale = true } }
        func setPlaying() { state.withLock { $0.isPlaying = true } }
        func isStale() -> Bool { state.withLock { $0.isStale } }
        func close() { state.withLock { $0.isClosed = true } }
        func shouldBeHearing(hasDelivered: Bool) -> Bool {
            source == .mic || (hasDelivered && state.withLock { $0.isPlaying })
        }
    }

    struct Broken: Error {}

    private struct State {
        var opened: [Device] = []
        var broken: Set<AudioSource> = []
        var micDenied = false
        var testSound: AudioChunk?
    }
    private let state = Mutex(State())

    func opened(_ source: AudioSource) -> [Device] { state.withLock { $0.opened.filter { $0.source == source } } }
    func setBroken(_ sources: Set<AudioSource>) { state.withLock { $0.broken = sources } }
    func denyMic() { state.withLock { $0.micDenied = true } }
    func setTestSound(_ chunk: AudioChunk) { state.withLock { $0.testSound = chunk } }

    func prepare(_ source: AudioSource) async throws {
        if source == .mic, state.withLock({ $0.micDenied }) { throw RecorderFailure.code(.micDenied) }
    }

    func open(
        _ source: AudioSource, deliver: @escaping @Sendable (AudioChunk) -> Void
    ) throws -> any OpenAudioDevice {
        try state.withLock {
            if $0.broken.contains(source) { throw Broken() }
            let device = Device(source, deliver)
            $0.opened.append(device)
            return device
        }
    }

    func playTestSound() throws -> @Sendable () -> Void {
        let (chunk, tap) = state.withLock { ($0.testSound, $0.opened.last) }
        if let chunk { tap?.deliver(chunk) }
        return {}
    }
}

/// Collects a recording's events so a test can look back at them.
final class EventLog: Sendable {
    private let events = Mutex<[RecorderEvent]>([])
    private let ended = Mutex(false)

    init(_ stream: AsyncStream<RecorderEvent>) {
        Task {
            for await event in stream { self.events.withLock { $0.append(event) } }
            self.ended.withLock { $0 = true }
        }
    }

    var all: [RecorderEvent] { events.withLock { $0 } }
    var hasEnded: Bool { ended.withLock { $0 } }
    func levels(_ source: AudioSource) -> [Double] {
        all.compactMap { if case .level(source, let rms) = $0 { rms } else { nil } }
    }
    func count(_ event: RecorderEvent) -> Int { all.filter { $0 == event }.count }
}

/// Waits for background work. Returns false after ten seconds.
func eventually(_ condition: @Sendable () async -> Bool) async -> Bool {
    for _ in 0..<2_000 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return false
}

func tone(_ seconds: Double, rate: Double, hertz: Double = 440, from: Double = 0, level: Float = 0.5) -> [Float] {
    (0..<Int((seconds * rate).rounded())).map { level * Float(sin(2 * .pi * hertz * (from + Double($0) / rate))) }
}

/// Sends a tone in 10 ms buffers, as a device would. `speed` is how much faster the device clock runs than the Mac's.
func feed(
    _ send: (AudioChunk) -> Void, from start: Double, seconds: Double, rate: Double, speed: Double = 1
) {
    let size = Int(rate / 100)
    let samples = tone(seconds * speed, rate: rate)
    for first in stride(from: 0, to: samples.count, by: size) {
        send(
            AudioChunk(
                samples: Array(samples[first..<min(first + size, samples.count)]), sampleRate: rate,
                hostTime: start + Double(first) / (rate * speed)))
    }
}

func temporaryFolder() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "goatola-audio-tests/\(UUID().uuidString)")
}

func read(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    guard file.length > 0 else { return [] }
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length))!
    try file.read(into: buffer)
    return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
}

extension [Float] {
    func rms(_ from: Double, _ to: Double) -> Double {
        let part = self[Int(from * 48_000)..<Int(to * 48_000)]
        return (part.reduce(0) { $0 + Double($1) * Double($1) } / Double(part.count)).squareRoot()
    }

    /// Longest stretch of exact silence, in frames.
    var longestSilence: Int {
        var longest = 0
        var current = 0
        for sample in self {
            current = sample == 0 ? current + 1 : 0
            longest = Swift.max(longest, current)
        }
        return longest
    }

    func upwardCrossings(_ from: Double, _ to: Double) -> Int {
        let part = self[Int(from * 48_000)..<Int(to * 48_000)]
        return zip(part, part.dropFirst()).count { $0 < 0 && $1 >= 0 }
    }
}
