import Foundation

@main
enum Main {
    static let usage = """
        usage: goatola-audio <command>

          check                        play a sound and see if the system track hears it
          start [--mic-only] [--folder PATH] [--pretend]
                                       record until Control-C or stop
          pause, resume, stop, status  control the recording from another window
          model                        download the speech model, about 620 MB, once
          transcribe FOLDER            write the transcript of a saved recording

        Each event is one line of JSON. --pretend records two test tones instead of the Mac's devices.
        """

    @MainActor
    static func main() {
        // Writing to a closed socket or pipe should return an error, not end the process.
        signal(SIGPIPE, SIG_IGN)
        var arguments = Array(CommandLine.arguments.dropFirst())
        if arguments == ["serve"] { RecorderApp.run() }
        if arguments == ["model"] { run { await Transcribing.getModel() } }
        if arguments.count == 2, arguments[0] == "transcribe" {
            let folder = arguments[1]
            run { await Transcribing.transcribe(folder) }
        }
        guard let name = arguments.first.flatMap(Command.Name.init) else { fail(usage) }
        arguments.removeFirst()
        var command = Command(name: name)
        while let option = arguments.first {
            arguments.removeFirst()
            switch option {
            case "--mic-only" where name == .start: command.micOnly = true
            case "--pretend" where name == .start || name == .check: command.pretend = true
            case "--folder" where name == .start && !arguments.isEmpty:
                command.folder = URL(filePath: arguments.removeFirst()).absoluteURL.path(percentEncoded: false)
            default: fail(usage)
            }
        }
        exit(Client.run(command))
    }

    private static func run(_ work: @escaping @Sendable () async -> Int32) -> Never {
        Task.detached { exit(await work()) }
        dispatchMain()
    }

    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(2)
    }
}
