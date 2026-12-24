import Testing

@testable import GoatolaAudio

@Suite struct RecordingClockTests {
    @Test func pausedTimeIsCutOut() {
        var clock = RecordingClock(startedAt: 100)
        clock.halt(at: 110)
        #expect(!clock.isRunning)
        #expect(clock.position(at: 150) == 10)
        clock.resume(at: 160)
        #expect(clock.isRunning)
        #expect(clock.position(at: 165) == 15)
        clock.halt(at: 170)
        #expect(clock.position(at: 999) == 20)
    }

    @Test func pausingOrResumingTwiceChangesNothing() {
        var clock = RecordingClock(startedAt: 0)
        clock.resume(at: 1)
        clock.halt(at: 2)
        clock.halt(at: 3)
        #expect(clock.position(at: 9) == 2)
        clock.resume(at: 4)
        clock.resume(at: 5)
        #expect(clock.position(at: 6) == 4)
    }

    @Test func soundFromBeforeTheStartIsDropped() {
        let clock = RecordingClock(startedAt: 100)
        #expect(clock.slices(startingAt: 99, frames: 1_000, sampleRate: 1_000).isEmpty)
        #expect(
            clock.slices(startingAt: 99.5, frames: 1_000, sampleRate: 1_000)
                == [.init(frames: 500..<1_000, position: 0)])
    }

    @Test func oneBufferCanSpanAPause() {
        var clock = RecordingClock(startedAt: 0)
        clock.halt(at: 1.25)
        clock.resume(at: 1.75)
        #expect(
            clock.slices(startingAt: 1, frames: 1_000, sampleRate: 1_000) == [
                .init(frames: 0..<250, position: 1), .init(frames: 750..<1_000, position: 1.25),
            ])
    }
}
