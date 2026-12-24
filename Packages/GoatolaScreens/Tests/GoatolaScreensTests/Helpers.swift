import CoreGraphics
import Foundation
import GoatolaKit
import Synchronization

@testable import GoatolaScreens

/// Shows each glimpse once, then closes.
final class ScriptedWindow: WindowSource {
    private let script: [Glimpse]
    private let shown = Mutex(0)
    /// Runs before each look, with its number.
    private let before: @Sendable (Int) async -> Void

    init(_ script: [Glimpse], before: @escaping @Sendable (Int) async -> Void = { _ in }) {
        self.script = script
        self.before = before
    }

    convenience init(pictures: [CGImage]) { self.init(pictures.map(Glimpse.picture)) }

    var looks: Int { shown.withLock { $0 } }

    func look() async -> Glimpse {
        let number = shown.withLock { shown in
            defer { shown += 1 }
            return shown
        }
        await before(number)
        return number < script.count ? script[number] : .closed
    }
}

final class ScriptedPicker: WindowPicking {
    private let sources: Mutex<[any WindowSource]>
    let finished = Mutex(0)

    init(_ sources: any WindowSource...) { self.sources = Mutex(sources) }

    func pick() async throws -> PickedWindow? {
        sources.withLock { sources in
            sources.isEmpty ? nil : PickedWindow(window: WatchedWindow(title: "slides"), source: sources.removeFirst())
        }
    }

    func finish() async { finished.withLock { $0 += 1 } }
}

/// Moves on by one second every time it is read.
final class TickingClock: Sendable {
    private let ms = Mutex(0)

    func read() -> Int {
        ms.withLock { ms in
            ms += 1_000
            return ms
        }
    }
}

struct Watched {
    var saved: [CapturedScreen] = []
    var dropped: [String] = []
    var stopped: [WatchStopReason] = []
    var mostAtOnce = 0

    var left: [CapturedScreen] { saved.filter { !dropped.contains($0.imagePath) } }

    mutating func add(_ event: WatchEvent) {
        switch event {
        case .saved(let screen): saved.append(screen)
        case .dropped(let path): dropped.append(path)
        case .stopped(let reason): stopped.append(reason)
        }
        mostAtOnce = max(mostAtOnce, left.count)
    }
}

func temporaryFolder() -> URL {
    URL.temporaryDirectory.appending(path: "goatola-screens-\(UUID().uuidString)", directoryHint: .isDirectory)
}

func files(in folder: URL) -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
}

func watch(_ source: ScriptedWindow, in folder: URL) async throws -> Watched {
    let watcher = ScreenWatcher(picker: ScriptedPicker(source), interval: .zero)
    _ = try await watcher.pickWindow()
    let clock = TickingClock()
    var watched = Watched()
    for await event in try await watcher.start(saveTo: folder, clock: { clock.read() }) { watched.add(event) }
    return watched
}

/// Watches the pictures, cleans up and returns what happened.
func watch(_ pictures: [CGImage]) async throws -> Watched {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    return try await watch(ScriptedWindow(pictures: pictures), in: folder)
}

func held<Value>(_ value: Value, for looks: Int) -> [Value] { Array(repeating: value, count: looks) }
