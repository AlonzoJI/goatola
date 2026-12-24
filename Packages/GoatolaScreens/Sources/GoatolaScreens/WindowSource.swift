import CoreGraphics
import GoatolaKit

enum Glimpse: Sendable {
    case picture(CGImage)
    /// Minimized, hidden or on another desktop, so nobody is looking at it.
    case outOfSight
    /// The Mac could not take a picture this time.
    case failed
    case closed
    case permissionDenied
}

/// One window and nothing else on the screen.
protocol WindowSource: Sendable {
    func look() async -> Glimpse
}

struct PickedWindow: Sendable {
    var window: WatchedWindow
    var source: any WindowSource
}

protocol WindowPicking: Sendable {
    /// Returns nil when the picker is cancelled.
    func pick() async throws -> PickedWindow?
    /// The picked window is no longer needed.
    func finish() async
}
