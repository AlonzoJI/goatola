import Foundation
import GoatolaCalendar
import GoatolaKit
import GoatolaStore

/// Every part the app is made of. Screens reach these through `AppModel`.
struct Services: Sendable {
    var store: any MeetingStore
    /// Where recordings and screens go.
    var folder: StoreFolder
    var recorder: any MeetingRecorder
    var watcher: any WindowWatcher
    var calendar: any CalendarReader
    var signIn: GoogleSignIn
    var keys: any KeyStore
    var videos: any VideoFetcher
    var exporter: any MarkdownExporter
    /// Returns nil only when another model has no address yet.
    var writer: @Sendable (_ provider: ModelProvider, _ address: URL?) -> (any NoteWriter)?
    /// Nil only when another model has no address yet, as above.
    var asker: @Sendable (_ provider: ModelProvider, _ model: String, _ address: URL?) -> (any AskAgent)?
    var corrector: @Sendable (_ provider: ModelProvider, _ model: String, _ address: URL?) -> (any TranscriptCorrector)?
}
