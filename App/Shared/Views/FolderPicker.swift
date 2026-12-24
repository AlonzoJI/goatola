import AppKit

@MainActor
enum FolderPicker {
    /// Returns nil when it is cancelled.
    static func pick() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save notes here"
        panel.message = "Choose the folder in your Obsidian vault for meeting notes."
        return panel.runModal() == .OK ? panel.url : nil
    }
}
