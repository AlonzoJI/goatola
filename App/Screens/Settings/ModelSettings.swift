import GoatolaKit
import GoatolaLook
import SwiftUI

/// Who writes the notes. A key goes to the Keychain and is never shown again.
struct ModelSettings: View {
    private enum Panel { case model, keys }

    @Environment(AppModel.self) private var app
    @State private var keysSaved: Set<ModelProvider> = []
    @State private var typedKeys: [ModelProvider: String] = [:]
    /// Set when the key for another model belongs to an address that is not in use.
    @State private var otherKeyHost: String?
    @State private var open: Panel?
    @State private var problem: String?

    private var provider: ModelProvider { app.settings.provider }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(ModelProvider.allCases, id: \.self) { choice in
                    RadioButton(isSelected: provider == choice, spacing: 14) { pick(choice) } label: {
                        ProviderLabel(provider: choice, detail: detail(choice))
                    }
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
            switch open {
            case .model: model
            case .keys: keys
            case nil: EmptyView()
            }
            if let problem { Text(problem).textStyle(.body).fixedSize(horizontal: false, vertical: true) }
        }
        .buttonStyle(.look(.quiet, size: .regular))
        .onAppear(perform: readKeys)
        .onChange(of: app.settings.compatibleURL?.origin) { readKeys() }
    }

    @ViewBuilder private var buttons: some View {
        Button(provider == .compatible ? "Change address and model" : "Change \(provider.displayName) model") {
            show(.model)
        }
        .accessibilityValue(open == .model ? "Open" : "Closed")
        Button("Edit API keys") { show(.keys) }.accessibilityValue(open == .keys ? "Open" : "Closed")
    }

    private func show(_ panel: Panel) {
        // A key left half typed should not be waiting there next time.
        typedKeys = [:]
        open = open == panel ? nil : panel
    }

    private func pick(_ choice: ModelProvider) {
        app.settings.provider = choice
        if choice == .compatible {
            open = app.settings.compatibleURL == nil ? .model : open
        } else if !keysSaved.contains(choice) {
            open = .keys
        } else if app.settings.model(for: choice).isEmpty {
            open = .model
        }
    }

    private func detail(_ choice: ModelProvider) -> String {
        if choice == .compatible {
            guard let host = app.settings.compatibleURL?.host() else {
                return "Any compatible address, or one running on this Mac"
            }
            let model = app.settings.model(for: choice)
            return model.isEmpty ? "Choose a model to use it" : "\(model) at \(host)"
        }
        return keysSaved.contains(choice) ? app.modelWords(for: choice) : "Add an API key to use it"
    }

    // MARK: Model

    @ViewBuilder private var model: some View {
        @Bindable var settings = app.settings
        VStack(alignment: .leading, spacing: 10) {
            if provider == .compatible {
                TextField(
                    "Address", text: $settings.compatibleAddress, prompt: Text(verbatim: "http://localhost:1234/v1")
                )
                .lookField().accessibilityLabel("Address")
                if !settings.compatibleAddress.isEmpty, settings.compatibleURL == nil {
                    Text("Enter an address that starts with http:// or https://.").textStyle(.body)
                } else if let otherKeyHost, settings.compatibleURL != nil {
                    Text("Your saved key is for \(otherKeyHost) and will not be sent here. If this address needs a key, add it under Edit API keys.")
                        .textStyle(.body).fixedSize(horizontal: false, vertical: true)
                }
            }
            ModelChooser(
                provider: provider,
                model: Binding { settings.model(for: provider) } set: { settings.setModel($0, for: provider) }
            )
            .id(provider)
        }
    }

    // MARK: Keys

    private var keys: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(ModelProvider.allCases, id: \.self) { provider in
                let isSaved = keysSaved.contains(provider)
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: keyLabel(provider)).textStyle(.label)
                    HStack(spacing: 8) {
                        SecureField(
                            "\(provider.displayName) API key", text: typed(provider),
                            prompt: Text(
                                isSaved
                                    ? "Type a new key to replace it"
                                    : provider == .compatible ? "API key, if it needs one" : "API key")
                        )
                        .lookField()
                        .onSubmit { save(provider) }
                        .accessibilityLabel("\(provider.displayName) API key")
                        Button("Save") { save(provider) }.disabled(typedKey(provider).isEmpty)
                            .accessibilityLabel("Save \(provider.displayName) key")
                        if isSaved || (provider == .compatible && otherKeyHost != nil) {
                            Button("Remove") { remove(provider) }
                                .accessibilityLabel("Remove \(provider.displayName) key")
                        }
                    }
                }
            }
        }
    }

    private func keyLabel(_ provider: ModelProvider) -> String {
        if keysSaved.contains(provider) { return "\(provider.displayName), key saved" }
        if provider == .compatible, let otherKeyHost { return "\(provider.displayName), key saved for \(otherKeyHost)" }
        return provider.displayName
    }

    private func typed(_ provider: ModelProvider) -> Binding<String> {
        Binding { typedKeys[provider] ?? "" } set: { typedKeys[provider] = $0 }
    }

    private func typedKey(_ provider: ModelProvider) -> String {
        (typedKeys[provider] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func readKeys() { attempt(refresh) }

    private func refresh() throws {
        keysSaved = try app.savedKeys()
        otherKeyHost = try app.otherKeyHost()
    }

    private func save(_ provider: ModelProvider) {
        let key = typedKey(provider)
        guard !key.isEmpty else { return }
        attempt {
            try app.saveKey(key, for: provider)
            typedKeys[provider] = nil
            try refresh()
        }
    }

    private func remove(_ provider: ModelProvider) {
        attempt {
            try app.services.keys.removeKey(for: provider)
            try refresh()
        }
    }

    private func attempt(_ action: () throws -> Void) {
        do {
            try action()
            problem = nil
        } catch { problem = error.localizedDescription }
    }
}
