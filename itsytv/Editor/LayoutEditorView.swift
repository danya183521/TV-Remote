import SwiftUI
import ItsytvCore

extension RemoteLayout {
    /// The built-in layouts are named in the user's language, the others as the user named them.
    var displayName: String { isBuiltIn ? template.title : name }
}

extension LayoutTemplate {
    /// In the user's language.
    var title: String {
        switch self {
        case .classic: L("Classic")
        case .compact: L("Compact")
        case .horizontal: L("Horizontal")
        case .media: L("Media")
        case .blank: L("Empty")
        }
    }

    var symbol: String {
        switch self {
        case .classic: "rectangle.portrait"
        case .compact: "rectangle.portrait.arrowtriangle.2.inward"
        case .horizontal: "rectangle"
        case .media: "play.rectangle"
        case .blank: "plus.rectangle.portrait"
        }
    }
}

/// What the canvas shows, apart from the layout itself.
@Observable
final class LayoutCanvasState {
    static let motion = Animation.spring(response: 0.34, dampingFraction: 0.84)
    static let zoomRange: ClosedRange<CGFloat> = 0.25...3
    static let zoomSteps: [CGFloat] = [0.5, 0.75, 1, 1.5, 2]

    /// nil fits the remote into the window.
    var zoom: CGFloat?
    var fittingZoom: CGFloat = 1
    /// Something is dragged or resized.
    var isBusy = false
    /// Escape was pressed during that; until the button is released the gesture does nothing.
    var isCancelled = false
    /// The element on its way from the catalogue.
    var incoming: Incoming?

    struct Incoming: Equatable {
        var kind: RemoteElementKind
        /// In the window.
        var location: CGPoint
        var id = UUID().uuidString
    }

    var scale: CGFloat { zoom ?? fittingZoom }

    func zoomIn() { step(1.25) }
    func zoomOut() { step(0.8) }

    func setZoom(_ value: CGFloat) { zoom = min(max(value, Self.zoomRange.lowerBound), Self.zoomRange.upperBound) }

    private func step(_ factor: CGFloat) {
        withAnimation(Self.motion) {
            setZoom(scale * factor)
        }
    }
}

struct LayoutEditorView: View {
    @Bindable var model: LayoutEditorModel
    @Bindable var canvas: LayoutCanvasState
    let apps: LayoutEditorApps
    let onSave: () -> Void
    let onCancel: () -> Void
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var showsInspector = true
    @State private var isRenaming = false
    @State private var newName = ""

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            CatalogView(model: model, canvas: canvas, apps: apps)
                .navigationSplitViewColumnWidth(min: 258, ideal: 262, max: 340)
        } detail: {
            LayoutCanvasView(model: model, canvas: canvas)
                .inspector(isPresented: $showsInspector) {
                    InspectorView(model: model, apps: apps)
                        .inspectorColumnWidth(min: 264, ideal: 280, max: 360)
                }
        }
        .overlay { dragPreview }
        .toolbar { toolbar }
        .frame(minWidth: 900, minHeight: 520)
        .alert("Rename Layout", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Rename") { model.rename(to: newName) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var dragPreview: some View {
        GeometryReader { geometry in
            if let incoming = canvas.incoming {
                let origin = geometry.frame(in: .global).origin
                DragPreview(kind: incoming.kind)
                    .fixedSize()
                    .shadow(color: .black.opacity(0.4), radius: 10, y: 5)
                    .position(x: incoming.location.x - origin.x, y: incoming.location.y - origin.y)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
        }
        .ignoresSafeArea()
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: canvas.incoming == nil)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) { layoutMenu }

        ToolbarItemGroup(placement: .navigation) {
            Button { animate(model.undo) } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                .disabled(!model.canUndo)
                .help(L("Undo") + " (⌘Z)")
            Button { animate(model.redo) } label: { Label("Redo", systemImage: "arrow.uturn.forward") }
                .disabled(!model.canRedo)
                .help(L("Redo") + " (⇧⌘Z)")
            Button { animate(model.reset) } label: { Label("Reset Layout", systemImage: "arrow.counterclockwise") }
                .disabled(!model.canReset)
                .help(String(format: L("Reset to “%@”"), model.layout.template.title))
        }
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", action: onCancel)
                .help("Discard the changes and close")
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Save", action: onSave)
                .buttonStyle(.borderedProminent)
                // Showing another layout and saving makes it the remote's.
                .disabled(!model.hasChanges)
                .help(L("Save") + " (⌘S)")
        }
        ToolbarItem(placement: .primaryAction) {
            Button { showsInspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.trailing") }
                .help("Show or hide the inspector")
        }
    }

    private var layoutMenu: some View {
        Menu {
            ForEach(model.library.layouts.filter(\.isBuiltIn)) { layoutItem($0, symbol: $0.template.symbol) }
            if !model.library.custom.isEmpty {
                Divider()
                ForEach(model.library.custom) { layoutItem($0, symbol: "person.crop.rectangle") }
            }
            Divider()
            Menu("New Layout") {
                ForEach(LayoutTemplate.allCases, id: \.self) { template in
                    Button { animate { model.create(from: template, named: L("My Layout")) } } label: {
                        Label(template.title, systemImage: template.symbol)
                    }
                }
            }
            Button("Duplicate Layout") {
                animate { model.duplicateLayout(named: String(format: L("%@ copy"), model.layout.displayName)) }
            }
            Button("Rename…") {
                newName = model.layout.name
                isRenaming = true
            }
            .disabled(model.layout.isBuiltIn)
            Button("Delete Layout", role: .destructive) { animate(model.deleteLayout) }
                .disabled(model.layout.isBuiltIn)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: model.layout.isBuiltIn ? model.layout.template.symbol : "person.crop.rectangle")
                Text(model.layout.displayName).lineLimit(1)
                if model.hasChanges {
                    Circle().fill(.orange).frame(width: 6, height: 6)
                        .accessibilityLabel(L("Unsaved changes"))
                }
            }
            .frame(maxWidth: 220)
            .padding(.horizontal, 4)
        }
        .menuIndicator(.visible)
        .help("Choose, create and manage layouts")
    }

    private func layoutItem(_ layout: RemoteLayout, symbol: String) -> some View {
        Toggle(isOn: Binding(get: { model.library.activeID == layout.id }, set: { _ in animate { model.show(layout.id) } })) {
            Label(layout.displayName, systemImage: symbol)
        }
    }

    private func animate(_ change: () -> Void) { withAnimation(LayoutCanvasState.motion, change) }
}

extension View {
    /// Liquid Glass for what floats over the canvas, a material before macOS 26.
    @ViewBuilder
    func floatingGlass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.stroke(.separator, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        }
    }
}
