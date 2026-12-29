import SwiftUI
import ItsytvCore

/// What the elements of the remote need to know, and the one way they send anything. The editor's
/// preview draws the same elements with `preview`: no gestures, and commands that go nowhere.
struct RemoteElementContext {
    var isInteractive = false
    var isConnected = true
    var isTouchEnabled = false
    var showingKeyboard = false
    var showingApps = false
    var isPinned = false
    var deviceMenuHasSettings = false
    var perform: (RemoteAction) -> Void = { _ in }

    static let preview = RemoteElementContext()

    func send(_ command: RemoteCommand, held: Bool = false, skipSeconds: Int = 10) {
        guard isInteractive, let action = command.action(held: held, skipSeconds: skipSeconds) else { return }
        perform(action)
    }

    func isOn(_ command: RemoteCommand) -> Bool {
        switch command {
        case .keyboard: showingKeyboard
        case .apps: showingApps
        case .pin: isPinned
        default: false
        }
    }
}

extension RemoteAction.Key {
    var companionButton: CompanionButton {
        switch self {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .select: .select
        case .back: .menu
        case .home: .home
        case .playPause: .playPause
        case .volumeUp: .volumeUp
        case .volumeDown: .volumeDown
        case .power: .pageDown
        }
    }
}

// MARK: - Names and symbols

extension RemoteCommand {
    func symbol(skipSeconds: Int = 10) -> String {
        switch self {
        case .back: "chevron.left"
        case .home: "tv"
        case .select: "circle.circle"
        case .up: "chevron.up"
        case .down: "chevron.down"
        case .left: "arrow.left"
        case .right: "arrow.right"
        case .playPause: "playpause.fill"
        case .previousTrack: "backward.end.fill"
        case .nextTrack: "forward.end.fill"
        case .skipBackward: "gobackward.\(skipSeconds)"
        case .skipForward: "goforward.\(skipSeconds)"
        case .mute: "speaker.slash"
        case .volumeDown: "speaker.minus.fill"
        case .volumeUp: "speaker.plus.fill"
        case .power: "power"
        case .keyboard: "keyboard"
        case .apps: "square.grid.2x2.fill"
        case .pin: "pin"
        case .settings: "gearshape.fill"
        }
    }

    /// The key of the short name, in the catalogue and on wide buttons.
    var title: String {
        switch self {
        case .back: "Back"
        case .home: "TV / Home"
        case .select: "Select"
        case .up: "Up"
        case .down: "Down"
        case .left: "Left"
        case .right: "Right"
        case .playPause: "Play / Pause"
        case .previousTrack: "Previous"
        case .nextTrack: "Next"
        case .skipBackward: "Rewind"
        case .skipForward: "Fast-forward"
        case .mute: "Mute"
        case .volumeDown: "Volume down"
        case .volumeUp: "Volume up"
        case .power: "Power"
        case .keyboard: "Keyboard"
        case .apps: "Apps"
        case .pin: "Pin"
        case .settings: "Settings"
        }
    }

    /// The tooltip on the remote, in the user's language.
    func help(isOn: Bool, skipSeconds: Int) -> String {
        switch self {
        case .back: L("Back – hold for the Home Screen")
        case .home: L("TV – hold for Control Center")
        case .keyboard: L("Type on Apple TV")
        case .pin: L(isOn ? "Unpin – close when clicking elsewhere" : "Keep on top")
        case .skipBackward: String(format: L("Back %lld seconds"), skipSeconds)
        case .skipForward: String(format: L("Forward %lld seconds"), skipSeconds)
        default: L(title)
        }
    }

    var shortcut: RemoteShortcut? {
        switch self {
        case .back: .back
        case .home: .home
        case .select: .select
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .playPause: .playPause
        case .mute: .mute
        case .volumeDown: .volumeDown
        case .volumeUp: .volumeUp
        case .keyboard: .keyboard
        default: nil
        }
    }

    /// The Apple TV button whose key on the keyboard lights this one up.
    fileprivate var feedbackButton: CompanionButton? {
        switch self {
        case .mute, .keyboard: .siri
        case .power: .pageDown
        default:
            if case .key(let key, _) = action(held: false) { key.companionButton } else { nil }
        }
    }

