import CryptoKit
import Foundation
import GoatolaKit

/// Writes a meeting as plain Markdown that Obsidian can read.
public struct ObsidianExporter: MarkdownExporter {
    private let timeZone: TimeZone

    public init(timeZone: TimeZone = .current) { self.timeZone = timeZone }

    // MARK: File name

    public func fileName(for detail: MeetingDetail) -> String { fileName(for: detail, copy: 1) }

    private func fileName(for detail: MeetingDetail, copy: Int) -> String {
        // Slashes and colons break macOS. The rest break Obsidian links or other systems the vault syncs to.
        let banned = CharacterSet(charactersIn: "\\/:*?\"<>|#^[]").union(.controlCharacters)
        let spaced = detail.meeting.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let kept = String(String.UnicodeScalarView(spaced.unicodeScalars.filter { !banned.contains($0) }))
        var title = kept.split(separator: " ").joined(separator: " ")
        // A file name can hold 255 bytes, and the date, number and ending need some of them.
        while title.utf8.count > 200 { title.removeLast() }
        title = title.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        let untitled = detail.video == nil ? "Meeting" : "Video"
        let ending = copy == 1 ? "" : " \(copy)"
        return "\(day(detail.meeting.startedAt)) \(title.isEmpty ? untitled : title)\(ending).md"
    }

    private func day(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
    }

    private func minute(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return "\(day(date))T\(String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0))"
    }

    // MARK: Contents

    public func markdown(for detail: MeetingDetail, includeTranscript: Bool) -> String {
        var sections = [properties(for: detail)]
        let note = body(for: detail)
        if !note.isEmpty { sections.append(note) }
        if includeTranscript, !detail.segments.isEmpty { sections.append(transcript(detail)) }
        return sections.joined(separator: "\n\n") + "\n"
    }

    private func properties(for detail: MeetingDetail) -> String {
        let meeting = detail.meeting
        var lines = ["---", "title: \(yaml(meeting.title))", "date: \(minute(meeting.startedAt))"]
        if let video = detail.video { lines += ["url: \(yaml(video.url.absoluteString))", "channel: \(yaml(video.channel))"] }
        if let endedAt = meeting.endedAt {
            lines.append("duration: \(max(1, Int((endedAt.timeIntervalSince(meeting.startedAt) / 60).rounded())))")
        }
        if let folder = detail.folder { lines.append("folder: \(yaml(folder.name))") }
        let guests = detail.guests.compactMap { guest -> String? in
            // These characters would end or redirect the link.
            let name = (guest.name ?? "").onOneLine.filter { !"[]|#^".contains($0) }.trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? guest.email.map(quoted) : quoted("[[\(name)]]")
        }
        if !guests.isEmpty { lines += ["guests:"] + guests.map { "  - \($0)" } }
        if let model = detail.notes?.model { lines.append("model: \(yaml(model))") }
        lines += ["goatola_id: \(yaml(meeting.id))", "---"]
        return lines.joined(separator: "\n")
    }

