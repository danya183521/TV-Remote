import SwiftUI
import ItsytvCore

/// Fixed measures of the remote's controls. Where the controls go is up to the layout (`RemoteLayout`);
/// Classic is the approved 340 × 637 remote, whose order and look follow the Apple TV Remote of iOS 26.
enum RemoteMetrics {
    static let windowCorner: CGFloat = 28
    static let touchCorner: CGFloat = 26
    /// The skip icons sit inside the touch area, this far above its bottom edge.
    static let mediaRowInset: CGFloat = 12
    static let mediaIcon: CGFloat = 30
    /// The height of a tool in Classic: its icon and those of other capsules are sized from it.
    static let toolHeight: CGFloat = 36

    static let press = Animation.spring(response: 0.22, dampingFraction: 0.7)
    static let swap = Animation.spring(response: 0.32, dampingFraction: 0.86)
}

/// The remote's main screen: the elements of a layout, and over the touch area the text field and the apps.
struct RemoteScreenView: View {
    @Environment(AppleTVManager.self) private var manager
    let layout: RemoteLayout
    @State private var showingKeyboard = false
    @State private var showingApps = false
    @State private var keyboardText = ""
    /// The field opened by itself because a text field got focus on the Apple TV.
    @State private var keyboardOpenedByAppleTV = false
    @State private var appSearchText = ""
    @AppStorage("showAppsSearch") private var showAppsSearch = false
    /// Unpinned, the remote goes away like a menu when the user clicks elsewhere.
    @AppStorage(CloseOnClickOutside.key) private var closeOnClickOutside = true

    private var isConnected: Bool {
        #if DEBUG
        if AppController.previewsLayout { return true }
        #endif
        return manager.connectionStatus == .connected
    }

    private var context: RemoteElementContext {
        RemoteElementContext(
            isInteractive: true, isConnected: isConnected,
            isTouchEnabled: isConnected && !showingKeyboard && !showingApps,
            showingKeyboard: showingKeyboard, showingApps: showingApps, isPinned: !closeOnClickOutside,
            // With no Settings button in the layout its menu moves into the Apple TV's.
            deviceMenuHasSettings: !layout.items.contains { $0.kind == .button(.settings) },
            perform: perform)
    }

    var body: some View {
        let frames = layout.frames()
        ZStack(alignment: .topLeading) {
            ForEach(layout.items) { item in
                if let frame = frames[item.id] {
                    RemoteElementView(item: item, size: frame.size, context: context)
                        .opacity(isCovered(item, frames: frames) ? 0 : 1)
                        .allowsHitTesting(!isCovered(item, frames: frames))
                        .placed(in: frame)
                }
            }
            appsOverlay
            keyboardOverlay
        }
        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
        .onChange(of: manager.keyboardToggleCounter) { _, _ in toggleKeyboard() }
        // A text field on the Apple TV takes the Mac's keyboard, and gives it back when it goes away.
        .onChange(of: manager.keyboardFocused) { _, focused in
            if focused, !showingKeyboard {
                toggleKeyboard()
                keyboardOpenedByAppleTV = showingKeyboard
            } else if !focused, keyboardOpenedByAppleTV {
                closeKeyboard()
            }
        }
        // ⌘F, Itsytv's app search, opens the apps with their search field.
        .onChange(of: showAppsSearch) { _, show in
            if show, !showingApps { toggleApps() }
        }
        .onChange(of: isConnected) { _, connected in
            if !connected {
                closeKeyboard()
                showingApps = false
            }
        }
        #if DEBUG
        .onAppear { if ProcessInfo.processInfo.environment["ITSYTV_PREVIEW_APPS"] == "1" { showingApps = true } }
        #endif
    }

    // MARK: Over the touch area

    private var touchFrame: CGRect {
        layout.items.first { $0.kind == .touchpad }.flatMap { layout.frames()[$0.id] } ?? contentFrame
    }

    private var contentFrame: CGRect {
        CGRect(origin: .zero, size: layout.size).insetBy(dx: RemoteLayout.margin, dy: RemoteLayout.margin)
    }

    /// A small touch area has no room for the apps: they take the whole remote then.
    private var appsCoverEverything: Bool { touchFrame.width < 200 || touchFrame.height < 190 }

