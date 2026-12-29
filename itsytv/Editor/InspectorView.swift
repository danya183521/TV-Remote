import SwiftUI
import ItsytvCore

/// The settings of the selected element, or of the remote while nothing is selected.
struct InspectorView: View {
    let model: LayoutEditorModel
    let apps: LayoutEditorApps

    var body: some View {
        Form {
            if let item = model.selected {
                ItemInspector(model: model, apps: apps, item: item)
            } else {
                RemoteInspector(model: model)
            }
        }
        .formStyle(.grouped)
        .controlSize(.small)
    }
}

private func editorAnimation(_ change: () -> Bool) {
    if !withAnimation(LayoutCanvasState.motion, change) { NSSound.beep() }
}

/// A number with a stepper that asks the layout before it changes.
private struct CellStepper: View {
    let title: LocalizedStringKey
    let value: Int
    /// The change by one cell, or nil when it isn't possible.
    let change: (Int) -> Bool

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                Text(verbatim: "\(value)").monospacedDigit().foregroundStyle(.primary)
                Stepper(title) { editorAnimation { change(1) } } onDecrement: { editorAnimation { change(-1) } }
                    .labelsHidden()
            }
        }
    }
}

// MARK: - An element

private struct ItemInspector: View {
    let model: LayoutEditorModel
    let apps: LayoutEditorApps
    let item: RemoteItem

    private var options: RemoteElementOptions { item.options }

