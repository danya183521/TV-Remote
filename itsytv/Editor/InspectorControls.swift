import SwiftUI

/// The building blocks of the inspector, after those of Keynote: titled groups between thin lines,
/// sizes in short fields with their name below, choices as pictures.

struct InspectorSection<Content: View>: View {
    let title: LocalizedStringKey
    var isFirst = false
    @ViewBuilder let content: () -> Content

    init(_ title: LocalizedStringKey, isFirst: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.isFirst = isFirst
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !isFirst { Divider() }
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                content()
            }
            .padding(.vertical, 14)
        }
    }
}

/// A name on the left, its control on the right.
struct InspectorRow<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            content()
        }
        .frame(minHeight: 22)
    }
}

struct InspectorSwitch: View {
    let title: LocalizedStringKey
    @Binding var isOn: Bool

    init(_ title: LocalizedStringKey, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        InspectorRow(title) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
    }
}

struct InspectorNote: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A whole number that is typed, or changed step by step. It never shows a value the layout refused.
struct MeasureField: View {
    let title: LocalizedStringKey
    let value: Double
    let range: ClosedRange<Double>
    var unit: String?
    let commit: (Double) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    init(_ title: LocalizedStringKey, value: Double, range: ClosedRange<Double>, unit: String? = nil, commit: @escaping (Double) -> Void) {
        self.title = title
        self.value = value
        self.range = range
        self.unit = unit
        self.commit = commit
    }

    private var isFixed: Bool { range.upperBound - range.lowerBound < 1 }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 3) {
                HStack(spacing: 3) {
                    TextField("", text: $text)
                        .labelsHidden()
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.trailing)
                        .focused($isFocused)
                        .onSubmit(apply)
                        .accessibilityLabel(Text(title))
                    if let unit { Text(verbatim: unit).foregroundStyle(.tertiary) }
                }
                .font(.system(size: 12).monospacedDigit())
                .padding(.horizontal, 7)
                .frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.primary.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isFocused ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.08)), lineWidth: isFocused ? 2 : 0.5))
                Stepper(title, onIncrement: value < range.upperBound - 0.5 ? { step(1) } : nil,
                        onDecrement: value > range.lowerBound + 0.5 ? { step(-1) } : nil)
                    .labelsHidden()
                    .controlSize(.small)
            }
            Text(title).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
        }
        .disabled(isFixed)
        .opacity(isFixed ? 0.5 : 1)
        .onChange(of: isFocused) { _, focused in if !focused { apply() } }
        .onChange(of: value, initial: true) { _, _ in show() }
    }

    private func step(_ change: Double) {
        commit(min(max(value.rounded() + change, range.lowerBound), range.upperBound))
    }

    private func show() { text = "\(Int(value.rounded()))" }

    private func apply() {
        if let number = Double(text.replacingOccurrences(of: ",", with: ".")), number.rounded() != value.rounded() {
            commit(min(max(number, range.lowerBound), range.upperBound))
        }
        show()
    }
}

/// A slider between a small and a large picture of what it changes, with its value.
struct InspectorSlider: View {
    let title: LocalizedStringKey
    let value: Double
    let range: ClosedRange<Double>
    let label: String
    let change: (Double) -> Void

    init(_ title: LocalizedStringKey, value: Double, range: ClosedRange<Double>, label: String, change: @escaping (Double) -> Void) {
        self.title = title
        self.value = value
        self.range = range
        self.label = label
        self.change = change
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text(title).foregroundStyle(.secondary)
                Spacer()
                Text(verbatim: label).monospacedDigit()
            }
            .font(.system(size: 12))
            Slider(value: Binding(get: { min(max(value, range.lowerBound), range.upperBound) }, set: change), in: range)
                .controlSize(.small)
                .accessibilityLabel(Text(title))
        }
    }
}

/// A row of pictures, one of them chosen – or none, where the element is somewhere in between.
struct SymbolSegments<Value: Hashable>: View {
    struct Choice {
        var value: Value
        var symbol: String
        /// The key of its name.
        var title: String
    }

    let choices: [Choice]
    let selection: Value?
    var isEnabled = true
    let choose: (Value) -> Void
    @State private var hovered: Value?
    @Namespace private var space

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.value) { choice in
                let isChosen = isEnabled && choice.value == selection
                Button { choose(choice.value) } label: {
                    Image(systemName: choice.symbol)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isChosen ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                        .background {
                            if isChosen {
                                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.accentColor)
                                    .matchedGeometryEffect(id: "chosen", in: space)
                            } else if hovered == choice.value {
                                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.primary.opacity(0.07))
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { inside in hovered = inside ? choice.value : hovered == choice.value ? nil : hovered }
                .help(L(choice.title))
                .accessibilityLabel(L(choice.title))
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.primary.opacity(0.07)))
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: selection)
    }
}

/// A choice shown as a drawing with its name below.
struct PictureTile<Picture: View>: View {
    let title: String
    let isChosen: Bool
    let action: () -> Void
    @ViewBuilder let picture: () -> Picture
    @State private var isHovered = false

    init(title: String, isChosen: Bool, action: @escaping () -> Void, @ViewBuilder picture: @escaping () -> Picture) {
        self.title = title
        self.isChosen = isChosen
        self.action = action
        self.picture = picture
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                picture()
                    .foregroundStyle(isChosen ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(isHovered ? 0.1 : 0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 2).opacity(isChosen ? 1 : 0))
                Text(L(title))
                    .font(.system(size: 10.5))
                    .foregroundStyle(isChosen ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .animation(.easeOut(duration: 0.15), value: isChosen)
        .accessibilityLabel(L(title))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A button as wide as its share of the row, for what is done with the whole element.
struct InspectorButton: View {
    let title: LocalizedStringKey
    let symbol: String
    var role: ButtonRole?
    let action: () -> Void
    @State private var isHovered = false

    init(_ title: LocalizedStringKey, symbol: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(role: role, action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(role == .destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.primary.opacity(isHovered ? 0.12 : 0.07)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
    }
}
