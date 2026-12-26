import GoatolaKit
import GoatolaLook
import SwiftUI

/// Shows the meeting's folder and moves it to another one. A repeating meeting goes to the same folder next time.
struct FolderMenu: View {
    let meetingID: String
    let folder: Folder?
    @Environment(AppModel.self) private var app
    @State private var folders: [Folder] = []
    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        Menu {
            ForEach(folders) { choice in
                Toggle(
                    choice.name,
                    isOn: Binding { choice.id == folder?.id } set: { _ in Task { await app.move(meetingID, to: choice) } })
            }
            Divider()
            Button("New folder") {
                name = ""
                isNaming = true
            }
            if folder != nil { Button("Take out of the folder") { Task { await app.move(meetingID, to: nil) } } }
        } label: {
            Text(verbatim: folder?.name ?? "Add to a folder").textStyle(.navigation).foregroundStyle(.look(.gray))
                .lineLimit(1)
        }
        .menuStyle(.button).menuIndicator(.hidden).fixedSize()
        .help(Video.isVideo(meetingID: meetingID) ? "Choose a folder for this video" : "Choose a folder for this meeting")
        .accessibilityLabel(Text(verbatim: folder.map { "Folder, \($0.name)" } ?? "Add to a folder"))
        .task(id: folder) { folders = (try? await app.services.store.folders()) ?? [] }
        .alert("New folder", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button("Add") { Task { await app.move(meetingID, toFolderNamed: name) } }
            Button("Cancel", role: .cancel) {}
        }
    }
}
