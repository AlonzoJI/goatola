import GoatolaKit

extension TemplateVersion {
    /// One plain line about what this version changed, for the list of earlier versions.
    public func whatChanged(since older: TemplateVersion?) -> String {
        guard let older else { return "The first version" }
        let before = Dictionary(older.sections.map { ($0.id, $0) }) { first, _ in first }
        let after = Dictionary(sections.map { ($0.id, $0) }) { first, _ in first }
        var changes: [String] = []
        let added = sections.filter { before[$0.id] == nil }.map(\.title.insideASentence)
        let dropped = older.sections.filter { after[$0.id] == nil }.map(\.title.insideASentence)
        if !added.isEmpty { changes.append("added \(added.inASentence)") }
        if !dropped.isEmpty { changes.append("dropped \(dropped.inASentence)") }
        let edited = sections.filter { section in before[section.id].map { $0 != section } ?? false }
        if !edited.isEmpty { changes.append("edited \(edited.map(\.title.insideASentence).inASentence)") }
        if sections.map(\.id).filter({ before[$0] != nil }) != older.sections.map(\.id).filter({ after[$0] != nil }) {
            changes.append("changed the order")
        }
        if persona != older.persona { changes.append("changed who takes the notes") }
        if myPart != older.myPart { changes.append("changed your part") }
        let line = changes.inASentence
        return line.isEmpty ? "No changes" : line.prefix(1).uppercased() + line.dropFirst()
    }
}

extension [String] {
    /// Such as "metrics, strengths and next steps".
    public var inASentence: String {
        count < 2 ? first ?? "" : dropLast().joined(separator: ", ") + " and " + self[count - 1]
    }
}
