import Foundation
import GoatolaAudio
import GoatolaKit

/// Answers commands inside the recorder app.
actor Service {
    private struct Current {
        var recorder: CaptureRecorder
        var folder: String
        /// Set once stopping began, so every caller gets the same answer.
        var ending: Task<Int, any Error>?
    }

    private let real: CaptureRecorder
    private let pretend: CaptureRecorder
    private var current: Current?
    private var working = 0

    init(real: CaptureRecorder, pretend: CaptureRecorder) {
        self.real = real
        self.pretend = pretend
    }

    var isBusy: Bool { working > 0 }

    func handle(_ command: Command, _ socket: LineSocket) async {
        working += 1
        defer { working -= 1 }
        do {
            switch command.name {
            case .check: try await check(command, socket)
            case .start: try await record(command, socket)
            case .pause:
                try await active().recorder.pause()
                await sendStatus(socket)
            case .resume:
                try await active().recorder.resume()
                await sendStatus(socket)
            case .stop:
                let folder = try active().folder
                socket.send(Reply.stopped(ms: try await stop(), folder: folder))
            case .status: await sendStatus(socket)
            }
        } catch {
            socket.send(Reply.failed(Self.describe(error)))
        }
    }

    private func check(_ command: Command, _ socket: LineSocket) async throws {
        let recorder = command.pretend ? pretend : real
        // Asking for the mic here means the question never interrupts a real call.
        if await !recorder.requestMic() { socket.send(RecorderEvent.error(.micDenied, source: .mic)) }
        let rms = try await recorder.measureTestSound()
        socket.send(
            rms > 0
                ? RecorderEvent.level(source: .system, rms: rms) : .error(.systemAudioSilent, source: .system))
    }

    private func record(_ command: Command, _ socket: LineSocket) async throws {
        guard current == nil else { throw RecorderFailure.alreadyRecording }
        let folder = command.folder.map { URL(filePath: $0) } ?? Place.newRecording()
        let path = folder.path(percentEncoded: false)
        let recorder = command.pretend ? pretend : real
        current = Current(recorder: recorder, folder: path)
        defer { current = nil }
        let events = try await recorder.start(
            RecordingRequest(
                meetingID: folder.lastPathComponent, folder: folder,
                sources: command.micOnly ? [.mic] : [.mic, .system]))
        socket.send(Reply.started(folder: path))
        // Closing the window or pressing Control-C ends the input. A recording nobody can see must not go on.
        Thread.detachNewThread {
            while socket.readLine() != nil {}
            Task { _ = try? await self.stop() }
        }
        for await event in events { socket.send(event) }
        socket.send(Reply.stopped(ms: try await stop(), folder: path))
    }

    private func active() throws -> Current {
        guard let current else { throw RecorderFailure.notRecording }
        return current
    }

    private func stop() async throws -> Int {
        let current = try active()
        if let ending = current.ending { return try await ending.value }
        let ending = Task { try await current.recorder.stop() }
        self.current?.ending = ending
        return try await ending.value
    }

    private func sendStatus(_ socket: LineSocket) async {
        guard let current else {
            socket.send(Reply.status(recording: false, paused: false, ms: nil, folder: nil))
            return
        }
        socket.send(
            Reply.status(
                recording: true, paused: await current.recorder.isPaused, ms: await current.recorder.elapsedMs,
                folder: current.folder))
    }

    private static func describe(_ error: any Error) -> String {
        switch error {
        case RecorderFailure.alreadyRecording: "The recorder is already busy"
        case RecorderFailure.notRecording: "Nothing is recording"
        case RecorderFailure.code(let code): code.rawValue
        case let error as POSIXError where error.code == .EEXIST: "That folder already has a recording"
        default: String(describing: error)
        }
    }
}
