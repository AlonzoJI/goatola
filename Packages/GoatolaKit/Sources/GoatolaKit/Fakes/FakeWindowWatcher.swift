import Foundation

/// Saves the three sample screens one after another.
public actor FakeWindowWatcher: WindowWatcher {
    private let window: WatchedWindow?
    private let interval: Duration
    private var continuation: AsyncStream<WatchEvent>.Continuation?
    private var task: Task<Void, Never>?

    /// Pass nil for `window` to act like a cancelled picker.
    public init(window: WatchedWindow? = WatchedWindow(title: "case prompt"), interval: Duration = .seconds(3)) {
        self.window = window
        self.interval = interval
    }

    public func pickWindow() async throws -> WatchedWindow? { window }

    public func start(saveTo folder: URL, clock: @escaping @Sendable () -> Int) async throws -> AsyncStream<WatchEvent> {
        stop()
        let (stream, continuation) = AsyncStream.makeStream(of: WatchEvent.self)
        self.continuation = continuation
        let interval = interval
        task = Task {
            for picture in Sample.Picture.allCases {
                do {
                    let path = try Sample.writePicture(picture, to: folder)
                    let text = Sample.meeting.screens[picture.rawValue].text
                    continuation.yield(.saved(CapturedScreen(atMs: clock(), imagePath: path, text: text)))
                    try await Task.sleep(for: interval)
                } catch {
                    return
                }
            }
        }
        return stream
    }

    public func stop() {
        task?.cancel()
        task = nil
        continuation?.yield(.stopped(.asked))
        continuation?.finish()
        continuation = nil
    }

    public func deleteScreen(at imagePath: String) throws {
        do { try FileManager.default.removeItem(atPath: imagePath) } catch CocoaError.fileNoSuchFile {}
    }
}
