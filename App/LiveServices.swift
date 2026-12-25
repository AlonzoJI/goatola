import Foundation
import GoatolaAsk
import GoatolaAudio
import GoatolaCalendar
import GoatolaKit
import GoatolaNotes
import GoatolaScreens
import GoatolaStore

extension Services {
    /// The real parts. Fails only when the library can't be opened.
    static func live() throws -> Services {
        try LiveServices.make()
    }
}

enum LiveServices {
    static func make() throws -> Services {
        let store = try SQLiteMeetingStore()
        let keychain = KeychainKeyStore()
        let signIn = GoogleSignIn(secrets: keychain)
        return Services(
            store: store, folder: store.folder, recorder: CaptureRecorder(), watcher: ScreenWatcher(),
            calendar: GoogleCalendarReader(signIn: signIn), signIn: signIn, keys: keychain,
            exporter: ObsidianExporter(),
            writer: { NoteWriters.writer(for: $0, keys: keychain, compatibleAddress: $1) },
            asker: { provider, model, address in
                AskModel(provider: provider, model: model, keys: keychain, compatibleAddress: address)
                    .map { MeetingAskAgent(model: $0) }
            },
            corrector: { provider, model, address in
                AskModel(provider: provider, model: model, keys: keychain, compatibleAddress: address)
                    .map { ModelTranscriptCorrector(model: $0) }
            })
    }

    static func words(for error: any Error) -> String {
        if case SQLiteStoreError.madeByNewerVersion = error {
            return "This library was made by a newer Goatola. Open that version to see your meetings."
        }
        return "Goatola could not open its library. Check that this Mac has free space, then quit and open Goatola again."
    }
}
