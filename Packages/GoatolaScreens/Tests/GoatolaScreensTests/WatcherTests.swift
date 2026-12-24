import CoreGraphics
import Foundation
import GoatolaKit
import ImageIO
import SampleSlides
import Synchronization
import Testing

@testable import GoatolaScreens

struct WatcherTests {
    let folder = temporaryFolder()

    private func cleanUp() { try? FileManager.default.removeItem(at: folder) }

    @Test func twentySlidesLeaveTenScreens() async throws {
        defer { cleanUp() }
        let slides = (0..<20).flatMap { held(SampleSlides.slide($0), for: 3) }
        let watched = try await watch(ScriptedWindow(pictures: slides), in: folder)
        #expect(watched.mostAtOnce == 10)
        #expect(watched.left.count == 10)
        #expect(files(in: folder).count == 10)
        #expect(Set(files(in: folder)) == Set(watched.left.map { URL(filePath: $0.imagePath).lastPathComponent }))
    }

    @Test func slidesThatStayUpLongerReplaceTheFirstOnes() async throws {
        defer { cleanUp() }
        let slides = (0..<20).flatMap { held(SampleSlides.slide($0), for: $0 < 10 ? 2 : 25) }
        let watched = try await watch(ScriptedWindow(pictures: slides), in: folder)
        let chapters = watched.left.compactMap { $0.text?.firstMatch(of: /chapter (\d+)/)?.1 }.compactMap { Int($0) }
        #expect(watched.mostAtOnce == 10)
        #expect(chapters.count { $0 > 10 } >= 8)
    }

    @Test func aWindowClosedMidwayStopsTheWatching() async throws {
        defer { cleanUp() }
        let source = ScriptedWindow(
            held(.picture(SampleSlides.slide(0)), for: 3) + [.closed]
                + held(.picture(SampleSlides.slide(1)), for: 3))
        let watched = try await watch(source, in: folder)
        #expect(watched.saved.count == 1)
        #expect(watched.stopped == [.windowClosed])
        #expect(source.looks == 4)
    }

    @Test func aHiddenWindowIsLeftAloneAndComesBack() async throws {
        defer { cleanUp() }
        let source = ScriptedWindow(
            [.picture(SampleSlides.slide(0)), .outOfSight, .failed, .outOfSight]
                + held(.picture(SampleSlides.slide(1)), for: 3))
        #expect(try await watch(source, in: folder).saved.count == 2)
    }

    @Test func aWindowThatNeverComesBackCountsAsClosed() async throws {
        defer { cleanUp() }
        let source = ScriptedWindow(held(.outOfSight, for: 200))
        #expect(try await watch(source, in: folder).stopped == [.windowClosed])
        #expect(source.looks == 101)
    }

    @Test func lostPermissionStopsTheWatching() async throws {
        defer { cleanUp() }
        let watched = try await watch(ScriptedWindow([.permissionDenied]), in: folder)
        #expect(watched.stopped == [.permissionDenied])
    }

    @Test func nothingIsWatchedBeforeAWindowIsPicked() async throws {
        let watcher = ScreenWatcher(picker: ScriptedPicker(), interval: .zero)
        #expect(try await watcher.pickWindow() == nil)
        await #expect(throws: WindowWatchError.noWindowPicked) {
            _ = try await watcher.start(saveTo: folder, clock: { 0 })
        }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func pickingAloneTakesNoPicture() async throws {
        let source = ScriptedWindow(pictures: [SampleSlides.slide(0)])
        let watcher = ScreenWatcher(picker: ScriptedPicker(source), interval: .zero)
        _ = try await watcher.pickWindow()
        try await Task.sleep(for: .milliseconds(50))
        #expect(source.looks == 0)
    }

