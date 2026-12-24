import Foundation

/// Plays a scripted conversation as if it were being heard. Writes no audio.
public actor FakeMeetingRecorder: MeetingRecorder {
    private let script: [HeardSegment]
    private let incidents: [Int: RecorderEvent]
    private let speed: Double
    private let hearsSystemAudio: Bool

    private var runID: UUID?
    private var isPaused = false
    private var clockMs = 0

    /// - Parameters:
    ///   - incidents: Extra events by second, such as `[30: .error(.trackLost, source: .system)]`.
    ///   - speed: 1 is real time.
    public init(
        script: [HeardSegment] = Sample.meeting.segments.map(HeardSegment.init),
        incidents: [Int: RecorderEvent] = [:], speed: Double = 1, hearsSystemAudio: Bool = true
    ) {
        self.script = script
        self.incidents = incidents
        self.speed = speed
        self.hearsSystemAudio = hearsSystemAudio
    }

    public nonisolated func prepareSpeechModel() -> AsyncThrowingStream<Double, any Error> {
        AsyncThrowingStream { continuation in
            for progress in [0, 0.25, 0.5, 0.75, 1] { continuation.yield(progress) }
            continuation.finish()
        }
    }

    public func testMic() async throws -> Bool { true }

    public func testSystemAudio() async throws -> Bool { hearsSystemAudio }

    public func start(_ request: RecordingRequest) async throws -> AsyncStream<RecorderEvent> {
        guard runID == nil else { throw RecorderFailure.alreadyRecording }
        let id = UUID()
        runID = id
        isPaused = false
        clockMs = 0
        let (stream, continuation) = AsyncStream.makeStream(of: RecorderEvent.self)
        Task { await play(id, script.filter { request.sources.contains($0.source) }, request.sources, continuation) }
        return stream
    }

    public func pause() async throws {
        guard runID != nil else { throw RecorderFailure.notRecording }
        isPaused = true
    }

    public func resume() async throws {
        guard runID != nil else { throw RecorderFailure.notRecording }
        isPaused = false
    }

    @discardableResult
    public func stop() async throws -> Int {
        guard runID != nil else { throw RecorderFailure.notRecording }
        runID = nil
        return clockMs
    }

    public nonisolated func finishTranscript(in folder: URL) -> AsyncThrowingStream<RecorderEvent, any Error> {
        AsyncThrowingStream { continuation in
            for heard in script { continuation.yield(.segment(heard)) }
            continuation.finish()
        }
    }

    private func play(
        _ id: UUID, _ script: [HeardSegment], _ sources: Set<AudioSource>,
        _ continuation: AsyncStream<RecorderEvent>.Continuation
    ) async {
        var next = 0
        while runID == id {
            if !isPaused {
                clockMs += 1_000
                if let incident = incidents[clockMs / 1_000] { continuation.yield(incident) }
                while next < script.count, script[next].endMs <= clockMs {
                    continuation.yield(.segment(script[next]))
                    next += 1
                }
                let current = next < script.count && script[next].startMs < clockMs ? script[next] : nil
                if let current { continuation.yield(.segment(draft(of: current, at: clockMs))) }
                for source in AudioSource.allCases where sources.contains(source) {
                    continuation.yield(.level(source: source, rms: current?.source == source ? current?.rms ?? 0 : 0))
                }
            }
            try? await Task.sleep(for: .seconds(1 / speed))
        }
        if next < script.count, script[next].startMs < clockMs {
            var last = draft(of: script[next], at: clockMs)
            last.isFinal = true
            continuation.yield(.segment(last))
        }
        continuation.finish()
    }

    private func draft(of heard: HeardSegment, at timeMs: Int) -> HeardSegment {
        var draft = heard
        let words = heard.text.split(separator: " ")
        let progress = Double(timeMs - heard.startMs) / Double(heard.endMs - heard.startMs)
        draft.text = words.prefix(max(1, Int(progress * Double(words.count)))).joined(separator: " ")
        draft.endMs = timeMs
        draft.isFinal = false
        return draft
    }
}

extension HeardSegment {
    public init(_ segment: Segment) {
        self.init(
            source: segment.source, startMs: segment.startMs, endMs: segment.endMs,
            text: segment.text, isFinal: true, rms: segment.rms)
    }
}
