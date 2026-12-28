import SwiftUI
import ItsytvCore

/// Sizes of the main screen. The order and the look of the controls follow the Apple TV Remote of
/// iOS 26, and so does the window's 260 : 487 shape, enlarged to 340 pt. Below the
/// main buttons come a volume control and a row of tools, as a Control Center module would have them.
enum RemoteMetrics {
    static let width: CGFloat = 340
    static let height: CGFloat = 637
    static let windowCorner: CGFloat = 28

    static let margin: CGFloat = 16
    static let topButton: CGFloat = 38
    static let topGap: CGFloat = 10
    static let touchTopGap: CGFloat = 12
    static let touchCorner: CGFloat = 26
    static let touchBottomGap: CGFloat = 10
    static let sideButton: CGFloat = 60
    static let backButton: CGFloat = 88
    static let bottomGap: CGFloat = 14
    static let rowGap: CGFloat = 12
    static let volumeHeight: CGFloat = 38
    static let toolHeight: CGFloat = 36
    static let toolGap: CGFloat = 10
    /// The skip icons sit inside the touch area, this far above its bottom edge.
    static let mediaRowInset: CGFloat = 12
    static let mediaIcon: CGFloat = 30

    static let press = Animation.spring(response: 0.22, dampingFraction: 0.7)
    static let swap = Animation.spring(response: 0.32, dampingFraction: 0.86)
}

/// The remote's main screen, top to bottom: Mute, the Apple TV's name and Power; the touch area;
/// Play/Pause, Back and TV; volume; keyboard, apps, pin and settings.
struct RemoteScreenView: View {
    @Environment(AppleTVManager.self) private var manager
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

    private var isPinned: Bool { !closeOnClickOutside }

    var body: some View {
        VStack(spacing: 0) {
            topRow
            centre
                .padding(.top, RemoteMetrics.touchTopGap)
                .padding(.bottom, RemoteMetrics.touchBottomGap)
            mainRow
            VolumeStepper()
                .padding(.top, RemoteMetrics.rowGap)
                .remoteDimmed(!isConnected)
            toolRow
                .padding(.top, RemoteMetrics.rowGap)
        }
        .padding(RemoteMetrics.margin)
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
    }

    // MARK: Top row

    private var topRow: some View {
        HStack(spacing: RemoteMetrics.topGap) {
            RemoteGlassButton(symbol: "speaker.slash", size: RemoteMetrics.topButton, symbolScale: 0.36,
                              feedbackButton: .siri, title: "Mute", shortcut: .mute) { action in
                guard action == .click else { return }
                manager.toggleMute()
            }
            .remoteDimmed(!isConnected)

            // Always live, also while connecting: another Apple TV, or closing the remote.
            devicePill

            RemoteGlassButton(symbol: "power", size: RemoteMetrics.topButton, symbolScale: 0.40,
                              feedbackButton: .pageDown, title: "Power") { action in
                // As in Itsytv: a click opens the Apple TV's power / Control Center sheet, a hold
                // keeps the button down for a second.
                manager.pressButton(.pageDown, action: action == .hold ? .hold : .click)
            }
            .remoteDimmed(!isConnected)
        }
        .frame(height: RemoteMetrics.topButton)
    }

