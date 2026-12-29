import SwiftUI
import ItsytvCore

/// The remote in the middle of the editor: select, drag, resize.
struct LayoutCanvasView: View {
    let model: LayoutEditorModel
    @Bindable var canvas: LayoutCanvasState
    @State private var hoveredID: String?
    @State private var drag: Drag?
    @State private var resize: ElementResize?
    @State private var remoteResize: RemoteResize?
    /// The remote as it was when a drag began. Until it ends the zoom and the top-left corner stay put,
    /// so that nothing slides away under the pointer.
    @State private var anchor: Anchor?
    @Environment(\.colorScheme) private var colorScheme
    /// The canvas and what it scrolls, in the window.
    @State private var visibleFrame: CGRect = .zero
    @State private var contentFrame: CGRect = .zero
    private var viewport: CGSize { visibleFrame.size }

    private struct Drag {
        var id: String
        /// From the catalogue: the system draws the element at the pointer.
        var isIncoming = false
        var translation: CGSize = .zero
        var drop: RemoteLayout.Drop?
    }

    private struct ElementResize {
        var id: String
        var isBlocked = false
    }

    private struct RemoteResize { var edges: RemoteEdges }

    private struct Anchor {
        var scale: CGFloat
        var origin: CGPoint
    }

    private static let space = "canvas"
    /// Room for the handles and the plus buttons; below also for the zoom bar.
    private static let margin = EdgeInsets(top: 34, leading: 76, bottom: 112, trailing: 76)

    private var isEditing: Bool { drag != nil || resize != nil }

