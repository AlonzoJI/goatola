import Foundation

/// Writes a mono 16-bit CAF file that is playable at every moment, even if the app is killed.
///
/// The CAF format lets the last chunk say "until the end of the file". Apple's own writers fill in the
/// length when they close, so this one writes the header by hand.
final class CafWriter {
    static let sampleRate = 48_000.0
    private static let headerSize = 68
    private static let dataSizeOffset = 56

    private var descriptor: Int32
    private(set) var frames = 0

    /// Fails when the file exists, so a recording is never overwritten.
    init(url: URL) throws {
        descriptor = Darwin.open(url.path(percentEncoded: false), O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw Self.lastError() }
        do {
            try Self.header().withUnsafeBytes { try write($0, at: 0) }
        } catch {
            Darwin.close(descriptor)
            unlink(url.path(percentEncoded: false))
            descriptor = -1
            throw error
        }
    }

    deinit {
        if descriptor >= 0 { Darwin.close(descriptor) }
    }

    func append(_ samples: some Collection<Float>) throws {
        let whole = samples.map { sample in
            Int16(max(-1, min(1, sample.isFinite ? sample : 0)) * Float(Int16.max)).littleEndian
        }
        do {
            try whole.withUnsafeBytes { try write($0, at: offset(of: frames)) }
        } catch {
            // Drop a half written piece so the file still ends where `frames` says.
            ftruncate(descriptor, off_t(offset(of: frames)))
            throw error
        }
        frames += whole.count
    }

    /// Adds silence up to a frame. It takes no disk space, because the file system stores a hole.
    func pad(to frame: Int) throws {
        guard frame > frames else { return }
        try setLength(frame)
    }

    /// Ends the file at a frame, adding silence or cutting what is past it.
    func setLength(_ frame: Int) throws {
        guard ftruncate(descriptor, off_t(offset(of: frame))) == 0 else { throw Self.lastError() }
        frames = frame
    }

    /// Asks the disk to keep what was written so far.
    func flush() {
        fsync(descriptor)
    }

    func close() throws {
        guard descriptor >= 0 else { return }
        defer {
            Darwin.close(descriptor)
            descriptor = -1
        }
        // The size covers the four byte edit count at the start of the chunk.
        try withUnsafeBytes(of: Int64(frames * 2 + 4).bigEndian) { try write($0, at: Self.dataSizeOffset) }
        fsync(descriptor)
    }

    private func offset(of frame: Int) -> Int { Self.headerSize + frame * 2 }

    private func write(_ bytes: UnsafeRawBufferPointer, at offset: Int) throws {
        var done = 0
        while done < bytes.count {
            let count = pwrite(descriptor, bytes.baseAddress! + done, bytes.count - done, off_t(offset + done))
            if count < 0 {
                if errno == EINTR { continue }
                throw Self.lastError()
            }
            done += count
        }
    }

    private static func lastError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    private static func header() -> [UInt8] {
        var bytes: [UInt8] = []
        func add(_ text: String) { bytes += Array(text.utf8) }
        func add(_ value: some FixedWidthInteger) { withUnsafeBytes(of: value.bigEndian) { bytes += Array($0) } }
        add("caff")
        add(UInt16(1))
        add(UInt16(0))
        add("desc")
        add(Int64(32))
        add(sampleRate.bitPattern)
        add("lpcm")
        add(UInt32(2))  // little endian integers
        add(UInt32(2))  // bytes per packet
        add(UInt32(1))  // frames per packet
        add(UInt32(1))  // channels
        add(UInt32(16))  // bits
        add("data")
        add(Int64(-1))  // until the end of the file
        add(UInt32(0))  // edit count
        return bytes
    }
}
