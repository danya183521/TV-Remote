import AppKit
import ApplicationServices
import os.log

private let log = Logger(subsystem: "com.itsytv.app", category: "MediaKeys")

/// Takes ⏮ ⏯ ⏭ and the volume keys away from macOS while the remote has the keyboard, so that they
/// reach the Apple TV and nothing on the Mac plays, pauses or changes volume at the same time.
///
/// Only an event tap can hold a media key back, and macOS lets an app install one only with
/// Accessibility access (System Settings → Privacy & Security → Accessibility). Without it `start`
/// does nothing: the on-screen buttons and the ordinary keys keep working, and the media keys stay
/// with the Mac. The tap exists only between `start` and `stop` – nothing listens in the background.
final class MediaKeyTap {
    static let shared = MediaKeyTap()

    var onAction: ((MediaKeyAction) -> Void)?
    /// Whether the keys still belong to the Apple TV at this very moment.
    var shouldCapture: (() -> Bool)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { tap != nil }

    static var hasAccess: Bool { AXIsProcessTrusted() }

    /// Shows macOS's own request for Accessibility access.
    static func requestAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func start() {
        guard tap == nil, Self.hasAccess else { return }
        let mask = CGEventMask(1) << CGEventMask(NSEvent.EventType.systemDefined.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: mediaKeyTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            log.error("media keys: macOS refused the event tap")
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        log.info("media keys: capturing")
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        self.source = nil
        log.info("media keys: released")
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == UInt32(NSEvent.EventType.systemDefined.rawValue),
              let nsEvent = NSEvent(cgEvent: event) else { return Unmanaged.passUnretained(event) }
        let key = MediaKeyEvent(subtype: Int(nsEvent.subtype.rawValue), data1: nsEvent.data1)
        switch MediaKeyRouting.decide(key, capturing: isRunning && (shouldCapture?() ?? false)) {
        case .passThrough:
            return Unmanaged.passUnretained(event)
        case .swallow:
            return nil
        case .send(let action):
            onAction?(action)
            return nil
        }
    }
}

private func mediaKeyTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                                 userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    return Unmanaged<MediaKeyTap>.fromOpaque(userInfo).takeUnretainedValue().handle(type: type, event: event)
}
