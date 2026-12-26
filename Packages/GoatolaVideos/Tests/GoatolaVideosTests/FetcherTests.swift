import Foundation
import GoatolaKit
import Testing

@testable import GoatolaVideos

@Suite struct FetcherTests {
    private let id = Fixture.real.videoId
    private let captions = (Fixture.xml(Fixture.real.segments), 200)

    private func problem(_ youTube: FakeYouTube) async -> VideoFetchError? {
        do { _ = try await youTube.fetcher.video(id) } catch { return error as? VideoFetchError }
        return nil
    }

    @Test func readsARealVideo() async throws {
        let youTube = FakeYouTube(player: FakeYouTube.player(), captions: captions)
        let video = try await youTube.fetcher.video(id)
        #expect(video.title == "Inside the Mind of a Master Procrastinator | Tim Urban | TED")
        #expect(video.channel == "TED" && video.lang == "en" && video.lengthMs == 844_000)
        #expect(video.passages.first?.text.hasPrefix("So in college, I was a government major, which means") == true)
        #expect(video.passages.map(\.text).joined(separator: " ").contains("a paper you're supposed to spend a year on."))
    }

    @Test func youTubeLearnsOnlyWhichVideo() async throws {
        let youTube = FakeYouTube(player: FakeYouTube.player(), captions: captions)
        _ = try await youTube.fetcher.video(id)
        let requests = youTube.requests
        #expect(requests.map { $0.url?.path() } == ["/watch", "/youtubei/v1/player", "/api/timedtext"])
        #expect(requests[0].url?.query() == "v=\(id)")
        #expect(requests[1].url?.query() == "key=test-key")
        #expect(requests[2].url?.query()?.contains("fmt=") == false)
        let body = try JSONSerialization.jsonObject(with: try #require(requests[1].httpBody)) as? NSDictionary
        #expect(body == ["context": ["client": ["clientName": "ANDROID", "clientVersion": "20.10.38"]], "videoId": id])
        for request in requests {
            #expect(request.url?.host() == "www.youtube.com" && request.url?.scheme == "https")
            #expect(!request.httpShouldHandleCookies)
            let headers = Set((request.allHTTPHeaderFields ?? [:]).keys)
            #expect(headers.isSubset(of: ["User-Agent", "Accept-Language", "Content-Type"]))
            #expect(request.value(forHTTPHeaderField: "Accept-Language") == "en")
        }
    }

    @Test(arguments: [
        (["ar", "en", "fr"], "en"), (["ar", "EN-us", "en-GB"], "EN-us"), (["es", "fr"], "es"), (["", "fr"], "fr"),
    ])
    func picksEnglishThenRegionalEnglishThenTheFirst(langs: [String], expected: String) {
        #expect(YouTubeFetcher.track(in: langs.map { .init(languageCode: $0) })?.languageCode == expected)
    }

    @Test func writtenCaptionsBeatAutomaticOnes() {
        let tracks: [YouTubeFetcher.Track] = [
            .init(baseUrl: "a", languageCode: "en", kind: "asr"), .init(baseUrl: "b", languageCode: "en"),
        ]
        #expect(YouTubeFetcher.track(in: tracks)?.baseUrl == "b")
        #expect(YouTubeFetcher.track(in: [tracks[0]])?.baseUrl == "a")
        #expect(YouTubeFetcher.track(in: []) == nil)
    }

    @Test func tellsEachRefusalApart() async {
        #expect(await problem(FakeYouTube(player: FakeYouTube.refusal("LOGIN_REQUIRED", "Sign in to confirm you\u{2019}re not a bot"))) == .botCheck)
        #expect(await problem(FakeYouTube(player: FakeYouTube.refusal("LOGIN_REQUIRED", "This is a private video. Please sign in."))) == .isPrivate)
        #expect(await problem(FakeYouTube(player: FakeYouTube.refusal("ERROR", "This video is unavailable"))) == .unavailable(reason: "This video is unavailable"))
        #expect(await problem(FakeYouTube(player: FakeYouTube.refusal("OK"))) == .captionsOff)
        #expect(await problem(FakeYouTube(player: "{}")) == .noCaptions)
        #expect(await problem(FakeYouTube(player: FakeYouTube.player(), captions: ("", 200))) == .noCaptions)
        #expect(await problem(FakeYouTube(player: FakeYouTube.player(), captions: ("", 429))) == .rateLimited)
        #expect(await problem(FakeYouTube(page: ("", 429), player: "{}")) == .rateLimited)
        #expect(await problem(FakeYouTube(page: (#"<div class="g-recaptcha">"#, 200), player: "{}")) == .botCheck)
        #expect(await problem(FakeYouTube(page: (#"<div class="g-recaptcha">"#, 429), player: "{}")) == .botCheck)
        #expect(await problem(FakeYouTube(page: ("<html>", 200), player: "{}")) == .unreadable)
        #expect(await problem(FakeYouTube(player: "not json")) == .unreadable)
        #expect(await problem(FakeYouTube([:])) == .offline)
    }

    @Test func everyProblemHasItsOwnPlainMessage() {
        let all: [VideoFetchError] = [
            .notALink, .isPrivate, .unavailable(reason: nil), .captionsOff, .noCaptions, .rateLimited, .botCheck, .tooSlow,
            .offline, .unreadable, .noTimes,
        ]
        #expect(Set(all.map(\.message)).count == all.count)
        #expect(all.allSatisfy { !$0.message.contains("\u{2014}") })
    }

    @Test func triesAgainWhenYouTubeIsBusy() async throws {
        let youTube = FakeYouTube([
            "/watch": [("", 503), (FakeYouTube.page, 200)], "/youtubei/v1/player": [(FakeYouTube.player(), 200)],
            "/api/timedtext": [("", 429), ("", 429), captions],
        ])
        #expect(try await youTube.fetcher.video(id).title.isEmpty == false)
        #expect(youTube.requests.count == 6)
    }

    @Test func givesUpAtTheLimit() async {
        let slow = YouTubeFetcher(fetch: { _ in try await Task.sleep(for: .seconds(60)); return (Data(), 200) }, limit: .milliseconds(20))
        await #expect(throws: VideoFetchError.tooSlow) { try await slow.video(id) }
    }

    @Test(arguments: ["https://evil.example/api", "http://www.youtube.com/api", "https://youtube.com.evil.example/", "file:///etc/hosts"])
    func neverFollowsCaptionsAwayFromYouTube(address: String) {
        #expect(throws: VideoFetchError.unreadable) { try YouTubeFetcher.address(of: .init(baseUrl: address)) }
    }

    @Test func aMissingTitleComesFromTheEmbedAddressAndNeverCostsTheTranscript() async throws {
        let oembed = String(decoding: Fixture.data("oembed"), as: UTF8.self)
        let named = FakeYouTube(player: FakeYouTube.player(title: " ", channel: ""), captions: captions, oembed: (oembed, 200))
        #expect(try await named.fetcher.video(id).title == Fixture.real.videoDetails.title)
        #expect(await named.fetcher.name(of: id)?.channel == "TED")
        let unnamed = FakeYouTube(player: FakeYouTube.player(title: "", channel: "Kept"), captions: captions)
        let video = try await unnamed.fetcher.video(id)
        #expect(video.title.contains(id) && video.channel == "Kept")
        for body in ["<html>", #"{"author_name":"TED"}"#, #"{"title":" ","author_name":"TED"}"#] {
            #expect(await FakeYouTube(player: "{}", oembed: (body, 200)).fetcher.name(of: id) == nil)
        }
    }

    @Test func aMissingLengthComesFromTheCaptions() async throws {
        let youTube = FakeYouTube(player: FakeYouTube.player(length: "0"), captions: captions)
        let video = try await youTube.fetcher.video(id)
        #expect(video.lengthMs == video.passages.last?.endMs)
    }
}
