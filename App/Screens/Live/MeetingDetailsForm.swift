import GoatolaKit
import GoatolaLook
import SwiftUI

/// The title, template and part, opened from the headline.
struct MeetingDetailsForm: View {
    let recording: Recording
    @Binding var title: String
    let templates: [Template]
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @LookScale private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            TextField("Title", text: $title)
                .textFieldStyle(.plain).textStyle(.control)
                .padding(.horizontal, 18).frame(minHeight: 44 * scale)
                .background(Capsule().fill(.look(.quietButton)))
                .onSubmit { dismiss() }
            group("Template") {
                ForEach(templates) { template in
                    RadioButton(isSelected: template.id == recording.template?.templateID) { choose(template) } label: {
                        Text(template.name).textStyle(.control)
                    }
                }
            }
            if recording.template?.myPart == .askEachTime {
                group("Your part") {
                    part("Interviewer", .interviewer)
                    part("Candidate", .candidate)
                }
            }
        }
        .padding(24)
        .frame(width: 340 * min(scale, 1.6), alignment: .leading)
        .foregroundStyle(.look(.ink))
        .background(.look(.ground))
        .onDisappear {
            Task {
                await recording.rename(title)
                // An empty title is not kept.
                title = recording.meeting.title
            }
        }
    }

    private func group(_ name: String, @ViewBuilder choices: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).textStyle(.label).accessibilityAddTraits(.isHeader)
            choices()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }

    private func part(_ name: String, _ part: MyPart) -> some View {
        RadioButton(isSelected: recording.meeting.myPart == part) {
            Task { await recording.choose(part) }
        } label: {
            Text(name).textStyle(.control)
        }
    }

    private func choose(_ template: Template) {
        guard template.id != recording.template?.templateID else { return }
        Task {
            guard let version = try? await app.services.store.templateVersions(template.id).first else {
                app.notice = "That template could not be opened. Try again."
                return
            }
            await recording.choose(version)
        }
    }
}
