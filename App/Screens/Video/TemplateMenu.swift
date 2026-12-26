import GoatolaKit
import GoatolaLook
import SwiftUI

/// Shows the template the note will use and changes it.
struct TemplateMenu: View {
    let chosenID: String?
    let onChoose: (Template) -> Void
    @Environment(AppModel.self) private var app
    @State private var templates: [Template] = []

    var body: some View {
        let name = templates.first { $0.id == chosenID }?.name
        Menu {
            ForEach(templates) { template in
                Toggle(
                    template.name,
                    isOn: Binding { template.id == chosenID } set: { _ in
                        if template.id != chosenID { onChoose(template) }
                    })
            }
        } label: {
            Text(verbatim: name.map { "\($0) template" } ?? "Choose a template")
                .textStyle(.navigation).foregroundStyle(.look(.gray)).lineLimit(1)
        }
        .menuStyle(.button).menuIndicator(.hidden).fixedSize()
        .help("Choose the template for this note")
        .accessibilityLabel(Text(verbatim: name.map { "Template, \($0)" } ?? "Choose a template"))
        .task { templates = (try? await app.services.store.templates()) ?? [] }
    }
}
