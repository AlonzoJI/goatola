import GoatolaKit
import GoatolaLook
import SwiftUI

/// How long audio and screens stay. A shorter time names what it deletes before anything goes.
struct RecordingSettings: View {
    /// Nil while the daily cleanup can't be told a different number, so the screen never promises one.
    let keepDays: Binding<Int>?

    @Environment(AppModel.self) private var app
    @State private var choice: Int?
    /// Meetings that would lose their audio and screens. Nil until they are counted.
    @State private var losing: [String]?
    @State private var problem: String?
    @State private var isDeleting = false

    static let usualDays = 7
    private static let choices = [1, 3, 7, 14, 30]

    private var days: Int { keepDays?.wrappedValue ?? Self.usualDays }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Recordings").textStyle(.row).accessibilityAddTraits(.isHeader)
                    Text("Audio and screens go after \(Self.words(days)). Transcripts stay.").textStyle(.detail)
                        .foregroundStyle(.look(.gray)).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if choice == nil {
                    Button("Change") { choice = days }
                        .buttonStyle(.look(.quiet, size: .regular)).disabled(keepDays == nil)
                        .accessibilityLabel("Change how long recordings are kept")
                }
            }
            if let choice { chooser(choice) }
            if let problem { Text(problem).textStyle(.body).fixedSize(horizontal: false, vertical: true) }
        }
        .task(id: choice) { await count() }
    }

    private func chooser(_ choice: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Self.choices, id: \.self) { days in
                RadioButton(isSelected: choice == days) { self.choice = days } label: {
                    Text(Self.words(days)).textStyle(.control)
                }
            }
            if let warning { Text(verbatim: warning).textStyle(.body).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) {
                Button(losing?.isEmpty == false ? "Delete them and change" : "Keep for \(Self.words(choice))") {
                    Task { await confirm(choice) }
                }
                .buttonStyle(.look(.main, size: .regular))
                .disabled(choice == days || losing == nil || isDeleting)
                Button("Cancel") { self.choice = nil }.buttonStyle(.look(.quiet, size: .regular)).disabled(isDeleting)
            }
        }
    }

    private var warning: String? {
        guard let choice, choice != days, let losing else { return nil }
        if losing.isEmpty { return "Nothing is deleted now." }
        return "This deletes the audio and screens of \(Self.names(losing)) now. The notes and transcripts stay."
    }

    private func count() async {
        losing = nil
        guard let choice else { return }
        problem = nil
        do {
            let found = try await Self.meetings(olderThan: choice, in: app.services.store)
            if !Task.isCancelled { losing = found }
        } catch {
            if !Task.isCancelled { problem = "Goatola could not check which recordings this deletes, so nothing was changed." }
        }
    }

    private func confirm(_ choice: Int) async {
        isDeleting = true
        defer { isDeleting = false }
        let expected = losing ?? []
        keepDays?.wrappedValue = choice
        let cleaned = expected.isEmpty ? [] : try? await app.services.store.cleanUp(now: .now, keepDays: choice)
        self.choice = nil
        if (cleaned?.count ?? 0) < expected.count {
            problem = "Some recordings could not be deleted. Goatola tries again every day."
        }
    }

    // MARK: Words and counting

    static func words(_ days: Int) -> String { days == 1 ? "1 day" : "\(days) days" }

    /// Uses the same rule as the cleanup. Cleanup clears audio and screens together, so audio stands for both.
    static func meetings(olderThan days: Int, in store: any MeetingStore, now: Date = .now) async throws -> [String] {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        return try await store.meetings(MeetingFilter(dates: .distantPast..<cutoff)).map(\.meeting)
            .filter { $0.audioPath != nil && $0.status.hasFinishedTranscript && ($0.endedAt ?? $0.startedAt) <= cutoff }
            .map(\.title)
    }

    static func names(_ titles: [String]) -> String {
        guard titles.count > 1, let last = titles.last else { return titles.first ?? "" }
        if titles.count <= 3 { return titles.dropLast().joined(separator: ", ") + " and " + last }
        return titles.prefix(2).joined(separator: ", ") + " and \(titles.count - 2) other meetings"
    }
}
