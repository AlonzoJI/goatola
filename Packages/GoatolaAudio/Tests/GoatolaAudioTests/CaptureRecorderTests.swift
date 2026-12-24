import CoreAudio
import Foundation
import GoatolaKit
import Testing

@testable import GoatolaAudio

@Suite struct CaptureRecorderTests {
    let time = ManualTime(1_000)
    let devices = FakeDevices()
    let folder = temporaryFolder()
    let recorder: CaptureRecorder

    init() {
        var timing = CaptureTiming()
        timing.now = { [time] in time.now }
        timing.poll = .milliseconds(2)
        timing.settle = .milliseconds(2)
        timing.retry = .milliseconds(5)
        timing.level = .milliseconds(10)
        timing.drain = .milliseconds(20)
        recorder = CaptureRecorder(devices: devices, timing: timing)
    }

    private func start(_ sources: Set<AudioSource> = [.mic, .system]) async throws -> EventLog {
        EventLog(try await recorder.start(RecordingRequest(meetingID: "m", folder: folder, sources: sources)))
    }

    private func device(_ source: AudioSource, number: Int = 1) async throws -> FakeDevices.Device {
        #expect(await eventually { devices.opened(source).count >= number })
        return try #require(devices.opened(source).dropFirst(number - 1).first)
    }

    private func saved(_ source: AudioSource) throws -> [Float] {
        try read(RecordingFiles.url(for: source, in: folder))
    }

    /// Moves time and sends sound for the same stretch, so nothing looks stuck.
    private func play(_ devices: FakeDevices.Device..., seconds: Double, rate: Double = 48_000) {
        let start = time.now
        time.advance(seconds)
        for device in devices { feed(device.deliver, from: start, seconds: seconds, rate: rate) }
    }

    @Test func bothFilesShareOneLengthThroughADeviceSwitch() async throws {
        let log = try await start()
        let mic = try await device(.mic)
        let system = try await device(.system)
        play(mic, system, seconds: 1)

        // AirPods connect. The mic is away for half a second and comes back at another rate.
        mic.goStale()
        let airPods = try await device(.mic, number: 2)
        #expect(mic.isClosed)
        play(system, seconds: 0.5)
        play(airPods, system, seconds: 1, rate: 24_000)
        #expect(try await recorder.stop() == 2_500)

        let me = try saved(.mic)
        let them = try saved(.system)
        #expect(me.count == 120_000)
        #expect(them.count == 120_000)
        #expect(me.rms(0, 1) > 0.35)
        #expect(me.rms(1.01, 1.49) == 0)
        #expect(me.rms(1.6, 2.4) > 0.34)
        #expect(them.rms(0, 2.5) > 0.34)
        #expect(await eventually { log.hasEnded })
        // A quick switch is not an outage.
        #expect(log.count(.error(.trackLost, source: .mic)) == 0)
    }

    @Test func oneBrokenTrackIsRetriedWhileTheOtherRecords() async throws {
        devices.setBroken([.system])
        let log = try await start()
        let mic = try await device(.mic)
        #expect(await eventually { log.count(.error(.trackLost, source: .system)) == 1 })
        play(mic, seconds: 1)
        #expect(await eventually { log.levels(.mic).contains { $0 > 0.3 } })
        #expect(log.levels(.system).isEmpty)

        devices.setBroken([])
        let system = try await device(.system)
        #expect(await eventually { !log.levels(.system).isEmpty })
        play(mic, system, seconds: 1)
        try await recorder.stop()
        #expect(log.count(.error(.trackLost, source: .system)) == 1)
        #expect(try saved(.mic).rms(0, 2) > 0.35)
        #expect(try saved(.system).rms(0, 1) == 0)
        #expect(try saved(.system).rms(1, 2) > 0.35)
    }