    var body: some View {
        Section {
            HStack(spacing: 11) {
                icon
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.kind.title).font(.headline).lineLimit(2)
                    if item.kind.isRequired {
                        Label("Always on the remote", systemImage: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if case .app(let app) = item.kind, !apps.apps.isEmpty, !apps.apps.contains(where: { $0.bundleID == app.bundleID }) {
                Label("This app isn’t on the Apple TV any more.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        action
        placement
        appearance
        if !item.kind.isRequired {
            Section {
                Button("Duplicate") { editorAnimation(model.duplicateSelected) }
                Button("Remove", role: .destructive) { editorAnimation(model.removeSelected) }
            }
        }
    }

    @ViewBuilder
    private var icon: some View {
        if case .app(let app) = item.kind {
            RemoteAppIcon(app: app)
                .frame(width: 50, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        } else {
            Image(systemName: item.kind.symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color(white: 0.26)))
        }
    }

    // MARK: Command

    @ViewBuilder
    private var action: some View {
        switch item.kind {
        case .button(let command):
            Section("Action") {
                if item.kind.isRequired {
                    LabeledContent("Command", value: L(command.title))
                } else {
                    Picker("Command", selection: Binding(get: { command }, set: { new in editorAnimation { model.assign(new, to: item.id) } })) {
                        ForEach(Self.commands, id: \.title) { group in
                            Section(L(group.title)) {
                                ForEach(group.commands, id: \.self) { Text(L($0.title)).tag($0) }
                            }
                        }
                    }
                }
                if command.isSkip { skipPicker("Interval") }
                if let hold = Self.holdDescription(command) {
                    Text(L(hold)).font(.caption).foregroundStyle(.secondary)
                }
            }
        case .app(let app):
            Section("Action") {
                if apps.apps.isEmpty {
                    LabeledContent("Opens", value: app.name)
                } else {
                    Picker("Opens", selection: Binding(get: { app }, set: { new in
                        editorAnimation { model.edit { $0.replacing(item.id, with: .app(new)) } }
                    })) {
                        if !apps.apps.contains(app) { Text(app.name).tag(app) }
                        ForEach(apps.apps) { Text($0.name).tag($0) }
                    }
                }
            }
        case .touchpad:
            Section("Action") {
                Toggle("Skip buttons", isOn: option(\.showsSkipButtons))
                if options.showsSkipButtons { skipPicker("Interval") }
                Text("They appear while the app that is playing supports them.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .nowPlaying:
            Section("Content") {
                Toggle("Artwork", isOn: option(\.showsArtwork))
                Toggle("Progress", isOn: option(\.showsProgress))
                Toggle("Playback buttons", isOn: option(\.showsControls))
                Text("Shows what the app on the Apple TV reports.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .deviceSelector, .volume:
            EmptyView()
        }
    }

    private static let commands: [(title: String, commands: [RemoteCommand])] = [
        ("Playback", [.playPause, .previousTrack, .nextTrack, .skipBackward, .skipForward]),
        ("Navigation", [.home, .select, .up, .down, .left, .right]),
        ("Sound", [.mute, .volumeDown, .volumeUp]),
        ("System", [.power, .keyboard, .apps, .pin, .settings]),
    ]

    private static func holdDescription(_ command: RemoteCommand) -> String? {
        switch command {
        case .back: "Hold to go to the Home Screen."
        case .home: "Hold to open Control Center."
        case .select: "Hold for the options of the selected item."
        default: command.repeatsWhileHeld ? "Hold to repeat." : nil
        }
    }

    private func skipPicker(_ title: LocalizedStringKey) -> some View {
        Picker(title, selection: option(\.skipSeconds)) {
            ForEach(RemoteElementOptions.skipChoices, id: \.self) { Text(String(format: L("%lld seconds"), $0)).tag($0) }
        }
    }

    // MARK: Size and position

    private var placement: some View {
        Section("Size and Position") {
            CellStepper(title: "Width", value: item.rect.columns) { resize(columns: $0, rows: 0) }
            CellStepper(title: "Height", value: item.rect.rows) { resize(columns: 0, rows: $0) }
            CellStepper(title: "Column", value: item.rect.column + 1) { model.nudgeSelected(columns: $0, rows: 0) }
            CellStepper(title: "Row", value: item.rect.row + 1) { model.nudgeSelected(columns: 0, rows: $0) }
            if item.rect.rows == 1, model.layout.rows.indices.contains(item.rect.row) {
                let height = model.layout.rows[item.rect.row].height
                LabeledContent("Row height") {
                    Slider(value: Binding(get: { height }, set: { new in
                        _ = model.edit(key: "row-\(item.rect.row)") { $0.settingRowHeight(item.rect.row, to: new.rounded(), limit: model.limit) }
                    }), in: 28...140)
                    .frame(width: 110)
                }
            }
        }
    }

    /// Grows to the right or down and, at the edge, to the other side.
    private func resize(columns: Int, rows: Int) -> Bool {
        let rect = item.rect
        let choices = [
            GridRect(rect.column, rect.row, rect.columns + columns, rect.rows + rows),
            GridRect(rect.column - columns, rect.row - rows, rect.columns + columns, rect.rows + rows),
        ]
        return choices.contains { choice in model.edit { $0.resizing(item.id, to: choice) } }
    }

    // MARK: Appearance

    @ViewBuilder
    private var appearance: some View {
        switch item.kind {
        case .button:
            Section("Appearance") {
                Picker("Shape", selection: option(\.shape)) {
                    Label("Circle", systemImage: "circle").tag(RemoteElementOptions.Shape.circle)
                    Label("Capsule", systemImage: "capsule").tag(RemoteElementOptions.Shape.capsule)
                }
                .pickerStyle(.segmented)
                if options.shape == .circle {
                    let cell = model.layout.cellFrame(item.rect)
                    let largest = min(cell.width, cell.height)
                    if largest > 29 {
                        LabeledContent("Diameter") {
                            Slider(value: Binding(get: { min(options.diameter ?? largest, largest) }, set: { new in
                                _ = model.editItem(item.id, key: "diameter") { $0.diameter = new >= largest - 0.5 ? nil : new.rounded() }
                            }), in: 28...largest)
                            .frame(width: 110)
                        }
                    }
                    if cell.width > largest + 1 || (options.diameter ?? largest) < cell.width - 1 {
                        Picker("Alignment", selection: option(\.alignment)) {
                            Image(systemName: "align.horizontal.left").tag(RemoteElementOptions.Alignment.leading)
                                .accessibilityLabel(L("Left"))
                            Image(systemName: "align.horizontal.center").tag(RemoteElementOptions.Alignment.center)
                                .accessibilityLabel(L("Center"))
                            Image(systemName: "align.horizontal.right").tag(RemoteElementOptions.Alignment.trailing)
                                .accessibilityLabel(L("Right"))
                        }
                        .pickerStyle(.segmented)
                    }
                } else {
                    Toggle("Show name", isOn: option(\.showsLabel))
                        .help("Shown when the button is wide enough")
                }
                iconSize
            }
        case .volume:
            Section("Appearance") { iconSize }
        case .app:
            Section("Appearance") {
                Toggle("Show name", isOn: option(\.showsLabel))
                Text("The name needs a button at least 46 points high.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        default:
            EmptyView()
        }
    }

    private var iconSize: some View {
        LabeledContent("Icon size") {
            Slider(value: Binding(get: { options.iconScale }, set: { new in
                _ = model.editItem(item.id, key: "icon") { $0.iconScale = (new * 20).rounded() / 20 }
            }), in: RemoteElementOptions.iconScaleRange)
            .frame(width: 110)
        }
    }

    private func option<Value>(_ path: WritableKeyPath<RemoteElementOptions, Value>) -> Binding<Value> {
        Binding(get: { options[keyPath: path] }, set: { new in
            editorAnimation { model.editItem(item.id) { $0[keyPath: path] = new } }
        })
    }
}

// MARK: - The remote

private struct RemoteInspector: View {
    let model: LayoutEditorModel

    private var layout: RemoteLayout { model.shown }

    var body: some View {
        Section {
            LabeledContent("Layout", value: layout.displayName)
            LabeledContent("Based on", value: layout.template.title)
            if model.canReset {
                Button("Reset Layout") { withAnimation(LayoutCanvasState.motion) { model.reset() } }
            }
        }
        Section("Size of the Remote") {
            dimension("Width", layout.width, range: layout.minimumSize.width...max(model.limit.width, layout.minimumSize.width + 1)) {
                CGSize(width: $0, height: model.layout.height)
            }
            dimension("Height", layout.height, range: layout.minimumSize.height...max(model.limit.height, layout.minimumSize.height + 1)) {
                CGSize(width: model.layout.width, height: $0)
            }
            LabeledContent("Proportions") {
                HStack(spacing: 6) {
                    proportion("rectangle.portrait", "Tall", 340.0 / 637)
                    proportion("square", "Square", 1)
                    proportion("rectangle", "Wide", 1.6)
                }
            }
            Text(String(format: L("From %lld × %lld to %lld × %lld points – what the elements need and what your screen has room for."),
                        Int(layout.minimumSize.width.rounded(.up)), Int(layout.minimumSize.height.rounded(.up)),
                        Int(model.limit.width), Int(model.limit.height)))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Section("Grid") {
            CellStepper(title: "Rows", value: layout.rows.count) { change in
                model.edit { change > 0 ? $0.addingRow(limit: model.limit) : $0.removingLastPossibleRow() }
            }
            CellStepper(title: "Columns", value: layout.columnCount) { change in
                model.edit { change > 0 ? $0.addingColumns(.trailing, limit: model.limit)
                    : $0.removingColumns(.trailing) ?? $0.removingColumns(.leading) }
            }
            Text("Select an element to change it, or drag a new one from the left.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func dimension(_ title: LocalizedStringKey, _ value: Double, range: ClosedRange<Double>,
                           size: @escaping (Double) -> CGSize) -> some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                Slider(value: Binding(get: { min(max(value, range.lowerBound), range.upperBound) }, set: { new in
                    _ = model.edit(key: "size-\(title)") { $0.resized(to: size(new.rounded()), limit: model.limit) }
                }), in: range)
                .frame(width: 84)
                SizeField(value: value) { new in
                    withAnimation(LayoutCanvasState.motion) {
                        _ = model.edit { $0.resized(to: size(new), limit: model.limit) }
                    }
                }
            }
        }
    }

    /// Keeps the area of the remote and changes its shape.
    private func proportion(_ symbol: String, _ title: String, _ ratio: Double) -> some View {
        Button {
            withAnimation(LayoutCanvasState.motion) {
                _ = model.edit { layout in
                    let area = layout.width * layout.height
                    let height = min((area / ratio).squareRoot(), model.limit.height, model.limit.width / ratio)
                    return layout.resized(to: CGSize(width: height * ratio, height: height).rounded, limit: model.limit)
                }
            }
        } label: {
            Image(systemName: symbol).frame(width: 22)
        }
        .help(L(title))
        .accessibilityLabel(L(title))
    }
}

/// A size typed in points, taken over with Return or when the field is left.
private struct SizeField: View {
    let value: Double
    let commit: (Double) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("", text: $text)
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: 52)
            .focused($isFocused)
            .onSubmit(apply)
            .onChange(of: isFocused) { _, focused in if !focused { apply() } }
            .onChange(of: value, initial: true) { _, _ in show() }
    }

    private func show() { text = "\(Int(value.rounded()))" }

    private func apply() {
        if let number = Double(text), number != value.rounded() { commit(number) }
        show()
    }
}
