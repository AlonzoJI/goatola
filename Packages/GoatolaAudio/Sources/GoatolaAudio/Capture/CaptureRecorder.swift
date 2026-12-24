import Foundation
import GoatolaKit
import Synchronization

/// Records the mic and the system audio to two files that always share one clock.
///
/// Pausing cuts the paused time out, so a timestamp is a place in the files. The transcript is written from those
/// files while they grow. Without a speech model the recording goes on, `model_unavailable` is sent once and
/// `finishTranscript` can be called later.
public actor CaptureRecorder: MeetingRecorder {
    private struct Recording {
        var clock: ClockBox
        var tracks: [Track]
        var outlet: EventOutlet
        var transcript: LiveTranscript?
        var tasks: [Task<Void, Never>]
        var activity: any NSObjectProtocol
    }

    private enum State {
        case idle
        /// Starting or stopping.
        case busy
        case recording(Recording)
    }

    private let devices: any AudioDevices
    private let timing: CaptureTiming
    private let onAudio: (@Sendable (RecordedAudio) -> Void)?
    private let loadEngine: SpeechLoader?
    private var state = State.idle

    /// - Parameter onAudio: Receives every saved piece in order for each track. It is called on the track's
    ///   queue, so hand the audio off and return.
    public init(onAudio: (@Sendable (RecordedAudio) -> Void)? = nil) {
        self.init(
            devices: MacAudioDevices(), timing: CaptureTiming(), onAudio: onAudio,
            loadEngine: { try await SpeechModels.shared.engine() })
    }

    /// Records without a transcript.
    package init(devices: any AudioDevices) {
        self.init(devices: devices, timing: CaptureTiming())
    }

    init(
        devices: any AudioDevices, timing: CaptureTiming, onAudio: (@Sendable (RecordedAudio) -> Void)? = nil,
        loadEngine: SpeechLoader? = nil
    ) {
        self.devices = devices
        self.timing = timing
        self.onAudio = onAudio
        self.loadEngine = loadEngine
    }

    /// Recorded time so far, without pauses. Nil when nothing is recording.
    public var elapsedMs: Int? {
        guard case .recording(let recording) = state else { return nil }
        return Int((recording.clock.value.position(at: timing.now()) * 1_000).rounded())
    }

    public var isPaused: Bool {
        guard case .recording(let recording) = state else { return false }
        return !recording.clock.value.isRunning
    }

    public func start(_ request: RecordingRequest) async throws -> AsyncStream<RecorderEvent> {
        guard case .idle = state else { throw RecorderFailure.alreadyRecording }
        state = .busy
        do {
            // With two tracks a denied mic becomes an event. With only the mic there is nothing left to record.
            if request.sources == [.mic] { try await devices.prepare(.mic) }
            let (stream, continuation) = AsyncStream.makeStream(of: RecorderEvent.self)
            state = .recording(try begin(request, EventOutlet(continuation)))
            return stream
        } catch {
            state = .idle
            if let code = (error as? POSIXError)?.code, code == .ENOSPC || code == .EDQUOT {
                throw RecorderFailure.code(.diskFull)
            }
            throw error
        }
    }

    public func pause() async throws {
        guard case .recording(let recording) = state else { throw RecorderFailure.notRecording }
        recording.clock.update { $0.halt(at: timing.now()) }
    }

    public func resume() async throws {
        guard case .recording(let recording) = state else { throw RecorderFailure.notRecording }
        recording.clock.update { $0.resume(at: timing.now()) }
    }

    @discardableResult
    public func stop() async throws -> Int {
        guard case .recording(let recording) = state else { throw RecorderFailure.notRecording }
        state = .busy
        let now = timing.now()
        recording.clock.update { $0.halt(at: now) }
        try? await Task.sleep(for: timing.drain)
        // Not awaited, because a device can hang while it closes and the files must still be finished.
        for task in recording.tasks { task.cancel() }
        let length = recording.clock.value.position(at: now)
        for track in recording.tracks {
            if let error = await track.finish(at: Track.frame(length)).writeError {
                recording.outlet.reportWriteError(Self.code(for: error), source: track.source)
            }
        }
        if let transcript = recording.transcript {
            // Closes the stream itself, after the last words.
            transcript.end(at: length)
        } else {
            recording.outlet.finish()
        }
        ProcessInfo.processInfo.endActivity(recording.activity)
        state = .idle
        return Int((length * 1_000).rounded())
    }

    /// Asks for the mic if macOS has not asked before. Returns false when it is denied.
    package func requestMic() async -> Bool {
        (try? await devices.prepare(.mic)) != nil
    }

    /// A working mic always hears some noise, so exact silence means macOS or the mic itself is muting it.
    public func testMic() async throws -> Bool {
        guard case .idle = state else { throw RecorderFailure.alreadyRecording }
        state = .busy
        defer { state = .idle }
        try await devices.prepare(.mic)
        let loudest = LoudestLevel()
        let device = try devices.open(.mic) { loudest.add($0.rms) }
        defer { device.close() }
        for _ in 0..<16 where loudest.value == 0 { try await Task.sleep(for: timing.poll) }
        return loudest.value > 0
    }

    public func testSystemAudio() async throws -> Bool {
        try await measureTestSound() > 0
    }

    /// Plays the test sound and returns how loud the system track heard it. Zero means exact silence.
    package func measureTestSound() async throws -> Double {
        guard case .idle = state else { throw RecorderFailure.alreadyRecording }
        state = .busy
        defer { state = .idle }
        let loudest = LoudestLevel()
        let device = try devices.open(.system) { loudest.add($0.rms) }
        defer { device.close() }
        try await Task.sleep(for: timing.settle)
        let stopSound = try devices.playTestSound()
        defer { stopSound() }
        // About four seconds. The sound itself lasts less than two.
        for _ in 0..<16 where loudest.value == 0 { try await Task.sleep(for: timing.poll) }
        // Hear a little more than the first instant, so the level means something.
        if loudest.value > 0 { try await Task.sleep(for: timing.poll) }
        return loudest.value
    }

    /// Fails with a `SpeechModelError`, whose description can be shown as it is.
    public nonisolated func prepareSpeechModel() -> AsyncThrowingStream<Double, any Error> {
        SpeechModels.shared.prepare()
    }

    public nonisolated func finishTranscript(in folder: URL) -> AsyncThrowingStream<RecorderEvent, any Error> {
        transcribe(folder) { [loadEngine] in
            guard let loadEngine else { throw RecorderFailure.code(.modelUnavailable) }
            return try await loadEngine()
        }
    }

    private func begin(_ request: RecordingRequest, _ outlet: EventOutlet) throws -> Recording {
        try FileManager.default.createDirectory(
            at: request.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let clock = ClockBox(RecordingClock(startedAt: timing.now()))
        let sources = AudioSource.allCases.filter(request.sources.contains)
        var tracks: [Track] = []
        do {
            for source in sources {
                tracks.append(
                    try Track(
                        source: source, url: RecordingFiles.url(for: source, in: request.folder),
                        clock: { clock.value }, now: timing.now, onAudio: onAudio))
            }
        } catch {
            // Only the empty files made just now.
            for track in tracks {
                try? FileManager.default.removeItem(at: RecordingFiles.url(for: track.source, in: request.folder))
            }
            throw error
        }
        var tasks = tracks.map { track in
            let keeper = TrackKeeper(
                source: track.source, devices: devices, timing: timing, outlet: outlet,
                deliver: { track.append($0) })
            return Task { await keeper.run() }
        }
        tasks.append(Task { [timing, tracks] in await Self.sendLevels(tracks, clock, timing, outlet) })
        // Stops macOS from slowing the app down or putting the Mac to sleep in the middle of a meeting.
        let activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiated, reason: "Recording a meeting")
        let transcript = loadEngine.map { loadEngine in
            LiveTranscript(folder: request.folder, outlet: outlet, loadEngine: loadEngine) { [timing] ago in
                clock.value.position(at: timing.now() - ago)
            }
        }
        return Recording(
            clock: clock, tracks: tracks, outlet: outlet, transcript: transcript, tasks: tasks, activity: activity)
    }

    private static func sendLevels(
        _ tracks: [Track], _ clock: ClockBox, _ timing: CaptureTiming, _ outlet: EventOutlet
    ) async {
        var reported: Set<RecorderErrorCode> = []
        while true {
            try? await Task.sleep(for: timing.level)
            var failing: Set<RecorderErrorCode> = []
            for track in tracks {
                let tick = await track.tick()
                // A stopped recording reports its own last error.
                if Task.isCancelled { return }
                if let error = tick.writeError {
                    let code = code(for: error)
                    failing.insert(code)
                    // A full disk stops both tracks, so one report is enough.
                    if !reported.contains(code) {
                        reported.insert(code)
                        outlet.reportWriteError(code, source: code == .diskFull ? nil : track.source)
                    }
                } else if clock.value.isRunning {
                    outlet.reportLevel(track.source, tick.rms)
                }
            }
            reported = failing
        }
    }

    private static func code(for error: POSIXErrorCode) -> RecorderErrorCode {
        error == .ENOSPC || error == .EDQUOT ? .diskFull : .saveFailed
    }
}

/// The recording's clock, read by both tracks.
private final class ClockBox: Sendable {
    private let clock: Mutex<RecordingClock>

    init(_ clock: RecordingClock) { self.clock = Mutex(clock) }

    var value: RecordingClock { clock.withLock { $0 } }

    func update(_ change: (inout RecordingClock) -> Void) { clock.withLock { change(&$0) } }
}

private final class LoudestLevel: Sendable {
    private let level = Mutex(0.0)

    var value: Double { level.withLock { $0 } }

    func add(_ rms: Double) { level.withLock { $0 = max($0, rms) } }
}
