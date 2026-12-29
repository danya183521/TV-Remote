import SwiftUI
import ItsytvCore

/// The settings of the selected element, or of the remote while nothing is selected.
struct InspectorView: View {
    let model: LayoutEditorModel
    let apps: LayoutEditorApps

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let item = model.selected {
                    // Another element gets fields of its own, not the text typed for the last one.
                    ItemInspector(model: model, apps: apps, item: item).id(item.id)
                } else {
                    RemoteInspector(model: model)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .modifier(HardTopEdge())
    }
}

private func editorAnimation(_ change: () -> Bool) {
    if !withAnimation(LayoutCanvasState.motion, change) { NSSound.beep() }
}

private struct FullWidthPicker: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.buttonSizing(.flexible)
        } else {
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// What the inspector is about.
private struct InspectorHeader<Icon: View>: View {
    let title: String
    let subtitle: String?
    var isLocked = false
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        HStack(spacing: 12) {
            icon()
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                if let subtitle {
                    HStack(spacing: 4) {
                        if isLocked { Image(systemName: "lock.fill").font(.system(size: 9)) }
                        Text(verbatim: subtitle).lineLimit(1)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 14)
        .padding(.bottom, 14)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - An element

private struct ItemInspector: View {
    let model: LayoutEditorModel
    let apps: LayoutEditorApps
    let item: RemoteItem

    private var options: RemoteElementOptions { item.options }

    var body: some View {
        header
        arrangement
        appearance
        action
        if !item.kind.isRequired {
            Divider()
            HStack(spacing: 8) {
                InspectorButton("Duplicate", symbol: "plus.square.on.square") { editorAnimation(model.duplicateSelected) }
                    .help(L("Duplicate") + " (⌘D)")
                InspectorButton("Remove", symbol: "trash", role: .destructive) { editorAnimation(model.removeSelected) }
                    .help(L("Remove") + " (⌫)")
            }
            .padding(.top, 14)
        }
    }

    @ViewBuilder
    private var header: some View {
        InspectorHeader(title: item.kind.title, subtitle: subtitle, isLocked: item.kind.isRequired) {
            if case .app(let app) = item.kind {
                RemoteAppIcon(app: app)
                    .frame(width: 58, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Image(systemName: item.kind.symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color(white: 0.24)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            }
        }
        if case .app(let app) = item.kind, !apps.apps.isEmpty, !apps.apps.contains(where: { $0.bundleID == app.bundleID }) {
            Label("This app isn’t on the Apple TV any more.", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
                .padding(.bottom, 12)
        }
    }

    private var subtitle: String? {
        if item.kind.isRequired { return L("Always on the remote") }
        return switch item.kind {
        case .button(let command): Self.commands.first { $0.commands.contains(command) }.map { L($0.title) }
        case .app: L("Apple TV app")
        default: L("Widget")
        }
    }

    // MARK: Size and place

    private var arrangement: some View {
        InspectorSection("Arrangement") {
            HStack(spacing: 8) {
                SymbolSegments(choices: Self.places, selection: model.shown.alignment(of: item.id), isEnabled: model.shown.canAlign(item.id)) { place in
                    editorAnimation { model.edit { $0.aligning(item.id, place) } }
                }
                SymbolSegments(choices: Self.moves, selection: nil) { rows in
                    editorAnimation { model.nudgeSelected(columns: 0, rows: rows) }
                }
                .frame(width: 72)
            }
            if item.isCircle { circleSize } else { size }
            if item.rect.rows == 1, !model.layout.hasRowsToItself(item.id) || item.isCircle, model.shown.rows.indices.contains(item.rect.row) {
                rowHeight
            }
        }
    }

    private static let places: [SymbolSegments<RemoteElementOptions.Alignment>.Choice] = [
        .init(value: .leading, symbol: "align.horizontal.left", title: "Left in the free room"),
        .init(value: .center, symbol: "align.horizontal.center", title: "Centered"),
        .init(value: .trailing, symbol: "align.horizontal.right", title: "Right in the free room"),
    ]

    private static let moves: [SymbolSegments<Int>.Choice] = [
        .init(value: -1, symbol: "arrow.up", title: "Move up"),
        .init(value: 1, symbol: "arrow.down", title: "Move down"),
    ]

    private var frame: CGRect { model.shown.frames()[item.id] ?? .zero }

    private var size: some View {
        HStack(spacing: 10) {
            MeasureField("Width", value: frame.width, range: model.shown.widths(of: item.id), unit: L("pt")) { new in
                editorAnimation { model.edit(key: "width-\(item.id)") { $0.resizing(item.id, width: new) } }
            }
            MeasureField("Height", value: frame.height, range: model.shown.heights(of: item.id, limit: model.limit), unit: L("pt")) { new in
                editorAnimation { model.edit(key: "height-\(item.id)") { $0.resizing(item.id, height: new, limit: model.limit) } }
            }
        }
    }

    @ViewBuilder
    private var circleSize: some View {
        let range = model.shown.widths(of: item.id)
        if range.upperBound - range.lowerBound > 1 {
            InspectorSlider("Diameter", value: frame.width, range: range, label: points(frame.width)) { new in
                _ = model.edit(key: "diameter-\(item.id)") { $0.resizing(item.id, width: new.rounded()) }
            }
        }
    }

    private var rowHeight: some View {
        let height = model.shown.rows[item.rect.row].height
        return InspectorSlider("Row height", value: height, range: 28...140, label: points(height)) { new in
            _ = model.edit(key: "row-\(item.rect.row)") { $0.settingRowHeight(item.rect.row, to: new.rounded(), limit: model.limit) }
        }
    }

    private func points(_ value: Double) -> String { "\(Int(value.rounded())) \(L("pt"))" }

    // MARK: Appearance

    @ViewBuilder
    private var appearance: some View {
        switch item.kind {
        case .button(let command):
            InspectorSection("Appearance") {
                HStack(spacing: 10) {
                    PictureTile(title: "Circle", isChosen: options.shape == .circle, action: { setShape(.circle) }) {
                        shapePicture(Circle(), width: 28, command: command)
                    }
                    PictureTile(title: "Capsule", isChosen: options.shape == .capsule, action: { setShape(.capsule) }) {
                        shapePicture(Capsule(), width: 58, command: command)
                    }
                }
                iconSize
                if options.shape == .capsule {
                    InspectorSwitch("Show name", isOn: option(\.showsLabel))
                        .help("Shown when the button is wide enough")
                }
            }
        case .volume:
            InspectorSection("Appearance") { iconSize }
        case .app:
            InspectorSection("Appearance") {
                InspectorSwitch("Show name", isOn: option(\.showsLabel))
                if options.showsLabel, frame.height < 46 {
                    InspectorNote("The name needs a button at least 46 points high.")
                }
            }
        default:
            EmptyView()
        }
    }

    private func setShape(_ shape: RemoteElementOptions.Shape) {
        editorAnimation { model.editItem(item.id) { $0.shape = shape } }
    }

    private func shapePicture<S: Shape>(_ shape: S, width: CGFloat, command: RemoteCommand) -> some View {
        shape.stroke(lineWidth: 1.5)
            .frame(width: width, height: 28)
            .overlay { Image(systemName: command.symbol(skipSeconds: options.skipSeconds)).font(.system(size: 11, weight: .medium)) }
    }

    private var iconSize: some View {
        InspectorSlider("Icon size", value: options.iconScale, range: RemoteElementOptions.iconScaleRange,
                        label: options.iconScale.formatted(.percent.precision(.fractionLength(0)))) { new in
            _ = model.editItem(item.id, key: "icon") { $0.iconScale = (new * 20).rounded() / 20 }
        }
    }

    // MARK: Action

    @ViewBuilder
    private var action: some View {
        switch item.kind {
        case .button(let command):
            let hold = Self.holdDescription(command)
            if !item.kind.isRequired || hold != nil {
                InspectorSection("Action") {
                    if !item.kind.isRequired {
                        Picker("Command", selection: Binding(get: { command }, set: { new in editorAnimation { model.assign(new, to: item.id) } })) {
                            ForEach(Self.commands, id: \.title) { group in
                                Section(L(group.title)) {
                                    ForEach(group.commands, id: \.self) { Label(L($0.title), systemImage: $0.symbol()).tag($0) }
                                }
                            }
                        }
                        .labelsHidden()
                        .modifier(FullWidthPicker())
                    }
                    if command.isSkip { skipInterval }
                    if let hold { InspectorNote(LocalizedStringKey(hold)) }
                }
            }
        case .app(let app):
            if !apps.apps.isEmpty {
                InspectorSection("Action") {
                    InspectorRow("Opens") {
                        Picker("Opens", selection: Binding(get: { app }, set: { new in
                            editorAnimation { model.edit { $0.replacing(item.id, with: .app(new)) } }
                        })) {
                            if !apps.apps.contains(app) { Text(app.name).tag(app) }
                            ForEach(apps.apps) { Text($0.name).tag($0) }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 160)
                    }
                }
            }
        case .touchpad:
            InspectorSection("Playback") {
                InspectorSwitch("Skip buttons", isOn: option(\.showsSkipButtons))
                if options.showsSkipButtons { skipInterval }
                InspectorNote("They appear while the app that is playing supports them.")
            }
        case .nowPlaying:
            InspectorSection("Content") {
                InspectorSwitch("Artwork", isOn: option(\.showsArtwork))
                InspectorSwitch("Progress", isOn: option(\.showsProgress))
                InspectorSwitch("Playback buttons", isOn: option(\.showsControls))
                InspectorNote("Shows what the app on the Apple TV reports.")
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

    private var skipInterval: some View {
        InspectorRow("Interval") {
            SymbolSegments(choices: RemoteElementOptions.skipChoices.map { .init(value: $0, symbol: "goforward.\($0)", title: "\($0)") },
                           selection: options.skipSeconds) { seconds in
                editorAnimation { model.editItem(item.id) { $0.skipSeconds = seconds } }
            }
            .frame(width: 120)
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
        InspectorHeader(title: layout.displayName,
                        subtitle: layout.isBuiltIn ? L("Built-in layout") : String(format: L("Based on “%@”"), layout.template.title)) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(white: 0.24))
                .frame(width: 40, height: 40)
                .overlay(Image(systemName: layout.isBuiltIn ? layout.template.symbol : "person.crop.rectangle")
                    .font(.system(size: 18, weight: .medium)).foregroundStyle(.white))
        }
        InspectorSection("Size of the Remote") {
            HStack(spacing: 10) {
                dimension("Width", layout.width, range: layout.minimumSize.width...max(model.limit.width, layout.minimumSize.width + 1)) {
                    CGSize(width: $0, height: model.layout.height)
                }
                dimension("Height", layout.height, range: layout.minimumSize.height...max(model.limit.height, layout.minimumSize.height + 1)) {
                    CGSize(width: model.layout.width, height: $0)
                }
            }
            .help(String(format: L("From %lld × %lld to %lld × %lld points – what the elements need and what your screen has room for."),
                         Int(layout.minimumSize.width.rounded(.up)), Int(layout.minimumSize.height.rounded(.up)),
                         Int(model.limit.width), Int(model.limit.height)))
            HStack(spacing: 8) {
                proportion("Tall", 340.0 / 637)
                proportion("Square", 1)
                proportion("Wide", 1.6)
            }
        }
        InspectorSection("Room for Elements") {
            HStack(spacing: 10) {
                MeasureField("Rows", value: Double(layout.rows.count), range: 1...Double(RemoteLayout.rowRange.upperBound)) { new in
                    steps(Int(new) - layout.rows.count) { $0 > 0 ? $1.addingRow(limit: model.limit) : $1.removingLastPossibleRow() }
                }
                MeasureField("Columns", value: Double(layout.columnCount),
                             range: Double(RemoteLayout.columnRange.lowerBound)...Double(RemoteLayout.columnRange.upperBound)) { new in
                    let change = Int(new) - layout.columnCount
                    // They come in pairs.
                    steps(change.signum() * (abs(change) + 1) / 2) {
                        $0 > 0 ? $1.addingColumns(.trailing, limit: model.limit) : $1.removingColumns(.trailing) ?? $1.removingColumns(.leading)
                    }
                }
            }
            InspectorNote("Select an element to change it, or drag a new one from the left.")
        }
        if model.canReset {
            Divider()
            InspectorButton("Reset Layout", symbol: "arrow.counterclockwise") { withAnimation(LayoutCanvasState.motion) { model.reset() } }
                .padding(.top, 14)
        }
    }

    /// One step after the other, as far as it goes.
    private func steps(_ count: Int, _ step: @escaping (Int, RemoteLayout) -> RemoteLayout?) {
        editorAnimation {
            model.edit { start in
                var layout = start
                for _ in 0..<abs(count) {
                    guard let next = step(count, layout) else { return layout == start ? nil : layout }
                    layout = next
                }
                return layout
            }
        }
    }

    private func dimension(_ title: LocalizedStringKey, _ value: Double, range: ClosedRange<Double>,
                           size: @escaping (Double) -> CGSize) -> some View {
        MeasureField(title, value: value, range: range, unit: L("pt")) { new in
            editorAnimation { model.edit(key: "size-\(title)") { $0.resized(to: size(new), limit: model.limit) } }
        }
    }

    /// Keeps the area of the remote and changes its shape.
    private func proportion(_ title: String, _ ratio: Double) -> some View {
        PictureTile(title: title, isChosen: abs(log(layout.width / layout.height / ratio)) < 0.06, action: {
            editorAnimation {
                model.edit { layout in
                    let area = layout.width * layout.height
                    let height = min((area / ratio).squareRoot(), model.limit.height, model.limit.width / ratio)
                    return layout.resized(to: CGSize(width: height * ratio, height: height).rounded, limit: model.limit)
                }
            }
        }) {
            let height = min(30, 40 / ratio)
            RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(lineWidth: 1.5)
                .frame(width: height * ratio, height: height)
        }
    }
}
