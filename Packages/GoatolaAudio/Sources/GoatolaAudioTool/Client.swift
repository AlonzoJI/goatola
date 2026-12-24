import Foundation

/// The part that runs in Terminal. It never touches audio, so Terminal needs no permission.
enum Client {
    static func run(_ command: Command) -> Int32 {
        guard let socket = connect(launching: command.name == .start || command.name == .check) else {
            switch command.name {
            case .status:
                print(#"{"paused":false,"recording":false,"type":"status"}"#)
                return 0
            case .start, .check:
                print(#"{"message":"The recorder app did not open","type":"failed"}"#)
            default:
                print(#"{"message":"Nothing is recording","type":"failed"}"#)
            }
            return 1
        }
        socket.send(command)

        // Control-C ends the recording and still prints how it ended.
        signal(SIGINT, SIG_IGN)
        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        interrupt.setEventHandler { socket.finishSending() }
        interrupt.resume()
        defer { interrupt.cancel() }

        var failed = false
        var ended = false
        while let line = socket.readLine() {
            let text = String(decoding: line, as: UTF8.self)
            print(text)
            fflush(stdout)
            // A lost track or a full disk is part of a recording. In a check, any error is the result.
            let type = (try? JSONDecoder().decode(Line.self, from: line))?.type
            if type == "failed" || (type == "error" && command.name == .check) { failed = true }
            if type == "stopped" || type == "failed" { ended = true }
        }
        if command.name == .start, !ended {
            print(#"{"message":"The recorder app quit. The audio it saved can still be played","type":"failed"}"#)
            return 1
        }
        return failed ? 1 : 0
    }

    private struct Line: Decodable { var type: String }

    private static func connect(launching: Bool) -> LineSocket? {
        if let socket = LineSocket.connect(to: Place.socket) { return socket }
        guard launching else { return nil }
        let app = Bundle.main.bundleURL
        guard app.pathExtension == "app" else {
            Main.fail("Run this through Packages/GoatolaAudio/Tool/goatola-audio, so macOS can ask for permission.")
        }
        for attempt in 0..<100 {
            // Ask again now and then, in case an old copy was on its way out.
            if attempt % 30 == 0 { open(app) }
            usleep(100_000)
            if let socket = LineSocket.connect(to: Place.socket) { return socket }
        }
        return nil
    }

    /// Launching with `open` makes macOS ask for permission in the recorder's name, not Terminal's.
    private static func open(_ app: URL) {
        let opener = Process()
        opener.executableURL = URL(filePath: "/usr/bin/open")
        opener.arguments = ["-g", app.path(percentEncoded: false), "--args", "serve"]
        try? opener.run()
        opener.waitUntilExit()
    }
}
