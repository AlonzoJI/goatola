import Foundation
import GoatolaKit

/// One mono buffer from a device.
package struct AudioChunk: Sendable {
    package var samples: [Float]
    package var sampleRate: Double
    /// When the first sample was heard, in seconds on the Mac's host clock.
    package var hostTime: Double

    package init(samples: [Float], sampleRate: Double, hostTime: Double) {
        self.samples = samples
        self.sampleRate = sampleRate
        self.hostTime = hostTime
    }

    var rms: Double {
        guard !samples.isEmpty else { return 0 }
        return (samples.reduce(0) { $0 + Double($1) * Double($1) } / Double(samples.count)).squareRoot()
    }
}

/// The Mac's mic and system audio, or stand-ins for tests.
package protocol AudioDevices: Sendable {
    /// Asks for permission when macOS has a way to ask. Throws `RecorderFailure.code(.micDenied)`.
    func prepare(_ source: AudioSource) async throws

    /// Opens whatever the Mac uses for this source right now.
    func open(
        _ source: AudioSource, deliver: @escaping @Sendable (AudioChunk) -> Void
    ) throws -> any OpenAudioDevice

    /// Plays a short sound from another process. Returns the call that cuts it off.
    func playTestSound() throws -> @Sendable () -> Void
}

package protocol OpenAudioDevice: Sendable {
    /// The Mac moved to another device, the format changed or the audio service restarted.
    func isStale() -> Bool

    /// Whether buffers should be arriving now. A mic always sends some, even in a silent room.
    /// A system tap sends nothing while no app plays sound, so no data is not always a fault.
    func shouldBeHearing(hasDelivered: Bool) -> Bool

    /// Never fails, because a device that is changing can refuse to be closed.
    func close()
}
