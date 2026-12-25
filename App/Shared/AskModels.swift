import Foundation
import GoatolaKit
import GoatolaNotes

/// Asks `Services` for Ask and the corrector, with what Settings says now.
extension AppModel {
    enum AskProblem: Error {
        case noAddress
        case noModel(ModelProvider)
    }

    func askAgent() throws -> any AskAgent {
        let provider = settings.provider
        let model = try named(settings.model(for: provider))
        guard let agent = services.asker(provider, model, settings.compatibleURL) else { throw AskProblem.noAddress }
        return agent
    }

    func corrector() throws -> any TranscriptCorrector {
        let provider = settings.provider
        let model = try named(provider == .openAI ? NoteWriters.correctionModel : settings.model(for: provider))
        guard let corrector = services.corrector(provider, model, settings.compatibleURL) else { throw AskProblem.noAddress }
        return corrector
    }

    private func named(_ model: String) throws -> String {
        guard !model.isEmpty else { throw AskProblem.noModel(settings.provider) }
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
