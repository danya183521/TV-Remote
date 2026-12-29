import SwiftUI
import ItsytvCore

/// The elements by category, to drag onto the remote or to add with a double click.
struct CatalogView: View {
    let model: LayoutEditorModel
    let canvas: LayoutCanvasState
    let apps: LayoutEditorApps
    @Environment(AppIconLoader.self) private var iconLoader
    @State private var search = ""

    private struct Category: Identifiable {
        let id: String
        let kinds: [RemoteElementKind]
    }

    private static let widgets: [RemoteElementKind] = [.nowPlaying, .volume]
    private static let categories = [
        Category(id: "Playback", kinds: [.button(.playPause), .button(.previousTrack), .button(.nextTrack), .button(.skipBackward), .button(.skipForward)]),
        Category(id: "Navigation", kinds: [.button(.home), .button(.select), .button(.up), .button(.down), .button(.left), .button(.right)]),
        Category(id: "Sound", kinds: [.button(.mute), .button(.volumeDown), .button(.volumeUp)]),
        Category(id: "System", kinds: [.button(.power), .button(.keyboard), .button(.apps), .button(.pin), .button(.settings)]),
    ]
    private static let grid = [SwiftUI.GridItem(.adaptive(minimum: 66), spacing: 8, alignment: .top)]

    private func matches(_ title: String) -> Bool {
        search.isEmpty || title.localizedStandardContains(search)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                let widgets = Self.widgets.filter { matches($0.title) }
                if !widgets.isEmpty {
                    section("Widgets") {
                        VStack(spacing: 8) {
                            ForEach(widgets, id: \.self) { kind in
                                source(kind) { WidgetCard(kind: kind) }
                            }
                        }
                    }
                }
                ForEach(Self.categories) { category in
                    let kinds = category.kinds.filter { matches($0.title) }
                    if !kinds.isEmpty {
                        section(category.id) { tiles(kinds) }
                    }
                }
                appSection
                let required = RemoteElementKind.required.filter { matches($0.title) }
                if !required.isEmpty {
                    section("Always on the Remote") {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(required, id: \.self) { kind in
                                Button { select(kind) } label: {
                                    Label(kind.title, systemImage: kind.symbol)
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("Select on the remote")
                            }
                        }
                    }
                }
                if nothingFound {
                    ContentUnavailableView.search(text: search)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .modifier(HardTopEdge())
        .searchable(text: $search, placement: .sidebar, prompt: Text("Search elements"))
        .onAppear(perform: loadIcons)
        .onChange(of: apps.apps) { _, _ in loadIcons() }
    }

    private var nothingFound: Bool {
        !search.isEmpty && !(Self.widgets + Self.categories.flatMap(\.kinds) + RemoteElementKind.required).contains { matches($0.title) }
            && !apps.apps.contains { matches($0.name) }
    }

    private func loadIcons() { iconLoader.loadIcons(for: apps.apps.map { (bundleID: $0.bundleID, name: $0.name) }) }

    private func select(_ kind: RemoteElementKind) {
        model.select(model.layout.items.first { $0.kind == kind }?.id)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(L(title))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func tiles(_ kinds: [RemoteElementKind]) -> some View {
        LazyVGrid(columns: Self.grid, alignment: .leading, spacing: 10) {
            ForEach(kinds, id: \.self) { kind in
                source(kind) { CatalogTile(kind: kind) }
            }
        }
    }

    // MARK: Apps

    @ViewBuilder
    private var appSection: some View {
        let found = apps.apps.filter { matches($0.name) }
        if !found.isEmpty || search.isEmpty {
            section("Apple TV Apps") {
                if !found.isEmpty { tiles(found.map { .app($0) }) }
                if search.isEmpty { appStatus }
            }
        }
    }

    @ViewBuilder
    private var appStatus: some View {
        switch apps.status {
        case .connected:
            if apps.apps.isEmpty { waiting("Loading apps...") }
        case .connecting:
            waiting("Connecting…")
        case .disconnected:
            VStack(alignment: .leading, spacing: 7) {
                Text(apps.apps.isEmpty ? "Connect to your Apple TV to see its apps." : "The list from the last connection.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(apps.apps.isEmpty ? "Load Apps" : "Refresh", action: apps.refresh)
                    .controlSize(.small)
            }
        case .unreachable:
            Text(apps.apps.isEmpty ? "No paired Apple TV is on the network." : "The list from the last connection.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func waiting(_ text: LocalizedStringKey) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Dragging

    private func source<Content: View>(_ kind: RemoteElementKind, @ViewBuilder content: () -> Content) -> some View {
        content()
            .contentShape(Rectangle())
            // Not the system's drag and drop: this never leaves the window, and the canvas can follow every step.
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { value in
                        if canvas.incoming?.kind != kind {
                            NSCursor.closedHand.set()
                            canvas.incoming = .init(kind: kind, location: value.location)
                        }
                        canvas.incoming?.location = value.location
                    }
                    .onEnded { _ in
                        NSCursor.arrow.set()
                        canvas.incoming = nil
                    })
            .onTapGesture(count: 2) { add(kind) }
            .contextMenu { Button("Add to Remote") { add(kind) } }
            .help(String(format: L("%@ – drag onto the remote or double-click"), kind.title))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(kind.title)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { add(kind) }
    }

    private func add(_ kind: RemoteElementKind) {
        if !withAnimation(LayoutCanvasState.motion, { model.add(kind) }) { NSSound.beep() }
    }
}

/// Keeps the tiles that scroll away from showing through the search field and the window's buttons.
private struct HardTopEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) { content.scrollEdgeEffectStyle(.hard, for: .top) } else { content }
    }
}

/// A round button as the remote has it, with its name.
private struct CatalogTile: View {
    let kind: RemoteElementKind
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 5) {
            CatalogIcon(kind: kind, isHovered: isHovered)
            Text(kind.title)
                .font(.caption)
                .foregroundStyle(isHovered ? .primary : .secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: false)
                .frame(maxWidth: .infinity)
        }
        .scaleEffect(isHovered ? 1.04 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

private struct CatalogIcon: View {
    let kind: RemoteElementKind
    var isHovered = false

    var body: some View {
        if case .app(let app) = kind {
            RemoteAppIcon(app: app)
                .frame(width: 60, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
                .frame(height: 44)
        } else {
            Image(systemName: kind.symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color(white: isHovered ? 0.34 : 0.24)))
                .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
        }
    }
}

private struct WidgetCard: View {
    let kind: RemoteElementKind
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 11) {
            CatalogIcon(kind: kind, isHovered: isHovered)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(.callout.weight(.medium))
                Text(kind == .volume ? "One control for both directions" : "Title, artwork and progress")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.primary.opacity(isHovered ? 0.09 : 0.05)))
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

/// What follows the pointer from the catalogue to the remote.
struct DragPreview: View {
    let kind: RemoteElementKind

    var body: some View {
        switch kind {
        case .volume, .nowPlaying:
            Label(kind.title, systemImage: kind.symbol)
                .font(.callout.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(Capsule().fill(Color(white: 0.26)))
        default:
            CatalogIcon(kind: kind, isHovered: true)
        }
    }
}
