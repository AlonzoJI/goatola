import Foundation
import GoatolaKit
import Synchronization

struct CaptureTiming: Sendable {
    var now: @Sendable () -> Double = RecordingClock.hostTime
    /// Time between checks for a changed or stuck device.
    var poll = Duration.milliseconds(250)
    /// Lets a device that is switching settle before it is opened again.
    var settle = Duration.milliseconds(250)
    var retry = Duration.seconds(1)
    /// Seconds without a buffer before a device counts as stuck. Bluetooth mics can take a second or two.
    var stall = 3.0
    var level = Duration.seconds(1)
    /// Lets the last buffers arrive after Stop.
    var drain = Duration.milliseconds(250)
}

/// Keeps one source open for as long as the recording runs. When the device changes, stalls or fails it is
/// opened again, and the other track never notices.
actor TrackKeeper {
    // Core Audio can block for seconds while a headset connects, so each keeper has a thread to itself.
    private nonisolated let queue: DispatchSerialQueue
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let source: AudioSource
    private let devices: any AudioDevices
    private let timing: CaptureTiming
    private let outlet: EventOutlet
    private let deliver: @Sendable (AudioChunk) -> Void

    init(
        source: AudioSource, devices: any AudioDevices, timing: CaptureTiming, outlet: EventOutlet,
        deliver: @escaping @Sendable (AudioChunk) -> Void
    ) {
        queue = DispatchSerialQueue(label: "goatola.keeper.\(source.rawValue)", qos: .userInitiated)
        self.source = source
        self.devices = devices
        self.timing = timing
        self.outlet = outlet
        self.deliver = deliver
    }

    /// Runs until its task is cancelled.
    func run() async {
        var failures = 0
        while !Task.isCancelled {
            do {
                try await devices.prepare(source)
                if Task.isCancelled { return }
                try await openAndWatch()
                failures = 0
                try? await Task.sleep(for: timing.settle)
            } catch {
                failures += 1
                if case RecorderFailure.code(let code) = error {
                    outlet.reportLost(source, code)
                } else if failures > 1 {
                    // The first failure is often a device halfway through a switch.
                    outlet.reportLost(source, .trackLost)
                }
                try? await Task.sleep(for: failures == 1 ? timing.settle : timing.retry)
            }
        }
    }

    /// Returns when the device has to be opened again.
    private func openAndWatch() async throws {
        let heard = Heard()
        let openedAt = timing.now()
        let device = try devices.open(source) { [source, outlet, deliver, timing] chunk in
            if heard.mark(timing.now()) { outlet.reportBack(source) }
            deliver(chunk)
        }
        defer { device.close() }
        // An open tap is healthy even when no app is playing anything.
        if source == .system { outlet.reportBack(source) }
        while !Task.isCancelled {
            try? await Task.sleep(for: timing.poll)
            if device.isStale() { return }
            let last = heard.last
            if timing.now() - (last ?? openedAt) > timing.stall,
                device.shouldBeHearing(hasDelivered: last != nil)
            {
                if last == nil { outlet.reportLost(source, .trackLost) }
                return
            }
        }
    }
}

/// When a device last sent a buffer.
private final class Heard: Sendable {
    private let time = Mutex<Double?>(nil)

    var last: Double? { time.withLock { $0 } }

    /// Returns true for the first buffer.
    func mark(_ now: Double) -> Bool {
        time.withLock {
            defer { $0 = now }
            return $0 == nil
        }
    }
}
