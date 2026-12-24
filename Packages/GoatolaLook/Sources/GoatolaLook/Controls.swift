import SwiftUI

/// The rounded button in every look the design has.
public struct LookButtonStyle: ButtonStyle {
    public enum Kind: Sendable, Hashable, CaseIterable {
        case main
        case quiet
        /// Stop recording, on the recording panel.
        case recording
        /// Play from a moment in the meeting.
        case marigold
        /// The main and quiet buttons on a marigold panel that stays marigold in dark mode.
        case mainOnMarigold
        case quietOnMarigold

        var fill: Palette {
            switch self {
            case .main: .ink
            case .quiet: .quietButton
            case .recording: .recordingButton
            case .marigold: .marigold
            case .mainOnMarigold: .onMarigold
            case .quietOnMarigold: .onMarigoldQuietButton
            }
        }

        var text: Palette {
            switch self {
            case .main: .ground
            case .quiet: .ink
            case .recording: .recordingButtonText
            case .marigold, .quietOnMarigold: .onMarigold
            case .mainOnMarigold: .onMarigoldButtonText
            }
        }
    }

    public enum Size: Sendable, Hashable {
        /// Beside headlines and on panels.
        case large
        /// Inside a page.
        case regular
        /// Beside the Ask field.
        case field

        var height: CGFloat {
            switch self {
            case .large: 46
            case .regular: 44
            case .field: 50
            }
        }

        var padding: CGFloat { self == .regular ? 20 : 22 }
    }

    let kind: Kind
    let size: Size
    let fillsWidth: Bool
    @Environment(\.isEnabled) private var isEnabled
    @LookScale private var scale

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textStyle(.button)
            .foregroundStyle(.look(kind.text))
            .padding(.horizontal, size.padding)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: size.height * scale)
            .background(Capsule(style: .circular).fill(.look(kind.fill)))
            .contentShape(Capsule(style: .circular))
            .contentShape(.focusEffect, Capsule(style: .circular))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
    }
}

extension ButtonStyle where Self == LookButtonStyle {
    public static func look(
        _ kind: LookButtonStyle.Kind, size: LookButtonStyle.Size = .large, fillsWidth: Bool = false
    ) -> LookButtonStyle {
        LookButtonStyle(kind: kind, size: size, fillsWidth: fillsWidth)
    }
}

/// The square checkbox. The label keeps whatever text style it was given.
public struct LookCheckboxStyle: ToggleStyle {
    let spacing: CGFloat
    @LookScale private var scale

    public func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: spacing) {
                CheckboxMark(isOn: configuration.isOn)
                    .frame(width: 18 * scale, height: 18 * scale)
                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

extension ToggleStyle where Self == LookCheckboxStyle {
    public static func lookCheckbox(spacing: CGFloat = 12) -> LookCheckboxStyle { LookCheckboxStyle(spacing: spacing) }
}

private struct CheckboxMark: View {
    let isOn: Bool

    var body: some View {
        if isOn {
            RoundedRectangle(cornerRadius: 2.5)
                .fill(.look(.ink))
                .overlay { Checkmark().stroke(.look(.ground), lineWidth: 2.4).padding(3.4) }
        } else {
            RoundedRectangle(cornerRadius: 2.5)
                .fill(.look(.controlFill))
                .strokeBorder(.look(.controlBorder), lineWidth: 1)
        }
    }
}

/// The check in checkboxes and beside finished setup steps.
public struct Checkmark: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.56))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.34, y: rect.minY + rect.height * 0.88))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.08))
        }
    }
}

/// One choice in a group. The label keeps whatever text style it was given.
public struct RadioButton<Label: View>: View {
    private let isSelected: Bool
    private let spacing: CGFloat
    private let action: () -> Void
    private let label: Label
    @LookScale private var scale

    public init(
        isSelected: Bool, spacing: CGFloat = 12, action: @escaping () -> Void, @ViewBuilder label: () -> Label
    ) {
        self.isSelected = isSelected
        self.spacing = spacing
        self.action = action
        self.label = label()
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: spacing) {
                Circle()
                    .fill(.look(isSelected ? .ground : .controlFill))
                    .strokeBorder(.look(isSelected ? .ink : .controlBorder), lineWidth: isSelected ? 1.5 : 1)
                    .overlay { if isSelected { Circle().fill(.look(.ink)).padding(3.5 * scale) } }
                    .frame(width: 18 * scale, height: 18 * scale)
                label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
