import AVFoundation
import CoreAudio
import GoatolaKit

/// The Mac's default mic, and a Core Audio tap on everything other apps play.
struct MacAudioDevices: AudioDevices {
    func prepare(_ source: AudioSource) async throws {
        // macOS has no call to ask about system audio. It asks when the first tap opens.
        guard source == .mic, AVCaptureDevice.authorizationStatus(for: .audio) != .authorized else { return }
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw RecorderFailure.code(.micDenied) }
    }

    func open(
        _ source: AudioSource, deliver: @escaping @Sendable (AudioChunk) -> Void
    ) throws -> any OpenAudioDevice {
        switch source {
        case .mic: try OpenMic(deliver: deliver)
        case .system: try OpenTap(deliver: deliver)
        }
    }

    func playTestSound() throws -> @Sendable () -> Void {
        let player = Process()
        player.executableURL = URL(filePath: "/usr/bin/afplay")
        player.arguments = ["/System/Library/Sounds/Glass.aiff"]
        try player.run()
        return { if player.isRunning { player.terminate() } }
    }
}

struct CoreAudioError: Error {
    var call: String
    var status: OSStatus

    static func check(_ status: OSStatus, _ call: String) throws {
        guard status == noErr else { throw CoreAudioError(call: call, status: status) }
    }
}

/// Reads the default input directly instead of through AVAudioEngine. The engine moves between devices by
/// itself and does not always say so, and its voice processing would turn the call down.
private final class OpenMic: OpenAudioDevice {
    private let device: AudioObjectID
    private let uid: String
    private let reader: DeviceReader

    init(deliver: @escaping @Sendable (AudioChunk) -> Void) throws {
        let device = try HAL.defaultDevice(kAudioHardwarePropertyDefaultInputDevice)
        self.device = device
        uid = try HAL.text(device, kAudioDevicePropertyDeviceUID)
        // Opening a Bluetooth mic can change its rate. Reading the rate with each buffer follows that without
        // opening the mic again, which could set off the same change forever.
        reader = try DeviceReader(
            device: device, format: HAL.inputFormat(device),
            sampleRate: { try? HAL.inputFormat(device).mSampleRate }, deliver: deliver)
    }

    func isStale() -> Bool {
        // After the audio service restarts, the same number can belong to another device.
        (try? HAL.defaultDevice(kAudioHardwarePropertyDefaultInputDevice)) != device
            || (try? HAL.text(device, kAudioDevicePropertyDeviceUID)) != uid
    }

    func shouldBeHearing(hasDelivered: Bool) -> Bool { true }

    func close() { reader.close() }
}

/// A tap on every process but this one, read through a private device that holds only the tap. The speakers are
/// left out of that device, so switching them never pulls it apart.
private final class OpenTap: OpenAudioDevice {
    private let tap: AudioObjectID
    private let uid: String
    private let format: AudioStreamBasicDescription
    private let outputUID: String?
    private let aggregate: AudioObjectID
    private let reader: DeviceReader

    init(deliver: @escaping @Sendable (AudioChunk) -> Void) throws {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: HAL.ownProcess().map { [$0] } ?? [])
        description.name = "Goatola system audio"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        try CoreAudioError.check(AudioHardwareCreateProcessTap(description, &tap), "create tap")
        var aggregate = AudioObjectID(kAudioObjectUnknown)
        do {
            let uid = try HAL.text(tap, kAudioTapPropertyUID)
            let format = try HAL.value(tap, kAudioTapPropertyFormat, AudioStreamBasicDescription())
            let settings: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Goatola system audio",
                kAudioAggregateDeviceUIDKey: "com.jaredalonzo.goatola.tap.\(uid)",
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceTapListKey: [
                    [kAudioSubTapUIDKey: uid, kAudioSubTapDriftCompensationKey: true]
                ],
            ]
            try CoreAudioError.check(
                AudioHardwareCreateAggregateDevice(settings as CFDictionary, &aggregate), "create tap device")
            let sampleRate = format.mSampleRate
            reader = try DeviceReader(
                device: aggregate, format: format, sampleRate: { sampleRate }, deliver: deliver)
            self.format = format
            self.uid = uid
        } catch {
            if aggregate != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregate) }
            AudioHardwareDestroyProcessTap(tap)
            throw error
        }
        self.tap = tap
        self.aggregate = aggregate
        outputUID = HAL.defaultOutputUID()
    }

    func isStale() -> Bool {
        guard (try? HAL.text(tap, kAudioTapPropertyUID)) == uid,
            let now = try? HAL.value(tap, kAudioTapPropertyFormat, AudioStreamBasicDescription())
        else { return true }
        return !now.matches(format) || HAL.defaultOutputUID() != outputUID
    }

    /// A tap that never sent anything is waiting for sound. One that did and went quiet while an app is still
    /// playing is stuck.
    func shouldBeHearing(hasDelivered: Bool) -> Bool {
        hasDelivered && HAL.isAnotherProcessPlaying()
    }

    func close() {
        reader.close()
        AudioHardwareDestroyAggregateDevice(aggregate)
        AudioHardwareDestroyProcessTap(tap)
    }
}

