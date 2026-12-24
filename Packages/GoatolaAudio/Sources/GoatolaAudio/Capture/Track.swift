import AVFAudio
import GoatolaKit

/// A piece of one track as it was saved, for live transcription.
public struct RecordedAudio: Sendable {
    public var source: AudioSource
    /// Mono at 48,000 samples a second.
    public var samples: [Float]
    /// Place in the file. A jump since the last piece is silence.
    public var startFrame: Int

    public static let sampleRate = CafWriter.sampleRate
    public var startMs: Int { Int(Double(startFrame) / Self.sampleRate * 1_000) }
}

/// Puts one source's buffers in its file at the time they were heard, with silence for any gap.
/// Everything runs on the track's own queue.
final class Track: @unchecked Sendable {
    /// A device clock never matches the Mac's exactly. Within this many seconds, samples follow each other
    /// without a cut. Past it the track moves back to host time.
    private static let clockTolerance = 0.005
    /// How far behind now the file is kept filled while a source sends nothing. It leaves room for late
    /// buffers, and it is the most a crash can lose.
    static let fillDelay = 2.0

    struct Tick: Sendable {
        var rms: Double
        /// Set when saving failed since the last tick.
        var writeError: POSIXErrorCode?
    }

    /// Buffers that follow each other in one format.
    private struct Run {
        var sampleRate: Double
        var converter: AVAudioConverter?
        /// Recorded seconds where the input so far ends.
        var inputEnd: Double
        var nextFrame: Int
    }

    let source: AudioSource
    private let queue: DispatchQueue
    private let writer: CafWriter
    private let clock: @Sendable () -> RecordingClock
    private let now: @Sendable () -> Double
    private let onAudio: (@Sendable (RecordedAudio) -> Void)?
    private var run: Run?
    private var energy = 0.0
    private var energyFrames = 0
    private var writeError: POSIXErrorCode?
    private var isClosed = false

    private static let output = AVAudioFormat(standardFormatWithSampleRate: CafWriter.sampleRate, channels: 1)!

    init(
        source: AudioSource, url: URL, clock: @escaping @Sendable () -> RecordingClock,
        now: @escaping @Sendable () -> Double, onAudio: (@Sendable (RecordedAudio) -> Void)? = nil
    ) throws {
        self.source = source
        self.clock = clock
        self.now = now
        self.onAudio = onAudio
        queue = DispatchQueue(label: "goatola.track.\(source.rawValue)", qos: .userInitiated)
        writer = try CafWriter(url: url)
    }

    func append(_ chunk: AudioChunk) {
        queue.async { self.place(chunk) }
    }

    /// Fills silence up to a moment ago and returns the level since the last tick.
    func tick() async -> Tick {
        await onQueue {
            if !self.isClosed {
                let filled = self.clock().position(at: self.now() - Self.fillDelay)
                // A source that went quiet gets its last samples before the silence.
                if let run = self.run, run.inputEnd < filled { self.endRun() }
                self.save { try self.writer.pad(to: Self.frame(filled)) }
                self.writer.flush()
            }
            return self.takeTick()
        }
    }

    /// Ends the file at exactly this length.
    func finish(at frame: Int) async -> Tick {
        await onQueue {
            if !self.isClosed {
                self.endRun()
                // A device with a fast clock can end a few milliseconds past the other track.
                self.save { try self.writer.setLength(frame) }
                self.save { try self.writer.close() }
                self.isClosed = true
            }
            return self.takeTick()
        }
    }

    static func frame(_ seconds: Double) -> Int { Int((seconds * CafWriter.sampleRate).rounded()) }

    private func onQueue<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    private func takeTick() -> Tick {
        let tick = Tick(
            rms: energyFrames == 0 ? 0 : (energy / Double(energyFrames)).squareRoot(), writeError: writeError)
        energy = 0
        energyFrames = 0
        writeError = nil
        return tick
    }

    private func place(_ chunk: AudioChunk) {
        guard !isClosed, !chunk.samples.isEmpty, (4_000...768_000).contains(chunk.sampleRate),
            // A wrong time from a device must not push the rest of the track into the future.
            chunk.hostTime.isFinite, chunk.hostTime < now() + 1
        else { return }
        let slices = clock().slices(
            startingAt: chunk.hostTime, frames: chunk.samples.count, sampleRate: chunk.sampleRate)
        for slice in slices {
            if let run, run.sampleRate == chunk.sampleRate,
                abs(slice.position - run.inputEnd) <= Self.clockTolerance
            {
                // The same run goes on.
            } else {
                endRun()
                run = startRun(at: slice.position, sampleRate: chunk.sampleRate)
            }
            run?.inputEnd += Double(slice.frames.count) / chunk.sampleRate
            convert(Array(chunk.samples[slice.frames]))
        }
    }

    private func startRun(at position: Double, sampleRate: Double) -> Run {
        var converter: AVAudioConverter?
        if sampleRate != CafWriter.sampleRate,
            let input = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
        {
            converter = AVAudioConverter(from: input, to: Self.output)
            // Treat what came before the run as silence, which keeps the output lined up with the input.
            converter?.primeMethod = .normal
        }
        return Run(
            sampleRate: sampleRate, converter: converter, inputEnd: position, nextFrame: Self.frame(position))
    }

    /// Writes what the converter still holds.
    private func endRun() {
        if run?.converter != nil { convert(nil) }
        run = nil
    }

    /// Pass nil to empty the converter.
    private func convert(_ samples: [Float]?) {
        guard let converter = run?.converter else {
            if let samples { emit(samples) }
            return
        }
        var input: AVAudioPCMBuffer?
        if let samples {
            input = AVAudioPCMBuffer(pcmFormat: converter.inputFormat, frameCapacity: UInt32(samples.count))
            guard let input else { return }
            input.frameLength = UInt32(samples.count)
            samples.withUnsafeBufferPointer {
                input.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count)
            }
        }
        // The converter calls this block before `convert` returns, on this same thread.
        nonisolated(unsafe) var pending = input
        let isEnding = samples == nil
        while true {
            guard let output = AVAudioPCMBuffer(pcmFormat: Self.output, frameCapacity: 8_192) else { return }
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { _, inputStatus in
                if let buffer = pending {
                    pending = nil
                    inputStatus.pointee = .haveData
                    return buffer
                }
                inputStatus.pointee = isEnding ? .endOfStream : .noDataNow
                return nil
            }
            if output.frameLength > 0 {
                emit(Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength))))
            }
            if status != .haveData || output.frameLength == 0 { return }
        }
    }

    /// Saves converted samples at the run's place.
    private func emit(_ samples: [Float]) {
        guard var run else { return }
        let start = run.nextFrame
        run.nextFrame += samples.count
        self.run = run
        // A converter can end with a few samples more than it was given, and a new run can overlap the last one.
        let end = min(run.nextFrame, Self.frame(run.inputEnd))
        let first = max(start, writer.frames)
        guard first < end else { return }
        let kept = Array(samples[(first - start)..<(end - start)])
        for sample in kept where sample.isFinite { energy += Double(sample) * Double(sample) }
        energyFrames += kept.count
        save {
            try writer.pad(to: first)
            try writer.append(kept)
        }
        onAudio?(RecordedAudio(source: source, samples: kept, startFrame: first))
    }

    /// A failed save leaves a gap. The next one that works fills it with silence.
    private func save(_ work: () throws -> Void) {
        do { try work() } catch { writeError = (error as? POSIXError)?.code ?? .EIO }
    }
}