    /// The size of the symbol in a circle of 1 pt, matched to Apple's remote.
    fileprivate var symbolScale: CGFloat {
        switch self {
        case .power: 0.40
        case .playPause: 0.30
        case .back: 0.34
        case .home: 0.33
        case .previousTrack, .nextTrack: 0.32
        case .skipBackward, .skipForward: 0.42
        default: 0.36
        }
    }

    var mediaCommand: MediaCommand? {
        switch self {
        case .previousTrack: .previousTrack
        case .nextTrack: .nextTrack
        case .skipBackward: .skipBackward
        case .skipForward: .skipForward
        default: nil
        }
    }
}

extension RemoteElementKind {
    var symbol: String {
        switch self {
        case .touchpad: "hand.draw.fill"
        case .deviceSelector: "appletv.fill"
        case .button(let command): command.symbol()
        case .volume: "speaker.wave.2.fill"
        case .nowPlaying: "music.note.tv.fill"
        case .app: "app.fill"
        }
    }

    /// In the user's language.
    var title: String {
        switch self {
        case .touchpad: L("Touch area")
        case .deviceSelector: L("Apple TV selection")
        case .button(let command): L(command.title)
        case .volume: L("Volume")
        case .nowPlaying: L("Now Playing")
        case .app(let app): app.name
        }
    }
}

// MARK: - One element

struct RemoteElementView: View {
    let item: RemoteItem
    let size: CGSize
    let context: RemoteElementContext

    var body: some View {
        switch item.kind {
        case .touchpad:
            RemoteTouchArea(size: size, options: item.options, context: context)
                .remoteDimmed(!context.isConnected)
        case .deviceSelector:
            // Always live, also while connecting: another Apple TV, or closing the remote.
            DevicePill(size: size, context: context)
        case .button(.settings):
            RemoteSettingsButton(size: size, options: item.options, context: context)
        case .button(let command):
            RemoteCommandButton(command: command, size: size, options: item.options, context: context)
                .remoteDimmed(!context.isConnected && !command.worksDisconnected)
        case .volume:
            VolumeStepper(size: size, iconScale: item.options.iconScale, context: context)
                .remoteDimmed(!context.isConnected)
        case .nowPlaying:
            NowPlayingWidget(size: size, options: item.options, context: context)
                .remoteDimmed(!context.isConnected)
        case .app(let app):
            RemoteAppTile(app: app, size: size, options: item.options, context: context)
                .remoteDimmed(!context.isConnected)
        }
    }
}

extension View {
    /// Puts the view into `frame` of a top-left aligned stack.
    func placed(in frame: CGRect) -> some View {
        self.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
    }
}

/// A capsule – or, on a block several rows tall, a rounded rectangle.
struct RemoteCapsule: InsettableShape {
    static let largestRadius: CGFloat = 26
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: inset, dy: inset)
        if min(rect.width, rect.height) <= Self.largestRadius * 2 { return Capsule().path(in: rect) }
        return RoundedRectangle(cornerRadius: Self.largestRadius, style: .continuous).path(in: rect)
    }

    func inset(by amount: CGFloat) -> RemoteCapsule { RemoteCapsule(inset: inset + amount) }
}

// MARK: - Buttons

/// A button of the remote: a glass circle, or a capsule. It lights up and shrinks a little while
/// pressed – with the mouse, or with its key on the keyboard. A switch that is on turns white.
struct RemoteCommandButton: View {
    @Environment(AppleTVManager.self) private var manager
    let command: RemoteCommand
    let size: CGSize
    let options: RemoteElementOptions
    let context: RemoteElementContext
    @State private var isPressed = false
    @State private var blinkOpacity: Double = 0

    private var isOn: Bool { context.isOn(command) }
    private var isCircle: Bool { options.shape == .circle }

    private var isDown: Bool {
        isPressed || (context.isInteractive && command.feedbackButton != nil && manager.heldButton == command.feedbackButton)
    }

    /// The app that is playing doesn't take this command, as far as the Apple TV tells.
    private var isUnsupported: Bool {
        guard context.isInteractive, context.isConnected, let needed = command.mediaCommand else { return false }
        return !manager.mrpManager.supportedCommands.contains(needed)
    }

