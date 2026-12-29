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
    private static let grid = [SwiftUI.GridItem(.adaptive(minimum: 68), spacing: 8, alignment: .top)]

    private func matches(_ title: String) -> Bool {
        search.isEmpty || title.localizedStandardContains(search)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                let widgets = Self.widgets.filter { matches($0.title) }
                if !widgets.isEmpty {
                    section("Widgets") {
                        VStack(spacing: 8) {
                            ForEach(widgets, id: \.self) { kind in
                                source(kind) { WideCard(kind: kind, detail: kind == .volume ? "One control for both directions" : "Title, artwork and progress") { badge(kind) } }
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
                        VStack(spacing: 8) {
                            ForEach(required, id: \.self) { kind in
                                Button { select(kind) } label: {
                                    WideCard(kind: kind, detail: "Select on the remote", isSelected: model.selected?.kind == kind) {
                                        Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(.tertiary)
                                    }
                                }
                                .buttonStyle(.plain)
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
                .font(.system(size: 12, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func tiles(_ kinds: [RemoteElementKind]) -> some View {
        LazyVGrid(columns: Self.grid, alignment: .leading, spacing: 8) {
            ForEach(kinds, id: \.self) { kind in
                source(kind) { CatalogTile(kind: kind, badge: { badge(kind) }) }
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

    /// Which elements the remote has already.
    @ViewBuilder
    private func badge(_ kind: RemoteElementKind) -> some View {
        if model.layout.items.contains(where: { $0.kind == kind }) {
            Image(systemName: "checkmark")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.secondary)
                .help("On the remote")
                .transition(.scale.combined(with: .opacity))
        }
    }

    private func source<Content: View>(_ kind: RemoteElementKind, @ViewBuilder content: () -> Content) -> some View {
        content()
            .contentShape(Rectangle())
            // The card stays where it was, faint, while its element is on the way.
            .opacity(canvas.incoming?.kind == kind ? 0.35 : 1)
            .animation(.easeOut(duration: 0.15), value: canvas.incoming?.kind == kind)
            .onHover { inside in if canvas.incoming == nil { (inside ? NSCursor.openHand : NSCursor.arrow).set() } }
            // Not the system's drag and drop: this never leaves the window, and the canvas can follow every step.
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { value in
                        guard !canvas.isCancelled else {
                            canvas.incoming = nil
                            return
                        }
                        if canvas.incoming?.kind != kind {
                            NSCursor.closedHand.set()
                            canvas.incoming = .init(kind: kind, location: value.location)
                        }
                        canvas.incoming?.location = value.location
                    }
                    .onEnded { _ in
                        NSCursor.arrow.set()
                        canvas.incoming = nil
                        canvas.isCancelled = false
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

/// Keeps what scrolls away from showing through the search field and the window's buttons.
struct HardTopEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) { content.scrollEdgeEffectStyle(.hard, for: .top) } else { content }
    }
}

/// The surface all cards of the catalogue share.
private struct CardSurface: ViewModifier {
    let isHovered: Bool
    var isSelected = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        content
            .background(shape.fill(.primary.opacity(isHovered ? 0.1 : 0.05)))
            .overlay(shape.strokeBorder(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(isHovered ? 0.14 : 0.06)),
                                        lineWidth: isSelected ? 2 : 0.5))
            .animation(.easeOut(duration: 0.15), value: isHovered)
    }
}

/// A button as the remote has it, with its name. All tiles are equally high, whatever the name.
private struct CatalogTile<Badge: View>: View {
    let kind: RemoteElementKind
    @ViewBuilder let badge: () -> Badge
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 6) {
            CatalogIcon(kind: kind, isHovered: isHovered)
            Text(kind.title)
                .font(.system(size: 10))
                .foregroundStyle(isHovered ? .primary : .secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity)
                .frame(height: 27, alignment: .top)
        }
        .padding(.horizontal, 2)
        .padding(.top, 9)
        .padding(.bottom, 4)
        .modifier(CardSurface(isHovered: isHovered))
        .overlay(alignment: .topTrailing) { badge().padding(6) }
        .onHover { isHovered = $0 }
    }
}

private struct CatalogIcon: View {
    let kind: RemoteElementKind
    var isHovered = false

    var body: some View {
        if case .app(let app) = kind {
            RemoteAppIcon(app: app)
                .frame(width: 54, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
                .frame(height: 38)
        } else {
            Image(systemName: kind.symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Circle().fill(Color(white: isHovered ? 0.32 : 0.24)))
                .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
        }
    }
}

/// An element that takes the whole width, with a line about it.
private struct WideCard<Accessory: View>: View {
    let kind: RemoteElementKind
    let detail: LocalizedStringKey
    var isSelected = false
    @ViewBuilder let accessory: () -> Accessory
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            CatalogIcon(kind: kind, isHovered: isHovered)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            accessory()
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 9)
        .frame(height: 54)
        .modifier(CardSurface(isHovered: isHovered, isSelected: isSelected))
        .contentShape(Rectangle())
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
