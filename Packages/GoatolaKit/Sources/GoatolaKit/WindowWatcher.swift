import Foundation

public struct WatchedWindow: Sendable, Hashable {
    public var title: String
    public var appName: String?

    public init(title: String, appName: String? = nil) {
        self.title = title
        self.appName = appName
    }
}

public struct CapturedScreen: Sendable, Hashable {
    public var atMs: Int
    public var imagePath: String
    public var text: String?

    public init(atMs: Int, imagePath: String, text: String? = nil) {
        self.atMs = atMs
        self.imagePath = imagePath
        self.text = text
    }
}

public enum WatchStopReason: Sendable, Hashable {
    case asked
    case windowClosed
    case permissionDenied
}

public enum WatchEvent: Sendable, Hashable {
    case saved(CapturedScreen)
    /// A more useful screen took its place, so delete the one with this path.
    case dropped(imagePath: String)
    /// Always the last event.
    case stopped(WatchStopReason)
}

public protocol WindowWatcher: Sendable {
    /// Shows Apple's window picker. Returns nil when it is cancelled.
    func pickWindow() async throws -> WatchedWindow?
    /// Watches the picked window. `clock` gives the current time in the recording in milliseconds.
    func start(saveTo folder: URL, clock: @escaping @Sendable () -> Int) async throws -> AsyncStream<WatchEvent>
    func stop() async
    /// Deletes one saved screen with its text at once. The same picture is not saved again while watching.
    /// Delete the matching store row too.
    func deleteScreen(at imagePath: String) async throws
}
