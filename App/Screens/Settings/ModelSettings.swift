import GoatolaKit
import GoatolaLook
import SwiftUI

/// Who writes the notes. A key goes to the Keychain and is never shown again.
struct ModelSettings: View {
    @Environment(AppModel.self) private var app
    @State private var keysSaved: Set<ModelProvider> = []
    @State private var key = ""
    @State private var models: [ModelInfo] = []
    @State private var isLoading = false
    @State private var problem: String?

    private var provider: ModelProvider { app.settings.provider }

    var body: some View {
        @Bindable var settings = app.settings
        VStack(alignment: .leading, spacing: 14) {
            Text("Who writes your notes").textStyle(.row).accessibilityAddTraits(.isHeader)
            ForEach(ModelProvider.allCases, id: \.self) { choice in
                RadioButton(isSelected: provider == choice) {
                    settings.provider = choice
                } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(choice.displayName).textStyle(.label)
                        Text(detail(choice)).textStyle(.detail).foregroundStyle(.look(.gray))
                    }
                }
            }
            if provider == .compatible {
                TextField("Address", text: $settings.compatibleAddress, prompt: Text(verbatim: "http://localhost:1234/v1"))
                    .textFieldStyle(.roundedBorder)
                if !settings.compatibleAddress.isEmpty, settings.compatibleURL == nil {
                    Text("Enter an address that starts with http:// or https://.").textStyle(.body)
                }
            }
            HStack(spacing: 8) {
                SecureField(provider == .compatible ? "API key, if it needs one" : "\(provider.displayName) API key", text: $key)
                    .textFieldStyle(.roundedBorder).onSubmit(saveKey)
                Button("Save key", action: saveKey).disabled(key.isEmpty)
                if keysSaved.contains(provider) { Button("Remove key", action: removeKey) }
            }
            HStack(spacing: 8) {
                TextField("Model", text: model).textFieldStyle(.roundedBorder)
                Menu("Choose") {
                    ForEach(models) { info in Button(info.name) { settings.setModel(info.id, for: provider) } }
                }
                .fixedSize().disabled(models.isEmpty)
                Button("Load the list") { Task { await loadModels() } }.disabled(isLoading)
            }
            if let problem { Text(problem).textStyle(.body).fixedSize(horizontal: false, vertical: true) }
        }
        .buttonStyle(.look(.quiet, size: .regular))
        .onAppear(perform: readKeys)
        .onChange(of: provider) {
            // A half-typed key must not end up with another provider.
            key = ""
            models = []
            problem = nil
        }
    }

    private var model: Binding<String> {
        Binding { app.settings.model(for: provider) } set: { app.settings.setModel($0, for: provider) }
    }

    private func detail(_ provider: ModelProvider) -> String {
        if provider == .compatible { return "Any compatible address, or one running on this Mac" }
        guard keysSaved.contains(provider) else { return "Add an API key to use it" }
        let model = app.settings.model(for: provider)
        return model.isEmpty ? "Key saved. Choose a model." : "Key saved. Uses \(model)."
    }

    private func readKeys() {
        do {
            keysSaved = Set(try ModelProvider.allCases.filter { try app.services.keys.key(for: $0)?.isEmpty == false })
        } catch { problem = error.localizedDescription }
    }

    private func saveKey() {
        guard !key.isEmpty else { return }
        do {
            try app.services.keys.setKey(key, for: provider)
            key = ""
            problem = nil
            readKeys()
        } catch { problem = error.localizedDescription }
    }

    private func removeKey() {
        do {
            try app.services.keys.removeKey(for: provider)
            readKeys()
        } catch { problem = error.localizedDescription }
    }

    private func loadModels() async {
        let provider = provider
        guard let writer = app.services.writer(provider, app.settings.compatibleURL) else {
            problem = "Enter the address first."
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let found = try await writer.models()
            guard provider == self.provider else { return }
            models = found
            problem = found.isEmpty ? "No models were found." : nil
        } catch {
            guard provider == self.provider else { return }
            problem = Finisher.words(for: error, provider: provider)
        }
    }
}