    private var appsFrame: CGRect { appsCoverEverything ? contentFrame : touchFrame }

    private func isCovered(_ item: RemoteItem, frames: [String: CGRect]) -> Bool {
        showingApps && (appsCoverEverything || item.kind == .touchpad)
    }

    @ViewBuilder
    private var appsOverlay: some View {
        if showingApps {
            let shape = RoundedRectangle(cornerRadius: RemoteMetrics.touchCorner, style: .continuous)
            VStack(spacing: 0) {
                if appsCoverEverything || !layout.items.contains(where: { $0.kind == .button(.apps) }) {
                    HStack {
                        Text("Apps").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button { toggleApps() } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Close")
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }
                AppGridView(searchText: $appSearchText)
            }
            .padding(.top, 14)
            .background(Color(white: 0.11))
            .clipShape(shape)
            .remoteDimmed(!isConnected)
            .placed(in: appsFrame)
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }

    @ViewBuilder
    private var keyboardOverlay: some View {
        if showingKeyboard {
            let area = touchFrame.width >= 180 ? touchFrame : contentFrame
            keyboardField
                .padding(10)
                .frame(width: area.width)
                .offset(x: area.minX, y: area.minY)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private var keyboardField: some View {
        HStack(spacing: 6) {
            Image(systemName: "keyboard")
                .font(.caption)
                .foregroundStyle(.secondary)
            ComposeAwareTextField(
                text: $keyboardText,
                placeholder: L("Type on Apple TV…"),
                onCommittedTextChange: { committed in manager.updateRemoteText(committed) },
                onSubmit: { closeKeyboard() }
            )
            .font(.caption)
            Button { closeKeyboard() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Close")
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(Capsule().fill(Color(white: 0.2)))
    }

    private func toggleKeyboard() {
        if showingKeyboard {
            closeKeyboard()
        } else if isConnected {
            withAnimation(RemoteMetrics.swap) {
                showingApps = false
                showingKeyboard = true
            }
        }
    }

    private func closeKeyboard() {
        guard showingKeyboard else { return }
        keyboardOpenedByAppleTV = false
        withAnimation(RemoteMetrics.swap) { showingKeyboard = false }
        keyboardText = ""
        manager.resetTextInputState()
    }

    private func toggleApps() {
        guard isConnected else { return }
        closeKeyboard()
        withAnimation(RemoteMetrics.swap) { showingApps.toggle() }
        if showingApps, manager.installedApps.isEmpty { manager.fetchApps() }
    }

    // MARK: Commands

    /// The only place where a control of the remote turns into a command to the Apple TV.
    private func perform(_ action: RemoteAction) {
        switch action {
        case .key(let key, let held): manager.pressButton(key.companionButton, action: held ? .hold : .click)
        case .mute: manager.toggleMute()
        case .nextTrack: manager.mrpManager.sendCommand(.nextTrack)
        case .previousTrack: manager.mrpManager.sendCommand(.previousTrack)
        case .skip(let seconds):
            manager.mrpManager.sendSkip(seconds < 0 ? .skipBackward : .skipForward, interval: Float(abs(seconds)))
        case .seek(let position): manager.mrpManager.seekToPosition(position)
        case .toggleKeyboard: toggleKeyboard()
        case .toggleApps: toggleApps()
        case .togglePin: withAnimation(RemoteMetrics.press) { closeOnClickOutside.toggle() }
        case .launchApp(let bundleID): manager.launchApp(bundleID: bundleID)
        }
    }
}

/// Volume, laid out like the slider of Control Center – but the Apple TV reports no level, so there
/// is no fill to draw: one half turns the volume down, the other up, and holding repeats. Taller than
/// wide, it stands upright with + on top.
struct VolumeStepper: View {
    @Environment(AppleTVManager.self) private var manager
    let size: CGSize
    var iconScale: CGFloat = 1
    let context: RemoteElementContext
    @State private var pressedDown = false
    @State private var pressedUp = false
    @State private var blinkDown: Double = 0
    @State private var blinkUp: Double = 0

    private var isVertical: Bool { size.height > size.width }
    /// 1 at Classic's 38 pt.
    private var scale: CGFloat { min(max(min(size.width, size.height) / 38, 0.8), 1.5) * iconScale }

    var body: some View {
        let shape = RemoteCapsule()
        let halves = isVertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        halves {
            if isVertical { up } else { down }
            if isVertical { down } else { up }
        }
        .frame(width: size.width, height: size.height)
        .overlay {
            Image(systemName: pressedDown ? "speaker.wave.1.fill" : "speaker.wave.2.fill")
                .font(.system(size: 13 * scale, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .contentTransition(.symbolEffect(.replace))
                .allowsHitTesting(false)
        }
        .clipShape(shape)
        .modifier(GlassSurface(shape: shape, fill: 0.06))
        .onChange(of: manager.keyboardBlinkCounter) { _, _ in
            guard context.isInteractive else { return }
            switch manager.keyboardBlinkButton {
            case .volumeDown:
                blinkDown = 0.2
                withAnimation(.easeOut(duration: 0.25)) { blinkDown = 0 }
            case .volumeUp:
                blinkUp = 0.2
                withAnimation(.easeOut(duration: 0.25)) { blinkUp = 0 }
            default:
                break
            }
        }
    }

    private var down: some View {
        half(symbol: "minus", title: "Volume down", shortcut: .volumeDown, edge: isVertical ? .bottom : .leading,
             isPressed: pressedDown, blink: blinkDown, onPressChanged: { pressedDown = $0 }, command: .volumeDown)
    }

    private var up: some View {
        half(symbol: "plus", title: "Volume up", shortcut: .volumeUp, edge: isVertical ? .top : .trailing,
             isPressed: pressedUp, blink: blinkUp, onPressChanged: { pressedUp = $0 }, command: .volumeUp)
    }

    private func half(symbol: String, title: String, shortcut: RemoteShortcut, edge: Edge,
                      isPressed: Bool, blink: Double,
                      onPressChanged: @escaping (Bool) -> Void, command: RemoteCommand) -> some View {
        let (alignment, start, end, hint): (Alignment, UnitPoint, UnitPoint, CGSize) = switch edge {
        case .leading: (.leading, .leading, .trailing, CGSize(width: 40, height: 0))
        case .trailing: (.trailing, .trailing, .leading, CGSize(width: -40, height: 0))
        case .top: (.top, .top, .bottom, CGSize(width: 0, height: 36))
        case .bottom: (.bottom, .bottom, .top, CGSize(width: 0, height: -36))
        }
        return Image(systemName: symbol)
            .font(.system(size: 15 * scale, weight: .semibold))
            .foregroundStyle(.white)
            .scaleEffect(isPressed ? 0.86 : 1)
            .padding(isVertical ? .vertical : .horizontal, isVertical ? 14 : (size.width < 120 ? 11 : 18))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .background(
                LinearGradient(colors: [.white.opacity(isPressed ? 0.22 : blink), .clear], startPoint: start, endPoint: end)
            )
            .animation(RemoteMetrics.press, value: isPressed)
            .overlay {
                if context.isInteractive {
                    RepeatingPressGesture(onPressChanged: onPressChanged) { context.send(command) }
                }
            }
            .shortcutHint(shortcut, alignment: alignment, offset: hint)
            .help("\(L(title)) (\(shortcut.label))")
            .accessibilityElement()
            .accessibilityLabel(L(title))
            .accessibilityAddTraits(.isButton)
    }
}

/// Fires on mouse down and, while the button stays down, again and again – a held volume key.
struct RepeatingPressGesture: NSViewRepresentable {
    let onPressChanged: (Bool) -> Void
    let onFire: () -> Void

    func makeNSView(context: Context) -> RepeatingPressNSView {
        let view = RepeatingPressNSView()
        view.onPressChanged = onPressChanged
        view.onFire = onFire
        return view
    }

    func updateNSView(_ nsView: RepeatingPressNSView, context: Context) {
        nsView.onPressChanged = onPressChanged
        nsView.onFire = onFire
    }

    static func dismantleNSView(_ nsView: RepeatingPressNSView, coordinator: ()) {
        nsView.stop()
    }
}

final class RepeatingPressNSView: NSView {
    var onPressChanged: ((Bool) -> Void)?
    var onFire: (() -> Void)?
    static let initialDelay: TimeInterval = 0.4
    static let interval: TimeInterval = 0.13
    private var timer: Timer?
    private var isDown = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() }
    }

    override func mouseDown(with event: NSEvent) {
        stop()
        isDown = true
        onPressChanged?(true)
        onFire?()
        timer = Timer.scheduledTimer(withTimeInterval: Self.initialDelay, repeats: false) { [weak self] _ in
            guard let self, self.isDown else { return }
            self.onFire?()
            self.timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
                guard let self, self.isDown, self.window?.isVisible == true else {
                    self?.stop()
                    return
                }
                self.onFire?()
            }
        }
    }

    override func mouseUp(with event: NSEvent) { stop() }

    /// Mouse up, or the remote went away mid-press: no more steps.
    func stop() {
        timer?.invalidate()
        timer = nil
        guard isDown else { return }
        isDown = false
        onPressChanged?(false)
    }
}

// MARK: - Controls

extension View {
    /// Controls wait, dimmed and dead, while the Apple TV is still connecting.
    func remoteDimmed(_ dimmed: Bool) -> some View {
        opacity(dimmed ? 0.4 : 1).allowsHitTesting(!dimmed)
    }
}

/// Liquid Glass on macOS 26 and later, a flat dark fill with a hairline before that.
struct GlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    /// White laid under the glass: the buttons are lighter than the Apple TV's name.
    var fill: Double = 0.10

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .background(shape.fill(Color.white.opacity(fill)))
                .glassEffect(.regular, in: shape)
        } else {
            content
                .background(shape.fill(Color(white: 0.07 + fill)))
                .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
        }
    }
}

/// A bare icon inside the touch area (skip back / forward), as on the iPhone remote.
struct RemotePlainButton: View {
    let symbol: String
    /// In the user's language.
    let title: String
    var isInteractive = true
    let action: () -> Void
    @State private var isPressed = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .regular))
            .foregroundStyle(.white.opacity(isPressed ? 1 : 0.8))
            .frame(width: RemoteMetrics.mediaIcon, height: RemoteMetrics.mediaIcon)
            .scaleEffect(isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.12), value: isPressed)
            .overlay {
                if isInteractive {
                    RemoteButtonGesture(onPressChanged: { isPressed = $0 }) { input in
                        if input == .click { action() }
                    }
                }
            }
            .help(title)
            .accessibilityElement()
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Touch area

