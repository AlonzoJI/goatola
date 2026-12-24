import CryptoKit
import Foundation
import Synchronization

public struct FakeNoteWriter: NoteWriter {
    public let provider: ModelProvider
    private let error: NoteWriterError?

    /// Pass an error to see how a screen handles a failed request.
    public init(provider: ModelProvider = .openAI, error: NoteWriterError? = nil) {
        self.provider = provider
        self.error = error
    }

    public func models() async throws -> [ModelInfo] {
        if let error { throw error }
        return [ModelInfo(id: "gpt-6.2-sol", name: "6.2 Sol"), ModelInfo(id: "gpt-6-luna", name: "6 Luna")]
    }

    /// Returns the sample note for the sample's notes. Otherwise keeps each typed line and adds one cited line.
    public func write(_ request: NoteRequest, model: String) async throws -> NoteDocument {
        if let error { throw error }
        if request.raw == Sample.rawNotes, request.segments.count == Sample.meeting.segments.count {
            return Sample.note
        }
        let lines = request.raw.lines
        var blocks = lines.enumerated().map { index, line in
            let hasLinesUnderIt = index + 1 < lines.count && lines[index + 1].indent > line.indent
            return NoteBlock(
                id: "user-\(line.id)", author: .user, kind: hasLinesUnderIt ? .heading : .line,
                text: line.text, indent: line.indent, rawLineID: line.id)
        }
        if let first = request.segments.first {
            blocks.append(NoteBlock(id: "ai-1", author: .ai, text: first.bestText, segmentIDs: [first.id]))
        }
        return NoteDocument(summary: "A short summary of the meeting.", blocks: blocks)
    }
}

/// Keeps files in memory. The real format is in the spec and belongs to GoatolaNotes.
public final class FakeMarkdownExporter: MarkdownExporter {
    private let files = Mutex<[String: String]>([:])

    public init() {}

    public func contents(of path: String) -> String? { files.withLock { $0[path] } }

    /// Acts like an edit made in Obsidian.
    public func editElsewhere(_ path: String, to text: String) { files.withLock { $0[path] = text } }

    public func fileName(for detail: MeetingDetail) -> String {
        let day = detail.meeting.startedAt.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        return "\(day) \(detail.meeting.title.replacing("/", with: "")).md"
    }

    public func markdown(for detail: MeetingDetail, includeTranscript: Bool) -> String {
        var lines = ["# \(detail.meeting.title)", ""]
        for block in detail.notes?.best?.blocks ?? [] {
            switch block.kind {
            case .heading: lines.append("## \(block.text)")
            case .line: lines.append(block.author == .user ? "- \(block.text)" : "  - \(block.text)")
            case .nextStep: lines.append("- [\(block.isDone ? "x" : " ")] \(block.text)")
            }
        }
        if includeTranscript { lines += [""] + detail.segments.map(\.bestText) }
        return lines.joined(separator: "\n") + "\n"
    }

    public func save(
        _ detail: MeetingDetail, to folder: URL, includeTranscript: Bool, replaceEdited: Bool
    ) async throws -> ExportResult {
        let path = folder.appending(path: fileName(for: detail)).path(percentEncoded: false)
        let text = markdown(for: detail, includeTranscript: includeTranscript)
        return files.withLock { files in
            if let current = files[path], hash(current) != detail.meeting.exportHash, !replaceEdited {
                return .editedElsewhere(path: path)
            }
            files[path] = text
            return .saved(path: path, hash: hash(text))
        }
    }

    private func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

public final class FakeKeyStore: KeyStore {
    private let keys: Mutex<[ModelProvider: String]>

    public init(keys: [ModelProvider: String] = [:]) { self.keys = Mutex(keys) }

    public func key(for provider: ModelProvider) -> String? { keys.withLock { $0[provider] } }
    public func setKey(_ key: String, for provider: ModelProvider) { keys.withLock { $0[provider] = key } }
    public func removeKey(for provider: ModelProvider) { keys.withLock { $0[provider] = nil } }
}
