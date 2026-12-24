@preconcurrency import CoreML
import FluidAudio
import Foundation
import GoatolaKit

/// Why the speech model could not be prepared, in words for the screen.
public enum SpeechModelError: LocalizedError, Sendable, Hashable {
    case offline
    case diskFull
    case serverBusy
    case damaged
    case other(String)

    public var errorDescription: String? {
        switch self {
        case .offline:
            "The speech model could not be downloaded because this Mac is offline. Connect to the internet and try again. The download continues where it stopped."
        case .diskFull:
            "The speech model needs about 700 MB of free space. Free some space and try again."
        case .serverBusy:
            "Hugging Face, which hosts the speech model, did not answer. Wait a few minutes and try again."
        case .damaged:
            "The downloaded speech model did not open, so it was removed. Try again to download a fresh copy."
        case .other(let reason):
            "The speech model could not be downloaded. \(reason)"
        }
    }

    init(_ error: any Error) {
        switch error {
        case let error as SpeechModelError: self = error
        case let error as DownloadError:
            switch error {
            case .downloadFailed(_, let cause): self = SpeechModelError(cause)
            case .rateLimited, .invalidResponse, .htmlErrorResponse, .stalled: self = .serverBusy
            default: self = .other(error.localizedDescription)
            }
        default: self = SpeechModelError(error as NSError)
        }
    }

    private init(_ error: NSError) {
        let offline = [
            NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorCannotFindHost,
            NSURLErrorDNSLookupFailed, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff,
        ]
        let noSpace = [Int(ENOSPC), Int(EDQUOT)]
        if error.domain == NSURLErrorDomain {
            self = offline.contains(error.code) ? .offline : .serverBusy
        } else if error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError
            || error.domain == NSPOSIXErrorDomain && noSpace.contains(error.code)
        {
            self = .diskFull
        } else if let cause = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            self = SpeechModelError(cause)
        } else {
            self = .other(error.localizedDescription)
        }
    }
}

