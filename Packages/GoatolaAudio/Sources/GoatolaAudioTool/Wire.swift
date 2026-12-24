import Foundation

/// What the command line sends to the recorder app, as one line of JSON.
struct Command: Codable, Sendable {
    enum Name: String, Codable, Sendable {
        case check, start, pause, resume, stop, status
    }

    var name: Name
    var micOnly = false
    var folder: String?
    var pretend = false
}

/// Lines about the tool itself, next to the recorder's own events.
enum Reply: Encodable {
    case status(recording: Bool, paused: Bool, ms: Int?, folder: String?)
    case started(folder: String)
    case stopped(ms: Int, folder: String)
    case transcribed(seconds: Double, cpuSeconds: Double, peakMB: Int)
    case failed(String)

    private enum CodingKeys: String, CodingKey {
        case type, recording, paused, ms, folder, message, seconds, cpuSeconds, peakMB
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .status(let recording, let paused, let ms, let folder):
            try container.encode("status", forKey: .type)
            try container.encode(recording, forKey: .recording)
            try container.encode(paused, forKey: .paused)
            try container.encodeIfPresent(ms, forKey: .ms)
            try container.encodeIfPresent(folder, forKey: .folder)
        case .started(let folder):
            try container.encode("started", forKey: .type)
            try container.encode(folder, forKey: .folder)
        case .stopped(let ms, let folder):
            try container.encode("stopped", forKey: .type)
            try container.encode(ms, forKey: .ms)
            try container.encode(folder, forKey: .folder)
        case .transcribed(let seconds, let cpuSeconds, let peakMB):
            try container.encode("transcribed", forKey: .type)
            try container.encode(seconds, forKey: .seconds)
            try container.encode(cpuSeconds, forKey: .cpuSeconds)
            try container.encode(peakMB, forKey: .peakMB)
        case .failed(let message):
            try container.encode("failed", forKey: .type)
            try container.encode(message, forKey: .message)
        }
    }
}

/// One end of a local socket that carries lines of JSON.
final class LineSocket: @unchecked Sendable {
    private let descriptor: Int32
    // Only one thread reads at a time.
    private var pending = Data()

    init(_ descriptor: Int32) { self.descriptor = descriptor }

    deinit { close(descriptor) }

    /// Nil when nobody is listening.
    static func connect(to path: String) -> LineSocket? {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }
        let socket = LineSocket(descriptor)
        return withAddress(path) { Darwin.connect(descriptor, $0, $1) } == 0 ? socket : nil
    }

    /// Returns a listening descriptor, or nil when another copy already listens there.
    static func listen(at path: String) -> Int32? {
        if connect(to: path) != nil { return nil }
        unlink(path)
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0, withAddress(path, { bind(descriptor, $0, $1) }) == 0,
            Darwin.listen(descriptor, 8) == 0
        else { return nil }
        return descriptor
    }

    /// The next line, or nil once the other end is done sending. Blocks.
    func readLine() -> Data? {
        while true {
            if let end = pending.firstIndex(of: 0x0A) {
                let line = Data(pending[..<end])
                pending = Data(pending[(end + 1)...])
                return line
            }
            var bytes = [UInt8](repeating: 0, count: 4_096)
            let count = read(descriptor, &bytes, bytes.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return nil }
            pending.append(contentsOf: bytes[..<count])
        }
    }

    func send(_ value: some Encodable) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        guard var line = try? encoder.encode(value) else { return }
        line.append(0x0A)
        line.withUnsafeBytes { bytes in
            var done = 0
            while done < bytes.count {
                let count = write(descriptor, bytes.baseAddress! + done, bytes.count - done)
                if count < 0, errno == EINTR { continue }
                // The reader left. Its missing end of input stops the recording.
                if count <= 0 { return }
                done += count
            }
        }
    }

    /// Tells the other end that nothing more is coming, while still reading what it sends.
    func finishSending() { shutdown(descriptor, SHUT_WR) }

    private static func withAddress(
        _ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32
    ) -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8CString)
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else {
            errno = ENAMETOOLONG
            return -1
        }
        withUnsafeMutableBytes(of: &address.sun_path) { target in
            bytes.withUnsafeBytes { target.copyMemory(from: $0) }
        }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }
}

enum Place {
    static let support = URL.applicationSupportDirectory.appending(path: "Goatola Recorder")
    static let socket = support.appending(path: "control.sock").path(percentEncoded: false)

    static func newRecording(_ date: Date = .now) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return support.appending(path: "recordings").appending(path: formatter.string(from: date))
    }
}