/// The large touch area: drag (or swipe with two fingers on the trackpad) to move around the
/// Apple TV, click to select, click and hold for the highlighted item's options.
struct TouchSurface: View {
    @Environment(AppleTVManager.self) private var manager
    let isEnabled: Bool
    /// The editor's preview only draws the area: nothing listens for clicks or scrolling.
    var isInteractive = true
    @State private var isTouching = false
    @State private var blinkOpacity: Double = 0

    private static let navigationButtons: Set<CompanionButton> = [.up, .down, .left, .right, .select]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(white: 0.11)
                Color.white.opacity(isTouching || manager.heldButton == .select ? 0.06 : blinkOpacity)
                    .animation(.easeOut(duration: 0.15), value: isTouching)
                    .allowsHitTesting(false)
                if isInteractive {
                    TouchSurfaceInput(
                        isEnabled: isEnabled,
                        onClick: {
                            blink()
                            manager.pressButton(.select)
                        },
                        onHold: {
                            blink()
                            manager.pressButton(.select, action: .hold)
                        },
                        onBegan: {
                            isTouching = true
                            manager.touchBegan(referenceSize: geo.size)
                        },
                        onChanged: { manager.touchMoved(translation: $0) },
                        onEnded: { translation, velocity in
                            isTouching = false
                            manager.touchEnded(translation: translation, velocity: velocity)
                        }
                    )
                }
            }
            // Two-finger swipe on the trackpad or Magic Mouse, as on Itsytv's pad.
            .overlay {
                if isInteractive {
                    DPadSwipeCapture(
                        isEnabled: isEnabled,
                        onBegan: { manager.touchBegan(referenceSize: geo.size) },
                        onChanged: { manager.touchMoved(translation: $0) },
                        onEnded: { manager.touchEnded(translation: $0, velocity: $1) }
                    )
                    .allowsHitTesting(false)
                }
            }
        }
        .help("Drag to move, click to select")
        .accessibilityElement()
        .accessibilityLabel(L("Touch area"))
        .onChange(of: manager.keyboardBlinkCounter) { _, _ in
            if isInteractive, Self.navigationButtons.contains(manager.keyboardBlinkButton) { blink() }
        }
    }

    private func blink() {
        blinkOpacity = 0.12
        withAnimation(.easeOut(duration: 0.25)) { blinkOpacity = 0 }
    }
}

