import AppKit

/// An optional Dock icon for Itsytv, a menu bar app (`LSUIElement`): a lasting way in for someone
/// whose menu bar icon is hidden. Clicking it reopens the app (`AppController.handleReopen`).
enum DockIcon {
    static let key = "showInDock"

    /// TV Remote is a menu bar app only: no Dock icon and no place in ⌘Tab, whatever was saved before.
    static var isAvailable: Bool { Bundle.main.bundleIdentifier == AppDelegate.upstreamBundleID }

    static var isOn: Bool { isAvailable && UserDefaults.standard.bool(forKey: key) }

    static func set(_ on: Bool) {
        guard isAvailable else { return }
        UserDefaults.standard.set(on, forKey: key)
        apply()
    }

    /// At launch and after a change.
    static func apply() {
        NSApp.setActivationPolicy(isOn ? .regular : .accessory)
    }
}
