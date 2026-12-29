import AppKit
import SwiftUI
import ItsytvCore

/// The apps the editor offers, and how fresh they are.
@Observable
final class LayoutEditorApps {
    enum Status { case connected, connecting, disconnected, unreachable }

    private(set) var apps: [RemoteApp] = []
    private(set) var status: Status = .unreachable
    @ObservationIgnored let refresh: () -> Void

    init(refresh: @escaping () -> Void) { self.refresh = refresh }

    func update(_ apps: [RemoteApp], status: Status) {
        if self.apps != apps { self.apps = apps }
        if self.status != status { self.status = status }
    }
}

/// The window of the layout editor.
///
/// Its preview is drawn by the remote's own views, with an `AppleTVManager` that never connects and a
/// context without gestures: nothing done here can reach the Apple TV.
final class LayoutEditorWindow: NSObject, NSWindowDelegate {
    let model: LayoutEditorModel
    let apps: LayoutEditorApps
    let canvas = LayoutCanvasState()
    private let window: NSWindow
    private let onKeyChange: () -> Void
    private let onClose: () -> Void
    private var keyMonitor: Any?
    private var clickMonitor: Any?
    private var isClosing = false

    var isActive: Bool { window.isKeyWindow }

    init(store: LayoutStore, limit: CGSize, apps: LayoutEditorApps, iconLoader: AppIconLoader, deviceName: String?,
         onKeyChange: @escaping () -> Void, onClose: @escaping () -> Void) {
        let model = LayoutEditorModel(library: store.library, limit: limit) { [weak store] in try store?.save($0) }
        self.model = model
        self.apps = apps
        self.onKeyChange = onKeyChange
        self.onClose = onClose
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
                          // No minimise button: a minimised window would put the app into the Dock.
                          styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()

        let preview = AppleTVManager()
        PreviewContent.fill(preview)
        preview.connectedDeviceName = deviceName

        let root = LayoutEditorView(
            model: model, canvas: canvas, apps: apps,
            onSave: { [weak self] in self?.save() },
            onCancel: { [weak self] in self?.cancel() })
            .environment(preview)
            .environment(iconLoader)
        let controller = NSHostingController(rootView: root)
        // SwiftUI's toolbar goes into this window's title bar.
        controller.sceneBridgingOptions = [.toolbars]
        controller.sizingOptions = [.minSize]
        window.contentViewController = controller
        window.title = L("Customize Remote")
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenNone]
        window.delegate = self
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
        window.setContentSize(CGSize(width: min(1240, visible.width - 40), height: min(820, visible.height - 40)))
        window.contentMinSize = CGSize(width: 900, height: 560)
        window.center()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        installMonitors()
        // AppKit starts in the first text field, where ⌫ and the arrows would edit a number.
        DispatchQueue.main.async { [window] in window.makeFirstResponder(nil) }
    }

    // MARK: Saving and closing

    @discardableResult
    private func save() -> Bool {
        do {
            try model.save()
            return true
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L("The layouts could not be saved")
            alert.informativeText = error.localizedDescription
            alert.beginSheetModal(for: window)
            return false
        }
    }

    /// Cancel says itself what happens to the changes, so it doesn't ask again.
    private func cancel() {
        model.cancel()
        window.close()
    }

    func closeWithoutAsking() {
        isClosing = true
        window.close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard model.hasChanges else { return true }
        _ = askAboutChanges { _ in }
        return false
    }

    /// Save, Don't Save or Cancel. The first two close the editor.
    /// - Parameter done: false after Cancel, or when the layouts could not be saved.
    /// - Returns: false if another sheet is open; `done` isn't called then.
    func askAboutChanges(done: @escaping (Bool) -> Void) -> Bool {
        // One question at a time, also when ⌘Q comes on top of the close button.
        guard window.attachedSheet == nil else { return false }
        let alert = NSAlert()
        alert.messageText = L("Save the changes to your layouts?")
        alert.informativeText = L("Your changes will be lost if you don’t save them.")
        alert.addButton(withTitle: L("Save"))
        alert.addButton(withTitle: L("Cancel"))
        let discard = alert.addButton(withTitle: L("Don’t Save"))
        discard.hasDestructiveAction = true
        discard.keyEquivalent = "d"
        discard.keyEquivalentModifierMask = .command
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return done(true) }
            switch response {
            case .alertFirstButtonReturn:
                let saved = self.save()
                if saved { self.window.close() }
                done(saved)
            case .alertThirdButtonReturn:
                self.cancel()
                done(true)
            default:
                done(false)
            }
        }
        return true
    }

    func windowDidBecomeKey(_ notification: Notification) { onKeyChange() }
    func windowDidResignKey(_ notification: Notification) { onKeyChange() }

    func windowWillClose(_ notification: Notification) {
        removeMonitors()
        window.delegate = nil
        guard !isClosing else { return }
        // After AppKit is done with the window: the owner lets go of it.
        DispatchQueue.main.async { [onClose] in onClose() }
    }

    // MARK: Keys

    /// A menu bar app has no Edit menu on screen, so the editor's shortcuts are handled here – and only
    /// while no text field has the keyboard.
    private func installMonitors() {
        guard keyMonitor == nil else { return }
        // A click beside a text field ends typing, so that the keys go to the selected element.
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, event.window === self.window, self.window.firstResponder is NSText else { return event }
            let hit = self.window.contentView?.superview?.hitTest(event.locationInWindow)
            if !(hit is NSText || hit is NSTextField) { self.window.makeFirstResponder(nil) }
            return event
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window, self.window.attachedSheet == nil,
                  !(self.window.firstResponder is NSText) else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func removeMonitors() {
        for monitor in [keyMonitor, clickMonitor] { monitor.map(NSEvent.removeMonitor) }
        keyMonitor = nil
        clickMonitor = nil
    }

    private func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        // By key code: the letters are elsewhere on a Russian keyboard.
        switch (event.keyCode, flags) {
        case (6, [.command]): model.undo()
        case (6, [.command, .shift]): model.redo()
        case (1, [.command]): save()
        case (2, [.command]): return model.duplicateSelected()
        case (24, [.command]), (69, [.command]): canvas.zoomIn()
        case (27, [.command]), (78, [.command]): canvas.zoomOut()
        case (29, [.command]): canvas.zoom = nil
        case (18, [.command]): canvas.zoom = 1
        case (51, []), (117, []): return model.removeSelected()
        case (53, []) where canvas.isBusy: canvas.isCancelled = true
        case (53, []):
            guard model.selectedID != nil else { return false }
            model.select(nil)
        case (123, _) where flags.isEmpty: return nudge(-1, 0)
        case (124, _) where flags.isEmpty: return nudge(1, 0)
        case (125, _) where flags.isEmpty: return nudge(0, 1)
        case (126, _) where flags.isEmpty: return nudge(0, -1)
        default: return false
        }
        return true
    }

    private func nudge(_ columns: Int, _ rows: Int) -> Bool {
        guard model.selectedID != nil else { return false }
        if !withAnimation(LayoutCanvasState.motion, { model.nudgeSelected(columns: columns, rows: rows) }) { NSSound.beep() }
        return true
    }
}

/// Something to show where no Apple TV is connected: in the editor's preview.
enum PreviewContent {
    static func fill(_ manager: AppleTVManager) {
        manager.mrpManager.nowPlaying = NowPlayingState(
            title: L("Title of the video"), artist: L("Artist or channel"), duration: 1260, elapsedTime: 486,
            playbackRate: 0, timestamp: Date())
        manager.mrpManager.supportedCommands = [.skipBackward, .skipForward, .nextTrack, .previousTrack, .seekToPlaybackPosition]
    }

    #if DEBUG
    static let apps = [
        RemoteApp(bundleID: "com.google.ios.youtube", name: "YouTube"),
        RemoteApp(bundleID: "com.netflix.Netflix", name: "Netflix"),
        RemoteApp(bundleID: "com.apple.TVWatchList", name: "TV"),
        RemoteApp(bundleID: "com.apple.TVMusic", name: "Music"),
        RemoteApp(bundleID: "com.spotify.client", name: "Spotify"),
        RemoteApp(bundleID: "com.example.unknown.app", name: "Kino"),
        RemoteApp(bundleID: "com.apple.TVSettings", name: "Settings"),
    ]
    #endif
}
