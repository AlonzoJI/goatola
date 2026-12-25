import GoatolaKit
import GoatolaLook
import SwiftUI

/// The window being watched and the screens saved so far.
struct WatchedScreens: View {
    let recording: Recording
    let isShort: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: isShort ? 6 : 14) {
            if !recording.screens.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(recording.screens) { screen in
                            SavedScreen(screen: screen, isShort: isShort) { Task { await recording.delete(screen) } }
                        }
                    }
                }
                .scrollIndicators(.never)
                .defaultScrollAnchor(.trailing, for: .sizeChanges)
            }
            if let window = recording.window {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 20) {
                        watching(window)
                        stopButton
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        watching(window)
                        stopButton
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        words(for: window).lineLimit(2)
                        count
                        stopButton
                    }
                }
            } else if app.settings.offersToWatch || !recording.screens.isEmpty {
                HStack(spacing: 20) {
                    if !recording.screens.isEmpty { count }
                    if app.settings.offersToWatch {
                        Button("Watch a window") { Task { await recording.watchWindow() } }
                            .buttonStyle(UnderlinedButtonStyle()).fixedSize()
                    }
                }
            }
        }
        .disabled(recording.isStopping)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Your screen")
    }

    private func watching(_ window: WatchedWindow) -> some View {
        HStack(spacing: 4) {
            words(for: window).fixedSize()
            count
        }
        .accessibilityElement(children: .combine)
    }

    private func words(for window: WatchedWindow) -> some View {
        Text(verbatim: "Watching the \(name(of: window)) window.").textStyle(.label)
    }

    private var stopButton: some View {
        Button("Stop watching") { Task { await recording.stopWatching() } }
            .buttonStyle(UnderlinedButtonStyle()).fixedSize()
    }

    private var count: some View {
        Text(recording.screens.count == 1 ? "1 screen saved." : "\(recording.screens.count) screens saved.")
            .textStyle(.body).foregroundStyle(.look(.gray)).fixedSize()
    }

    /// Long titles keep their start and end, which usually hold the file and the app.
    private func name(of window: WatchedWindow) -> String {
        let name = window.title.isEmpty ? window.appName ?? "picked" : window.title
        return name.count <= 40 ? name : "\(name.prefix(24).trimmingCharacters(in: .whitespaces))…\(name.suffix(14).trimmingCharacters(in: .whitespaces))"
    }
}

/// Opens larger, with a way to delete it.
private struct SavedScreen: View {
    let screen: Screen
    let isShort: Bool
    let delete: () -> Void
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            Color.look(.quietButton)
                .frame(width: isShort ? 90 : 148, height: isShort ? 56 : 92)
                .overlay { picture.scaledToFill() }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .contextMenu { Button("Delete this screen", action: delete) }
        .accessibilityLabel("Screen saved at \(LookFormat.clock(screen.atMs))")
        .accessibilityAction(named: "Delete this screen", delete)
        .popover(isPresented: $isOpen) {
            VStack(alignment: .leading, spacing: 14) {
                picture.scaledToFit().frame(width: 560, height: 350).background(.look(.quietButton))
                HStack {
                    Text("Saved at \(LookFormat.clock(screen.atMs))").textStyle(.body)
                    Spacer()
                    Button("Delete this screen") {
                        isOpen = false
                        delete()
                    }
                    .buttonStyle(.look(.quiet, size: .regular))
                }
            }
            .padding(20)
            .foregroundStyle(.look(.ink))
            .background(.look(.ground))
        }
    }

    private var picture: some View {
        AsyncImage(url: screen.imagePath.map { URL(filePath: $0) }) { $0.resizable() } placeholder: { Color.clear }
            .accessibilityHidden(true)
    }
}
