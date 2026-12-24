import CoreGraphics
import Foundation
import GoatolaKit
import ScreenCaptureKit

/// Takes pictures of one window. Anything in front of it, attached to it or behind it is left out.
///
/// The filter never changes after it is made, so sharing it is safe.
struct MacWindow: WindowSource, @unchecked Sendable {
    private enum State: Equatable {
        case visible, outOfSight, closed
    }

    private let filter: SCContentFilter
    private let id: CGWindowID
    private let owner: pid_t?

    /// Nil unless the filter holds exactly one window.
    init?(_ filter: SCContentFilter) {
        guard filter.style == .window, filter.includedWindows.count == 1, let window = filter.includedWindows.first
        else { return nil }
        self.filter = filter
        id = window.windowID
        owner = window.owningApplication?.processID
    }

    var watched: WatchedWindow {
        let window = filter.includedWindows.first
        let appName = window?.owningApplication?.applicationName
        let title = [window?.title, appName].compactMap { $0 }.first { !$0.isEmpty }
        return WatchedWindow(title: title ?? "Untitled window", appName: appName)
    }

    func look() async -> Glimpse {
        if let gone = goneGlimpse { return gone }
        let configuration = SCScreenshotConfiguration()
        configuration.showsCursor = false
        configuration.ignoreShadows = true
        configuration.includeChildWindows = false
        do {
            let output = try await SCScreenshotManager.captureScreenshot(
                contentFilter: filter, configuration: configuration)
            // macOS hands back an old picture for a window that has closed, so check again.
            if let gone = goneGlimpse { return gone }
            return output.sdrImage.map(Glimpse.picture) ?? .failed
        } catch let error as SCStreamError where error.code == .userDeclined {
            return .permissionDenied
        } catch {
            return .failed
        }
    }

    private var goneGlimpse: Glimpse? {
        switch state {
        case .visible: nil
        case .outOfSight: .outOfSight
        case .closed: .closed
        }
    }

    /// This needs no permission, because it never asks for the window's name or picture.
    private var state: State {
        var number = UnsafeRawPointer(bitPattern: UInt(id))
        guard let ids = CFArrayCreate(nil, &number, 1, nil),
            let found = CGWindowListCreateDescriptionFromArray(ids) as? [[CFString: Any]],
            let window = found.first
        else { return .closed }
        if let owner, let current = window[kCGWindowOwnerPID] as? pid_t, current != owner { return .closed }
        return window[kCGWindowIsOnscreen] as? Bool == true ? .visible : .outOfSight
    }
}

/// Apple's own window picker.
@MainActor
final class MacWindowPicker: NSObject, WindowPicking, SCContentSharingPickerObserver {
    private var waiting: CheckedContinuation<PickedWindow?, any Error>?

    nonisolated override init() { super.init() }

    func pick() async throws -> PickedWindow? {
        answer(.success(nil))
        let picker = SCContentSharingPicker.shared
        var configuration = SCContentSharingPickerConfiguration()
        configuration.allowedPickerModes = .singleWindow
        configuration.allowsChangingSelectedContent = false
        configuration.excludedBundleIDs = [Bundle.main.bundleIdentifier].compactMap { $0 }
        picker.defaultConfiguration = configuration
        picker.add(self)
        picker.isActive = true
        return try await withCheckedThrowingContinuation { continuation in
            waiting = continuation
            picker.present(using: .window)
        }
    }

    /// The picker stays active while a window is watched, because that is what allows the pictures.
    func finish() {
        answer(.success(nil))
        SCContentSharingPicker.shared.remove(self)
        SCContentSharingPicker.shared.isActive = false
    }

    /// Later choices from the menu bar find nobody waiting and are ignored.
    private func answer(_ result: Result<PickedWindow?, any Error>) {
        waiting?.resume(with: result)
        waiting = nil
    }

    nonisolated func contentSharingPicker(
        _ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?
    ) {
        let window = MacWindow(filter)
        Task { @MainActor in
            guard let window else { return answer(.failure(WindowWatchError.notOneWindow)) }
            answer(.success(PickedWindow(window: window.watched, source: window)))
        }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in answer(.success(nil)) }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        Task { @MainActor in answer(.failure(WindowWatchError.pickerFailed)) }
    }
}
