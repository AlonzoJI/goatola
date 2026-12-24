import Foundation
import GoatolaKit
import Testing

@testable import GoatolaAudio
@testable import GoatolaAudioTool

@Suite struct ToolTests {
    private func connect(_ command: Command, to service: Service) -> LineSocket {
        var ends: [Int32] = [0, 0]
        socketpair(AF_UNIX, SOCK_STREAM, 0, &ends)
        let far = LineSocket(ends[1])
        Task { await service.handle(command, far) }
        return LineSocket(ends[0])
    }

    private func type(_ line: Data?) throws -> String? {
        try (JSONSerialization.jsonObject(with: #require(line)) as? [String: Any])?["type"] as? String
    }

    @Test func closingTheTerminalStopsTheRecording() async throws {
        let recorder = CaptureRecorder(devices: ToneDevices())
        let service = Service(real: recorder, pretend: recorder)
        let folder = temporaryFolder()
        let terminal = connect(
            Command(name: .start, folder: folder.path(percentEncoded: false), pretend: true), to: service)
        #expect(try type(terminal.readLine()) == "started")
        let event = try JSONDecoder().decode(RecorderEvent.self, from: #require(terminal.readLine()))
        guard case .level = event else { return #expect(Bool(false), "Expected a level first") }

        let status = connect(Command(name: .status), to: service).readLine()
        #expect(String(decoding: status ?? Data(), as: UTF8.self).contains(#""recording":true"#))

        terminal.finishSending()
        var last: Data?
        while let line = terminal.readLine() { last = line }
        #expect(try type(last) == "stopped")
        #expect(await recorder.elapsedMs == nil)
        let mic = try read(RecordingFiles.url(for: .mic, in: folder))
        #expect(mic.count == (try read(RecordingFiles.url(for: .system, in: folder))).count)
        #expect(mic.count > 24_000)
    }

    @Test func stoppingNothingSaysSo() throws {
        let recorder = CaptureRecorder(devices: ToneDevices())
        let line = connect(Command(name: .stop), to: Service(real: recorder, pretend: recorder)).readLine()
        #expect(String(decoding: line ?? Data(), as: UTF8.self) == #"{"message":"Nothing is recording","type":"failed"}"#)
    }
}
