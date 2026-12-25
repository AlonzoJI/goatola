import GoatolaKit
import GoatolaLook
import GoatolaTemplates
import SwiftUI

/// What Goatola noticed, and the way back to an earlier version.
struct TemplateChanges: View {
    let editor: TemplateEditor
    let page: TemplatePage
    @State private var isShowingVersions = false

    var body: some View {
        VStack(alignment: .leading, spacing: 44) {
            ForEach(page.changes) { change in
                VStack(alignment: .leading, spacing: 16) {
                    if !change.meetings.isEmpty { MeetingHorns(meetings: change.meetings) }
                    TwoToneHeadline(change.suggestion.change.headline, detail: change.suggestion.change.reason, style: .answer)
                    WrappingLine(spacing: 8, lineSpacing: 8) {
                        Button(change.accept) { Task { await editor.accept(change) } }.buttonStyle(.look(.main, size: .regular))
                        Button(change.refuse) { Task { await editor.refuse(change) } }.buttonStyle(.look(.quiet, size: .regular))
                    }
                    .disabled(editor.isBusy)
                }
                .accessibilityElement(children: .contain)
            }
            if page.changes.isEmpty {
                TwoToneHeadline(
                    "No changes to suggest.",
                    detail: "When you make the same edit to 3 of your last 10 notes, Goatola asks about it here.", style: .answer)
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("Nothing changes until you say so. You can go back to any earlier version.")
                    .textStyle(.body).foregroundStyle(.look(.gray)).fixedSize(horizontal: false, vertical: true)
                if page.versions.count > 1 {
                    Button { isShowingVersions = true } label: {
                        Text("See earlier versions").textStyle(.label).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $isShowingVersions, arrowEdge: .bottom) {
                        VersionList(versions: page.versions) { version in
                            isShowingVersions = false
                            Task { await editor.restore(version) }
                        }
                    }
                }
            }
        }
    }
}

/// One small horn for each meeting that led to a suggestion. Clicking one opens its note.
private struct MeetingHorns: View {
    let meetings: [MeetingRow]
    @Environment(AppModel.self) private var app
    @LookScale private var scale

    var body: some View {
        WrappingLine(spacing: 12, lineSpacing: 12) {
            ForEach(meetings) { row in
                let words = "\(row.meeting.title), \(row.meeting.startedAt.formatted(date: .abbreviated, time: .omitted))"
                Button { app.open(row.meeting) } label: {
                    Horn(segments: row.segments, size: .small).frame(width: 62 * scale, height: 62 * scale)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(words).accessibilityLabel(words)
            }
        }
    }
}

private struct VersionList: View {
    /// Newest first.
    let versions: [TemplateVersion]
    let restore: (TemplateVersion) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(Array(versions.enumerated()), id: \.element.version) { index, version in
                    HStack(alignment: .top, spacing: 20) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: version.whatChanged(since: versions.dropFirst(index + 1).first)).textStyle(.body)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(version.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .textStyle(.detail).foregroundStyle(.look(.gray))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if index == 0 {
                            Text("In use").textStyle(.label).foregroundStyle(.look(.gray))
                        } else {
                            Button { restore(version) } label: { Text("Go back to this").textStyle(.label).contentShape(Rectangle()) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(24)
        }
        .frame(width: 460).frame(maxHeight: 420)
        .foregroundStyle(.look(.ink)).background(.look(.ground))
    }
}
