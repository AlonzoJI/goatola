import CoreGraphics
import Foundation
import GoatolaKit
import ScreenCaptureKit

/// Picks a window of the running app without the picker, so the test tool can try real pictures
/// without asking for permission. It can never reach another app's window.
struct OwnWindowPicker: WindowPicking {
    let id: CGWindowID

    func pick() async throws -> PickedWindow? {
        let content = try await SCShareableContent.currentProcess
        guard let window = content.windows.first(where: { $0.windowID == id }),
            let source = MacWindow(SCContentFilter(desktopIndependentWindow: window))
        else { throw WindowWatchError.notOneWindow }
        return PickedWindow(window: source.watched, source: source)
    }

    func finish() async {}
}

extension ScreenWatcher {
    /// For the test tool only.
    package init(ownWindow id: CGWindowID, interval: Duration) {
        self.init(picker: OwnWindowPicker(id: id), interval: interval)
    }
}
