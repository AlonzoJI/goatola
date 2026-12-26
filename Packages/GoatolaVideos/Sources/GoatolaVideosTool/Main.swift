import Foundation
import GoatolaKit
import GoatolaVideos

/// Prints what Goatola can read from one YouTube link: `swift run --package-path Packages/GoatolaVideos goatola-video <link>`
@main
struct Main {
    static func main() async {
        guard CommandLine.arguments.count == 2 else { return fail("Give one YouTube link.") }
        guard let id = VideoLink.videoID(in: CommandLine.arguments[1]) else { return fail(VideoFetchError.notALink.message) }
        do {
            let video = try await YouTubeFetcher().video(id)
            print("Title: \(video.title)")
            print("Channel: \(video.channel)")
            print("Length: \(Duration.milliseconds(video.lengthMs).formatted(.time(pattern: .hourMinuteSecond)))")
            print("Language: \(video.lang ?? "not given")")
            print("Passages: \(video.passages.count)")
            print(video.passages.map(\.text).joined(separator: " ").prefix(200))
        } catch {
            fail((error as? VideoFetchError)?.message ?? error.localizedDescription)
        }
    }

    private static func fail(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}