    var body: some View {
        if isCircle {
            button(in: Circle(), fill: 0.10, pressedScale: 0.94, pressedLight: 0.22)
        } else {
            button(in: RemoteCapsule(), fill: 0.06, pressedScale: 0.95, pressedLight: 0.2)
        }
    }

    private func button<S: InsettableShape>(in shape: S, fill: Double, pressedScale: CGFloat, pressedLight: Double) -> some View {
        content
            .foregroundStyle(.white)
            .frame(width: size.width, height: size.height)
            .modifier(GlassSurface(shape: shape, fill: fill))
            .overlay(shape.fill(.white.opacity(isOn ? 0.92 : (isDown ? pressedLight : blinkOpacity))).allowsHitTesting(false))
            .overlay {
                // Over the white fill the symbol is drawn again, dark.
                if isOn { content.foregroundStyle(.black).allowsHitTesting(false) }
            }
            .opacity(isUnsupported ? 0.45 : 1)
            .scaleEffect(isDown ? pressedScale : 1)
            .animation(RemoteMetrics.press, value: isDown)
            .animation(RemoteMetrics.press, value: isOn)
            .overlay { gesture }
            .overlay(alignment: isCircle ? .bottom : .top) {
                if let shortcut = command.shortcut {
                    Color.clear.shortcutHint(shortcut, alignment: isCircle ? .bottom : .top,
                                             offset: CGSize(width: 0, height: isCircle ? 5 : -5))
                }
            }
            .help(helpText)
            .accessibilityElement()
            .accessibilityLabel(command.help(isOn: isOn, skipSeconds: options.skipSeconds))
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
            .onChange(of: manager.keyboardBlinkCounter) { _, _ in
                guard context.isInteractive, let button = command.feedbackButton,
                      manager.keyboardBlinkButton == button else { return }
                blinkOpacity = 0.25
                withAnimation(.easeOut(duration: 0.2)) { blinkOpacity = 0 }
            }
    }

    @ViewBuilder
    private var content: some View {
        let symbol = isOn && command == .pin ? "pin.fill" : command.symbol(skipSeconds: options.skipSeconds)
        if isCircle {
            Image(systemName: symbol)
                .font(.system(size: size.width * command.symbolScale * options.iconScale, weight: .medium))
        } else {
            RemoteCapsuleLabel(symbol: symbol, title: command.title, size: size, options: options)
        }
    }

    @ViewBuilder
    private var gesture: some View {
        if context.isInteractive {
            if command.repeatsWhileHeld {
                RepeatingPressGesture(onPressChanged: { isPressed = $0 }) { context.send(command) }
            } else {
                RemoteButtonGesture(onPressChanged: { isPressed = $0 }) { input in
                    context.send(command, held: input == .hold, skipSeconds: options.skipSeconds)
                }
            }
        }
    }

    private var helpText: String {
        let help = command.help(isOn: isOn, skipSeconds: options.skipSeconds)
        if isUnsupported { return "\(help)\n\(L("The app that is playing may not support this."))" }
        return command.shortcut.map { "\(help) (\($0.label))" } ?? help
    }
}

/// The icon of a capsule, with its name next to it when there is room.
private struct RemoteCapsuleLabel: View {
    let symbol: String
    let title: String
    let size: CGSize
    let options: RemoteElementOptions

    var body: some View {
        let icon = min(max(size.height * 14 / RemoteMetrics.toolHeight, 12), 26, max(size.width * 0.4, 12)) * options.iconScale
        let image = Image(systemName: symbol)
            .font(.system(size: icon, weight: .medium))
            .contentTransition(.symbolEffect(.replace))
        if options.showsLabel, size.width >= 90 {
            HStack(spacing: 7) {
                image
                Text(L(title))
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 10)
        } else {
            image
        }
    }
}

/// The gear: its menu holds the settings of the remote, so it isn't a command.
private struct RemoteSettingsButton: View {
    @Environment(AppleTVManager.self) private var manager
    let size: CGSize
    let options: RemoteElementOptions
    let context: RemoteElementContext

    private var isCircle: Bool { options.shape == .circle }