    var body: some View {
        GeometryReader { geometry in
            let layout = model.shown
            let fitting = fittingScale(in: geometry.size)
            let scale = anchor?.scale ?? canvas.zoom ?? fitting
            let size = CGSize(width: layout.width * scale, height: layout.height * scale)
            let (area, centred) = Self.place(size, in: geometry.size)
            let origin = anchor.flatMap { remoteResize == nil ? $0.origin : nil } ?? centred

            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { select(nil) }
                    remote(layout, scale: scale)
                        .offset(x: origin.x, y: origin.y)
                }
                .frame(width: area.width, height: area.height, alignment: .topLeading)
                .coordinateSpace(name: Self.space)
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { contentFrame = $0 }
            }
            .scrollIndicators(.never)
        }
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { visibleFrame = $0 }
        .onChange(of: canvas.incoming) { _, incoming in
            guard let incoming else { return endDrag(commit: true) }
            if visibleFrame.contains(incoming.location) { bringIn(incoming) } else { endDrag(commit: false) }
        }
        .onChange(of: fittingScale(in: viewport), initial: true) { _, fitting in canvas.fittingZoom = fitting }
        .background(CanvasBackground())
        .overlay(alignment: .top) { hint }
        .overlay(alignment: .bottom) { zoomBar }
        .clipped()
    }

    /// The scrollable area, and where a remote of that size lies in it.
    private static func place(_ size: CGSize, in viewport: CGSize) -> (area: CGSize, origin: CGPoint) {
        let needed = CGSize(width: size.width + margin.leading + margin.trailing, height: size.height + margin.top + margin.bottom)
        let area = CGSize(width: max(viewport.width, needed.width), height: max(viewport.height, needed.height))
        return (area, CGPoint(x: margin.leading + (area.width - needed.width) / 2, y: margin.top + (area.height - needed.height) / 2))
    }

    private func fittingScale(in size: CGSize) -> CGFloat {
        let layout = model.layout
        let room = CGSize(width: size.width - Self.margin.leading - Self.margin.trailing,
                          height: size.height - Self.margin.top - Self.margin.bottom)
        return min(max(min(room.width / layout.width, room.height / layout.height), 0.3), 1.6)
    }

    private func select(_ id: String?) { withAnimation(.easeOut(duration: 0.15)) { model.select(id) } }

    // MARK: The remote

    private func remote(_ layout: RemoteLayout, scale: CGFloat) -> some View {
        let frames = layout.frames()
        let size = CGSize(width: layout.width * scale, height: layout.height * scale)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: RemoteMetrics.windowCorner * scale, style: .continuous)
                .fill(Color(white: 0.045))
                .overlay(RoundedRectangle(cornerRadius: RemoteMetrics.windowCorner * scale, style: .continuous)
                    .strokeBorder(.white.opacity(0.10), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.35), radius: 26, y: 12)
                .onTapGesture { select(nil) }

            if canvas.showsGrid || isEditing { grid(layout, scale: scale) }

            ForEach(layout.items) { item in
                if let frame = frames[item.id], !isFloating(item.id) {
                    element(item, frame: frame, scale: scale)
                        .opacity(isIncoming(item.id) ? 0.55 : 1)
                }
            }
            target(layout, scale: scale)
            ForEach(layout.items) { item in
                if let frame = frames[item.id] { handleArea(item, frame: frame, layout: layout, scale: scale) }
            }
            if let selected = model.selected, drag == nil {
                SelectionFrame(
                    frame: outline(selected, layout: layout, frames: frames).scaled(scale),
                    isBlocked: resize?.isBlocked ?? false,
                    canRemove: !selected.kind.isRequired,
                    space: Self.space,
                    onResize: { edges, translation in pull(selected.id, edges, translation, scale: scale) },
                    onResizeEnd: endResize,
                    onRemove: { withAnimation(LayoutCanvasState.motion) { _ = model.removeSelected() } })
            }
            floating(scale: scale)
            remoteHandles(layout, size: size, scale: scale)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
        .environment(\.windowColorScheme, colorScheme)
        .animation(remoteResize == nil ? LayoutCanvasState.motion : nil, value: layout)
    }

    /// The remote's own view at the preview's scale. It takes no clicks and has no gestures.
    private func element(_ item: RemoteItem, frame: CGRect, scale: CGFloat, isLifted: Bool = false) -> some View {
        RemoteElementView(item: item, size: frame.size, context: .preview)
            .frame(width: frame.width, height: frame.height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: frame.width * scale, height: frame.height * scale, alignment: .topLeading)
            // Before the offset: the scale would move the element away from the pointer otherwise.
            .scaleEffect(isLifted ? 1.05 : 1)
            .offset(x: frame.minX * scale, y: frame.minY * scale)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    private func isFloating(_ id: String) -> Bool { drag.map { $0.id == id && !$0.isIncoming } ?? false }
    private func isIncoming(_ id: String) -> Bool { drag.map { $0.id == id && $0.isIncoming } ?? false }

    /// The cells of a circle, the drawn frame of an element that stretches past its cells.
    private func outline(_ item: RemoteItem, layout: RemoteLayout, frames: [String: CGRect]) -> CGRect {
        item.kind.stretches ? frames[item.id] ?? layout.cellFrame(item.rect) : layout.cellFrame(item.rect)
    }

    // MARK: Grid

    /// Faint while looking, and lit where the dragged element can go.
    private func grid(_ layout: RemoteLayout, scale: CGFloat) -> some View {
        let free = isEditing ? layout.freeCells(ignoring: drag?.id ?? resize?.id) : []
        return Canvas { context, _ in
            for row in layout.rows.indices {
                for column in 0..<layout.columnCount {
                    let cell = GridRect(column, row, 1, 1)
                    let frame = layout.cellFrame(cell).scaled(scale)
                    let path = Path(roundedRect: frame, cornerRadius: min(5 * scale, frame.width / 3, frame.height / 3))
                    context.fill(path, with: .color(.white.opacity(isEditing ? 0.05 : 0.03)))
                }
            }
            for cell in free {
                let frame = layout.cellFrame(cell).scaled(scale)
                let path = Path(roundedRect: frame, cornerRadius: min(5 * scale, frame.width / 3, frame.height / 3))
                context.fill(path, with: .color(.accentColor.opacity(0.38)))
            }
        }
        .frame(width: layout.width * scale, height: layout.height * scale)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.15), value: isEditing)
    }

    /// Where the dragged element will land.
    @ViewBuilder
    private func target(_ layout: RemoteLayout, scale: CGFloat) -> some View {
        if let drop = drag?.drop, let rect = layout[drop.itemID]?.rect {
            let frame = layout.cellFrame(rect).insetBy(dx: -3, dy: -3).scaled(scale)
            let (color, symbol): (Color, String?) = switch drop.effect {
            case .place, .push: (.accentColor, nil)
            case .swap: (.accentColor, "arrow.left.arrow.right")
            case .replace: (.orange, "arrow.2.squarepath")
            }
            RoundedRectangle(cornerRadius: 12 * scale, style: .continuous)
                .fill(color.opacity(0.22))
                .overlay(RoundedRectangle(cornerRadius: 12 * scale, style: .continuous).strokeBorder(color, lineWidth: 2))
                .overlay(alignment: .topTrailing) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(color))
                            .offset(x: 8, y: -8)
                    }
                }
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
                .allowsHitTesting(false)
        }
    }

    // MARK: Dragging

    /// The invisible area over an element that takes the clicks and drags.
    private func handleArea(_ item: RemoteItem, frame: CGRect, layout: RemoteLayout, scale: CGFloat) -> some View {
        let frame = frame.scaled(scale)
        let isHovered = hoveredID == item.id && drag == nil && resize == nil && model.selectedID != item.id
        return RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(.white.opacity(isHovered ? 0.55 : 0), lineWidth: 1.5)
            .contentShape(Rectangle())
            .frame(width: frame.width, height: frame.height)
            .onHover { inside in
                if inside { hoveredID = item.id } else if hoveredID == item.id { hoveredID = nil }
                (inside ? NSCursor.openHand : NSCursor.arrow).set()
            }
            .onTapGesture { select(item.id) }
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
                    .onChanged { value in move(item.id, value, scale: scale) }
                    .onEnded { _ in endDrag(commit: true) })
            .contextMenu { itemMenu(item) }
            .offset(x: frame.minX, y: frame.minY)
            .accessibilityElement()
            .accessibilityLabel(item.kind.title)
            .accessibilityAddTraits(model.selectedID == item.id ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { select(item.id) }
    }

    @ViewBuilder
    private func itemMenu(_ item: RemoteItem) -> some View {
        if item.kind.isRequired {
            Text("Always on the remote")
        } else {
            Button("Duplicate") {
                model.select(item.id)
                withAnimation(LayoutCanvasState.motion) { _ = model.duplicateSelected() }
            }
            Button("Remove", role: .destructive) {
                model.select(item.id)
                withAnimation(LayoutCanvasState.motion) { _ = model.removeSelected() }
            }
        }
    }

    private func move(_ id: String, _ value: DragGesture.Value, scale: CGFloat) {
        let layout = model.layout
        if drag == nil {
            NSCursor.closedHand.set()
            model.select(id)
            anchor = Anchor(scale: scale, origin: currentOrigin(scale: scale))
            drag = Drag(id: id)
        }
        let origin = anchor?.origin ?? .zero
        let translation = CGSize(width: value.translation.width / scale, height: value.translation.height / scale)
        let pointer = CGPoint(x: (value.location.x - origin.x) / scale, y: (value.location.y - origin.y) / scale)
        let drop = layout.dragging(id, by: translation, pointer: pointer, limit: model.limit)
        show(drop, translation: value.translation, id: id)
    }

    private func bringIn(_ incoming: LayoutCanvasState.Incoming) {
        if drag == nil {
            anchor = Anchor(scale: canvas.scale, origin: currentOrigin(scale: canvas.scale))
            drag = Drag(id: incoming.id, isIncoming: true)
            model.select(nil)
        }
        guard let anchor else { return }
        let pointer = CGPoint(x: (incoming.location.x - contentFrame.minX - anchor.origin.x) / anchor.scale,
                              y: (incoming.location.y - contentFrame.minY - anchor.origin.y) / anchor.scale)
        let drop = model.layout.dragging(incoming.kind, id: incoming.id, pointer: pointer, limit: model.limit)
        show(drop, translation: .zero, id: incoming.id)
    }

    private func show(_ drop: RemoteLayout.Drop?, translation: CGSize, id: String) {
        drag?.translation = translation
        guard drag?.drop != drop else { return }
        if drop != nil, drag?.drop?.rect != drop?.rect {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .drawCompleted)
        }
        drag?.drop = drop
        model.preview(drop?.layout)
    }

    private func endDrag(commit: Bool) {
        guard let drag else { return }
        NSCursor.arrow.set()
        withAnimation(LayoutCanvasState.motion) {
            if commit, drag.drop != nil { model.commitPreview(selecting: drag.id) } else { model.preview(nil) }
            self.drag = nil
            anchor = nil
        }
        if commit || drag.isIncoming { hoveredID = nil }
    }

    private func currentOrigin(scale: CGFloat) -> CGPoint {
        let layout = model.layout
        return Self.place(CGSize(width: layout.width * scale, height: layout.height * scale), in: viewport).origin
    }

    /// The element under the pointer.
    @ViewBuilder
    private func floating(scale: CGFloat) -> some View {
        if let drag, !drag.isIncoming, let item = model.layout[drag.id], let frame = model.layout.frames()[drag.id] {
            element(item, frame: frame, scale: scale, isLifted: true)
                .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
                .opacity(drag.drop == nil ? 0.6 : 0.95)
                .offset(drag.translation)
                .allowsHitTesting(false)
                .transaction { $0.animation = nil }
        }
    }

    // MARK: Resizing an element

    private func pull(_ id: String, _ edges: RemoteEdges, _ translation: CGSize, scale: CGFloat) {
        let layout = model.layout
        guard let item = layout[id] else { return }
        if resize == nil {
            anchor = Anchor(scale: scale, origin: currentOrigin(scale: scale))
            resize = ElementResize(id: id)
        }
        let target = layout.rect(item.rect, pulling: edges, by: CGSize(width: translation.width / scale, height: translation.height / scale))
        if let resized = layout.resizing(id, to: target) {
            resize?.isBlocked = false
            model.preview(resized)
        } else {
            // Stays at the last size that works, and says that there is no going further.
            resize?.isBlocked = true
        }
    }

    private func endResize() {
        withAnimation(LayoutCanvasState.motion) {
            model.commitPreview()
            resize = nil
            anchor = nil
        }
    }

    // MARK: Resizing the remote

    @ViewBuilder
    private func remoteHandles(_ layout: RemoteLayout, size: CGSize, scale: CGFloat) -> some View {
        if !isEditing {
            let outside: CGFloat = 13
            remoteHandle(.leading, layout, scale).position(x: -outside, y: size.height / 2)
            remoteHandle(.trailing, layout, scale).position(x: size.width + outside, y: size.height / 2)
            remoteHandle(.bottom, layout, scale).position(x: size.width / 2, y: size.height + outside)
            remoteHandle(.top, layout, scale).position(x: size.width / 2, y: -outside)
            remoteHandle([.bottom, .trailing], layout, scale).position(x: size.width + 5, y: size.height + 5)

            if remoteResize == nil {
                AddLineButton(title: "Add a column on the left") { grow { $0.addingColumns(.leading, limit: model.limit) } }
                    .position(x: -42, y: size.height / 2)
                AddLineButton(title: "Add a column on the right") { grow { $0.addingColumns(.trailing, limit: model.limit) } }
                    .position(x: size.width + 42, y: size.height / 2)
                AddLineButton(title: "Add a row at the bottom") { grow { $0.addingRow(limit: model.limit) } }
                    .position(x: size.width / 2, y: size.height + 41)
            } else {
                SizeBadge(size: layout.size)
                    .position(x: size.width / 2, y: size.height + 41)
            }
        }
    }

    private func grow(_ change: (RemoteLayout) -> RemoteLayout?) {
        if !withAnimation(LayoutCanvasState.motion, { model.edit(change) }) { NSSound.beep() }
    }

    private func remoteHandle(_ edges: RemoteEdges, _ layout: RemoteLayout, _ scale: CGFloat) -> some View {
        RemoteEdgeHandle(edges: edges, isActive: remoteResize?.edges == edges)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        if remoteResize == nil {
                            anchor = Anchor(scale: scale, origin: .zero)
                            remoteResize = RemoteResize(edges: edges)
                            model.select(nil)
                        }
                        let scale = anchor?.scale ?? scale
                        let translation = CGSize(width: value.translation.width / scale, height: value.translation.height / scale)
                        model.preview(model.layout.resized(to: model.layout.size(pulling: edges, by: translation).rounded, limit: model.limit))
                    }
                    .onEnded { _ in
                        withAnimation(LayoutCanvasState.motion) {
                            model.commitPreview()
                            remoteResize = nil
                            anchor = nil
                        }
                    })
            .accessibilityLabel(L("Resize the remote"))
    }

    // MARK: Bars

    @ViewBuilder
    private var hint: some View {
        if let drag {
            let text = if drag.drop == nil { L("No room here") } else {
                switch drag.drop?.effect {
                case .swap: L("Release to swap")
                case .replace: L("Release to replace")
                case .push: L("Other elements will make room")
                default: L("Release to place")
                }
            }
            Text(text)
                .font(.callout.weight(.medium))
                .contentTransition(.opacity)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .floatingGlass(in: Capsule())
                .padding(.top, 14)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }

    private var zoomBar: some View {
        HStack(spacing: 2) {
            barButton("minus", "Zoom out") { canvas.zoomOut() }
            Menu {
                Button("Fit to Window") { withAnimation(LayoutCanvasState.motion) { canvas.zoom = nil } }
                Divider()
                ForEach(LayoutCanvasState.zoomSteps, id: \.self) { step in
                    Button(Double(step).formatted(.percent.precision(.fractionLength(0)))) { withAnimation(LayoutCanvasState.motion) { canvas.zoom = step } }
                }
            } label: {
                Text(Double(canvas.scale).formatted(.percent.precision(.fractionLength(0))))
                    .font(.callout.monospacedDigit())
                    .frame(width: 50)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Preview zoom. The remote itself keeps its size.")
            barButton("plus", "Zoom in") { canvas.zoomIn() }
            Divider().frame(height: 16).padding(.horizontal, 4)
            Button { canvas.showsGrid.toggle() } label: {
                Image(systemName: "grid")
                    .foregroundStyle(canvas.showsGrid ? Color.accentColor : .primary)
                    .frame(width: 26, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Show grid")
            .accessibilityAddTraits(canvas.showsGrid ? .isSelected : [])
            Divider().frame(height: 16).padding(.horizontal, 4)
            Text(verbatim: "\(Int(model.shown.width.rounded())) × \(Int(model.shown.height.rounded()))")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.trailing, 6)
                .help("Size of the remote in points")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .floatingGlass(in: Capsule())
        .padding(.bottom, 14)
    }

    private func barButton(_ symbol: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 26, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(Text(title))
    }
}

// MARK: - Parts

private struct CanvasBackground: View {
    var body: some View {
        Rectangle().fill(.background.secondary)
            .overlay {
                Canvas { context, size in
                    for x in stride(from: 12.0, to: size.width, by: 22) {
                        for y in stride(from: 12.0, to: size.height, by: 22) {
                            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.5, height: 1.5)), with: .color(.primary.opacity(0.08)))
                        }
                    }
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

/// The frame around the selected element, with a handle on every edge and corner.
private struct SelectionFrame: View {
    let frame: CGRect
    let isBlocked: Bool
    let canRemove: Bool
    let space: String
    let onResize: (RemoteEdges, CGSize) -> Void
    let onResizeEnd: () -> Void
    let onRemove: () -> Void

    var body: some View {
        let box = frame.insetBy(dx: -5, dy: -5)
        let color: Color = isBlocked ? .orange : .accentColor
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(color, lineWidth: 2)
                .allowsHitTesting(false)
            ForEach(RemoteEdges.handles, id: \.self) { edges in
                // The remove badge takes the top left corner; short edges have no room for a middle handle.
                if !(edges == [.top, .leading] && canRemove), fits(edges, in: box.size) {
                    handle(edges, color: color).position(place(edges, in: box.size))
                }
            }
            if canRemove {
                Button(action: onRemove) {
                    Image(systemName: "minus")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(.black)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color(white: 0.86)))
                        .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                }
                .buttonStyle(.plain)
                .help(L("Remove") + " (⌫)")
                .accessibilityLabel(L("Remove"))
                .position(x: 0, y: 0)
            }
        }
        .frame(width: box.width, height: box.height)
        .offset(x: box.minX, y: box.minY)
    }

    private func fits(_ edges: RemoteEdges, in size: CGSize) -> Bool {
        switch edges {
        case .top, .bottom: size.width >= 48
        case .leading, .trailing: size.height >= 48
        default: true
        }
    }

    private func place(_ edges: RemoteEdges, in size: CGSize) -> CGPoint {
        CGPoint(x: edges.contains(.leading) ? 1 : edges.contains(.trailing) ? size.width - 1 : size.width / 2,
                y: edges.contains(.top) ? 1 : edges.contains(.bottom) ? size.height - 1 : size.height / 2)
    }

    private func handle(_ edges: RemoteEdges, color: Color) -> some View {
        Circle()
            .fill(.white)
            .overlay(Circle().strokeBorder(color, lineWidth: 2))
            .frame(width: 11, height: 11)
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
            .padding(6)
            .contentShape(Rectangle())
            .onHover { inside in (inside ? edges.cursor : NSCursor.arrow).set() }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named(space))
                    .onChanged { onResize(edges, $0.translation) }
                    .onEnded { _ in onResizeEnd() })
    }
}

