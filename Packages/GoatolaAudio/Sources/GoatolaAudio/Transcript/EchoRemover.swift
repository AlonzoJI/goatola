import Accelerate

/// Finds a delayed copy of the call in the mic.
struct EchoMeter {
    /// About a second.
    static let window = 1 << 14
    private static let size = window * 2
    private static let log2Size = vDSP_Length(15)
    /// Speech between 300 and 4,000 Hz.
    private static let band = (300 * size / Speech.sampleRate)..<(4_000 * size / Speech.sampleRate)
    /// The copy comes after the call. The little room before it absorbs clock error.
    private static let lags = -Speech.samples(0.01)...Speech.samples(0.4)

    private let transform = vDSP.FFT(log2n: log2Size, radix: .radix2, ofType: DSPSplitComplex.self)!

    /// How much one delay stands out, from 0 to 1. Unrelated sound stays near 0.05.
    /// Only the timing of each frequency counts, not its loudness, so a quiet echo stands out as well.
    func echo(mic: [Float], system: [Float]) -> (strength: Float, lag: Int) {
        let mic = spectrum(mic)
        let system = spectrum(system)
        var real = [Float](repeating: 0, count: Self.size / 2)
        var imaginary = real
        for bin in Self.band {
            let a = mic.real[bin] * system.real[bin] + mic.imaginary[bin] * system.imaginary[bin]
            let b = mic.imaginary[bin] * system.real[bin] - mic.real[bin] * system.imaginary[bin]
            let length = (a * a + b * b).squareRoot()
            guard length > 0 else { continue }
            real[bin] = a / length
            imaginary[bin] = b / length
        }
        let match = inverse(real, imaginary)
        var best = (strength: Float(0), lag: 0)
        for lag in Self.lags {
            let height = abs(match[lag < 0 ? lag + Self.size : lag])
            if height > best.strength { best = (height, lag) }
        }
        // The inverse transform returns twice the sum over the band.
        best.strength /= Float(2 * Self.band.count)
        return best
    }

    private func spectrum(_ samples: [Float]) -> (real: [Float], imaginary: [Float]) {
        var real = [Float](repeating: 0, count: Self.size / 2)
        var imaginary = real
        for index in 0..<(min(samples.count, Self.window) / 2) {
            real[index] = samples[index * 2]
            imaginary[index] = samples[index * 2 + 1]
        }
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                transform.forward(input: split, output: &split)
            }
        }
        return (real, imaginary)
    }

    private func inverse(_ real: [Float], _ imaginary: [Float]) -> [Float] {
        var real = real
        var imaginary = imaginary
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                transform.inverse(input: split, output: &split)
            }
        }
        var result = [Float](repeating: 0, count: Self.size)
        for index in 0..<(Self.size / 2) {
            result[index * 2] = real[index]
            result[index * 2 + 1] = imaginary[index]
        }
        return result
    }
}

/// Takes the call out of the mic while it plays through speakers, and leaves the mic alone otherwise.
///
/// It listens for the echo instead of asking which device is in use. macOS does not say whether a Bluetooth
/// device is a speaker or a headset, and a recording finished later no longer knows what was plugged in.
struct EchoRemover {
    /// Below this the call is silent.
    private static let audible = 0.001
    static let heardEcho: Float = 0.08
    /// Blocks of call without any echo before the mic counts as being on headphones. About five seconds.
    private static let proof = 20
    /// Blocks the call can pause before the mic is left alone. The room needs a moment to go quiet.
    private static let patience = 4
    /// Blocks the model hears before its output is used.
    private static let warmUp = 4

    private let engine: any SpeechEngine
    private let meter = EchoMeter()
    private var mic: [Float] = []
    private var system: [Float] = []
    private var canceller: (any EchoCanceller)?
    /// Samples to drop, because they came out of the warm-up.
    private var stale = 0
    private var blocksWithoutEcho = 0
    private var quietBlocks = Self.patience

    init(engine: any SpeechEngine) { self.engine = engine }

    /// Whether the call was not heard in the mic for so long that this must be headphones.
    var isOnHeadphones: Bool { blocksWithoutEcho >= Self.proof }

    /// Takes one block of each track. Returns the mic in order, now and then a few samples late.
    mutating func clean(mic block: [Float], system call: [Float]) async throws -> [Float] {
        let before = (mic: mic.suffix(Self.warmUp * Speech.block), system: system.suffix(Self.warmUp * Speech.block))
        mic = mic.suffix(EchoMeter.window - Speech.block) + block
        system = system.suffix(EchoMeter.window - Speech.block) + call
        quietBlocks = Speech.rms(call) > Self.audible ? 0 : quietBlocks + 1
        if quietBlocks == 0, mic.count == EchoMeter.window, Speech.rms(block) > 0 {
            blocksWithoutEcho =
                meter.echo(mic: mic, system: system).strength > Self.heardEcho ? 0 : blocksWithoutEcho + 1
        }
        guard quietBlocks < Self.patience, !isOnHeadphones else { return try await finish() + block }
        if canceller == nil {
            let fresh = try await engine.makeEchoCanceller()
            stale = before.mic.count
            _ = try await take(fresh.clean(mic: Array(before.mic), system: Array(before.system)))
            canceller = fresh
        }
        return try await take(canceller!.clean(mic: block, system: call))
    }

    /// Returns what the model still holds.
    mutating func finish() async throws -> [Float] {
        guard let canceller else { return [] }
        self.canceller = nil
        return take(try await canceller.finish())
    }

    private mutating func take(_ samples: [Float]) -> [Float] {
        let dropped = min(stale, samples.count)
        stale -= dropped
        return Array(samples.dropFirst(dropped))
    }
}
