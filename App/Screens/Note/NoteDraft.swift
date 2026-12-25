import GoatolaKit
import GoatolaLook
import Observation

/// The finished note as it stands on screen. Edits are saved beside what the model wrote, never over it.
@MainActor @Observable
final class NoteDraft {
    private(set) var note: NoteDocument?
    private(set) var isEditing = false
    private(set) var isUnsaved = false
    private(set) var couldNotSave = false

    /// What the library has, so opening the editor and closing it again saves nothing.
    private var saved: NoteDocument?
    private var saving: Task<Void, Never>?
    private let save: @Sendable (NoteDocument) async throws -> Void

    init(save: @escaping @Sendable (NoteDocument) async throws -> Void) { self.save = save }

    /// Takes a new version from the library, unless there are edits here it does not have yet.
    func show(_ latest: NoteDocument?) {
        guard !isEditing, !isUnsaved else { return }
        saved = latest
        note = latest
    }

    func startEditing() { isEditing = note != nil }

    /// Returns true when every edit is in the library.
    @discardableResult
    func finishEditing() async -> Bool {
        isEditing = false
        if let note { self.note = note.tidied }
        return await saveNow()
    }

    func change(_ body: (inout NoteDocument) -> Void) {
        guard var note else { return }
        body(&note)
        guard note != self.note else { return }
        self.note = note
        isUnsaved = true
        saveSoon()
    }

    func setText(_ text: String, of blockID: String) {
        change { note in
            guard let index = note.blocks.firstIndex(where: { $0.id == blockID }) else { return }
            note.blocks[index].text = text
        }
    }

    func setDone(_ isDone: Bool, _ blockID: String) {
        change { note in
            guard let index = note.blocks.firstIndex(where: { $0.id == blockID }) else { return }
            note.blocks[index].isDone = isDone
        }
    }

    /// Adds an empty line under the one this block is on and returns its ID.
    func addLine(after blockID: String) -> String? {
        guard let note, let line = NoteLineContent.line(with: blockID, in: note),
            let last = note.blocks.lastIndex(where: { line.contains($0.id) }),
            let block = note.blocks.first(where: { $0.id == blockID })
        else { return nil }
        let next = note.blocks.dropFirst(last + 1).first
        // Under a heading, a new line sits where the lines below it already are.
        let below = block.kind == .heading && next?.kind != .heading ? next : nil
        let new = NoteBlock(
            author: .user, kind: below?.kind ?? (block.kind == .nextStep ? .nextStep : .line), text: "",
            indent: max(block.indent, below?.indent ?? block.indent))
        change { $0.blocks.insert(new, at: last + 1) }
        return new.id
    }

    // MARK: Saving

    private func saveSoon() {
        guard saving == nil else { return }
        saving = Task {
            while isUnsaved {
                try? await Task.sleep(for: .milliseconds(500))
                if await !saveNow() { try? await Task.sleep(for: .seconds(2)) }
            }
            saving = nil
        }
    }

    @discardableResult
    func saveNow() async -> Bool {
        guard isUnsaved, let current = note else { return true }
        let tidied = current.tidied
        do {
            if tidied != saved { try await save(tidied) }
            saved = tidied
            isUnsaved = note != current
            couldNotSave = false
            return !isUnsaved
        } catch {
            couldNotSave = true
            return false
        }
    }
}

extension NoteDocument {
    /// Without the lines that were emptied. A gray line whose own line is gone stands alone.
    var tidied: NoteDocument {
        var note = self
        note.summary = summary.onOneLine
        note.blocks = blocks.compactMap { block in
            var block = block
            block.text = block.text.onOneLine
            return block.text.allSatisfy(\.isWhitespace) ? nil : block
        }
        let kept = Set(note.blocks.map(\.id))
        for index in note.blocks.indices {
            if let parent = note.blocks[index].extendsBlockID, !kept.contains(parent) {
                note.blocks[index].extendsBlockID = nil
            }
        }
        return note
    }
}

extension String {
    /// Pasted text can carry line breaks, which a single line of a note cannot hold.
    fileprivate var onOneLine: String {
        contains(where: \.isNewline) ? split(whereSeparator: \.isNewline).joined(separator: " ") : self
    }
}

extension NoteLineContent {
    /// The IDs of every block on the same line as this one.
    fileprivate static func line(with blockID: String, in note: NoteDocument) -> Set<String>? {
        lines(in: note).lazy.map { Set(([$0.typed].compactMap(\.self) + $0.added).map(\.id)) }
            .first { $0.contains(blockID) }
    }
}
