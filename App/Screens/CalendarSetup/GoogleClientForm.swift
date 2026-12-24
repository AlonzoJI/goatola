import GoatolaLook
import SwiftUI

/// The client ID and secret. What is typed goes to the Keychain and is never shown again.
struct GoogleClientForm: View {
    let connection: CalendarConnection
    /// Nil when there is no earlier client to go back to.
    let cancel: (() -> Void)?
    let saved: () -> Void

    @State private var clientID = ""
    @State private var secret = ""

    private var canSave: Bool { !clientID.isEmpty && !secret.isEmpty && connection.work == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            field("Client ID") { TextField("Client ID", text: $clientID, prompt: Text(verbatim: "")) }
            field("Client secret") { SecureField("Client secret", text: $secret, prompt: Text(verbatim: "")) }
            HStack(spacing: 8) {
                Button("Save", action: save).buttonStyle(.look(.main, size: .regular)).disabled(!canSave)
                if let cancel { Button("Cancel", action: cancel).buttonStyle(.look(.quiet, size: .regular)) }
            }
        }
        .onSubmit(save)
    }

    private func field(_ name: String, @ViewBuilder _ input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).textStyle(.label).foregroundStyle(.look(.ink)).accessibilityHidden(true)
            input()
                .textFieldStyle(.plain).textStyle(.body).foregroundStyle(.look(.ink))
                .autocorrectionDisabled()
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(.look(.controlFill)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.look(.controlBorder)))
        }
    }

    private func save() {
        guard canSave else { return }
        Task {
            guard await connection.save(id: clientID, secret: secret) else { return }
            clientID = ""
            secret = ""
            saved()
        }
    }
}
