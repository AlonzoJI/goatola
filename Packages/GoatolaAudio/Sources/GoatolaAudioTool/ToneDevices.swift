import AVFAudio
import GoatolaAudio
import GoatolaKit

/// Makes a steady tone for each track, to try the tool without devices or permission.
struct ToneDevices: AudioDevices {
    func prepare(_ source: AudioSource) async throws {}

    func open(
        _ source: AudioSource, deliver: @escaping @Sendable (AudioChunk) -> Void
    ) throws -> any OpenAudioDevice {
        // Different rates, so both the plain and the converted path run.
        source == .mic ? Tone(hertz: 440, sampleRate: 44_100, deliver) : Tone(hertz: 880, sampleRate: 48_000, deliver)
    }

    func playTestSound() throws -> @Sendable () -> Void { {} }
}

private final class Tone: OpenAudioDevice, @unchecked Sendable {
    private let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "goatola.tone"))

    init(hertz: Double, sampleRate: Double, _ deliver: @escaping @Sendable (AudioChunk) -> Void) {
        let start = AVAudioTime.seconds(forHostTime: mach_absolute_time())
        var sent = 0
        timer.setEventHandler {
            // Sends whatever became due, so a late timer never leaves a gap.
            let due = Int((AVAudioTime.seconds(forHostTime: mach_absolute_time()) - start) * sampleRate)
            guard due > sent else { return }
            let samples = (sent..<due).map { Float(0.1 * sin(2 * .pi * hertz * Double($0) / sampleRate)) }
            deliver(AudioChunk(samples: samples, sampleRate: sampleRate, hostTime: start + Double(sent) / sampleRate))
            sent = due
        }
        timer.schedule(deadline: .now(), repeating: .milliseconds(20))
        timer.resume()
    }

    func isStale() -> Bool { false }
    func shouldBeHearing(hasDelivered: Bool) -> Bool { true }
    func close() { timer.cancel() }
}
