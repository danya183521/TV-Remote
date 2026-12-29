import Foundation

/// What a Mac media key does to the Apple TV while the remote has the keyboard.
enum MediaKeyAction: Equatable {
    case playPause, nextTrack, previousTrack, volumeUp, volumeDown, mute
}

/// A press of ⏮ ⏯ ⏭ or of a volume key, as macOS reports it: a "system defined" event of subtype 8.
/// These are the keys' media functions. With "Use F1, F2, etc. keys as standard function keys" on,
/// a plain F8 is an ordinary key press and never comes through here; Fn-F8 does.
struct MediaKeyEvent: Equatable {
    static let subtype = 8

    let keyType: Int
    let isDown: Bool
    let isRepeat: Bool

    init(keyType: Int, isDown: Bool, isRepeat: Bool = false) {
        self.keyType = keyType
        self.isDown = isDown
        self.isRepeat = isRepeat
    }

    /// - Parameters: `subtype` and `data1` of the `NSEvent`.
    init?(subtype: Int, data1: Int) {
        guard subtype == Self.subtype else { return nil }
        let flags = data1 & 0xFFFF
        let state = (flags & 0xFF00) >> 8
        guard state == 0xA || state == 0xB else { return nil }
        keyType = (data1 & 0xFFFF_0000) >> 16
        isDown = state == 0xA
        isRepeat = flags & 0x1 == 1
    }

    /// NX_KEYTYPE_* of IOKit's ev_keymap.h.
    var action: MediaKeyAction? {
        switch keyType {
        case 0: .volumeUp
        case 1: .volumeDown
        case 7: .mute
        case 16: .playPause
        case 17, 19: .nextTrack        // NEXT, FAST
        case 18, 20: .previousTrack    // PREVIOUS, REWIND
        default: nil
        }
    }
}

enum MediaKeyRouting {
    enum Decision: Equatable {
        /// Not ours: macOS handles the key as usual.
        case passThrough
        /// Ours, nothing to send (key up, or a repeat of a key that doesn't repeat): the Mac must not act on it.
        case swallow
        case send(MediaKeyAction)
    }

    /// - Parameter capturing: The remote is open, has the keyboard and is connected (`InputCapture`).
    static func decide(_ event: MediaKeyEvent?, capturing: Bool) -> Decision {
        guard capturing, let event, let action = event.action else { return .passThrough }
        guard event.isDown else { return .swallow }
        if event.isRepeat {
            // Holding a volume key keeps changing the volume; a held ⏭ is one skip, not a burst.
            switch action {
            case .volumeUp, .volumeDown: return .send(action)
            default: return .swallow
            }
        }
        return .send(action)
    }
}

/// When the Mac's keys and media keys belong to the Apple TV: only while the remote's window has
/// the keyboard and the Apple TV is connected. Everything else – closed, another app in front,
/// connection lost, the Mac asleep, or the user turned it off – hands them back to macOS at once.
struct InputCapture: Equatable {
    static let mediaKeysKey = "captureMediaKeys"

    var remoteHasKeyboard = false
    var connected = false
    var asleep = false
    /// "Mac media keys" in the remote's settings.
    var mediaKeysEnabled = true
    /// The layout editor is the active window: the keys belong to it, and the media keys to macOS.
    var editing = false

    /// Arrows, Return, Escape, Space and typed text.
    var capturesKeys: Bool { remoteHasKeyboard && connected && !asleep && !editing }

    var capturesMediaKeys: Bool { capturesKeys && mediaKeysEnabled }
}
