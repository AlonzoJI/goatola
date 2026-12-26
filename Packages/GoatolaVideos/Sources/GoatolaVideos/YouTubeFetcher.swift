import Foundation
import GoatolaKit

/// Sends one request. Tests answer it themselves.
typealias Fetch = @Sendable (URLRequest) async throws -> (Data, Int)

/// Reads captions the way YouTube's own apps do. There is no official way, so this can stop working any day.
///
/// The requests come from youtube-transcript-plus. See `THIRD_PARTY.md`.
public struct YouTubeFetcher: VideoFetcher {
    private let fetch: Fetch
    private let limit: Duration
    private let retryDelay: Duration

    public init() { self.init(fetch: Self.session) }

    init(fetch: @escaping Fetch, limit: Duration = .seconds(45), retryDelay: Duration = .seconds(1)) {
        self.fetch = fetch
        self.limit = limit
        self.retryDelay = retryDelay
    }

    /// Carries no cookies and keeps nothing, so YouTube only learns which video was asked for.
    private static let session: Fetch = {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpCookieStorage = nil
        settings.httpShouldSetCookies = false
        settings.httpCookieAcceptPolicy = .never
        settings.urlCredentialStorage = nil
        settings.urlCache = nil
        settings.timeoutIntervalForRequest = 45
        settings.timeoutIntervalForResource = 45
        let session = URLSession(configuration: settings)
        return { request in
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }()

    // MARK: The video

    public func video(_ videoID: String) async throws -> FetchedVideo {
        try await withThrowingTaskGroup(of: FetchedVideo.self) { group in
            group.addTask { try await read(videoID) }
            group.addTask { [limit] in
                try await Task.sleep(for: limit)
                throw VideoFetchError.tooSlow
            }
            defer { group.cancelAll() }
            guard let video = try await group.next() else { throw VideoFetchError.unreadable }
            return video
        }
    }

    private func read(_ videoID: String) async throws -> FetchedVideo {
        let player = try await player(videoID, key: try await key(videoID))
        if let problem = player.problem { throw problem }
        guard let track = Self.track(in: player.tracks) else { throw VideoFetchError.captionsOff }
        let lines = Self.lines(in: try await text(at: Self.address(of: track)))
        guard !lines.isEmpty else { throw VideoFetchError.noCaptions }

        var title = player.videoDetails?.title?.trimmed ?? ""
        var channel = player.videoDetails?.author?.trimmed ?? ""
        if title.isEmpty || channel.isEmpty {
            let name = await name(of: videoID) ?? .unknown(videoID)
            if title.isEmpty { title = name.title }
            if channel.isEmpty { channel = name.channel }
        }
        let lengthMs = (player.videoDetails?.lengthSeconds.flatMap { Int($0) } ?? 0) * 1_000
        return FetchedVideo(
            videoID: videoID, title: title, channel: channel,
            lengthMs: max(lengthMs, lines.map(\.endMs).max() ?? 0), lang: track.languageCode,
            passages: Passages.join(lines))
    }

    /// The page holds the key that the next request needs.
    private func key(_ videoID: String) async throws -> String {
        let page = try await text(at: Self.url("https://www.youtube.com/watch", ["v": videoID]))
        guard
            let match = page.firstMatch(of: /"INNERTUBE_API_KEY":"([^"]+)"/)
                ?? page.firstMatch(of: /INNERTUBE_API_KEY\\":\\"([^\\"]+)\\"/)
        else { throw VideoFetchError.unreadable }
        return String(match.output.1)
    }

    private func player(_ videoID: String, key: String) async throws -> Player {
        var request = Self.request(try Self.url("https://www.youtube.com/youtubei/v1/player", ["key": key]))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "context": ["client": ["clientName": "ANDROID", "clientVersion": "20.10.38"]], "videoId": videoID,
        ])
        guard let player = try? JSONDecoder().decode(Player.self, from: try await send(request)) else {
            throw VideoFetchError.unreadable
        }
        return player
    }

    /// Uses YouTube's public address for embedding. A missing title never costs Jared the transcript.
    public func name(of videoID: String) async -> VideoName? {
        struct Reply: Decodable {
            let title: String
            let author_name: String
        }
        guard
            let url = try? Self.url(
                "https://www.youtube.com/oembed",
                ["url": "https://www.youtube.com/watch?v=\(videoID)", "format": "json"])
        else { return nil }
        var request = Self.request(url)
        request.timeoutInterval = 10
        guard let (data, status) = try? await fetch(request), status == 200,
            let reply = try? JSONDecoder().decode(Reply.self, from: data)
        else { return nil }
        let name = VideoName(title: reply.title.trimmed, channel: reply.author_name.trimmed)
        return name.title.isEmpty || name.channel.isEmpty ? nil : name
    }

