import Foundation
import GoatolaAsk
import GoatolaKit
import GoatolaNotes

/// Makes Ask and the corrector from what Settings says now.
/// These belong in `Services` beside the other parts once assembly puts them there.
extension AppModel {
    enum AskProblem: Error {
        case noAddress
        case noModel(ModelProvider)
    }

    func askAgent() throws -> any AskAgent {
        #if DEBUG
        if services.keys is FakeKeyStore { return FakeAskAgent() }
        #endif
        return MeetingAskAgent(model: try askModel(settings.model(for: settings.provider)))
    }

    func corrector() throws -> any TranscriptCorrector {
        #if DEBUG
        if services.keys is FakeKeyStore { return FakeTranscriptCorrector() }
        #endif
        let provider = settings.provider
        return ModelTranscriptCorrector(
            model: try askModel(provider == .openAI ? NoteWriters.correctionModel : settings.model(for: provider)))
    }

    private func askModel(_ name: String) throws -> AskModel {
        guard !name.isEmpty else { throw AskProblem.noModel(settings.provider) }
        guard
            let model = AskModel(
                provider: settings.provider, model: name, keys: services.keys,
                compatibleAddress: settings.compatibleURL)
        else { throw AskProblem.noAddress }
        return model
    }

    func askWords(for error: any Error) -> String {
        switch error {
        case AskProblem.noAddress: "Enter the address of the other model in Settings, then try again."
        case AskProblem.noModel(let provider): "Choose a model for \(provider.displayName) in Settings, then try again."
        case AskError.closedWhileRecording: "In a real interview, Ask opens after you stop recording."
        case NoteWriterError.badReply(let reason): "That did not work. \(reason)"
        default: Finisher.words(for: error, provider: settings.provider)
        }
    }
}
