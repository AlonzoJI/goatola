import AppKit
import GoatolaLook
import SwiftUI

/// Run with `swift run --package-path Packages/GoatolaLook GoatolaLookGallery`.
/// Add `--pictures some/folder` to save every page in light and dark instead of opening a window.
@main
enum GalleryMain {
    @MainActor static func main() throws {
        let arguments = CommandLine.arguments
        if let flag = arguments.firstIndex(of: "--pictures"), flag + 1 < arguments.count {
            try GalleryPictures.save(to: URL(filePath: arguments[flag + 1]))
        } else {
            GalleryApp.main()
        }
    }
}

struct GalleryApp: App {
    @NSApplicationDelegateAdaptor private var delegate: GalleryDelegate
    @State private var page = GalleryPage.today
    @State private var isDark = false

    var body: some Scene {
        Window("Goatola pieces", id: "gallery") {
            VStack(spacing: 0) {
                HStack {
                    Picker("Page", selection: $page) {
                        ForEach(GalleryPage.allCases) { Text($0.title).tag($0) }
                    }
                    .fixedSize()
                    Toggle("Dark", isOn: $isDark)
                    Spacer()
                }
                .padding(12)
                ScrollView([.horizontal, .vertical]) {
                    page.content(isMoving: true)
                        .frame(width: page.size.width, height: page.size.height)
                }
            }
            .background(.look(.ground))
            .preferredColorScheme(isDark ? .dark : .light)
        }
        .defaultSize(width: 1180, height: 860)
    }
}

final class GalleryDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // A program started from Terminal has no Dock icon or menu bar until it asks.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
enum GalleryPictures {
    static func save(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for page in GalleryPage.allCases {
            for scheme in [ColorScheme.light, .dark] {
                let view = page.content(isMoving: false)
                    .frame(width: page.size.width, height: page.size.height)
                    .background(.look(.ground))
                    .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                guard let image = renderer.cgImage,
                    let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                else { throw CocoaError(.fileWriteUnknown) }
                try png.write(to: folder.appending(path: page.rawValue + (scheme == .dark ? "Dark" : "") + ".png"))
            }
        }
        print("Saved the gallery to \(folder.path)")
    }
}
