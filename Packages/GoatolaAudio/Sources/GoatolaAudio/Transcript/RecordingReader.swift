import Accelerate
import Foundation
import GoatolaKit

/// Reads the files `CafWriter` makes, at the speech models' rate. A file can be read while it is being written,
/// and what is not there yet reads as silence.
///
/// Live transcription reads the files too. That way a busy Mac only makes the transcript late: nothing piles up
/// in memory and nothing is dropped.
final class RecordingReader {
    private static let step = Int(CafWriter.sampleRate) / Speech.sampleRate
    private static let reach = 48
    private static let lowPass = makeLowPass()

    let sources: [AudioSource]
    private var descriptors: [AudioSource: Int32] = [:]

    /// Fails when none of the files is there.
    init(folder: URL) throws {
        for source in AudioSource.allCases {
            let path = RecordingFiles.url(for: source, in: folder).path(percentEncoded: false)
            let descriptor = open(path, O_RDONLY)
            if descriptor >= 0 {
                descriptors[source] = descriptor
            } else if errno != ENOENT {
                let code = POSIXErrorCode(rawValue: errno) ?? .EIO
                descriptors.values.forEach { close($0) }
                throw POSIXError(code)
            }
        }
        sources = AudioSource.allCases.filter { [descriptors] in descriptors[$0] != nil }
        if sources.isEmpty { throw CocoaError(.fileNoSuchFile) }
    }

    deinit { descriptors.values.forEach { close($0) } }

    /// Samples in the longest file. A crash can leave one a little shorter.
    var length: Int {
        let frames = descriptors.values.map { descriptor in
            var info = stat()
            return fstat(descriptor, &info) == 0 ? max(0, (Int(info.st_size) - CafWriter.headerSize) / 2) : 0
        }
        return (frames.max() ?? 0) / Self.step
    }

    func samples(_ source: AudioSource, from start: Int, count: Int) throws -> [Float] {
        guard count > 0 else { return [] }
        let frames = try frames(
            source, from: start * Self.step - Self.reach, count: (count - 1) * Self.step + Self.lowPass.count)
        // Most of a call is silence on one side.
        guard frames.contains(where: { $0 != 0 }) else { return [Float](repeating: 0, count: count) }
        var result = [Float](repeating: 0, count: count)
        vDSP_desamp(
            frames, vDSP_Stride(Self.step), Self.lowPass, &result, vDSP_Length(count),
            vDSP_Length(Self.lowPass.count))
        return result
    }

    private func frames(_ source: AudioSource, from start: Int, count: Int) throws -> [Float] {
        var whole = [Int16](repeating: 0, count: count)
        let missing = max(0, -start)
        if let descriptor = descriptors[source], missing < count {
            try whole.withUnsafeMutableBytes { bytes in
                var done = missing * 2
                while done < bytes.count {
                    let place = CafWriter.headerSize + start * 2 + done
                    let got = pread(descriptor, bytes.baseAddress! + done, bytes.count - done, off_t(place))
                    if got < 0, errno == EINTR { continue }
                    guard got >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                    if got == 0 { return }
                    done += got
                }
            }
        }
        return vDSP.multiply(1 / Float(Int16.max), vDSP.integerToFloatingPoint(whole, floatingPointType: Float.self))
    }

    /// Keeps what fits in the lower rate, so higher sounds do not fold back into speech.
    private static func makeLowPass() -> [Float] {
        let cutoff = 7_400 / CafWriter.sampleRate
        let taps = (-reach...reach).map { tap -> Double in
            let x = Double(tap)
            let sinc = tap == 0 ? 2 * cutoff : sin(2 * .pi * cutoff * x) / (.pi * x)
            return sinc * (0.54 + 0.46 * cos(.pi * x / Double(reach)))
        }
        let sum = taps.reduce(0, +)
        return taps.map { Float($0 / sum) }
    }
}