extension RemoteEdges {
    var cursor: NSCursor {
        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition = switch self {
            case .top: .top
            case .bottom: .bottom
            case .leading: .left
            case .trailing: .right
            case [.top, .leading]: .topLeft
            case [.top, .trailing]: .topRight
            case [.bottom, .leading]: .bottomLeft
            default: .bottomRight
            }
            return .frameResize(position: position, directions: .all)
        }
        switch self {
        case .top, .bottom: return .resizeUpDown
        case .leading, .trailing: return .resizeLeftRight
        default: return .crosshair
        }
    }
}

/// The grip on an edge or the corner of the remote.
private struct RemoteEdgeHandle: View {
    let edges: RemoteEdges
    let isActive: Bool
    @State private var isHovered = false

    private var isCorner: Bool { edges == [.bottom, .trailing] }
    private var isUpright: Bool { edges == .leading || edges == .trailing }

    var body: some View {
        Group {
            if isCorner {
                CornerGrip().stroke(style: StrokeStyle(lineWidth: 5, lineCap: .round)).frame(width: 18, height: 18)
            } else {
                Capsule().frame(width: isUpright ? 5 : 46, height: isUpright ? 46 : 5)
            }
        }
        .foregroundStyle(isActive ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(isHovered ? 0.6 : 0.28)))
        .padding(6)
        .contentShape(Rectangle())
        .scaleEffect(isHovered || isActive ? 1.1 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isHovered)
        .onHover { inside in
            isHovered = inside
            (inside ? edges.cursor : NSCursor.arrow).set()
        }
        .help("Drag to resize the remote")
        .modifier(SystemColorScheme())
    }
}

