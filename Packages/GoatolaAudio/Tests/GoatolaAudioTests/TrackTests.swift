import Foundation
import GoatolaKit
import Synchronization
import Testing

@testable import GoatolaAudio

@Suite struct TrackTests {
    let time = ManualTime(1_000)
    let folder = temporaryFolder()
    var url: URL { folder.appending(path: "mic.caf") }

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func track(
        _ clock: RecordingClock = RecordingClock(startedAt: 1_000),
        onAudio: (@Sendable (RecordedAudio) -> Void)? = nil
    ) throws -> Track {
        try Track(source: .mic, url: url, clock: { clock }, now: { [time] in time.now }, onAudio: onAudio)
    }

    @Test func gapsAndALateStartBecomeSilence() async throws {
        let track = try track()
        time.advance(10)
        feed(track.append, from: 1_001, seconds: 1, rate: 48_000)
        feed(track.append, from: 1_004, seconds: 1, rate: 48_000)
        _ = await track.finish(at: 480_000)
        let samples = try read(url)
        #expect(samples.count == 480_000)
        #expect(samples.rms(0, 1) == 0)
        #expect(abs(samples.rms(1, 2) - 0.3535) < 0.001)
        #expect(samples.rms(2, 4) == 0)
        #expect(abs(samples.rms(4, 5) - 0.3535) < 0.001)
        #expect(samples.rms(5, 10) == 0)
    }

    @Test(arguments: [8_000.0, 16_000, 24_000, 44_100, 96_000])
    func everySampleRateKeepsItsPitchAndPlace(rate: Double) async throws {
        let track = try track()
        time.advance(4)
        feed(track.append, from: 1_001, seconds: 2, rate: rate)
        _ = await track.finish(at: 192_000)
        let samples = try read(url)
        #expect(samples.count == 192_000)
        #expect(samples.rms(0, 0.99) == 0)
        #expect(samples.rms(3.01, 4) == 0)
        #expect(abs(samples.rms(1.1, 2.9) - 0.3535) < 0.01)
        #expect(abs(samples.upwardCrossings(1.5, 2.5) - 440) <= 1)
        // The sound starts within a fifth of a millisecond of when it was heard.
        let onset = try #require(samples.firstIndex { abs($0) > 0.02 })
        #expect(abs(onset - 48_000) < 10)
    }

    @Test func theRateCanChangeInTheMiddle() async throws {
        let track = try track()
        time.advance(3)
        feed(track.append, from: 1_000, seconds: 1, rate: 48_000)
        feed(track.append, from: 1_001, seconds: 1, rate: 16_000)
        feed(track.append, from: 1_002, seconds: 1, rate: 44_100)
        _ = await track.finish(at: 144_000)
        let samples = try read(url)
        #expect(samples.count == 144_000)
        #expect(samples.longestSilence < 10)
        for second in 0..<3 {
            let from = Double(second) + 0.1
            #expect(abs(samples.upwardCrossings(from, from + 0.8) - 352) <= 1)
        }
    }

    /// Real devices drift by up to about 0.01 percent. This is ten times that.
    @Test(arguments: [0.999, 1.001]) func aDriftingDeviceNeverFallsOutOfPlace(speed: Double) async throws {
        let track = try track()
        time.advance(60)
        feed(track.append, from: 1_000, seconds: 60, rate: 48_000, speed: speed)
        _ = await track.finish(at: 60 * 48_000)
        let samples = try read(url)
        #expect(samples.count == 60 * 48_000)
        // Each correction is at most the 5 ms tolerance plus one buffer's drift.
        #expect(samples.longestSilence < 300)
        #expect(samples.rms(59.9, 59.98) > 0.3)
    }

    @Test func pausedSoundIsNeverSaved() async throws {
        var clock = RecordingClock(startedAt: 1_000)
        clock.halt(at: 1_001)
        clock.resume(at: 1_003)
        clock.halt(at: 1_004)
        let track = try track(clock)
        time.advance(4)
        feed(track.append, from: 1_000, seconds: 1, rate: 48_000)
        track.append(AudioChunk(samples: .init(repeating: 1, count: 96_000), sampleRate: 48_000, hostTime: 1_001))
        feed(track.append, from: 1_003, seconds: 1, rate: 48_000)
        _ = await track.finish(at: 96_000)
        let samples = try read(url)
        #expect(samples.count == 96_000)
        #expect(samples.allSatisfy { abs($0) <= 0.51 })
        #expect(samples.longestSilence < 10)
    }

    @Test func badBuffersAreIgnored() async throws {
        let track = try track()
        time.advance(1)
        track.append(AudioChunk(samples: [1, 1], sampleRate: 48_000, hostTime: 5_000))
        track.append(AudioChunk(samples: [1, 1], sampleRate: 48_000, hostTime: .nan))
        track.append(AudioChunk(samples: [1, 1], sampleRate: 0, hostTime: 1_000))
        track.append(AudioChunk(samples: [.nan, .infinity], sampleRate: 48_000, hostTime: 1_000))
        let tick = await track.finish(at: 48_000)
        #expect(tick.rms == 0)
        #expect(tick.writeError == nil)
        #expect(try read(url) == [Float](repeating: 0, count: 48_000))
    }

    @Test func aRepeatedBufferIsSavedOnce() async throws {
        let track = try track()
        time.advance(1)
        feed(track.append, from: 1_000, seconds: 0.5, rate: 48_000)
        feed(track.append, from: 1_000, seconds: 0.5, rate: 48_000)
        _ = await track.finish(at: 48_000)
        #expect(try read(url).rms(0.51, 1) == 0)
    }

    @Test func aFileThatWasNeverClosedStillPlays() async throws {
        let track = try track()
        time.advance(10)
        feed(track.append, from: 1_000, seconds: 5, rate: 48_000)
        let tick = await track.tick()
        #expect(abs(tick.rms - 0.3535) < 0.001)
        // Nothing finished the file, as after a crash. Silence is filled up to two seconds ago.
        let samples = try read(url)
        #expect(samples.count == 8 * 48_000)
        #expect(abs(samples.rms(0, 5) - 0.3535) < 0.001)
        withExtendedLifetime(track) {}
    }

    @Test func anOldRecordingIsNeverOverwritten() async throws {
        try Data("keep".utf8).write(to: url)
        #expect(throws: POSIXError.self) { try track() }
        #expect(try Data(contentsOf: url) == Data("keep".utf8))
    }

    @Test func liveAudioMatchesTheFile() async throws {
        let box = Box()
        let track = try track { piece in box.add(piece) }
        time.advance(4)
        feed(track.append, from: 1_000.5, seconds: 1, rate: 16_000)
        feed(track.append, from: 1_002, seconds: 1, rate: 48_000)
        _ = await track.finish(at: 4 * 48_000)
        var rebuilt = [Float](repeating: 0, count: 4 * 48_000)
        for piece in box.all { rebuilt.replaceSubrange(piece.startFrame..<(piece.startFrame + piece.samples.count), with: piece.samples) }
        #expect(zip(rebuilt, try read(url)).allSatisfy { abs($0 - $1) < 0.0001 })
        #expect(box.all.first?.startMs == 500)
    }
}

private final class Box: Sendable {
    private let pieces = Mutex<[RecordedAudio]>([])
    var all: [RecordedAudio] { pieces.withLock { $0 } }
    func add(_ piece: RecordedAudio) { pieces.withLock { $0.append(piece) } }
}
