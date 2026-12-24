import Foundation

public enum AudioSource: String, Codable, Sendable, CaseIterable {
    /// Me
    case mic
    /// Them
    case system
}

public struct Segment: Codable, Sendable, Hashable, Identifiable {
    public var id: Int64
    public var meetingID: String
    public var source: AudioSource
    public var startMs: Int
    public var endMs: Int
    /// The words as first heard. Never changed by a correction.
    public var text: String
    public var correctedText: String?
    /// Loudness from 0 to 1.
    public var rms: Double?

    public var bestText: String { correctedText ?? text }

    public init(
        id: Int64, meetingID: String, source: AudioSource, startMs: Int, endMs: Int,
        text: String, correctedText: String? = nil, rms: Double? = nil
    ) {
        self.id = id
        self.meetingID = meetingID
        self.source = source
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
        self.correctedText = correctedText
        self.rms = rms
    }
}

/// One entry in the personal word list.
public struct WordFix: Codable, Sendable, Hashable, Identifiable {
    public var heard: String
    public var correct: String

    public var id: String { heard }

    public init(heard: String, correct: String) {
        self.heard = heard
        self.correct = correct
    }
}

/// A saved picture of the watched window. The text outlives the picture.
public struct Screen: Codable, Sendable, Hashable, Identifiable {
    public var id: Int64
    public var meetingID: String
    public var atMs: Int
    public var imagePath: String?
    public var text: String?

    public init(id: Int64, meetingID: String, atMs: Int, imagePath: String? = nil, text: String? = nil) {
        self.id = id
        self.meetingID = meetingID
        self.atMs = atMs
        self.imagePath = imagePath
        self.text = text
    }
}