private struct TouchSurfaceInput: NSViewRepresentable {
    let isEnabled: Bool
    let onClick: () -> Void
    let onHold: () -> Void
    let onBegan: () -> Void
    let onChanged: (CGPoint) -> Void
    let onEnded: (CGPoint, CGPoint) -> Void

    func makeNSView(context: Context) -> TouchSurfaceNSView {
        let view = TouchSurfaceNSView()
        apply(to: view)
        return view
    }

    func updateNSView(_ nsView: TouchSurfaceNSView, context: Context) { apply(to: nsView) }

    private func apply(to view: TouchSurfaceNSView) {
        view.onClick = onClick
        view.onHold = onHold
        view.onBegan = onBegan
        view.onChanged = onChanged
        view.onEnded = onEnded
        view.isEnabled = isEnabled
    }

    static func dismantleNSView(_ nsView: TouchSurfaceNSView, coordinator: ()) {
        nsView.cancel()
    }
}

/// Mouse handling of the touch area. A press that stays put is a click (or, after half a second, a
/// hold); once the pointer travels it becomes a touch that streams to the Apple TV until release.
final class TouchSurfaceNSView: NSView {
    var onClick: (() -> Void)?
    var onHold: (() -> Void)?
    var onBegan: (() -> Void)?
    var onChanged: ((CGPoint) -> Void)?
    var onEnded: ((CGPoint, CGPoint) -> Void)?
    var isEnabled = true {
        didSet { if !isEnabled { cancel() } }
    }