    /// Leaves simple values bare, as in the spec, and quotes anything YAML could misread.
    private func yaml(_ text: String) -> String {
        let isPlain = text.wholeMatch(of: /[\p{L}\p{N}](?:[\p{L}\p{N} ._()'\/-]*[\p{L}\p{N}.)])?/) != nil
        let isNumberOrDate = Double(text) != nil || text.wholeMatch(of: /[\d._-]+|0[ob]\w+/) != nil
        let isWord = ["true", "false", "yes", "no", "on", "off", "null", "y", "n"].contains(text.lowercased())
        return isPlain && !isNumberOrDate && !isWord ? text : quoted(text)
    }

    private func quoted(_ text: String) -> String {
        let clean = text.map { $0.isNewline || $0 == "\t" ? " " : $0 }
        return "\"" + String(clean).replacing("\\", with: "\\\\").replacing("\"", with: "\\\"") + "\""
    }

    private func body(for detail: MeetingDetail) -> String {
        // Without a finished note, the typed lines are still worth saving.
        let blocks =
            detail.notes?.best?.blocks
            ?? (detail.notes?.raw.wordedLines ?? []).map {
                NoteBlock(author: .user, text: $0.text, indent: $0.indent, rawLineID: $0.id)
            }
        let starts = Dictionary(detail.segments.map { ($0.id, $0.startMs) }, uniquingKeysWith: { first, _ in first })
        let authors = Dictionary(blocks.map { ($0.id, $0.author) }, uniquingKeysWith: { first, _ in first })
        var lines: [String] = []
        /// How far in the lines under the current heading start.
        var base = 0
        /// The depth of the last bullet. Markdown can only nest one level at a time.
        var depth = -1
        for block in blocks {
            let text = block.author == .ai ? inert(block.text.onOneLine) : block.text.onOneLine
            if block.kind == .heading {
                if !lines.isEmpty { lines.append("") }
                lines += [String(repeating: "#", count: min(6, max(0, block.indent) + 2)) + " " + capitalized(text), ""]
                (base, depth) = (max(0, block.indent) + 1, -1)
                continue
            }
            var wanted = max(0, block.indent - base)
            if block.author == .ai, let parent = block.extendsBlockID, authors[parent] == .user, depth >= 0 { wanted += 1 }
            depth = min(wanted, depth + 1)
            var line = String(repeating: "  ", count: depth) + "- "
            if block.kind == .nextStep { line += block.isDone ? "[x] " : "[ ] " }
            line += text
            if block.kind == .nextStep {
                if let owner = block.owner { line += " (\(inert(owner.onOneLine)))" }
            } else if block.author == .ai, let start = block.segmentIDs.compactMap({ starts[$0] }).last {
                line += " (\(time(start, in: detail.video)))"
            }
            lines.append(line)
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
    }

    private func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    /// In a video it opens YouTube at that second.
    private func time(_ ms: Int, in video: Video?) -> String {
        video.map { "[\(clock(ms))](\($0.url(atMs: ms).absoluteString))" } ?? clock(ms)
    }

    /// Stops words from a model or a call from becoming links, HTML or pictures that load from the web.
    private func inert(_ text: String) -> String {
        text.replacing("\\", with: "\\\\").replacing("[", with: "\\[").replacing("<", with: "\\<")
    }

    /// The minus sign keeps an Obsidian callout collapsed. Other apps show it as a quote.
    private func transcript(_ detail: MeetingDetail) -> String {
        let lines = detail.segments.map { "> **\($0.speaker(.written))** (\(time($0.startMs, in: detail.video))) \(inert($0.bestText.onOneLine))" }
        return (["> [!quote]- Transcript"] + lines).joined(separator: "\n>\n")
    }

    // MARK: Saving

    /// Goes back to the file this meeting was saved to, so a new title never leaves two copies behind.
    public func save(
        _ detail: MeetingDetail, to folder: URL, includeTranscript: Bool, replaceEdited: Bool
    ) async throws -> ExportResult {
        let new = Data(markdown(for: detail, includeTranscript: includeTranscript).utf8)
        let url = try destination(for: detail, in: folder)
        let path = url.path(percentEncoded: false)
        // An unreadable file throws here instead of being replaced.
        if let current = try contents(of: url), current != new {
            if !replaceEdited, hash(current) != detail.meeting.exportHash { return .editedElsewhere(path: path) }
        }
        try new.write(to: url, options: .atomic)
        return .saved(path: path, hash: hash(new))
    }

    private func destination(for detail: MeetingDetail, in folder: URL) throws -> URL {
        if let saved = detail.meeting.exportPath.map({ URL(filePath: $0) }),
            saved.standardizedFileURL.pathComponents.dropLast() == folder.standardizedFileURL.pathComponents[...],
            try contents(of: saved) != nil
        {
            return saved
        }
        var copy = 1
        while true {
            let url = folder.appending(path: fileName(for: detail, copy: copy))
            // Two meetings can share a day and a title. Never offer to replace a different meeting.
            guard let current = try contents(of: url), let owner = meetingID(in: current),
                owner != detail.meeting.id
            else { return url }
            copy += 1
        }
    }

    private func contents(of url: URL) throws -> Data? {
        do { return try Data(contentsOf: url) } catch CocoaError.fileReadNoSuchFile { return nil }
    }

    /// The `goatola_id` from the properties at the top. Obsidian can add or remove quotes there.
    private func meetingID(in file: Data) -> String? {
        let lines = String(decoding: file, as: UTF8.self).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard lines.first == "---" else { return nil }
        return lines.dropFirst().prefix { $0 != "---" }.first { $0.hasPrefix("goatola_id:") }
            .map { $0.dropFirst("goatola_id:".count).trimmingCharacters(in: CharacterSet(charactersIn: " \"'")) }
    }

    private func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
