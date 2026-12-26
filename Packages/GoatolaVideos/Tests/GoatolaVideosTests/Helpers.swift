import Foundation
import GoatolaKit
import Synchronization

@testable import GoatolaVideos

/// A real transcript, captured by youtube-mcp on December 20, 2026.
struct Fixture: Decodable {
    struct Line: Decodable {
        let text: String
        let offset: Double
        let duration: Double
    }
    struct Details: Decodable {
        let title: String
        let author: String
    }
    let videoId: String
    let videoDetails: Details
    let segments: [Line]
    let quoteSegments: [Line]

    static let real = try! JSONDecoder().decode(Fixture.self, from: data("real-transcript"))

    static func data(_ name: String) -> Data {
        try! Data(contentsOf: Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!)
    }

    /// YouTube encodes the text twice, and the fixture was kept with one layer taken off.
    static func xml(_ lines: [Line]) -> String {
        let rows = lines.map {
            #"<text start="\#($0.offset)" dur="\#($0.duration)">\#($0.text.replacing("&", with: "&amp;"))</text>"#
        }
        return #"<?xml version="1.0" encoding="utf-8" ?><transcript>\#(rows.joined())</transcript>"#
    }
}

/// Stands in for YouTube and remembers what it was asked.
final class FakeYouTube: Sendable {
    typealias Reply = (body: String, status: Int)
    private let replies: Mutex<[String: [Reply]]>
    private let asked = Mutex<[URLRequest]>([])

    static let page = #"<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key"})</script></html>"#
    static let captionsPath = "/api/timedtext"

    /// The last reply for a path is used again when there are more requests.
    init(_ replies: [String: [Reply]]) { self.replies = Mutex(replies) }

    convenience init(page: Reply = (page, 200), player: String, captions: Reply = ("", 200), oembed: Reply = ("", 404)) {
        self.init([
            "/watch": [page], "/youtubei/v1/player": [(player, 200)], Self.captionsPath: [captions], "/oembed": [oembed],
        ])
    }

    var requests: [URLRequest] { asked.withLock { $0 } }

    var fetcher: YouTubeFetcher {
        YouTubeFetcher(
            fetch: { [self] request in
                asked.withLock { $0.append(request) }
                let reply = replies.withLock { replies -> Reply? in
                    guard let path = request.url?.path(), let left = replies[path], let first = left.first else { return nil }
                    if left.count > 1 { replies[path] = Array(left.dropFirst()) }
                    return first
                }
                guard let reply else { throw URLError(.badURL) }
                return (Data(reply.body.utf8), reply.status)
            }, retryDelay: .zero)
    }

    static func player(
        title: String = Fixture.real.videoDetails.title, channel: String = "TED", length: String = "844",
        tracks: [(lang: String, kind: String?)] = [("en", nil)]
    ) -> String {
        let list = tracks.map { track -> [String: Any] in
            var entry = [
                "baseUrl": "https://www.youtube.com/api/timedtext?v=x&lang=\(track.lang)&kind=\(track.kind ?? "")&fmt=srv3",
                "languageCode": track.lang,
            ]
            entry["kind"] = track.kind
            return entry
        }
        return json([
            "playabilityStatus": ["status": "OK"],
            "videoDetails": ["title": title, "author": channel, "lengthSeconds": length],
            "captions": ["playerCaptionsTracklistRenderer": ["captionTracks": list]],
        ])
    }

    static func refusal(_ status: String, _ reason: String? = nil) -> String {
        var playability = ["status": status]
        playability["reason"] = reason
        return json(["playabilityStatus": playability])
    }

    private static func json(_ value: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: value), as: UTF8.self)
    }
}

func words(_ text: String) -> [Substring] { text.split(whereSeparator: \.isWhitespace) }