    var body: some View {
        Group {
            if context.isInteractive {
                PanelMenuButton(
                    deviceID: manager.connectedDeviceID ?? "",
                    compact: true,
                    onClose: { manager.disconnect() },
                    onUnpair: { manager.unpairConnected() },
                    label: { label }
                )
            } else {
                label
            }
        }
        // The menu draws its label with the font around it, not with the label's own.
        .font(.system(size: iconSize, weight: .medium))
        .frame(width: size.width, height: size.height)
        .modifier(GlassSurface(shape: isCircle ? AnyInsettableShape(Circle()) : AnyInsettableShape(RemoteCapsule()),
                               fill: isCircle ? 0.10 : 0.06))
        .help("Settings")
        .accessibilityLabel(L("Settings"))
    }

    private var iconSize: CGFloat {
        let base = isCircle ? size.width * 0.36 : min(max(size.height * 14 / RemoteMetrics.toolHeight, 12), 26)
        return base * options.iconScale
    }

    private var label: some View {
        HStack(spacing: 7) {
            Image(systemName: "gearshape.fill")
            if options.showsLabel, !isCircle, size.width >= 90 {
                Text("Settings").font(.system(size: 12.5, weight: .medium)).lineLimit(1)
            }
        }
        .foregroundStyle(.white)
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
    }
}

struct AnyInsettableShape: InsettableShape {
    private let base: @Sendable (CGRect, CGFloat) -> Path
    private var amount: CGFloat = 0

    init<S: InsettableShape>(_ shape: S) {
        base = { rect, amount in shape.inset(by: amount).path(in: rect) }
    }

    func path(in rect: CGRect) -> Path { base(rect, amount) }

    func inset(by amount: CGFloat) -> AnyInsettableShape {
        var copy = self
        copy.amount += amount
        return copy
    }
}

extension AppleTVManager {
    /// Forgets the pairing with the connected Apple TV and closes the remote.
    func unpairConnected() {
        if let connectedDeviceID { KeychainStorage.delete(for: connectedDeviceID) }
        disconnect()
    }
}

// MARK: - The Apple TV's name

/// The paired Apple TVs on the network, to switch the open remote to another one.
private struct DevicePill: View {
    @Environment(AppleTVManager.self) private var manager
    let size: CGSize
    let context: RemoteElementContext
    @State private var hotkey = HotkeyRecorderState()

    private var fontSize: CGFloat { min(max(size.height * 13 / 38, 12), 18) }
    private var showsChevron: Bool { size.width >= 110 }