    /// Travel, in points, before a press counts as a swipe rather than a click.
    static let dragThreshold: CGFloat = 4
    static let holdDelay: TimeInterval = 0.5

    private var start: CGPoint?
    private var isDragging = false
    private var holdFired = false
    private var holdTimer: Timer?
    private var translation: CGPoint = .zero
    private var velocity: CGPoint = .zero
    private var lastMoveTime: TimeInterval = 0

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { cancel() }
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        cancel()
        start = event.locationInWindow
        holdTimer = Timer.scheduledTimer(withTimeInterval: Self.holdDelay, repeats: false) { [weak self] _ in
            guard let self, self.start != nil, !self.isDragging else { return }
            self.holdFired = true
            self.onHold?()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, !holdFired else { return }
        let location = event.locationInWindow
        // AppKit's y grows upwards, the Apple TV's touch surface downwards.
        let now = CGPoint(x: location.x - start.x, y: start.y - location.y)
        if !isDragging {
            guard hypot(now.x, now.y) >= Self.dragThreshold else { return }
            isDragging = true
            holdTimer?.invalidate()
            holdTimer = nil
            lastMoveTime = 0
            velocity = .zero
            onBegan?()
        }
        if lastMoveTime > 0 {
            let dt = max(event.timestamp - lastMoveTime, 1.0 / 1000)
            velocity = CGPoint(x: (now.x - translation.x) / dt, y: (now.y - translation.y) / dt)
        }
        lastMoveTime = event.timestamp
        translation = now
        onChanged?(now)
    }

    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        holdTimer?.invalidate()
        holdTimer = nil
        let wasDragging = isDragging
        let wasHold = holdFired
        // A pointer that rested before release ends the touch without a flick.
        let flick = event.timestamp - lastMoveTime < 0.08 ? velocity : .zero
        let end = translation
        reset()
        if wasDragging {
            onEnded?(end, flick)
        } else if !wasHold {
            onClick?()
        }
    }

    /// The remote closed or the connection dropped mid-touch: lift the finger, send no click.
    func cancel() {
        holdTimer?.invalidate()
        holdTimer = nil
        let wasDragging = isDragging
        let end = translation
        reset()
        if wasDragging { onEnded?(end, .zero) }
    }

    private func reset() {
        start = nil
        isDragging = false
        holdFired = false
        translation = .zero
        velocity = .zero
        lastMoveTime = 0
    }
}
