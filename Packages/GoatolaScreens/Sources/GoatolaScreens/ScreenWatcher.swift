import CoreGraphics
import Foundation
import GoatolaKit

public enum WindowWatchError: Error, Sendable, Hashable, LocalizedError {
    /// `start` was called before a window was picked.
    case noWindowPicked
    /// The picker gave back something other than one window, so nothing is watched.
    case notOneWindow
    case pickerFailed

    public var errorDescription: String? {
        switch self {
        case .noWindowPicked: "Pick a window first."
        case .notOneWindow: "Goatola can only watch one window. Pick a single window."
        case .pickerFailed: "The window picker did not open. Check Screen Recording in System Settings, then try again."
        }
    }
}

/// Watches the one window Jared picks and saves up to 10 useful pictures of it per meeting.
///
/// Watching is off until `pickWindow` and `start` have both been called. Looks are skipped while the
/// recording clock stands still, so nothing is saved during a pause. Call `stop` when recording stops.
public actor ScreenWatcher: WindowWatcher {
    /// A picture that was not useful enough yet. It gets its chance if it stays on screen.
    private struct Waiting {
        var look: Look
        let image: CGImage
    }

    private enum Showing {
        case saved(String)
        case waiting(Waiting)
    }

    private struct Session {
        let id = UUID()
        let source: any WindowSource
        let folder: URL
        let clock: @Sendable () -> Int
        let events: AsyncStream<WatchEvent>.Continuation
        var task: Task<Void, Never>?
        var spotter = ChangeSpotter()
        var showing: Showing?
        var lastLookMs: Int?
        var looksOutOfSight = 0
    }

    private let picker: any WindowPicking
    private let interval: Duration
    private let longestOutOfSight: Int
    private let read: @Sendable (CGImage) async -> ScreenText
    private var picked: PickedWindow?
    private var picksOpen = 0
    private var session: Session?
    private var shelf = Shelf()
    private var shelfFolder: URL?

    public init() {
        self.init(picker: MacWindowPicker(), interval: .seconds(3))
    }

    /// `longestOutOfSight` is how many looks a window can stay out of sight before it counts as closed.
    /// Some apps keep a closed window around, and macOS shows that the same way as a minimized one.
    init(
        picker: any WindowPicking, interval: Duration, longestOutOfSight: Int = 100,
        read: @escaping @Sendable (CGImage) async -> ScreenText = ScreenText.read
    ) {
        self.picker = picker
        self.interval = interval
        self.longestOutOfSight = longestOutOfSight
        self.read = read
    }

    /// A window that is already being watched stays watched until `start` is called again.
    public func pickWindow() async throws -> WatchedWindow? {
        picksOpen += 1
        do {
            let new = try await picker.pick()
            picksOpen -= 1
            if let new { picked = new }
            await letGoOfPicker()
            return new?.window
        } catch {
            picksOpen -= 1
            await letGoOfPicker()
            throw error
        }
    }

    private func letGoOfPicker() async {
        if session == nil, picked == nil, picksOpen == 0 { await picker.finish() }
    }

    /// The 10 screens are counted per folder, so picking another window in the same meeting carries on.
    public func start(
        saveTo folder: URL, clock: @escaping @Sendable () -> Int
    ) async throws -> AsyncStream<WatchEvent> {
        guard let picked else { throw WindowWatchError.noWindowPicked }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        end(.asked)
        self.picked = nil
        if shelfFolder != folder {
            shelf = Shelf()
            shelfFolder = folder
        }

        let (stream, events) = AsyncStream.makeStream(of: WatchEvent.self)
        var new = Session(source: picked.source, folder: folder, clock: clock, events: events)
        let id = new.id
        events.onTermination = { [weak self] _ in Task { await self?.stop(id) } }
        new.task = Task { [weak self, interval] in
            while !Task.isCancelled {
                guard let self, await self.look(id) else { return }
                do { try await Task.sleep(for: interval) } catch { return }
            }
        }
        session = new
        return stream
    }

    public func stop() async {
        end(.asked)
        picked = nil
        await picker.finish()
    }

    /// Deletes one saved screen now, with its text, and does not save the same picture again while watching.
    ///
    /// Deleting the file another way, such as `MeetingStore.deleteScreen`, is noticed at the next look.
    public func deleteScreen(at imagePath: String) throws {
        if case .saved(imagePath)? = session?.showing { session?.showing = nil }
        shelf.delete(imagePath)
        try Self.remove(imagePath)
    }

    private func stop(_ id: UUID) async {
        if session?.id == id { await stop() }
    }

    /// Nothing is saved after this, even when a picture is being read at this moment.
    private func end(_ reason: WatchStopReason) {
        guard let ended = session else { return }
        session = nil
        shelf.forgetUnwanted()
        ended.task?.cancel()
        ended.events.yield(.stopped(reason))
        ended.events.finish()
    }

    // MARK: One look

    /// Returns false when watching is over.
    private func look(_ id: UUID) async -> Bool {
        guard let current = session, current.id == id else { return false }
        let now = current.clock()
        guard now != current.lastLookMs else { return true }
        session?.lastLookMs = now

        let glimpse = await current.source.look()
        guard session?.id == id else { return false }
        switch glimpse {
        case .picture(let image):
            session?.looksOutOfSight = 0
            await consider(image, at: now, in: id)
        case .outOfSight:
            session?.looksOutOfSight += 1
            if let looks = session?.looksOutOfSight, looks > longestOutOfSight { return await finish(.windowClosed) }
        case .failed: break
        case .closed: return await finish(.windowClosed)
        case .permissionDenied: return await finish(.permissionDenied)
        }
        return session?.id == id
    }

    private func finish(_ reason: WatchStopReason) async -> Bool {
        end(reason)
        await letGoOfPicker()
        return false
    }

    private func consider(_ image: CGImage, at now: Int, in id: UUID) async {
        noticeDeletedFiles()
        guard let fingerprint = Fingerprint(image), !fingerprint.isBlank,
            let finding = session?.spotter.look(at: fingerprint)
        else { return }

        switch finding {
        case .moving: break
        case .same: await stillShowing(in: id)
        case .changed(let ignored):
            session?.showing = nil
            let text = await read(image)
            guard session?.id == id else { return }
            let look = Look(atMs: now, fingerprint: fingerprint, text: text, ignored: ignored)
            await judge(Waiting(look: look, image: image), in: id)
        }
    }

    /// The longer something stays on screen, the more useful it is.
    private func stillShowing(in id: UUID) async {
        switch session?.showing {
        case .saved(let path): shelf.sawAgain(path)
        case .waiting(var waiting):
            waiting.look.timesSeen += 1
            await judge(waiting, in: id)
        case nil: break
        }
    }

    private func judge(_ waiting: Waiting, in id: UUID) async {
        switch shelf.decide(on: waiting.look) {
        case .alreadySaved(let path):
            shelf.sawAgain(path)
            session?.showing = .saved(path)
        case .unwanted:
            session?.showing = nil
        case .notUseful:
            session?.showing = .waiting(waiting)
        case .save:
            guard let jpeg = await PictureFile.jpeg(from: waiting.image), session?.id == id else { return }
            // A screen may have been deleted while the picture was shrinking, so decide again.
            guard case .save(let dropped) = shelf.decide(on: waiting.look) else { return }
            // Without settling on it, a picture that could not be written is tried again at the next look.
            guard write(jpeg, of: waiting.look, dropping: dropped) else { return }
        }
        session?.spotter.settle(on: waiting.look.fingerprint)
    }

    private func write(_ jpeg: Data, of look: Look, dropping dropped: String?) -> Bool {
        guard let session else { return false }
        let name = "screen-\(look.atMs)-\(UUID().uuidString.prefix(8)).jpg"
        let path = session.folder.appending(path: name).path(percentEncoded: false)
        do { try jpeg.write(to: URL(filePath: path), options: .atomic) } catch { return false }
        // The old one only goes once the new one is safe.
        if let dropped {
            shelf.drop(dropped)
            try? Self.remove(dropped)
            session.events.yield(.dropped(imagePath: dropped))
        }
        shelf.add(look, at: path)
        self.session?.showing = .saved(path)
        session.events.yield(.saved(CapturedScreen(atMs: look.atMs, imagePath: path, text: look.text.joined)))
        return true
    }

    private func noticeDeletedFiles() {
        for path in shelf.saved.keys where !FileManager.default.fileExists(atPath: path) {
            shelf.delete(path)
            if case .saved(path)? = session?.showing { session?.showing = nil }
        }
    }

    /// A file that is already gone counts as removed.
    private static func remove(_ path: String) throws {
        do { try FileManager.default.removeItem(atPath: path) } catch CocoaError.fileNoSuchFile {}
    }
}
