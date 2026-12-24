import GoatolaKit
import GoatolaLook
import SwiftUI

/// A plain stand-in until the templates stage.
struct TemplatesScreen: View {
    @Environment(AppModel.self) private var app
    @State private var templates: [Template] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TwoToneHeadline("Templates.", detail: "You pick one while you record.")
            ForEach(templates) { Text($0.name).textStyle(.row) }
        }
        .padding(56)
        .task { templates = (try? await app.services.store.templates()) ?? [] }
    }
}