    @Test func aStuckMicIsOpenedAgain() async throws {
        let log = try await start([.mic])
        let first = try await device(.mic)
        play(first, seconds: 1)
        time.advance(4)
        // The second one never sends anything, so now it is an outage.
        _ = try await device(.mic, number: 2)
        time.advance(4)
        #expect(await eventually { log.count(.error(.trackLost, source: .mic)) == 1 })
        let third = try await device(.mic, number: 3)
        play(third, seconds: 1)
        #expect(await eventually {
            guard case .level(.mic, _) = log.all.last else { return false }
            return true
        })
        #expect(try await recorder.stop() == 10_000)
        #expect(try saved(.mic).count == 480_000)
    }

    @Test func aQuietCallIsNotAFault() async throws {
        let log = try await start()
        let mic = try await device(.mic)
        let system = try await device(.system)
        play(mic, system, seconds: 1)
        for _ in 0..<10 {
            play(mic, seconds: 1)
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(devices.opened(.system).count == 1)
        // An app is playing now, yet nothing arrives.
        system.setPlaying()
        _ = try await device(.system, number: 2)
        try await recorder.stop()
        #expect(!log.all.contains { if case .error = $0 { true } else { false } })
        #expect(try saved(.system).count == 11 * 48_000)
    }

    @Test func pausingCutsTheTimeOutOfBothFiles() async throws {
        let log = try await start()
        let mic = try await device(.mic)
        let system = try await device(.system)
        play(mic, system, seconds: 1)
        try await recorder.pause()
        #expect(await recorder.isPaused)
        try await Task.sleep(for: .milliseconds(50))
        let levels = log.all.count
        play(mic, system, seconds: 2)
        try await Task.sleep(for: .milliseconds(50))
        #expect(log.all.count == levels)
        #expect(await recorder.elapsedMs == 1_000)
        try await recorder.resume()
        play(mic, system, seconds: 1)
        #expect(try await recorder.stop() == 2_000)
        #expect(try saved(.mic).count == 96_000)
        #expect(try saved(.system).count == 96_000)
        #expect(try saved(.mic).longestSilence < 10)
    }

    @Test func aDeniedMicStillRecordsTheCall() async throws {
        devices.denyMic()
        let log = try await start()
        let system = try await device(.system)
        #expect(await eventually { log.count(.error(.micDenied, source: .mic)) == 1 })
        play(system, seconds: 1)
        try await recorder.stop()
        #expect(log.levels(.mic).isEmpty)
        #expect(try saved(.system).rms(0, 1) > 0.35)
        #expect(try saved(.mic).count == 48_000)
    }

    @Test func aDeniedMicStopsAMicOnlyRecordingBeforeItStarts() async throws {
        devices.denyMic()
        await #expect(throws: RecorderFailure.code(.micDenied)) { _ = try await start([.mic]) }
        #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
        #expect(await recorder.elapsedMs == nil)
    }

    @Test func aLectureRecordsOnlyTheMic() async throws {
        let log = try await start([.mic])
        play(try await device(.mic), seconds: 1)
        try await recorder.stop()
        #expect(devices.opened(.system).isEmpty)
        #expect(log.levels(.system).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) == ["mic.caf"])
    }

    @Test func stoppingClosesTheDevicesAndAllowsAnotherRecording() async throws {
        await #expect(throws: RecorderFailure.notRecording) { try await recorder.stop() }
        _ = try await start()
        let mic = try await device(.mic)
        let system = try await device(.system)
        await #expect(throws: RecorderFailure.alreadyRecording) { _ = try await start() }
        try await recorder.stop()
        #expect(await eventually { mic.isClosed && system.isClosed })
        // The same folder would overwrite the audio.
        await #expect(throws: POSIXError.self) { _ = try await start() }
        _ = try await recorder.start(RecordingRequest(meetingID: "n", folder: temporaryFolder()))
        try await recorder.stop()
    }

    @Test func theMicTestNeedsPermissionAndSomeSound() async throws {
        #expect(try await !recorder.testMic())
        async let heard = recorder.testMic()
        #expect(await eventually { devices.opened(.mic).count == 2 })
        devices.opened(.mic).last?.deliver(
            AudioChunk(samples: tone(0.01, rate: 48_000), sampleRate: 48_000, hostTime: 1_000))
        #expect(try await heard)
        #expect(devices.opened(.mic).allSatisfy { $0.isClosed })
        devices.denyMic()
        await #expect(throws: RecorderFailure.code(.micDenied)) { try await recorder.testMic() }
    }

    @Test func theSetupTestTellsExactSilenceFromSound() async throws {
        #expect(try await !recorder.testSystemAudio())
        devices.setTestSound(AudioChunk(samples: .init(repeating: 0, count: 480), sampleRate: 48_000, hostTime: 1_000))
        #expect(try await !recorder.testSystemAudio())
        devices.setTestSound(AudioChunk(samples: tone(0.01, rate: 48_000), sampleRate: 48_000, hostTime: 1_000))
        #expect(try await recorder.testSystemAudio())
        #expect(devices.opened(.system).allSatisfy { $0.isClosed })
    }
}

@Test func everyChannelIsMixedToMono() {
    var stereo: [Float] = [1, 0, 0.5, 0.5]
    var mono: [Float] = [0.4, 1]
    stereo.withUnsafeMutableBytes { stereo in
        mono.withUnsafeMutableBytes { mono in
            let list = AudioBufferList.allocate(maximumBuffers: 2)
            defer { free(list.unsafeMutablePointer) }
            list[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: 16, mData: stereo.baseAddress)
            list.count = 1
            #expect(mixToMono(list.unsafePointer) == [0.5, 0.5])
            list.count = 2
            list[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 8, mData: mono.baseAddress)
            let mixed = mixToMono(list.unsafePointer)
            #expect(abs(mixed[0] - 1.4 / 3) < 0.0001 && abs(mixed[1] - 2.0 / 3) < 0.0001)
        }
    }
}

/// Looks up this Mac's devices without opening one, so no permission is needed and nothing is heard.
@Test(.enabled(if: (try? HAL.defaultDevice(kAudioHardwarePropertyDefaultInputDevice)) != nil))
func theDefaultMicCanBeLookedUp() throws {
    let mic = try HAL.defaultDevice(kAudioHardwarePropertyDefaultInputDevice)
    #expect(try !HAL.text(mic, kAudioDevicePropertyDeviceUID).isEmpty)
    let format = try HAL.inputFormat(mic)
    #expect(format.mSampleRate > 0)
    #expect(format.mFormatFlags & kAudioFormatFlagIsFloat != 0)
    _ = HAL.isAnotherProcessPlaying()
}