    // MARK: Captions

    /// English, then English from one country, then whatever comes first. Written captions beat automatic ones.
    static func track(in tracks: [Track]) -> Track? {
        func best(_ matches: (String) -> Bool) -> Track? {
            let found = tracks.filter { matches($0.languageCode?.lowercased() ?? "") }
            return found.first { $0.kind != "asr" } ?? found.first
        }
        return best { $0 == "en" } ?? best { $0.hasPrefix("en-") } ?? tracks.first { $0.languageCode?.isEmpty == false }
            ?? tracks.first
    }

    /// The address comes from YouTube's answer, so check that it still leads to YouTube.
    static func address(of track: Track) throws -> URL {
        guard let text = track.baseUrl ?? track.url,
            let url = URL(string: text.replacing(/&fmt=[^&]+/, with: "")), url.scheme == "https",
            let host = url.host()?.lowercased(), host == "youtube.com" || host.hasSuffix(".youtube.com")
        else { throw VideoFetchError.unreadable }
        return url
    }

    static func lines(in xml: String) -> [CaptionLine] {
        xml.matches(of: /<text start="([^"]*)"(?: dur="([^"]*)")?[^>]*>([^<]*)<\/text>/).compactMap { match in
            guard let start = Double(match.output.1), start.isFinite, (0..<1_000_000).contains(start) else { return nil }
            let length = match.output.2.flatMap { Double($0) }.map { min(max($0, 0), 1_000_000) } ?? 0
            let text = CaptionText.clean(String(match.output.3))
            guard !text.isEmpty else { return nil }
            return CaptionLine(
                startMs: Int((start * 1_000).rounded()), endMs: Int(((start + length) * 1_000).rounded()), text: text)
        }
    }

    // MARK: Requests

    private func text(at url: URL) async throws -> String {
        String(decoding: try await send(Self.request(url)), as: UTF8.self)
    }

    /// Tries twice more when YouTube is busy, waiting longer each time.
    private func send(_ request: URLRequest) async throws -> Data {
        for attempt in 0... {
            let (data, status) = try await answer(to: request)
            if data.range(of: Data(#"class="g-recaptcha""#.utf8)) != nil { throw VideoFetchError.botCheck }
            switch status {
            case 200..<300: return data
            case 429, 500..<600:
                guard attempt < 2 else { throw status == 429 ? VideoFetchError.rateLimited : .unreadable }
                try await Task.sleep(for: retryDelay * (1 << attempt))
            default: throw VideoFetchError.unavailable(reason: nil)
            }
        }
        throw VideoFetchError.unreadable
    }

    private func answer(to request: URLRequest) async throws -> (Data, Int) {
        do { return try await fetch(request) } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw VideoFetchError.tooSlow
            default: throw VideoFetchError.offline
            }
        }
    }

    private static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        request.setValue(browser, forHTTPHeaderField: "User-Agent")
        // Without this macOS would send the languages this Mac is set to.
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        return request
    }

    private static let browser =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    private static func url(_ address: String, _ query: KeyValuePairs<String, String>) throws -> URL {
        guard let url = URL(string: address) else { throw VideoFetchError.unreadable }
        return url.appending(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) })
    }
}

extension YouTubeFetcher {
    struct Track: Decodable {
        var baseUrl: String?
        var url: String?
        var languageCode: String?
        /// `asr` when a machine wrote the captions.
        var kind: String?
    }

    /// The parts of YouTube's answer that matter here.
    struct Player: Decodable {
        struct Playability: Decodable {
            let status: String?
            let reason: String?
        }
        struct Details: Decodable {
            let title: String?
            let author: String?
            let lengthSeconds: String?
        }
        struct Captions: Decodable {
            struct List: Decodable { let captionTracks: [Track]? }
            let playerCaptionsTracklistRenderer: List?
        }
        let playabilityStatus: Playability?
        let videoDetails: Details?
        let captions: Captions?

        var tracks: [Track] { captions?.playerCaptionsTracklistRenderer?.captionTracks ?? [] }

        /// Nil when there are captions to read, or when the video plays and simply has none.
        var problem: VideoFetchError? {
            guard tracks.isEmpty, let status = playabilityStatus?.status else { return tracks.isEmpty ? .noCaptions : nil }
            let reason = playabilityStatus?.reason?.trimmed ?? ""
            if status == "OK" { return .captionsOff }
            if reason.localizedCaseInsensitiveContains("private") { return .isPrivate }
            if status == "LOGIN_REQUIRED", reason.firstMatch(of: /\bbot\b/.ignoresCase()) != nil { return .botCheck }
            return .unavailable(reason: reason.isEmpty ? nil : reason)
        }
    }
}

extension String {
    fileprivate var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
