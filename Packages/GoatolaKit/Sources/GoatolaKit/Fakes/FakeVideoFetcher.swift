/// Has the sample video's captions for every link. YouTube is never asked.
public struct FakeVideoFetcher: VideoFetcher {
    private let error: VideoFetchError?
    private let delay: Duration

    /// Pass an error to see how a screen handles it, or a delay to see it load.
    public init(error: VideoFetchError? = nil, delay: Duration = .zero) {
        self.error = error
        self.delay = delay
    }

    public func video(_ videoID: String) async throws -> FetchedVideo {
        try await Task.sleep(for: delay)
        if let error { throw error }
        let name = Self.name
        return FetchedVideo(
            videoID: videoID, title: name.title, channel: name.channel, lengthMs: SampleVideo.lengthMs, lang: "en",
            passages: SampleVideo.passages)
    }

    public func name(of videoID: String) async -> VideoName? { Self.name }

    private static let name = VideoName(title: "How to answer a product design question", channel: "Example Product School")
}
