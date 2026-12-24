import Accelerate
import AVFAudio
import Foundation
import GoatolaKit

@testable import GoatolaAudio

/// A recording made with the Mac's `say` command.
struct SpokenMeeting {
    static let rate = Int(CafWriter.sampleRate)

    private(set) var mic: [Float]
    private(set) var system: [Float]
    /// What was already said, by voice and text.
    private var spoken: [String: [Float]] = [:]

    /// The mic starts with the faint noise of a quiet room. The call starts with exact silence, like a real tap.
    init(seconds: Double) {
        let count = Int(seconds * Double(Self.rate))
        var random = SplitMix(state: 7)
        mic = (0..<count).map { _ in 0.0006 * Float.random(in: -1...1, using: &random) }
        system = [Float](repeating: 0, count: count)
    }

    var seconds: Double { Double(mic.count) / Double(Self.rate) }

    /// Says something at a moment. Returns when it ends.
    @discardableResult
    mutating func say(_ text: String, _ source: AudioSource, at second: Double) throws -> Double {
        let speaker = source == .mic ? "Samantha" : "Daniel"
        let voice = try spoken["\(speaker) \(text)"] ?? Self.speech(text, voice: speaker)
        spoken["\(speaker) \(text)"] = voice
        let start = Int(second * Double(Self.rate))
        let count = min(voice.count, mic.count - start)
        for index in 0..<count {
            if source == .mic { mic[start + index] += voice[index] } else { system[start + index] += voice[index] }
        }
        return second + Double(count) / Double(Self.rate)
    }

    /// Plays the call through speakers in a small room. Jared measured the call 25 ms late and 12 to 15 dB
    /// quieter in the mic.
    mutating func addEcho(from: Double = 0, to: Double? = nil, decibels: Float = -13) {
        let first = Int(from * Double(Self.rate))
        let last = Int((to ?? seconds) * Double(Self.rate))
        var random = SplitMix(state: 11)
        var taps = [(delay: Self.rate * 25 / 1_000, gain: Float(1))]
        for _ in 0..<80 {
            let late = Double.random(in: 0.002...0.25, using: &random)
            let gain = Float(0.35 * pow(10, -3 * late / 0.35)) * (Bool.random(using: &random) ? 1 : -1)
            taps.append((taps[0].delay + Int(late * Double(Self.rate)), gain))
        }
        let power = taps.reduce(0) { $0 + $1.gain * $1.gain }.squareRoot()
        let level = pow(10, decibels / 20) / power
        // Small speakers distort a little.
        let played = system[first..<last].map { tanh(1.5 * $0) / 1.5 }
        for tap in taps {
            let start = first + tap.delay
            let count = min(played.count, mic.count - start)
            var gain = tap.gain * level
            played.withUnsafeBufferPointer { played in
                mic.withUnsafeMutableBufferPointer { mic in
                    let target = mic.baseAddress! + start
                    vDSP_vsma(played.baseAddress!, 1, &gain, target, 1, target, 1, vDSP_Length(count))
                }
            }
        }
    }

    func save(in folder: URL = temporaryFolder()) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (source, samples) in [(AudioSource.mic, mic), (.system, system)] {
            let writer = try CafWriter(url: RecordingFiles.url(for: source, in: folder))
            try writer.append(samples)
            try writer.close()
        }
        return folder
    }

    private struct SayFailed: Error {}

    private static func speech(_ text: String, voice: String) throws -> [Float] {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        // `say` now and then waits forever for the speech service, so it gets 20 seconds and another try.
        for _ in 0..<3 {
            let say = Process()
            say.executableURL = URL(filePath: "/usr/bin/say")
            say.arguments = [
                "-v", voice, "-o", url.path(percentEncoded: false), "--data-format=LEI16@\(rate)", "--", text,
            ]
            let ended = DispatchSemaphore(value: 0)
            say.terminationHandler = { _ in ended.signal() }
            try say.run()
            if ended.wait(timeout: .now() + 20) == .success, say.terminationStatus == 0 { return try read(url) }
            say.terminate()
        }
        throw SayFailed()
    }
}

struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