/// The speech models on disk, and in memory while something is being transcribed.
///
/// - Parakeet Ultra writes the words. CC BY 4.0, by Moondream and NVIDIA.
/// - Silero VAD tells speech from other sound. MIT.
/// - LocalVQE takes the call out of the mic. Apache 2.0.
actor SpeechModels {
    static let shared = SpeechModels(
        folder: URL.applicationSupportDirectory.appending(path: "Goatola/Models", directoryHint: .isDirectory))

    private struct Part {
        var repo: Repo
        /// The commit that was tested. The files behind it can never change.
        var commit: String
        var variant: String?
        /// Share of the whole download.
        var share: Double
    }

    static let echo = LocalVqeConfig(variant: .v13, chunk: .batch256ms)
    private static let parts = [
        Part(repo: .vad, commit: "b419383c55c110e2c9271fa6ee0ea83d03c70d96", share: 0.01),
        Part(
            repo: .localVqe, commit: "4205430781c240397073d6f7bf676fb4c732fc12",
            variant: ModelNames.LocalVQE.variantKey(variant: echo.variant, chunk: echo.chunk), share: 0.03),
        Part(repo: .parakeetUltra, commit: "95eaa59a39d4394f047a4dc5cce480388a60d1b6", share: 0.96),
    ]
    /// The rest is the first load, when macOS prepares the model for this Mac.
    private static let downloadShare = 0.95

    private let folder: URL
    private weak var loaded: FluidSpeech?
    private var loading: Task<FluidSpeech, any Error>?
    private var preparing: Task<Void, any Error>?

    init(folder: URL) { self.folder = folder }

    /// Lists what a finished download holds, so an update that needs other files downloads them.
    private var receipt: URL { folder.appending(path: "ready.txt") }
    private static var receiptText: String { parts.map { "\($0.repo.rawValue) \($0.commit)\n" }.joined() }

    var isReady: Bool { (try? String(contentsOf: receipt, encoding: .utf8)) == Self.receiptText }

    /// Never downloads. Throws `RecorderFailure.code(.modelUnavailable)` when that has not been done.
    func engine() async throws -> any SpeechEngine {
        if let loaded { return loaded }
        if let loading { return try await loading.value }
        guard isReady else { throw RecorderFailure.code(.modelUnavailable) }
        let task = Task.detached(priority: .userInitiated) { [folder] in
            do { return try await FluidSpeech(folder: folder) } catch {
                throw RecorderFailure.code(.modelUnavailable)
            }
        }
        loading = task
        defer { loading = nil }
        let engine = try await task.value
        // Held weakly, so the memory is free again after the last transcript.
        loaded = engine
        return engine
    }

    nonisolated func prepare() -> AsyncThrowingStream<Double, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.prepare { continuation.yield($0) }
                    continuation.yield(1)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error is CancellationError ? error : SpeechModelError(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func prepare(_ progress: @escaping @Sendable (Double) -> Void) async throws {
        // Two downloads at once would write the same files. The second one waits, then finds the work done.
        while let preparing { _ = await preparing.result }
        try Task.checkCancellation()
        if isReady { return }
        let task = Task { try await download(progress) }
        preparing = task
        defer { preparing = nil }
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func download(_ progress: @escaping @Sendable (Double) -> Void) async throws {
        FluidSpeech.quietLogs()
        ModelRegistry.revisionOverrides = Dictionary(
            uniqueKeysWithValues: Self.parts.map { ($0.repo.rawValue, $0.commit) })
        progress(0)
        var done = 0.0
        for part in Self.parts {
            let before = done
            try await ModelHub.download(part.repo, to: folder, variant: part.variant) { step in
                // FluidAudio counts a download as the first half of its own progress.
                let share = min(1, step.fractionCompleted * 2) * part.share
                progress((before + share) * Self.downloadShare)
            }
            try Task.checkCancellation()
            done += part.share
            progress(done * Self.downloadShare)
        }
        do {
            _ = try await FluidSpeech(folder: folder).words(in: [Float](repeating: 0, count: Speech.sampleRate))
        } catch {
            try Task.checkCancellation()
            try? FileManager.default.removeItem(at: folder)
            throw SpeechModelError.damaged
        }
        try Self.receiptText.write(to: receipt, atomically: true, encoding: .utf8)
    }
}

/// FluidAudio's models, loaded from disk without touching the network.
final class FluidSpeech: SpeechEngine {
    private let parakeet: AsrManager
    private let silero: VadManager
    private let echo: LocalVqeManager

    init(folder: URL) async throws {
        Self.quietLogs()
        func place(_ repo: Repo) -> URL { folder.appending(path: repo.folderName, directoryHint: .isDirectory) }
        parakeet = AsrManager()
        try await parakeet.loadModels(AsrModels.loadLocal(from: place(.parakeetUltra), version: .ultra))
        let settings = MLModelConfiguration()
        settings.computeUnits = .cpuOnly
        silero = VadManager(
            vadModel: try MLModel(
                contentsOf: place(.vad).appending(path: ModelNames.VAD.sileroVadFile), configuration: settings))
        echo = try LocalVqeManager(
            config: SpeechModels.echo, modelDirectory: place(.localVqe))
    }

    /// FluidAudio's debug lines can hold words from the transcript.
    static func quietLogs() {
        AppLogger.minimumLevel = .fault
        AppLogger.mirrorsToConsole = false
    }

    func words(in samples: [Float]) async throws -> [HeardWord] {
        // The model refuses less than 0.3 seconds.
        let padded = samples + [Float](repeating: 0, count: max(0, Speech.samples(0.5) - samples.count))
        var state = TdtDecoderState.make()
        let result = try await parakeet.transcribe(padded, decoderState: &state)
        return buildWordTimings(from: result.tokenTimings ?? []).map {
            HeardWord(text: $0.word, start: $0.startTime, end: $0.endTime)
        }
    }

    func makeVoiceDetector() -> any VoiceDetector { SileroDetector(silero: silero) }

    func makeEchoCanceller() async throws -> any EchoCanceller {
        VqeCanceller(stream: try await echo.makeStream())
    }
}

private struct SileroDetector: VoiceDetector {
    let silero: VadManager
    var state = VadStreamState.initial()

    mutating func voice(in block: [Float]) async throws -> Float {
        let result = try await silero.processStreamingChunk(block, state: state)
        state = result.state
        return result.probability
    }
}

private struct VqeCanceller: EchoCanceller {
    let stream: LocalVqeStream

    func clean(mic: [Float], system: [Float]) async throws -> [Float] {
        try await stream.enhance(mic: mic, reference: system)
    }

    func finish() async throws -> [Float] { try await stream.flush() }
}
