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
    @State private var guides: [AlignmentGuide] = []
    /// The zoom when the fingers came down.
    @State private var pinchStart: CGFloat?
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
        var edges: RemoteEdges
        var isBlocked = false
    }

    private struct RemoteResize { var edges: RemoteEdges }

    private struct Anchor {
        var scale: CGFloat
        var origin: CGPoint
    }

    private static let space = "canvas"
    /// Room for the handles and the plus buttons; below also for the zoom bar.
    private static let margin = EdgeInsets(top: 54, leading: 76, bottom: 108, trailing: 76)

    /// How close to a guide something catches, in points on the screen.
    private static let snapDistance: CGFloat = 6

    private var isEditing: Bool { drag != nil || resize != nil }

    /// With ⌘ held nothing catches, as in Keynote.
    private func snap(_ scale: CGFloat) -> Double {
        NSEvent.modifierFlags.contains(.command) ? 0 : Double(Self.snapDistance / scale)
    }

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
            guard let incoming else { return endDrag(commit: !canvas.isCancelled) }
            if visibleFrame.contains(incoming.location) { bringIn(incoming) } else { endDrag(commit: false) }
        }
        .onChange(of: fittingScale(in: viewport), initial: true) { _, fitting in canvas.fittingZoom = fitting }
        .onChange(of: isEditing || remoteResize != nil) { _, busy in canvas.isBusy = busy }
        .onChange(of: canvas.isCancelled) { _, cancelled in if cancelled { cancel() } }
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { value in
                    guard !canvas.isBusy else { return }
                    if pinchStart == nil { pinchStart = canvas.scale }
                    canvas.setZoom((pinchStart ?? 1) * value.magnification)
                }
                .onEnded { _ in pinchStart = nil })
        .background(Rectangle().fill(.background.secondary).ignoresSafeArea())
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

            zones(besides: layout, scale: scale)
            landing(layout, frames: frames, scale: scale)

            ForEach(layout.items) { item in
                if let frame = frames[item.id] { element(item, frame: frame, scale: scale) }
            }
            ForEach(layout.items) { item in
                if let frame = frames[item.id] { handleArea(item, frame: frame, layout: layout, scale: scale) }
            }
            if let selected = model.selected, drag == nil, let frame = frames[selected.id] {
                SelectionFrame(
                    frame: frame.scaled(scale),
                    outline: ElementOutline(selected, size: frame.size, scale: scale),
                    isCircle: selected.isCircle,
                    isResizing: resize != nil,
                    isBlocked: resize?.isBlocked ?? false,
                    canRemove: !selected.kind.isRequired,
                    space: Self.space,
                    onResize: { edges, translation in pull(selected.id, edges, translation, scale: scale) },
                    onResizeEnd: endResize,
                    onRemove: { withAnimation(LayoutCanvasState.motion) { _ = model.removeSelected() } })
                    .transaction { if resize != nil { $0.animation = Self.follow } }
                    .transition(.opacity)
                if resize != nil {
                    SizeBadge(size: selected.isCircle ? CGSize(width: frame.width, height: frame.width) : frame.size)
                        .position(x: frame.midX * scale, y: frame.height * scale > 90 ? frame.midY * scale : frame.maxY * scale + 24)
                        .transaction { $0.animation = nil }
                }
            }
            GuideLines(guides: isEditing ? guides : [], scale: scale)
            remoteHandles(layout, size: size, scale: scale)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
        .environment(\.windowColorScheme, colorScheme)
        .animation(remoteResize == nil ? LayoutCanvasState.motion : nil, value: layout)
    }

    /// Close behind the pointer, soft enough for the steps of a neighbour that gives way.
    private static let follow = Animation.interactiveSpring(response: 0.12, dampingFraction: 0.9)

    /// The remote's own view at the preview's scale. It takes no clicks and has no gestures. The one that
    /// is dragged leaves its place and follows the pointer, and glides from there to where it is dropped.
    private func element(_ item: RemoteItem, frame: CGRect, scale: CGFloat) -> some View {
        let lifted = drag.flatMap { $0.id == item.id && !$0.isIncoming ? $0 : nil }
        let start = lifted == nil ? frame : model.layout.frames()[item.id] ?? frame
        let isHeld = lifted != nil, isResized = resize?.id == item.id
        return RemoteElementView(item: isHeld ? model.layout[item.id] ?? item : item, size: start.size, context: .preview)
            .frame(width: start.width, height: start.height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: start.width * scale, height: start.height * scale, alignment: .topLeading)
            // Before the offset: the scale would move the element away from the pointer otherwise.
            .scaleEffect(isHeld ? 1.04 : 1)
            .shadow(color: .black.opacity(isHeld ? 0.55 : 0), radius: isHeld ? 16 : 0, y: isHeld ? 10 : 0)
            .opacity(isIncoming(item.id) ? 0.7 : lifted.map { $0.drop == nil ? 0.55 : 0.92 } ?? 1)
            .offset(x: start.minX * scale + (lifted?.translation.width ?? 0), y: start.minY * scale + (lifted?.translation.height ?? 0))
            .transaction { if isHeld { $0.animation = nil } else if isResized { $0.animation = Self.follow } }
            .zIndex(isHeld ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.scale(scale: 0.8).combined(with: .opacity))
    }

    private func isIncoming(_ id: String) -> Bool { drag.map { $0.id == id && $0.isIncoming } ?? false }

    // MARK: Where a dragged element can go

    /// The free room, only while something is dragged: at rest the preview is the remote and nothing else.
    @ViewBuilder
    private func zones(besides layout: RemoteLayout, scale: CGFloat) -> some View {
        if let drag, let kind = canvas.incoming?.kind ?? model.layout[drag.id]?.kind {
            // Without those that an element making room has just moved into.
            let zones = model.layout.dropZones(for: kind, ignoring: drag.id).filter { zone in
                !layout.items.contains { $0.id != drag.id && $0.rect.intersects(zone) }
            }
            ForEach(zones, id: \.self) { zone in
                let frame = model.layout.cellFrame(zone).scaled(scale)
                let shape = RoundedRectangle(cornerRadius: min(16 * scale, min(frame.width, frame.height) / 2), style: .continuous)
                shape.fill(.white.opacity(0.055))
                    .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 1))
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
            .transition(.opacity)
            .allowsHitTesting(false)
        }
    }

    /// Where the dragged element will land, in its own shape and size, with the element itself faintly in it.
    @ViewBuilder
    private func landing(_ layout: RemoteLayout, frames: [String: CGRect], scale: CGFloat) -> some View {
        if let drag, let drop = drag.drop, let item = layout[drop.itemID], let own = frames[drop.itemID] {
            let frame = own.scaled(scale)
            let outline = ElementOutline(item, size: own.size, scale: scale)
            let (color, symbol): (Color, String?) = switch drop.effect {
            case .place, .push: (.accentColor, nil)
            case .swap: (.accentColor, "arrow.left.arrow.right")
            case .replace: (.orange, "arrow.2.squarepath")
            }
            ZStack {
                outline.fill(color.opacity(0.24))
                if !drag.isIncoming {
                    RemoteElementView(item: item, size: own.size, context: .preview)
                        .frame(width: own.width, height: own.height)
                        .scaleEffect(scale)
                        .opacity(0.4)
                }
                outline.inset(by: -3).strokeBorder(color, lineWidth: 2)
            }
            .overlay(alignment: .topTrailing) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(color))
                        .offset(x: 9, y: -9)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
        }
    }

    // MARK: Dragging

    /// The invisible area over an element that takes the clicks and drags.
    private func handleArea(_ item: RemoteItem, frame: CGRect, layout: RemoteLayout, scale: CGFloat) -> some View {
        let outline = ElementOutline(item, size: frame.size, scale: scale)
        let frame = frame.scaled(scale)
        let isHovered = hoveredID == item.id && drag == nil && resize == nil && model.selectedID != item.id
        return outline.inset(by: -2)
            .strokeBorder(Color.accentColor.opacity(isHovered ? 0.75 : 0), lineWidth: 1.5)
            .animation(.easeOut(duration: 0.12), value: isHovered)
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
                    .onEnded { _ in
                        endDrag(commit: true)
                        canvas.isCancelled = false
                    })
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
        guard !canvas.isCancelled else { return }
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
        let drop = layout.dragging(id, by: translation, pointer: pointer, limit: model.limit, snap: snap(scale))
        show(drop, translation: value.translation, id: id)
    }

    private func bringIn(_ incoming: LayoutCanvasState.Incoming) {
        guard !canvas.isCancelled else { return }
        if drag == nil {
            anchor = Anchor(scale: canvas.scale, origin: currentOrigin(scale: canvas.scale))
            drag = Drag(id: incoming.id, isIncoming: true)
            model.select(nil)
        }
        guard let anchor else { return }
        let pointer = CGPoint(x: (incoming.location.x - contentFrame.minX - anchor.origin.x) / anchor.scale,
                              y: (incoming.location.y - contentFrame.minY - anchor.origin.y) / anchor.scale)
        let drop = model.layout.dragging(incoming.kind, id: incoming.id, pointer: pointer, limit: model.limit, snap: snap(anchor.scale))
        show(drop, translation: .zero, id: incoming.id)
    }

    private func show(_ drop: RemoteLayout.Drop?, translation: CGSize, id: String) {
        drag?.translation = translation
        guard drag?.drop != drop else { return }
        if drop != nil, drag?.drop?.rect != drop?.rect {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .drawCompleted)
        }
        // Animated, so that the landing place and the elements that make room glide.
        withAnimation(LayoutCanvasState.motion) {
            drag?.drop = drop
            model.preview(drop?.layout)
            guides = drop.map { $0.layout.guides(for: id) } ?? []
        }
    }

    private func endDrag(commit: Bool) {
        guard let drag else { return }
        NSCursor.arrow.set()
        withAnimation(LayoutCanvasState.motion) {
            if commit, drag.drop != nil { model.commitPreview(selecting: drag.id) } else { model.preview(nil) }
            self.drag = nil
            anchor = nil
            guides = []
        }
        if commit || drag.isIncoming { hoveredID = nil }
    }

    private func currentOrigin(scale: CGFloat) -> CGPoint {
        let layout = model.layout
        return Self.place(CGSize(width: layout.width * scale, height: layout.height * scale), in: viewport).origin
    }

    /// Escape: everything goes back, and the rest of the gesture is ignored.
    private func cancel() {
        endDrag(commit: false)
        withAnimation(LayoutCanvasState.motion) {
            model.preview(nil)
            resize = nil
            remoteResize = nil
            anchor = nil
            guides = []
        }
    }

    // MARK: Resizing an element

    private func pull(_ id: String, _ edges: RemoteEdges, _ translation: CGSize, scale: CGFloat) {
        guard !canvas.isCancelled else { return }
        if resize == nil {
            anchor = Anchor(scale: scale, origin: currentOrigin(scale: scale))
            resize = ElementResize(id: id, edges: edges)
        }
        let distance = CGSize(width: translation.width / scale, height: translation.height / scale)
        guard let pull = model.layout.pulling(id, edges, by: distance, snap: snap(scale)) else {
            // Stays at the last size that works, and says that there is no going further.
            resize?.isBlocked = true
            return
        }
        let found = pull.layout.guides(for: id, moving: edges)
        if !found.isEmpty, found != guides { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        guides = found
        resize?.isBlocked = pull.isBlocked
        model.preview(pull.layout)
    }

    private func endResize() {
        withAnimation(LayoutCanvasState.motion) {
            model.commitPreview()
            resize = nil
            anchor = nil
            guides = []
        }
        canvas.isCancelled = false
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

            if remoteResize == nil, model.selectedID == nil {
                AddLineButton(title: "Add a column on the left") { grow { $0.addingColumns(.leading, limit: model.limit) } }
                    .position(x: -42, y: size.height / 2)
                AddLineButton(title: "Add a column on the right") { grow { $0.addingColumns(.trailing, limit: model.limit) } }
                    .position(x: size.width + 42, y: size.height / 2)
                AddLineButton(title: "Add a row at the bottom") { grow { $0.addingRow(limit: model.limit) } }
                    .position(x: size.width / 2, y: size.height + 41)
            } else if remoteResize != nil {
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
                        guard !canvas.isCancelled else { return }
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
                        canvas.isCancelled = false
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
                .padding(.top, 9)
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

/// The shape of an element as the remote draws it, at the preview's scale.
struct ElementOutline: InsettableShape {
    var radius: CGFloat
    private var inset: CGFloat = 0

    init(_ item: RemoteItem, size: CGSize, scale: CGFloat) {
        let side = min(size.width, size.height)
        let corner: CGFloat = switch item.kind {
        case .touchpad: min(RemoteMetrics.touchCorner, size.height / 4)
        case .nowPlaying: min(22, size.height / 2.6)
        case .app: min(12, size.height * 0.26)
        case .button where item.options.shape == .circle: side / 2
        default: side <= RemoteCapsule.largestRadius * 2 ? side / 2 : RemoteCapsule.largestRadius
        }
        radius = corner * scale
    }

    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: inset, dy: inset)
        let radius = min(max(radius - inset, 0), min(rect.width, rect.height) / 2)
        // A circle and the ends of a capsule are round; everything else has the softer corners of the system.
        let style: RoundedCornerStyle = radius >= min(rect.width, rect.height) / 2 - 0.5 ? .circular : .continuous
        return Path(roundedRect: rect, cornerRadius: radius, style: style)
    }

    func inset(by amount: CGFloat) -> ElementOutline {
        var shape = self
        shape.inset += amount
        return shape
    }
}

/// The lines that show what is aligned, in the yellow of Keynote.
private struct GuideLines: View {
    let guides: [AlignmentGuide]
    let scale: CGFloat
    private static let color = Color(red: 1, green: 0.8, blue: 0.1)

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(guides, id: \.self) { guide in
                let past: CGFloat = guide.isCentre ? 0 : 8
                let start = guide.start * scale - past, length = (guide.end - guide.start) * scale + past * 2
                let position = guide.position * scale - 0.5
                Rectangle()
                    .fill(Self.color)
                    .frame(width: guide.axis == .vertical ? 1 : length, height: guide.axis == .vertical ? length : 1)
                    .offset(x: guide.axis == .vertical ? position : start, y: guide.axis == .vertical ? start : position)
                    .transition(.opacity.animation(.easeOut(duration: 0.1)))
            }
        }
        .shadow(color: .black.opacity(0.4), radius: 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The outline of the selected element in its own shape, with handles on its edges. A circle has two:
/// it always fills the height of its row at most.
private struct SelectionFrame: View {
    let frame: CGRect
    let outline: ElementOutline
    let isCircle: Bool
    let isResizing: Bool
    let isBlocked: Bool
    let canRemove: Bool
    let space: String
    let onResize: (RemoteEdges, CGSize) -> Void
    let onResizeEnd: () -> Void
    let onRemove: () -> Void
    private static let distance: CGFloat = 4

    var body: some View {
        let box = CGSize(width: frame.width + Self.distance * 2, height: frame.height + Self.distance * 2)
        let color: Color = isBlocked ? .orange : .accentColor
        ZStack(alignment: .topLeading) {
            outline.inset(by: -Self.distance)
                .strokeBorder(color, lineWidth: 2)
                .frame(width: frame.width, height: frame.height)
                .offset(x: Self.distance, y: Self.distance)
                .allowsHitTesting(false)
            ForEach(RemoteEdges.handles, id: \.self) { edges in
                // The remove badge takes the top left corner.
                if !(edges == [.top, .leading] && canRemove), fits(edges, in: box) {
                    handle(edges, color: color).position(place(edges, in: box))
                }
            }
            if canRemove, !isResizing {
                Button(action: onRemove) {
                    Image(systemName: "minus")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(.black)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color(white: 0.9)))
                        .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                        .contentShape(Circle().inset(by: -2))
                }
                .buttonStyle(.plain)
                .help(L("Remove") + " (⌫)")
                .accessibilityLabel(L("Remove"))
                // A little outside, clear of the handle in the middle of a low element.
                .position(CGPoint(x: place([.top, .leading], in: box).x / 2, y: place([.top, .leading], in: box).y / 2))
                .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: box.width, height: box.height)
        .offset(x: frame.minX - Self.distance, y: frame.minY - Self.distance)
        .animation(.easeOut(duration: 0.15), value: isBlocked)
    }

    private func fits(_ edges: RemoteEdges, in size: CGSize) -> Bool {
        switch edges {
        case .leading, .trailing: true
        case .top, .bottom: !isCircle && size.width >= 84
        default: !isCircle && min(size.width, size.height) >= 72
        }
    }

    /// On the outline itself, also where its corners are round.
    private func place(_ edges: RemoteEdges, in size: CGSize) -> CGPoint {
        let isCorner = edges.contains(where: [.leading, .trailing]) && edges.contains(where: [.top, .bottom])
        let radius = min(outline.radius + Self.distance, min(size.width, size.height) / 2)
        let inset = 1 + (isCorner ? radius * (1 - 0.7071) : 0)
        return CGPoint(x: edges.contains(.leading) ? inset : edges.contains(.trailing) ? size.width - inset : size.width / 2,
                       y: edges.contains(.top) ? inset : edges.contains(.bottom) ? size.height - inset : size.height / 2)
    }

    private func handle(_ edges: RemoteEdges, color: Color) -> some View {
        ResizeHandle(edges: edges, color: color)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named(space))
                    .onChanged { onResize(edges, $0.translation) }
                    .onEnded { _ in onResizeEnd() })
    }
}

private struct ResizeHandle: View {
    let edges: RemoteEdges
    let color: Color
    @State private var isHovered = false

    var body: some View {
        Circle()
            .fill(.white)
            .overlay(Circle().strokeBorder(color, lineWidth: 2))
            .frame(width: 11, height: 11)
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
            .scaleEffect(isHovered ? 1.25 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: isHovered)
            .padding(6)
            .contentShape(Rectangle())
            .onHover { inside in
                isHovered = inside
                (inside ? edges.cursor : NSCursor.arrow).set()
            }
            .accessibilityHidden(true)
    }
}

extension RemoteEdges {
    func contains(where any: RemoteEdges) -> Bool { !isDisjoint(with: any) }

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