/// Copies a device's input into mono chunks stamped with host time.
private final class DeviceReader: Sendable {
    private let device: AudioObjectID
    private let procID: AudioDeviceIOProcID

    init(
        device: AudioObjectID, format: AudioStreamBasicDescription,
        sampleRate: @escaping @Sendable () -> Double?, deliver: @escaping @Sendable (AudioChunk) -> Void
    ) throws {
        guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
            format.mBitsPerChannel == 32, format.mSampleRate > 0
        else { throw CoreAudioError(call: "read format", status: kAudioDeviceUnsupportedFormatError) }
        let queue = DispatchQueue(label: "goatola.device", qos: .userInteractive)
        var procID: AudioDeviceIOProcID?
        try CoreAudioError.check(
            AudioDeviceCreateIOProcIDWithBlock(&procID, device, queue) { _, input, time, _, _ in
                guard time.pointee.mFlags.contains(.hostTimeValid) else { return }
                let samples = mixToMono(input)
                guard !samples.isEmpty, let sampleRate = sampleRate() else { return }
                deliver(
                    AudioChunk(
                        samples: samples, sampleRate: sampleRate,
                        hostTime: AVAudioTime.seconds(forHostTime: time.pointee.mHostTime)))
            }, "create reader")
        guard let procID else { throw CoreAudioError(call: "create reader", status: kAudioHardwareUnspecifiedError) }
        let status = AudioDeviceStart(device, procID)
        guard status == noErr else {
            AudioDeviceDestroyIOProcID(device, procID)
            throw CoreAudioError(call: "start device", status: status)
        }
        self.device = device
        self.procID = procID
    }

    func close() {
        AudioDeviceStop(device, procID)
        AudioDeviceDestroyIOProcID(device, procID)
    }
}

/// Averages every channel of 32-bit float buffers, interleaved or not.
func mixToMono(_ list: UnsafePointer<AudioBufferList>) -> [Float] {
    let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        .filter { $0.mData != nil && $0.mNumberChannels > 0 }
    let frames = buffers.map { Int($0.mDataByteSize) / 4 / Int($0.mNumberChannels) }.min() ?? 0
    guard frames > 0 else { return [] }
    var mono = [Float](repeating: 0, count: frames)
    var channels = 0
    for buffer in buffers {
        let stride = Int(buffer.mNumberChannels)
        let samples = buffer.mData!.assumingMemoryBound(to: Float.self)
        for channel in 0..<stride {
            for frame in 0..<frames { mono[frame] += samples[frame * stride + channel] }
        }
        channels += stride
    }
    if channels > 1 {
        let scale = 1 / Float(channels)
        for frame in 0..<frames { mono[frame] *= scale }
    }
    return mono
}

extension AudioStreamBasicDescription {
    fileprivate func matches(_ other: Self) -> Bool {
        mSampleRate == other.mSampleRate && mChannelsPerFrame == other.mChannelsPerFrame
            && mFormatFlags == other.mFormatFlags && mBitsPerChannel == other.mBitsPerChannel
    }
}

/// Reads of Core Audio properties.
enum HAL {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    static func value<Value: BitwiseCopyable>(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: Value,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) throws -> Value {
        var address = address(selector, scope)
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        try CoreAudioError.check(AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value), "read property")
        return value
    }

    static func text(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> String {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        try CoreAudioError.check(AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value), "read text")
        return value?.takeRetainedValue() as String? ?? ""
    }

    static func defaultDevice(_ selector: AudioObjectPropertySelector) throws -> AudioObjectID {
        let device = try value(system, selector, AudioObjectID(kAudioObjectUnknown))
        guard device != kAudioObjectUnknown else {
            throw CoreAudioError(call: "find device", status: kAudioHardwareBadDeviceError)
        }
        return device
    }

    static func defaultOutputUID() -> String? {
        guard let device = try? defaultDevice(kAudioHardwarePropertyDefaultOutputDevice) else { return nil }
        return try? text(device, kAudioDevicePropertyDeviceUID)
    }

    static func inputFormat(_ device: AudioObjectID) throws -> AudioStreamBasicDescription {
        try value(
            device, kAudioDevicePropertyStreamFormat, AudioStreamBasicDescription(), scope: kAudioObjectPropertyScopeInput)
    }

    /// Core Audio's object for this process. Nil until the process uses audio.
    static func ownProcess() -> AudioObjectID? {
        var address = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pid = getpid()
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            system, &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object)
        return status == noErr && object != kAudioObjectUnknown ? object : nil
    }

    static func isAnotherProcessPlaying() -> Bool {
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        var objects = [AudioObjectID](
            repeating: AudioObjectID(kAudioObjectUnknown), count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return false }
        let own = ownProcess()
        return objects.contains { object in
            object != own && object != kAudioObjectUnknown
                && (try? value(object, kAudioProcessPropertyIsRunningOutput, UInt32(0))) == 1
        }
    }

    private static func address(
        _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}
