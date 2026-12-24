import AVFAudio

/// Turns host time, which every audio device reports, into a place in the recording.
/// Paused time is cut out, so both files and every timestamp count recorded time only.
struct RecordingClock: Sendable {
    /// Recorded audio at one place in the files.
    struct Slice: Equatable {
        /// Which of the buffer's frames to keep.
        var frames: Range<Int>
        /// Seconds from the start of the recording to the first kept frame.
        var position: Double
    }

    private struct Window {
        var start: Double
        var end: Double?
        /// Recorded seconds before this window.
        var base: Double
    }

    private var windows: [Window]

    init(startedAt time: Double) {
        windows = [Window(start: time, end: nil, base: 0)]
    }

    static func hostTime() -> Double {
        AVAudioTime.seconds(forHostTime: mach_absolute_time())
    }

    var isRunning: Bool { windows[windows.count - 1].end == nil }

    /// Closes the current window, for a pause or the end of the recording.
    mutating func halt(at time: Double) {
        guard isRunning else { return }
        let last = windows.count - 1
        windows[last].end = max(time, windows[last].start)
    }

    mutating func resume(at time: Double) {
        guard let end = windows[windows.count - 1].end else { return }
        windows.append(Window(start: max(time, end), end: nil, base: position(at: end)))
    }

    /// Recorded seconds at a host time.
    func position(at time: Double) -> Double {
        guard let window = windows.last(where: { $0.start <= time }) else { return 0 }
        return window.base + min(time, window.end ?? time) - window.start
    }

    /// The parts of a buffer that fall inside recorded time.
    func slices(startingAt time: Double, frames: Int, sampleRate: Double) -> [Slice] {
        let bufferEnd = time + Double(frames) / sampleRate
        return windows.compactMap { window in
            let low = max(time, window.start)
            let high = min(bufferEnd, window.end ?? bufferEnd)
            guard high > low else { return nil }
            // The small allowance absorbs rounding, so a whole buffer never loses a frame.
            let first = max(0, Int(((low - time) * sampleRate - 0.001).rounded(.up)))
            let last = min(frames, Int(((high - time) * sampleRate + 0.001).rounded(.down)))
            guard first < last else { return nil }
            let start = time + Double(first) / sampleRate
            return Slice(frames: first..<last, position: window.base + max(0, start - window.start))
        }
    }
}
