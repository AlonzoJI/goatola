import GoatolaKit
import GoatolaLook
import SwiftUI

/// Every meeting and video, with search across all of it and a link for each kind and folder.
struct LibraryScreen: View {
    /// Set only to look at another day.
    var fixedNow: Date?
    var adding = VideoAdding.shared
    @Environment(AppModel.self) private var app
    @State private var search = ""
    @State private var folderID: String?
    /// Nil for both.
    @State private var kind: MeetingKind?
    @State private var limit = Self.pageSize
    @State private var folders: [Folder] = []
    @State private var rows: [MeetingRow]?
    @State private var hasFailed = false
    @FocusState private var isSearching: Bool

    /// Each row carries its whole transcript for the horn, so they come in parts.
    private static let pageSize = 100

    private var words: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var folderName: String? { folders.first { $0.id == folderID }?.name }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .top, spacing: 24) {
                    TwoToneHeadline(folderName ?? "Library.", detail: detail, style: .headline)
                    Spacer(minLength: 0)
                    if !adding.isOpen {
                        Button("Add a video") { adding.isOpen = true }
                            .buttonStyle(.look(.quiet, size: .regular)).fixedSize()
                    }
                }
                if adding.isOpen { AddVideoForm(adding: adding) }
                VStack(alignment: .leading, spacing: 18) {
                    LibraryField(prompt: "Search titles, notes, transcripts and screens", text: $search, isFocused: isSearching)
                        .focused($isSearching)
                        .onExitCommand { search = "" }
                    kindLinks
                    if !folders.isEmpty { folderLinks }
                }
                if words.isEmpty {
                    meetings
                } else {
                    LibrarySearch(words: words, folderID: folderID, kind: kind, now: fixedNow ?? .now)
                }
            }
            .padding(EdgeInsets(top: 34, leading: 56, bottom: 40, trailing: 56))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // `defaultFocus` would take the cursor back from the form for adding a video.
        .task {
            // The field can't take the cursor until it is in the window.
            try? await Task.sleep(for: .milliseconds(50))
            if !adding.isOpen { isSearching = true }
        }
        .background {
            Button("Search") { isSearching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true)
        }
        .task(id: filter) {
            do {
                for try await new in app.services.store.watchMeetings(filter) {
                    rows = new
                    hasFailed = false
                    if let latest = try? await app.services.store.folders() { folders = latest }
                    if folderID != nil, folderName == nil { folderID = nil }
                }
            } catch { if !(error is CancellationError) { hasFailed = true } }
        }
    }

    private var filter: MeetingFilter { MeetingFilter(folderID: folderID, limit: limit, kind: kind) }

    private var detail: String? {
        guard let rows, !rows.isEmpty else { return nil }
        if rows.count == limit { return "The newest \(limit) \(LibraryWords.things(kind))." }
        return LibraryWords.count(rows)
    }

    private var kindLinks: some View {
        HStack(spacing: 24) {
            filterLink("All", isOn: kind == nil) { kind = nil }
            filterLink("Meetings", isOn: kind == .meetings) { kind = .meetings }
            filterLink("Videos", isOn: kind == .videos) { kind = .videos }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What to show")
    }

    private var folderLinks: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 24) {
                filterLink("All folders", isOn: folderID == nil) { folderID = nil }
                ForEach(folders) { folder in
                    filterLink(folder.name, isOn: folderID == folder.id) { folderID = folder.id }
                }
            }
            // Leaves room for the keyboard focus ring.
            .padding(4)
        }
        .scrollIndicators(.never)
        .padding(-4)
        .accessibilityLabel("Folders")
    }

    private func filterLink(_ name: String, isOn: Bool, choose: @escaping () -> Void) -> some View {
        Button {
            guard !isOn else { return }
            choose()
            limit = Self.pageSize
        } label: {
            Text(verbatim: name).textStyle(.navigation).foregroundStyle(.look(isOn ? .ink : .gray))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private var meetings: some View {
        if hasFailed {
            Text(RecentMeetings.failure).textStyle(.body).foregroundStyle(.look(.gray))
        } else if let rows, rows.isEmpty {
            Text(LibraryWords.empty(kind, inFolder: folderID != nil))
                .textStyle(.body).foregroundStyle(.look(.gray))
        } else if let rows {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { row in
                    MeetingLine(row.withChannel, now: fixedNow ?? .now) { app.open(row.meeting) }.lineLimit(2)
                }
                if rows.count == limit {
                    Button("Show more") { limit += Self.pageSize }
                        .buttonStyle(.look(.quiet, size: .regular)).padding(.top, 16)
                }
            }
        }
    }
}
