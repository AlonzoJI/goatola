import AppKit
import GoatolaAudio

/// The signed app that holds the permissions. It has no window and quits when it is no longer needed.
@MainActor
enum RecorderApp {
    static func run() -> Never {
        try? FileManager.default.createDirectory(
            at: Place.support, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let listener = LineSocket.listen(at: Place.socket) else { exit(0) }
        let service = Service(real: CaptureRecorder(), pretend: CaptureRecorder(devices: ToneDevices()))
        Thread.detachNewThread { accept(on: listener, for: service) }
        Task {
            // Quits after ten idle seconds, so nothing stays running once the work is done.
            var idle = 0
            while idle < 10 {
                try? await Task.sleep(for: .seconds(1))
                idle = await service.isBusy ? 0 : idle + 1
            }
            unlink(Place.socket)
            exit(0)
        }
        // A regular app loop lets macOS show its permission questions.
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.run()
        exit(0)
    }

    private nonisolated static func accept(on listener: Int32, for service: Service) {
        while true {
            let descriptor = Darwin.accept(listener, nil, nil)
            guard descriptor >= 0 else { continue }
            let socket = LineSocket(descriptor)
            Thread.detachNewThread {
                guard let line = socket.readLine(),
                    let command = try? JSONDecoder().decode(Command.self, from: line)
                else { return }
                Task { await service.handle(command, socket) }
            }
        }
    }
}
