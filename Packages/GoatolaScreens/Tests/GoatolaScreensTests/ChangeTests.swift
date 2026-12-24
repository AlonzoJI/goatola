import CoreGraphics
import Foundation
import SampleSlides
import Testing

@testable import GoatolaScreens

struct ChangeTests {
    @Test func aSlideThatStaysUpIsSavedOnce() async throws {
        let watched = try await watch(held(SampleSlides.slide(0), for: 8))
        #expect(watched.saved.count == 1)
        #expect(watched.saved.first?.text?.contains("Coffee") == true)
    }

    @Test func eachNewSlideIsSaved() async throws {
        let watched = try await watch((0..<5).flatMap { held(SampleSlides.slide($0), for: 3) })
        #expect(watched.saved.count == 5)
        #expect(watched.dropped.isEmpty)
    }

    @Test func goingBackToASlideSavesNothing() async throws {
        let watched = try await watch([0, 1, 0, 1, 0].flatMap { held(SampleSlides.slide($0), for: 3) })
        #expect(watched.saved.count == 2)
    }

    @Test func aBlinkingCursorAndATickingClockAreNotChanges() async throws {
        let pages = (0..<150).map { look in
            let seconds = look * 3
            let time = String(format: "%d:%02d:%02d", 9 + seconds / 3_600, seconds / 60 % 60, seconds % 60)
            return SampleSlides.clockPage(time: time, cursor: look.isMultiple(of: 2))
        }
        #expect(try await watch(pages).saved.count == 1)
    }

    @Test func aClockThatOnlyShowsMinutesIsNotAChange() async throws {
        let pages = (0..<6).flatMap { held(SampleSlides.clockPage(time: "\(7 + $0):\(58 - $0 * 9)"), for: 10) }
        #expect(try await watch(pages).saved.count == 1)
    }

    @Test func aPlayingVideoIsNotAChange() async throws {
        #expect(try await watch((0..<40).map { SampleSlides.videoPage(frame: $0) }).saved.count == 1)
    }

    @Test func aNewSlideBesideAPlayingVideoIsSaved() async throws {
        let pages = (0..<40).map { SampleSlides.videoPage(frame: $0, slide: $0 < 20 ? 0 : 1) }
        let watched = try await watch(pages)
        #expect(watched.saved.count == 2)
        #expect(watched.saved.last?.text?.contains("Bicycles") == true)
    }

    @Test func scrollingALittleSavesNothing() async throws {
        let pages = [0, 60, 120, 60, 0].flatMap { held(SampleSlides.scrollingPage(offset: $0), for: 3) }
        #expect(try await watch(pages).saved.count == 1)
    }

    @Test func aMovingPageIsSavedOnlyOnceItStops() async throws {
        let moving = (1..<20).map { SampleSlides.scrollingPage(offset: CGFloat($0) * 95) }
        let watched = try await watch(
            held(SampleSlides.scrollingPage(offset: 0), for: 3) + moving
                + held(SampleSlides.scrollingPage(offset: 1_900), for: 8))
        #expect(watched.saved.count == 2)
        #expect(watched.saved.last?.text?.contains("section 34") == true)
    }

    @Test func aDesignThatChangesUnderTheSameWordsIsSaved() async throws {
        let watched = try await watch((0..<3).flatMap { held(SampleSlides.design($0), for: 3) })
        #expect(watched.saved.count == 3)
    }

    @Test func anEmptyWindowIsNotSaved() async throws {
        let watched = try await watch(held(SampleSlides.blank(), for: 4) + held(SampleSlides.slide(2), for: 3))
        #expect(watched.saved.count == 1)
        #expect(watched.saved.first?.text?.contains("Lighthouses") == true)
    }

    @Test func clockTimesAreNotWords() {
        let line = ScreenText.Line(text: "Tue 10:42:07 AM", box: CGRect(x: 0.9, y: 0, width: 0.1, height: 0.02))
        let text = ScreenText(lines: [line])
        #expect(text.words == ["tue"])
        #expect(text.clocks.share > 0)
        #expect(text.joined == "Tue 10:42:07 AM")
    }
}
