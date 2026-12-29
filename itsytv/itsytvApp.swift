import SwiftUI
import AppIntents
import ItsytvCore

@main
struct itsytvApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        Settings {
            SettingsView()
                .environment(appDelegate.manager)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static private(set) weak var shared: AppDelegate?
    static let upstreamBundleID = "com.itsytv.app"

    let manager = AppleTVManager()
    let iconLoader = AppIconLoader()
    var appController: AppController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        ItsytvCoreLog.verbose = true
        #endif
        Self.shared = self
        // A local build lives next to an installed Itsytv: its own pairings, no shared Keychain items.
        if let bundleID = Bundle.main.bundleIdentifier, bundleID != AppDelegate.upstreamBundleID {
            KeychainStorage.configure(service: "\(bundleID).credentials")
        }
        #if DEBUG
        // The layout preview touches no real pairing, so it never asks for Keychain access.
        if AppController.previewsLayout { KeychainStorage.configure(service: "local.tvremote.preview") }
        #endif
        // Always: a relaunch by macOS can otherwise bring the app back with the policy it had before.
        DockIcon.apply()
        appController = AppController(manager: manager, iconLoader: iconLoader, supportDirectory: Self.supportDirectory)
        #if DEBUG
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.appController?.showLayoutPreview()
        }
        #endif
        #if !APPSTORE
        _ = UpdateChecker.shared
        #endif
        ItsyTVShortcuts.updateAppShortcutParameters()
        // Give the menu bar a moment to place the icon before checking whether it can be seen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.greet()
        }
    }

    /// Where the layouts and the list of apps are kept.
    private static var supportDirectory: URL {
        #if DEBUG
        // Every layout preview starts from the standard layouts.
        if AppController.previewsLayout {
            return FileManager.default.temporaryDirectory.appendingPathComponent("preview-\(ProcessInfo.processInfo.processIdentifier)")
        }
        #endif
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "TV Remote")
    }

    /// The welcome or (direct build) the iPhone app promo, as `LaunchGreeting` decides.
    private func greet() {
        guard let appController else { return }
        let hasUsedApp = manager.lastConnectedDeviceID != nil
        let showWelcome = WelcomeGate(defaults: .standard).shouldShow(
            hasUsedApp: hasUsedApp, iconHidden: appController.isIconHidden, inDock: DockIcon.isOn)
        #if APPSTORE
        let promoAvailable = false
        #else
        // Itsytv promotes its iPhone app here; TV Remote has none.
        let promoAvailable = IosPromoHelper.shouldShow && Bundle.main.bundleIdentifier == AppDelegate.upstreamBundleID
        #endif
        switch LaunchGreeting.decide(showWelcome: showWelcome, hasUsedApp: hasUsedApp, promoAvailable: promoAvailable) {
        case .welcome:
            WelcomeWindow.show(iconHidden: { appController.isIconHidden }, showDevices: appController.showDevices)
        case .iPhonePromo:
            #if !APPSTORE
            IosPromoHelper.showIfNeeded()
            #endif
        case .nothing:
            break
        }
    }

    /// Opening Itsytv again while it runs shows the remote or the device menu (`AppController.handleReopen`).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        appController?.handleReopen()
        return false
    }

    /// Quitting with changes in the layout editor asks about them first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let appController, appController.hasUnsavedLayouts else { return .terminateNow }
        // The answer to the sheet comes later, from the event loop.
        let asked = appController.askAboutUnsavedLayouts { sender.reply(toApplicationShouldTerminate: $0) }
        return asked ? .terminateLater : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        appController?.cleanup()
    }
}
