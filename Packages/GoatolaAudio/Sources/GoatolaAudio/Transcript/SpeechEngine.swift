import Foundation

/// The audio every speech model here takes: mono at 16,000 samples a second, in blocks of 256 ms.
enum Speech {
    static let sampleRate = 16_000
    static let block = 4_096

    static func ms(_ sample: Int) -> Int { sample * 1_000 / sampleRate }
    static func seconds(_ sample: Int) -> Double { Double(sample) / Double(sampleRate) }
    static func samples(_ seconds: Double) -> Int { Int(seconds * Double(sampleRate)) }

    static func rms(_ samples: some Collection<Float>) -> Double {
        guard !samples.isEmpty else { return 0 }
        return (samples.reduce(0) { $0 + Double($1) * Double($1) } / Double(samples.count)).squareRoot()
    }
}

struct HeardWord: Sendable, Equatable {
    var text: String
    /// Seconds from the start of the audio that was passed in.
    var start: Double
    var end: Double
}

/// The models, or stand-ins for tests.
protocol SpeechEngine: Sendable {
    /// One for each track, because it remembers what came before.
    func makeVoiceDetector() -> any VoiceDetector
    func makeEchoCanceller() async throws -> any EchoCanceller
    /// Takes at most 15 seconds.
    func words(in samples: [Float]) async throws -> [HeardWord]
}

protocol VoiceDetector {
    /// How likely it is, from 0 to 1, that someone speaks in the next block.
    mutating func voice(in block: [Float]) async throws -> Float
}

protocol EchoCanceller {
    /// Takes the same stretch of both tracks and returns the mic without the call. The result can trail behind.
    func clean(mic: [Float], system: [Float]) async throws -> [Float]
    /// Returns what still trails and forgets everything heard so far.
    func finish() async throws -> [Float]
}