    /// The paired Apple TVs on the network, to switch the open remote to another one.
    private var devicePill: some View {
        Menu {
            ForEach(manager.discoveredDevices.filter { KeychainStorage.load(for: $0.id) != nil }, id: \.id) { device in
                Button {
                    guard device.id != manager.connectedDeviceID else { return }
                    AppDelegate.shared?.appController?.openRemote(for: device.id)
                } label: {
                    if device.id == manager.connectedDeviceID {
                        Label(device.name, systemImage: "checkmark")
                    } else {
                        Text(device.name)
                    }
                }
            }
            Divider()
            Button("Close remote") { manager.disconnect() }
        } label: {
            HStack(spacing: 5) {
                if isConnected {
                    Image(systemName: "appletv.fill")
                } else {
                    ProgressView()
                        .controlSize(.mini)
                }
                Text(manager.connectedDeviceName ?? "Apple TV")
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(.white)
            .padding(.leading, 10)
            .padding(.trailing, 18)
            .frame(maxWidth: .infinity, minHeight: RemoteMetrics.topButton, maxHeight: RemoteMetrics.topButton)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .font(.system(size: 13, weight: .medium))
        .frame(maxWidth: .infinity)
        .frame(height: RemoteMetrics.topButton)
        // The menu draws its own label, so the chevron of Apple's pill sits on top of it.
        .overlay(alignment: .trailing) {
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(.white.opacity(0.4))
                .padding(.trailing, 12)
                .allowsHitTesting(false)
        }
        .modifier(GlassSurface(shape: Capsule(), fill: 0.04))
        .help(L(isConnected ? "Choose an Apple TV" : "Connecting…"))
    }

    // MARK: Centre: touch area or apps

    private var centre: some View {
        let shape = RoundedRectangle(cornerRadius: RemoteMetrics.touchCorner, style: .continuous)
        return ZStack {
            TouchSurface(isEnabled: isConnected && !showingKeyboard && !showingApps)
                .overlay(alignment: .bottom) { mediaRow }
                .opacity(showingApps ? 0 : 1)
                .allowsHitTesting(!showingApps)

            if showingApps {
                AppGridView(searchText: $appSearchText)
                    .padding(.top, 14)
                    .background(Color(white: 0.11))
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .clipShape(shape)
        .overlay(alignment: .top) {
            if showingKeyboard {
                keyboardField
                    .padding(10)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .clipShape(shape)
        .remoteDimmed(!isConnected)
    }

    /// Skip back / forward 10 seconds, drawn only while the app that is playing accepts them.
    @ViewBuilder
    private var mediaRow: some View {
        let mrp = manager.mrpManager
        let back = mrp.supportedCommands.contains(.skipBackward)
        let forward = mrp.supportedCommands.contains(.skipForward)
        if isConnected, back || forward {
            HStack {
                if back {
                    RemotePlainButton(symbol: "gobackward.10", title: "Back 10 seconds") {
                        mrp.sendSkip(.skipBackward, interval: 10)
                    }
                }
                Spacer()
                if forward {
                    RemotePlainButton(symbol: "goforward.10", title: "Forward 10 seconds") {
                        mrp.sendSkip(.skipForward, interval: 10)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, RemoteMetrics.mediaRowInset)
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

    // MARK: Main buttons

    private var mainRow: some View {
        HStack(spacing: RemoteMetrics.bottomGap) {
            RemoteGlassButton(symbol: "playpause.fill", size: RemoteMetrics.sideButton, symbolScale: 0.30,
                              feedbackButton: .playPause, title: "Play / Pause", shortcut: .playPause) { action in
                manager.pressButton(.playPause, action: action)
            }
            RemoteGlassButton(symbol: "chevron.left", size: RemoteMetrics.backButton, symbolScale: 0.34,
                              feedbackButton: .menu, title: "Back – hold for the Home Screen", shortcut: .back) { action in
                // Apple's remote: touch and hold Back returns to the Home Screen.
                if action == .hold {
                    manager.pressButton(.home)
                } else {
                    manager.pressButton(.menu, action: action)
                }
            }
            RemoteGlassButton(symbol: "tv", size: RemoteMetrics.sideButton, symbolScale: 0.33,
                              feedbackButton: .home, title: "TV – hold for Control Center", shortcut: .home) { action in
                manager.pressButton(.home, action: action)
            }
        }
        .frame(height: RemoteMetrics.backButton)
        .remoteDimmed(!isConnected)
    }

    // MARK: Tools

    private var toolRow: some View {
        HStack(spacing: RemoteMetrics.toolGap) {
            RemoteToolButton(symbol: "keyboard", title: "Type on Apple TV", isOn: showingKeyboard, shortcut: .keyboard) {
                toggleKeyboard()
            }
            .remoteDimmed(!isConnected)

            RemoteToolButton(symbol: "square.grid.2x2.fill", title: "Apps", isOn: showingApps) {
                toggleApps()
            }
            .remoteDimmed(!isConnected)

            RemoteToolButton(symbol: isPinned ? "pin.fill" : "pin",
                             title: isPinned ? "Unpin – close when clicking elsewhere" : "Keep on top",
                             isOn: isPinned) {
                withAnimation(RemoteMetrics.press) { closeOnClickOutside.toggle() }
            }

            PanelMenuButton(
                deviceID: manager.connectedDeviceID ?? "",
                compact: true,
                onClose: { manager.disconnect() },
                onUnpair: {
                    if let deviceID = manager.connectedDeviceID {
                        KeychainStorage.delete(for: deviceID)
                    }
                    manager.disconnect()
                },
                label: {
                    Image(systemName: "gearshape.fill")
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: RemoteMetrics.toolHeight, maxHeight: RemoteMetrics.toolHeight)
                        .contentShape(Capsule())
                }
            )
            .font(.system(size: 14, weight: .medium))
            .frame(maxWidth: .infinity)
            .frame(height: RemoteMetrics.toolHeight)
            .modifier(GlassSurface(shape: Capsule(), fill: 0.06))
            .help("Settings")
        }
        .frame(height: RemoteMetrics.toolHeight)
    }
}

/// A tool at the bottom of the remote. Switched on it turns white, like a Control Center toggle.
struct RemoteToolButton: View {
    let symbol: String
    let title: String
    var isOn = false
    var shortcut: RemoteShortcut?
    let action: () -> Void
    @State private var isPressed = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(isOn ? Color.black : Color.white)
            .contentTransition(.symbolEffect(.replace))
            .frame(maxWidth: .infinity)
            .frame(height: RemoteMetrics.toolHeight)
            .modifier(GlassSurface(shape: Capsule(), fill: 0.06))
            .overlay(Capsule().fill(.white.opacity(isOn ? 0.92 : (isPressed ? 0.2 : 0))).allowsHitTesting(false))
            .overlay {
                // Over the white fill the symbol is drawn again, dark.
                if isOn {
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.black)
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(isPressed ? 0.95 : 1)
            .animation(RemoteMetrics.press, value: isPressed)
            .animation(RemoteMetrics.press, value: isOn)
            .overlay(RemoteButtonGesture(onPressChanged: { isPressed = $0 }) { input in
                if input == .click { action() }
            })
            .overlay(alignment: .top) {
                if let shortcut { Color.clear.shortcutHint(shortcut, alignment: .top, offset: CGSize(width: 0, height: -5)) }
            }
            .help(shortcut.map { "\(L(title)) (\($0.label))" } ?? L(title))
            .accessibilityElement()
            .accessibilityLabel(L(title))
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// Volume, laid out like the slider of Control Center – but the Apple TV reports no level, so there
/// is no fill to draw: the left half turns the volume down, the right half up, and holding repeats.
struct VolumeStepper: View {
    @Environment(AppleTVManager.self) private var manager
    @State private var pressedDown = false
    @State private var pressedUp = false
    @State private var blinkDown: Double = 0
    @State private var blinkUp: Double = 0

    var body: some View {
        HStack(spacing: 0) {
            half(symbol: "minus", title: "Volume down", shortcut: .volumeDown, alignment: .leading,
                 isPressed: pressedDown, blink: blinkDown,
                 onPressChanged: { pressedDown = $0 }) { manager.pressButton(.volumeDown) }
            half(symbol: "plus", title: "Volume up", shortcut: .volumeUp, alignment: .trailing,
                 isPressed: pressedUp, blink: blinkUp,
                 onPressChanged: { pressedUp = $0 }) { manager.pressButton(.volumeUp) }
        }
        .frame(height: RemoteMetrics.volumeHeight)
        .overlay {
            Image(systemName: pressedDown ? "speaker.wave.1.fill" : "speaker.wave.2.fill")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .contentTransition(.symbolEffect(.replace))
                .allowsHitTesting(false)
        }
        .clipShape(Capsule())
        .modifier(GlassSurface(shape: Capsule(), fill: 0.06))
        .onChange(of: manager.keyboardBlinkCounter) { _, _ in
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

    private func half(symbol: String, title: String, shortcut: RemoteShortcut, alignment: Alignment,
                      isPressed: Bool, blink: Double,
                      onPressChanged: @escaping (Bool) -> Void, step: @escaping () -> Void) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .scaleEffect(isPressed ? 0.86 : 1)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .background(
                LinearGradient(colors: [.white.opacity(isPressed ? 0.22 : blink), .clear],
                               startPoint: alignment == .leading ? .leading : .trailing,
                               endPoint: alignment == .leading ? .trailing : .leading)
            )
            .animation(RemoteMetrics.press, value: isPressed)
            .overlay(RepeatingPressGesture(onPressChanged: onPressChanged, onFire: step))
            .shortcutHint(shortcut, alignment: alignment, offset: CGSize(width: alignment == .leading ? 40 : -40, height: 0))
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

/// A round glass button of the remote. It lights up and shrinks a little while pressed – with the
/// mouse, or with its key on the keyboard.
struct RemoteGlassButton: View {
    @Environment(AppleTVManager.self) private var manager
    let symbol: String
    let size: CGFloat
    var symbolScale: CGFloat = 0.36
    /// The Apple TV button whose keyboard presses this control mirrors.
    var feedbackButton: CompanionButton?
    let title: String
    var shortcut: RemoteShortcut?
    let action: (InputAction) -> Void

    @State private var isPressed = false
    @State private var blinkOpacity: Double = 0

    private var isDown: Bool {
        isPressed || (feedbackButton != nil && manager.heldButton == feedbackButton)
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * symbolScale, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .modifier(GlassSurface(shape: Circle()))
            .overlay(Circle().fill(.white.opacity(isDown ? 0.22 : blinkOpacity)).allowsHitTesting(false))
            .scaleEffect(isDown ? 0.94 : 1)
            .animation(RemoteMetrics.press, value: isDown)
            .overlay(RemoteButtonGesture(onPressChanged: { isPressed = $0 }, onInput: action))
            .overlay(alignment: .bottom) {
                if let shortcut { Color.clear.shortcutHint(shortcut, alignment: .bottom, offset: CGSize(width: 0, height: 5)) }
            }
            .help(shortcut.map { "\(L(title)) (\($0.label))" } ?? L(title))
            .accessibilityElement()
            .accessibilityLabel(L(title))
            .accessibilityAddTraits(.isButton)
            .onChange(of: manager.keyboardBlinkCounter) { _, _ in
                guard let feedbackButton, manager.keyboardBlinkButton == feedbackButton else { return }
                blinkOpacity = 0.25
                withAnimation(.easeOut(duration: 0.2)) { blinkOpacity = 0 }
            }
    }
}

/// A bare icon inside the touch area (skip back / forward), as on the iPhone remote.
struct RemotePlainButton: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @State private var isPressed = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .regular))
            .foregroundStyle(.white.opacity(isPressed ? 1 : 0.8))
            .frame(width: RemoteMetrics.mediaIcon, height: RemoteMetrics.mediaIcon)
            .scaleEffect(isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.12), value: isPressed)
            .overlay(RemoteButtonGesture(onPressChanged: { isPressed = $0 }) { input in
                if input == .click { action() }
            })
            .help(L(title))
            .accessibilityElement()
            .accessibilityLabel(L(title))
            .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Touch area

/// The large touch area: drag (or swipe with two fingers on the trackpad) to move around the
/// Apple TV, click to select, click and hold for the highlighted item's options.
struct TouchSurface: View {
    @Environment(AppleTVManager.self) private var manager
    let isEnabled: Bool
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
            // Two-finger swipe on the trackpad or Magic Mouse, as on Itsytv's pad.
            .overlay(
                DPadSwipeCapture(
                    isEnabled: isEnabled,
                    onBegan: { manager.touchBegan(referenceSize: geo.size) },
                    onChanged: { manager.touchMoved(translation: $0) },
                    onEnded: { manager.touchEnded(translation: $0, velocity: $1) }
                )
                .allowsHitTesting(false)
            )
        }
        .help("Drag to move, click to select")
        .accessibilityElement()
        .accessibilityLabel(L("Touch area"))
        .onChange(of: manager.keyboardBlinkCounter) { _, _ in
            if Self.navigationButtons.contains(manager.keyboardBlinkButton) { blink() }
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
