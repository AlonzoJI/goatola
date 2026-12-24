import AppKit
import GoatolaKit
import GoatolaScreens
import SampleSlides

let usage = """
    usage: goatola-screens <command> [--folder PATH]

      watch   pick a window and watch it until Control-C
      demo    watch 20 made-up slides in a window of its own, then close it

    Each event is one line of JSON. It gives the number of characters read, never the words.
    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

struct Line: Encodable {
    var type: String
    var atMs: Int?
    var path: String?
    var characters: Int?
    var reason: String?
}

func show(_ line: Line) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(line) else { return }
    FileHandle.standardOutput.write(data + Data("\n".utf8))
}

func show(_ event: WatchEvent) {
    switch event {
    case .saved(let screen):
        show(Line(type: "saved", atMs: screen.atMs, path: screen.imagePath, characters: screen.text?.count ?? 0))
    case .dropped(let path): show(Line(type: "dropped", path: path))
    case .stopped(let reason): show(Line(type: "stopped", reason: "\(reason)"))
    }
}

@MainActor
func follow(_ watcher: ScreenWatcher, in folder: URL) async throws {
    guard try await watcher.pickWindow() != nil else { return show(Line(type: "cancelled")) }
    let began = ContinuousClock.now
    let events = try await watcher.start(saveTo: folder) { Int((ContinuousClock.now - began) / .milliseconds(1)) }
    show(Line(type: "watching", path: folder.path(percentEncoded: false)))
    for await event in events { show(event) }
}

@MainActor
func demo(in folder: URL) async throws {
    let view = NSImageView(frame: NSRect(x: 0, y: 0, width: 800, height: 450))
    view.imageScaling = .scaleAxesIndependently
    let window = NSWindow(
        contentRect: view.frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.title = "Made-up slides"
    window.contentView = view
    view.image = NSImage(cgImage: SampleSlides.slide(0), size: view.frame.size)
    window.orderFrontRegardless()
    try await Task.sleep(for: .milliseconds(500))

    // Looks are quicker than in the app, so the demo is short.
    let watcher = ScreenWatcher(ownWindow: CGWindowID(window.windowNumber), interval: .milliseconds(300))
    let slides = Task {
        for number in 0..<20 {
            view.image = NSImage(cgImage: SampleSlides.slide(number), size: view.frame.size)
            try await Task.sleep(for: .milliseconds(1_200))
        }
        window.close()
        // The window is only put away by closing it here, so stop the way the app would.
        try await Task.sleep(for: .seconds(1))
        await watcher.stop()
    }
    try await follow(watcher, in: folder)
    slides.cancel()
}

var arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first, ["watch", "demo"].contains(command) else { fail(usage) }
arguments.removeFirst()
var folder = URL.temporaryDirectory.appending(path: "goatola-screens-\(UUID().uuidString)", directoryHint: .isDirectory)
if arguments.count == 2, arguments[0] == "--folder" {
    folder = URL(filePath: arguments[1], directoryHint: .isDirectory).absoluteURL
} else if !arguments.isEmpty {
    fail(usage)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let watcher = ScreenWatcher()
var signals: [any DispatchSourceSignal] = []
for number in [SIGINT, SIGTERM] {
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler {
        Task {
            await watcher.stop()
            if command == "demo" { exit(0) }
        }
    }
    source.resume()
    signals.append(source)
}
let chosenFolder = folder
Task { @MainActor in
    do {
        if command == "demo" { try await demo(in: chosenFolder) } else { try await follow(watcher, in: chosenFolder) }
        exit(0)
    } catch { fail(error.localizedDescription) }
}
app.run()