    var body: some View {
        Group {
            if context.isInteractive { menu } else { label }
        }
        .font(.system(size: fontSize, weight: .medium))
        .frame(width: size.width, height: size.height)
        // The menu draws its own label, so the chevron of Apple's pill sits on top of it.
        .overlay(alignment: .trailing) {
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.trailing, 12)
                    .allowsHitTesting(false)
            }
        }
        .modifier(GlassSurface(shape: RemoteCapsule(), fill: 0.04))
        .help(L(context.isConnected ? "Choose an Apple TV" : "Connecting…"))
    }

    private var menu: some View {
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
            if context.deviceMenuHasSettings {
                Menu("Settings") {
                    PanelMenuItems(deviceID: manager.connectedDeviceID ?? "", compact: true,
                                   onUnpair: { manager.unpairConnected() }, hotkey: $hotkey)
                }
            }
            Button("Close remote") { manager.disconnect() }
        } label: {
            label
        }
        .buttonStyle(.plain)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .hotkeyRecorder(deviceID: manager.connectedDeviceID ?? "", state: $hotkey)
    }

    private var label: some View {
        HStack(spacing: 5) {
            if context.isConnected {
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
        .padding(.trailing, showsChevron ? 18 : 10)
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
    }
}

// MARK: - Touch area

private struct RemoteTouchArea: View {
    @Environment(AppleTVManager.self) private var manager
    let size: CGSize
    let options: RemoteElementOptions
    let context: RemoteElementContext

    var body: some View {
        TouchSurface(isEnabled: context.isTouchEnabled, isInteractive: context.isInteractive)
            .overlay(alignment: .bottom) { mediaRow }
            .clipShape(RoundedRectangle(cornerRadius: min(RemoteMetrics.touchCorner, size.height / 4), style: .continuous))
    }

    /// Skip back / forward 10 seconds, drawn only while the app that is playing accepts them.
    @ViewBuilder
    private var mediaRow: some View {
        let supported = manager.mrpManager.supportedCommands
        let back = supported.contains(.skipBackward)
        let forward = supported.contains(.skipForward)
        if options.showsSkipButtons, context.isConnected, back || forward {
            HStack {
                if back { skip(.skipBackward) }
                Spacer()
                if forward { skip(.skipForward) }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, RemoteMetrics.mediaRowInset)
        }
    }

    private func skip(_ command: RemoteCommand) -> some View {
        RemotePlainButton(symbol: command.symbol(skipSeconds: options.skipSeconds),
                          title: command.help(isOn: false, skipSeconds: options.skipSeconds),
                          isInteractive: context.isInteractive) {
            context.send(command, skipSeconds: options.skipSeconds)
        }
    }
}

// MARK: - Now Playing

/// What the Apple TV is playing: artwork, title, artist and progress, as far as the app reports them.
struct NowPlayingWidget: View {
    @Environment(AppleTVManager.self) private var manager
    @Environment(AppIconLoader.self) private var iconLoader
    let size: CGSize
    let options: RemoteElementOptions
    let context: RemoteElementContext

    private var isUpright: Bool { size.height >= 200 && size.height > size.width * 0.7 }
    private var isLow: Bool { size.height < 76 }
    private var padding: CGFloat { size.height < 60 ? 8 : 12 }

    var body: some View {
        let playing = manager.mrpManager.nowPlaying
        let shape = RoundedRectangle(cornerRadius: min(22, size.height / 2.6), style: .continuous)
        Group {
            if let playing {
                if isUpright { upright(playing) } else { flat(playing) }
            } else {
                nothing
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .bottom) {
            if let playing, isLow, options.showsProgress, let duration = playing.duration, duration > 0 {
                thinProgress(playing, duration: duration)
            }
        }
        .clipShape(shape)
        .modifier(GlassSurface(shape: shape, fill: 0.06))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("Now Playing"))
    }

    private var nothing: some View {
        HStack(spacing: 9) {
            Image(systemName: "play.tv")
                .font(.system(size: 17, weight: .medium))
            Text("Nothing is playing")
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(.white.opacity(0.45))
        .padding(.horizontal, padding)
    }

    private func flat(_ playing: NowPlayingState) -> some View {
        HStack(spacing: 11) {
            if options.showsArtwork {
                let side = min(size.height - padding * 2, size.width * 0.36)
                artwork(playing, corner: min(10, side / 5))
                    .frame(width: side, height: side)
            }
            VStack(alignment: .leading, spacing: isLow ? 1 : 3) {
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    names(playing, large: size.height >= 100)
                    if options.showsControls, isLow || size.height < 110 { controls(playing, spacing: 14) }
                }
                if options.showsControls, size.height >= 110 {
                    controls(playing, spacing: 26)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
                }
                if options.showsProgress, !isLow { progress(playing) }
                Spacer(minLength: 0)
            }
        }
        .padding(padding)
    }

    private func upright(_ playing: NowPlayingState) -> some View {
        VStack(spacing: 8) {
            if options.showsArtwork {
                Color.clear.overlay { artwork(playing, corner: 12) }
            } else {
                Spacer(minLength: 0)
            }
            names(playing, large: true)
            if options.showsControls { controls(playing, spacing: 30) }
            if options.showsProgress { progress(playing) }
        }
        .padding(padding)
    }

    private func names(_ playing: NowPlayingState, large: Bool) -> some View {
        let detail = [playing.artist, playing.album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " — ")
        return VStack(alignment: .leading, spacing: 1) {
            Text(playing.title ?? L("Unknown title"))
                .font(.system(size: large ? 14 : 12.5, weight: .semibold))
                .foregroundStyle(.white)
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: large ? 12 : 11))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func artwork(_ playing: NowPlayingState, corner: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        if let data = playing.artworkData, let image = NSImage(data: data) {
            Color.clear
                .overlay { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
                .clipShape(shape)
        } else {
            shape.fill(.white.opacity(0.09)).overlay {
                if let app = manager.mrpManager.activeAppBundleID, let icon = iconLoader.icons[app] {
                    Image(nsImage: icon).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "music.note").font(.system(size: 16, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .clipShape(shape)
        }
    }

    private func controls(_ playing: NowPlayingState, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            RemotePlainButton(symbol: "backward.end.fill", title: L("Previous"), isInteractive: context.isInteractive) { context.send(.previousTrack) }
            RemotePlainButton(symbol: playing.isPlaying ? "pause.fill" : "play.fill", title: L("Play / Pause"), isInteractive: context.isInteractive) { context.send(.playPause) }
            RemotePlainButton(symbol: "forward.end.fill", title: L("Next"), isInteractive: context.isInteractive) { context.send(.nextTrack) }
        }
    }

    private func progress(_ playing: NowPlayingState) -> some View {
        let duration = playing.duration ?? 0
        return NowPlayingProgress(nowPlaying: playing, duration: duration) { context.perform(.seek($0)) }
            .allowsHitTesting(context.isInteractive && manager.mrpManager.supportedCommands.contains(.seekToPlaybackPosition))
            // A live stream has no length to show progress in.
            .opacity(duration > 0 ? 1 : 0.3)
    }

    private func thinProgress(_ playing: NowPlayingState, duration: TimeInterval) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            Rectangle()
                .fill(.white.opacity(0.55))
                .frame(width: size.width * min(1, playing.currentPosition / duration), height: 2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 2)
        .allowsHitTesting(false)
    }
}

// MARK: - Apps

/// An app of the Apple TV as a button of its own.
private struct RemoteAppTile: View {
    @Environment(AppleTVManager.self) private var manager
    let app: RemoteApp
    let size: CGSize
    let options: RemoteElementOptions
    let context: RemoteElementContext
    @State private var isPressed = false

    private var availability: AppAvailability {
        guard context.isInteractive else { return .available }
        return .of(app.bundleID, installed: manager.installedApps.map(\.bundleID), connected: context.isConnected)
    }

    var body: some View {
        let hasLabel = options.showsLabel && size.height >= 46
        let isMissing = availability == .missing
        VStack(spacing: 3) {
            RemoteAppIcon(app: app)
                .overlay(.white.opacity(isPressed ? 0.2 : 0))
                .clipShape(RoundedRectangle(cornerRadius: min(12, size.height * 0.26), style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: min(12, size.height * 0.26), style: .continuous)
                        .strokeBorder(.white.opacity(0.10), lineWidth: 0.5)
                }
            if hasLabel {
                Text(app.name)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                    .frame(height: 12)
            }
        }
        .saturation(isMissing ? 0 : 1)
        .opacity(isMissing ? 0.4 : 1)
        .overlay(alignment: .topTrailing) {
            if isMissing {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.white, .orange)
                    .padding(3)
            }
        }
        .frame(width: size.width, height: size.height)
        .scaleEffect(isPressed ? 0.95 : 1)
        .animation(RemoteMetrics.press, value: isPressed)
        .overlay {
            if context.isInteractive, !isMissing {
                RemoteButtonGesture(onPressChanged: { isPressed = $0 }) { input in
                    if input == .click { context.perform(.launchApp(app.bundleID)) }
                }
            }
        }
        .help(isMissing ? String(format: L("%@ is not on this Apple TV"), app.name) : app.name)
        .accessibilityElement()
        .accessibilityLabel(app.name)
        .accessibilityAddTraits(.isButton)
    }
}

/// The app's own icon; until it's there, or for an app without one, its symbol or first letter.
struct RemoteAppIcon: View {
    @Environment(AppIconLoader.self) private var iconLoader
    let app: RemoteApp

    var body: some View {
        GeometryReader { geometry in
            if let icon = iconLoader.icons[app.bundleID] {
                Color.clear.overlay {
                    Image(nsImage: icon).resizable().aspectRatio(contentMode: .fill)
                }
                .clipped()
            } else {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.30), Color(white: 0.21)], startPoint: .top, endPoint: .bottom)
                    let side = min(geometry.size.width, geometry.size.height)
                    if let symbol = AppIconFetcher.builtInSymbols[app.bundleID] {
                        Image(systemName: symbol).font(.system(size: side * 0.45, weight: .medium))
                    } else {
                        Text(app.name.prefix(1).uppercased()).font(.system(size: side * 0.5, weight: .semibold, design: .rounded))
                    }
                }
                .foregroundStyle(.white.opacity(0.85))
            }
        }
        .task(id: app.bundleID) { iconLoader.loadIcons(for: [(bundleID: app.bundleID, name: app.name)]) }
    }
}