    @Test func stoppingWhileTextIsBeingReadSavesNothing() async throws {
        defer { cleanUp() }
        let (reading, started) = AsyncStream.makeStream(of: Void.self)
        let (release, releaser) = AsyncStream.makeStream(of: Void.self)
        let picker = ScriptedPicker(ScriptedWindow(pictures: held(SampleSlides.slide(0), for: 5)))
        let watcher = ScreenWatcher(picker: picker, interval: .zero) { _ in
            started.yield()
            // The same task may be cancelled, so wait in one that is not.
            await Task { for await _ in release { break } }.value
            return ScreenText()
        }
        _ = try await watcher.pickWindow()
        let events = try await watcher.start(saveTo: folder, clock: { 1 })
        for await _ in reading { break }
        await watcher.stop()
        releaser.yield()

        var watched = Watched()
        for await event in events { watched.add(event) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(watched.saved.isEmpty)
        #expect(watched.stopped == [.asked])
        #expect(files(in: folder).isEmpty)
        #expect(picker.finished.withLock { $0 } >= 1)
    }

    @Test func nothingIsLookedAtWhileTheRecordingIsPaused() async throws {
        defer { cleanUp() }
        let source = ScriptedWindow(pictures: held(SampleSlides.slide(0), for: 5))
        let watcher = ScreenWatcher(picker: ScriptedPicker(source), interval: .milliseconds(1))
        _ = try await watcher.pickWindow()
        let events = try await watcher.start(saveTo: folder, clock: { 5_000 })
        for await _ in events { break }
        #expect(source.looks == 1)
        await watcher.stop()
    }

    /// Runs `delete` with the first screen's path while the same slide is still showing.
    private func watchDeleting(
        _ delete: @escaping @Sendable (ScreenWatcher, String) async throws -> Void
    ) async throws -> Watched {
        let watcherBox = Mutex<ScreenWatcher?>(nil)
        let folder = folder
        let source = ScriptedWindow(
            held(.picture(SampleSlides.slide(0)), for: 8) + held(.picture(SampleSlides.slide(1)), for: 3)
                + held(.picture(SampleSlides.slide(0)), for: 3)
        ) { look in
            guard look == 3, let watcher = watcherBox.withLock({ $0 }), let name = files(in: folder).first else { return }
            try? await delete(watcher, folder.appending(path: name).path(percentEncoded: false))
        }
        let watcher = ScreenWatcher(picker: ScriptedPicker(source), interval: .zero)
        watcherBox.withLock { $0 = watcher }
        _ = try await watcher.pickWindow()
        let clock = TickingClock()
        var watched = Watched()
        for await event in try await watcher.start(saveTo: folder, clock: { clock.read() }) { watched.add(event) }
        return watched
    }

    @Test func aDeletedScreenStaysDeleted() async throws {
        defer { cleanUp() }
        let watched = try await watchDeleting { try await $0.deleteScreen(at: $1) }
        #expect(watched.saved.count == 2)
        #expect(files(in: folder).count == 1)
        #expect(watched.saved.last?.text?.contains("Bicycles") == true)
    }

    @Test func aFileDeletedByTheStoreStaysDeleted() async throws {
        defer { cleanUp() }
        let watched = try await watchDeleting { try FileManager.default.removeItem(atPath: $1) }
        #expect(watched.saved.count == 2)
        #expect(files(in: folder).count == 1)
    }

    @Test func anotherWindowInTheSameMeetingSharesTheTen() async throws {
        defer { cleanUp() }
        func window(_ slides: Range<Int>) -> ScriptedWindow {
            ScriptedWindow(pictures: slides.flatMap { held(SampleSlides.slide($0), for: 3) })
        }
        let watcher = ScreenWatcher(picker: ScriptedPicker(window(0..<8), window(8..<16)), interval: .zero)
        let clock = TickingClock()
        for _ in 0..<2 {
            _ = try await watcher.pickWindow()
            for await _ in try await watcher.start(saveTo: folder, clock: { clock.read() }) {}
        }
        #expect(files(in: folder).count == 10)
    }

    @Test func picturesAreShrunkBeforeTheyAreStored() async throws {
        defer { cleanUp() }
        let watched = try await watch(ScriptedWindow(pictures: [SampleSlides.slide(0)]), in: folder)
        let path = try #require(watched.saved.first?.imagePath)
        let source = try #require(CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 1_300)
        #expect(image.height == 731)
    }
}
