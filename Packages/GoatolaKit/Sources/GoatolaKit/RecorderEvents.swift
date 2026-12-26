import Foundation

public enum RecorderErrorCode: String, Codable, Sendable, CaseIterable {
    /// The system track hears exact silence during the setup test, so permission is missing.
    case systemAudioSilent = "system_audio_silent"
    case micDenied = "mic_denied"
    /// One track failed and is being retried. The next level event for that track means it came back.
    case trackLost = "track_lost"
    case diskFull = "disk_full"
    /// A piece of audio could not be saved, for a reason other than a full disk.
    case saveFailed = "save_failed"
    case modelUnavailable = "model_unavailable"
}

/// Words from one track. A track has at most one draft, and the next segment for that track replaces it.
/// A draft with empty text means the last draft was not speech, so clear it.
public struct HeardSegment: Codable, Sendable, Hashable {
    public var source: AudioSource
    public var startMs: Int
    public var endMs: Int
    public var text: String
    public var isFinal: Bool
    public var rms: Double?

    public init(source: AudioSource, startMs: Int, endMs: Int, text: String, isFinal: Bool, rms: Double? = nil) {
        self.source = source
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
        self.isFinal = isFinal
        self.rms = rms
    }

    /// A caption from a video. Everything in a video is on the system track, and nobody measured how loud it was.
    public init(caption: CaptionLine) {
        self.init(source: .system, startMs: caption.startMs, endMs: caption.endMs, text: caption.text, isFinal: true)
    }

    enum CodingKeys: String, CodingKey {
        case source, startMs, endMs, text, rms
        case isFinal = "final"
    }
}

/// Encodes to one JSON object in the format shown in the spec.
public enum RecorderEvent: Sendable, Hashable {
    case level(source: AudioSource, rms: Double)
    case segment(HeardSegment)
    case error(RecorderErrorCode, source: AudioSource? = nil)
}

extension RecorderEvent: Codable {
    private enum Kind: String, Codable {
        case level, segment, error
    }

    private enum CodingKeys: String, CodingKey {
        case type, source, rms, code
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .level:
            self = .level(
                source: try container.decode(AudioSource.self, forKey: .source),
                rms: try container.decode(Double.self, forKey: .rms))
        case .segment:
            self = .segment(try HeardSegment(from: decoder))
        case .error:
            self = .error(
                try container.decode(RecorderErrorCode.self, forKey: .code),
                source: try container.decodeIfPresent(AudioSource.self, forKey: .source))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .level(let source, let rms):
            try container.encode(Kind.level, forKey: .type)
            try container.encode(source, forKey: .source)
            try container.encode(rms, forKey: .rms)
        case .segment(let heard):
            try container.encode(Kind.segment, forKey: .type)
            try heard.encode(to: encoder)
        case .error(let code, let source):
            try container.encode(Kind.error, forKey: .type)
            try container.encode(code, forKey: .code)
            try container.encodeIfPresent(source, forKey: .source)
        }
    }
}
