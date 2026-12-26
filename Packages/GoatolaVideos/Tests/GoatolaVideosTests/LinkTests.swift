import Testing

@testable import GoatolaVideos

@Suite struct LinkTests {
    private static let id = "arj7oStGLkU"

    @Test(arguments: [
        id, "  \(id)\n", "https://www.youtube.com/watch?v=\(id)", "http://www.youtube.com/watch?v=\(id)",
        "https://youtube.com/watch?v=\(id)", "www.youtube.com/watch?v=\(id)", "youtube.com/watch?v=\(id)",
        "https://m.youtube.com/watch?v=\(id)", "https://music.youtube.com/watch?v=\(id)&feature=share",
        "https://www.youtube.com/watch?v=\(id)&t=42s", "https://www.youtube.com/watch?v=\(id)&list=PL1234567890&index=3",
        "https://www.youtube.com/watch?feature=shared&v=\(id)", "https://www.youtube.com/watch?v=\(id)#t=1m",
        "https://youtu.be/\(id)", "youtu.be/\(id)", "https://youtu.be/\(id)?si=AbCdEfGh12345&t=30",
        "https://www.youtube.com/shorts/\(id)", "https://youtube.com/shorts/\(id)?si=xyz",
        "https://www.youtube.com/embed/\(id)", "https://www.youtube.com/embed/\(id)?start=10",
        "https://www.youtube-nocookie.com/embed/\(id)", "https://www.youtube.com/live/\(id)?si=xyz",
        "https://www.youtube.com/v/\(id)", "HTTPS://WWW.YOUTUBE.COM/watch?v=\(id)",
    ])
    func readsTheID(from link: String) { #expect(VideoLink.videoID(in: link) == Self.id) }

    @Test(arguments: [
        "", "   ", "not a video", "arj7oStGLk", "arj7oStGLkU1", "arj7oStGLk!", "https://www.youtube.com/",
        "https://www.youtube.com/watch", "https://www.youtube.com/watch?v=short", "https://www.youtube.com/watch?v=\(id)x",
        "https://www.youtube.com/playlist?list=\(id)", "https://www.youtube.com/@TED", "https://vimeo.com/\(id)",
        "https://example.com/watch?v=\(id)", "https://youtube.com.evil.example/watch?v=\(id)",
        "https://youtube.com@evil.example/watch?v=\(id)", "ftp://www.youtube.com/watch?v=\(id)",
        "javascript:alert(1)//\(id)",
    ])
    func refusesAnythingElse(text: String) { #expect(VideoLink.videoID(in: text) == nil) }

    @Test(arguments: ["a_b-C1d2E3f", "-_b-C1d2E3f"])
    func takesUnderscoresAndHyphens(id: String) {
        #expect(VideoLink.videoID(in: id) == id)
        #expect(VideoLink.videoID(in: "https://youtu.be/\(id)") == id)
    }

    @Test func oneCopiedWordIsNotALink() {
        for word in ["performance", "Interviewer", "arj7oStGLkU"] { #expect(!VideoLink.isLink(word)) }
        for link in ["https://youtu.be/arj7oStGLkU", "youtube.com/watch?v=arj7oStGLkU"] { #expect(VideoLink.isLink(link)) }
        #expect(!VideoLink.isLink("https://vimeo.com/12345678901"))
    }
}
