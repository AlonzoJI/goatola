import GoatolaKit
import GoatolaLook
import SwiftUI

/// Every meeting, with search across all of it and a link for each folder.
struct LibraryScreen: View {
    /// Set only to look at another day.
    var fixedNow: Date?
    @Environment(AppModel.self) private var app
    @State private var search = ""
    @State private var folderID: String?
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
                TwoToneHeadline(folderName ?? "Library.", detail: detail, style: .headline)
                VStack(alignment: .leading, spacing: 18) {
                    searchField
                    if !folders.isEmpty { folderLinks }
                }
                if words.isEmpty {
                    meetings
                } else {
                    LibrarySearch(words: words, folderID: folderID, now: fixedNow ?? .now)
                }
            }
            .padding(EdgeInsets(top: 34, leading: 56, bottom: 40, trailing: 56))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultFocus($isSearching, true)
        .background {
            Button("Search") { isSearching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true)
        }
        .task(id: MeetingFilter(folderID: folderID, limit: limit)) {
            do {
                for try await new in app.services.store.watchMeetings(MeetingFilter(folderID: folderID, limit: limit)) {
                    rows = new
                    hasFailed = false
                    if let latest = try? await app.services.store.folders() { folders = latest }
                    if folderID != nil, folderName == nil { folderID = nil }
                }
            } catch { if !(error is CancellationError) { hasFailed = true } }
        }
    }

    private var detail: String? {
        guard let rows, !rows.isEmpty else { return nil }
        if rows.count == limit { return "The newest \(limit) meetings." }
        return rows.count == 1 ? "1 meeting." : "\(rows.count) meetings."
    }

    private var searchField: some View {
        TextField("Search", text: $search, prompt: Text(verbatim: ""))
        .textFieldStyle(.plain).textStyle(.control).foregroundStyle(.look(.ink))
        .background(alignment: .leading) {
            if search.isEmpty {
                Text("Search titles, notes, transcripts and screens").textStyle(.control).foregroundStyle(.look(.gray))
                    .lineLimit(1).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .focused($isSearching)
        .onExitCommand { search = "" }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8).fill(.look(.controlFill)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.look(isSearching ? .ink : .controlBorder)))
        .accessibilityLabel("Search every meeting")
    }

    private var folderLinks: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 24) {
                folderLink("All meetings", nil)
                ForEach(folders) { folderLink($0.name, $0.id) }
            }
            // Leaves room for the keyboard focus ring.
            .padding(4)
        }
        .scrollIndicators(.never)
        .padding(-4)
        .accessibilityLabel("Folders")
    }

    private func folderLink(_ name: String, _ id: String?) -> some View {
        Button {
            guard folderID != id else { return }
            folderID = id
            limit = Self.pageSize
        } label: {
            Text(verbatim: name).textStyle(.navigation).foregroundStyle(.look(folderID == id ? .ink : .gray))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(folderID == id ? .isSelected : [])
    }

    @ViewBuilder private var meetings: some View {
        if hasFailed {
            Text(RecentMeetings.failure).textStyle(.body).foregroundStyle(.look(.gray))
        } else if let rows, rows.isEmpty {
            Text(folderID == nil ? "Meetings you record show up here." : "This folder is empty.")
                .textStyle(.body).foregroundStyle(.look(.gray))
        } else if let rows {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { row in
                    MeetingLine(row.withStatus, now: fixedNow ?? .now) { app.open(row.meeting) }.lineLimit(2)
                }
                if rows.count == limit {
                    Button("Show more") { limit += Self.pageSize }
                        .buttonStyle(.look(.quiet, size: .regular)).padding(.top, 16)
                }
            }
        }
    }
}
