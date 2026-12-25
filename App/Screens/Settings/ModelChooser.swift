import GoatolaKit
import GoatolaLook
import GoatolaNotes
import SwiftUI

extension AppModel {
    /// The ones that have what they need to be called.
    func readyProviders() throws -> Set<ModelProvider> {
        var ready = try savedKeys()
        ready.remove(.compatible)
        if settings.compatibleURL != nil { ready.insert(.compatible) }
        return ready
    }

    func savedKeys() throws -> Set<ModelProvider> {
        Set(try ModelProvider.allCases.filter { try services.keys.key(for: $0)?.isEmpty == false })
    }

    /// The line under a provider that is ready to use.
    func modelWords(for provider: ModelProvider) -> String {
        let model = settings.model(for: provider)
        if model.isEmpty { return "Choose a model to use it" }
        return model == NoteWriters.defaultModel && provider == NoteWriters.defaultProvider
            ? "6.2 Sol, about 5 cents a meeting" : model
    }
}

struct ProviderLabel: View {
    let provider: ModelProvider
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(provider.displayName).textStyle(.label).foregroundStyle(.look(.ink))
            Text(verbatim: detail).textStyle(.detail).foregroundStyle(.look(.gray))
        }
        .multilineTextAlignment(.leading)
    }
}

/// A model by name, with the provider's own list to pick from.
struct ModelChooser: View {
    let provider: ModelProvider
    @Binding var model: String

    @Environment(AppModel.self) private var app
    @State private var models: [ModelInfo] = []
    @State private var isLoading = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Model", text: $model, prompt: Text("Model name")).lookField()
                    .accessibilityLabel("Model")
                if models.isEmpty {
                    Button(isLoading ? "Loading" : "Load the list") { Task { await load() } }.disabled(isLoading)
                } else {
                    Menu {
                        ForEach(models) { info in Button(info.name) { model = info.id } }
                    } label: {
                        Text("Choose")
                    }
                    .menuStyle(.button).menuIndicator(.hidden).fixedSize()
                }
            }
            .buttonStyle(.look(.quiet, size: .regular))
            if let problem { Text(problem).textStyle(.body).fixedSize(horizontal: false, vertical: true) }
        }
        .task {
            // Another address may still be half typed, so it waits for the button.
            if provider != .compatible, (try? app.readyProviders().contains(provider)) == true { await load() }
        }
    }

    private func load() async {
        guard let writer = app.services.writer(provider, app.settings.compatibleURL) else {
            problem = "Enter the address first."
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            models = try await writer.models()
            problem = models.isEmpty ? "No models were found." : nil
        } catch is CancellationError {
        } catch { problem = Finisher.words(for: error, provider: provider) }
    }
}

extension View {
    /// A plain text field in the app's colors.
    func lookField() -> some View {
        textFieldStyle(.plain)
            .textStyle(.body)
            .autocorrectionDisabled()
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(.look(.controlFill)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.look(.controlBorder)))
    }
}