private struct CornerGrip: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(center: CGPoint(x: rect.minX, y: rect.minY), radius: rect.width, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        return path
    }
}

private struct AddLineButton: View {
    let title: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isHovered ? Color.accentColor : .primary)
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .floatingGlass(in: Circle(), interactive: true)
        .scaleEffect(isHovered ? 1.1 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isHovered)
        .onHover { isHovered = $0 }
        .help(L(title))
        .accessibilityLabel(L(title))
        .modifier(SystemColorScheme())
    }
}

/// The remote is always dark; what lies around it follows the window.
private struct SystemColorScheme: ViewModifier {
    @Environment(\.windowColorScheme) private var scheme

    func body(content: Content) -> some View { content.environment(\.colorScheme, scheme) }
}

private struct WindowColorSchemeKey: EnvironmentKey { static let defaultValue = ColorScheme.dark }

private extension EnvironmentValues {
    var windowColorScheme: ColorScheme {
        get { self[WindowColorSchemeKey.self] }
        set { self[WindowColorSchemeKey.self] = newValue }
    }
}

private struct SizeBadge: View {
    let size: CGSize

    var body: some View {
        Text(verbatim: "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))")
            .font(.callout.weight(.medium).monospacedDigit())
            .fixedSize()
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .floatingGlass(in: Capsule())
            .modifier(SystemColorScheme())
            .allowsHitTesting(false)
    }
}

extension CGRect {
    func scaled(_ scale: CGFloat) -> CGRect {
        CGRect(x: minX * scale, y: minY * scale, width: width * scale, height: height * scale)
    }
}

extension CGSize {
    var rounded: CGSize { CGSize(width: width.rounded(), height: height.rounded()) }
}
