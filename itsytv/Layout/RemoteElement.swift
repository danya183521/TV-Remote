import Foundation

/// Everything a single button of the remote can do. Each case maps to a command itsytv-core really
/// sends (`RemoteCommand.action`), or to something in the remote's own window.
enum RemoteCommand: String, Codable, CaseIterable, Hashable {
    case back, home, select, up, down, left, right
    case playPause, previousTrack, nextTrack, skipBackward, skipForward
    case mute, volumeDown, volumeUp
    case power, keyboard, apps, pin, settings

    var isSkip: Bool { self == .skipBackward || self == .skipForward }

    /// Held down, it fires again and again, as its key on the keyboard does.
    var repeatsWhileHeld: Bool {
        switch self {
        case .up, .down, .left, .right, .volumeUp, .volumeDown: true
        default: false
        }
    }

    /// Works in the remote's window itself, so it stays live while the Apple TV is still connecting.
    var worksDisconnected: Bool { self == .pin || self == .settings }

    /// Shown as a switch: lit while on.
    var isToggle: Bool { self == .keyboard || self == .apps || self == .pin }
}

/// What a press sends. Plain values, so the whole mapping is covered by tests without an Apple TV.
enum RemoteAction: Equatable {
    enum Key: String, CaseIterable {
        case up, down, left, right, select, back, home, playPause, volumeUp, volumeDown, power
    }

    case key(Key, held: Bool)
    case mute
    case nextTrack, previousTrack
    /// Seconds; negative goes back.
    case skip(Int)
    case seek(Double)
    case toggleKeyboard, toggleApps, togglePin
    case launchApp(String)
}

extension RemoteCommand {
    /// - Returns: nil when the press does nothing (holding a button that has no hold action, and
    ///   Settings, which is a menu).
    func action(held: Bool, skipSeconds: Int = 10) -> RemoteAction? {
        switch self {
        // Apple's remote: touch and hold Back returns to the Home Screen.
        case .back: held ? .key(.home, held: false) : .key(.back, held: false)
        case .home: .key(.home, held: held)
        case .select: .key(.select, held: held)
        case .playPause: .key(.playPause, held: held)
        // A click opens the Apple TV's power / Control Center sheet, a hold keeps the button down.
        case .power: .key(.power, held: held)
        case .up: held ? nil : .key(.up, held: false)
        case .down: held ? nil : .key(.down, held: false)
        case .left: held ? nil : .key(.left, held: false)
        case .right: held ? nil : .key(.right, held: false)
        case .volumeUp: held ? nil : .key(.volumeUp, held: false)
        case .volumeDown: held ? nil : .key(.volumeDown, held: false)
        case .mute: held ? nil : .mute
        case .previousTrack: held ? nil : .previousTrack
        case .nextTrack: held ? nil : .nextTrack
        case .skipBackward: held ? nil : .skip(-skipSeconds)
        case .skipForward: held ? nil : .skip(skipSeconds)
        case .keyboard: held ? nil : .toggleKeyboard
        case .apps: held ? nil : .toggleApps
        case .pin: held ? nil : .togglePin
        case .settings: nil
        }
    }
}

/// An app of the Apple TV. The name is kept with the button, so it can be drawn while disconnected.
struct RemoteApp: Codable, Hashable, Identifiable {
    var bundleID: String
    var name: String
    var id: String { bundleID }
}

enum RemoteElementKind: Hashable {
    case touchpad
    case deviceSelector
    case button(RemoteCommand)
    case volume
    case nowPlaying
    case app(RemoteApp)

    /// The touch area, the Apple TV's name and Back can't be removed.
    var isRequired: Bool {
        switch self {
        case .touchpad, .deviceSelector, .button(.back): true
        default: false
        }
    }

    static let required: [RemoteElementKind] = [.deviceSelector, .touchpad, .button(.back)]

    /// Fills its cells instead of being drawn inside them.
    var stretches: Bool {
        switch self {
        case .touchpad, .deviceSelector, .volume, .nowPlaying: true
        case .button, .app: false
        }
    }

    /// The smallest size, in points, that can still be read and clicked.
    func minimumSize(vertical: Bool = false) -> CGSize {
        switch self {
        case .touchpad: CGSize(width: 120, height: 100)
        case .deviceSelector: CGSize(width: 96, height: 28)
        case .button: CGSize(width: 28, height: 28)
        case .volume: vertical ? CGSize(width: 28, height: 84) : CGSize(width: 84, height: 28)
        case .nowPlaying: CGSize(width: 150, height: 48)
        case .app: CGSize(width: 32, height: 28)
        }
    }

    /// The size a new element asks for when it's dropped on the remote.
    var preferredSize: CGSize {
        switch self {
        case .touchpad: CGSize(width: 240, height: 200)
        case .deviceSelector: CGSize(width: 150, height: 32)
        case .button: CGSize(width: 40, height: 36)
        case .volume: CGSize(width: 150, height: 34)
        case .nowPlaying: CGSize(width: 240, height: 64)
        case .app: CGSize(width: 66, height: 40)
        }
    }
}

extension RemoteElementKind: Codable {
    private enum CodingKeys: String, CodingKey { case type, command, app }
    private enum Tag: String, Codable { case touchpad, deviceSelector, button, volume, nowPlaying, app }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Tag.self, forKey: .type) {
        case .touchpad: self = .touchpad
        case .deviceSelector: self = .deviceSelector
        case .button: self = .button(try container.decode(RemoteCommand.self, forKey: .command))
        case .volume: self = .volume
        case .nowPlaying: self = .nowPlaying
        case .app: self = .app(try container.decode(RemoteApp.self, forKey: .app))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .touchpad: try container.encode(Tag.touchpad, forKey: .type)
        case .deviceSelector: try container.encode(Tag.deviceSelector, forKey: .type)
        case .button(let command):
            try container.encode(Tag.button, forKey: .type)
            try container.encode(command, forKey: .command)
        case .volume: try container.encode(Tag.volume, forKey: .type)
        case .nowPlaying: try container.encode(Tag.nowPlaying, forKey: .type)
        case .app(let app):
            try container.encode(Tag.app, forKey: .type)
            try container.encode(app, forKey: .app)
        }
    }
}

/// The settings of one element. A setting that doesn't apply to an element is simply ignored.
struct RemoteElementOptions: Codable, Hashable {
    enum Shape: String, Codable, CaseIterable { case circle, capsule }
    enum Alignment: String, Codable, CaseIterable { case leading, center, trailing }

    /// Buttons: a circle inside the cells, or a capsule that fills them.
    var shape: Shape = .circle
    /// Circles: the largest diameter in points; nil takes all the room there is.
    var diameter: Double?
    /// Circles: where in wide cells they sit.
    var alignment: Alignment = .center
    var iconScale: Double = 1
    /// Capsules and apps: the name next to, or under, the icon.
    var showsLabel = false
    var skipSeconds = 10
    /// Touch area: ±10 seconds at its bottom while the playing app takes them.
    var showsSkipButtons = true
    /// Now Playing.
    var showsArtwork = true
    var showsProgress = true
    var showsControls = false

    static let iconScaleRange = 0.7...1.5
    static let skipChoices = [10, 15, 30]

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? container.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        shape = value(.shape, .circle)
        diameter = (try? container.decodeIfPresent(Double.self, forKey: .diameter)) ?? nil
        alignment = value(.alignment, .center)
        iconScale = value(.iconScale, 1)
        showsLabel = value(.showsLabel, false)
        skipSeconds = value(.skipSeconds, 10)
        showsSkipButtons = value(.showsSkipButtons, true)
        showsArtwork = value(.showsArtwork, true)
        showsProgress = value(.showsProgress, true)
        showsControls = value(.showsControls, false)
        repair()
    }

    /// Values from a file that no control in the editor can produce.
    private mutating func repair() {
        iconScale = iconScale.isFinite ? min(max(iconScale, Self.iconScaleRange.lowerBound), Self.iconScaleRange.upperBound) : 1
        if !Self.skipChoices.contains(skipSeconds) { skipSeconds = 10 }
        if let diameter, !diameter.isFinite || diameter < 28 { self.diameter = nil }
    }
}

/// How far an element stays inside its cells, or – where a circle next to it leaves room – reaches
/// past them. In parts of a cell and its gap, so that it keeps its place when the remote changes size.
/// nil is the edge of the cells.
struct CellInsets: Codable, Hashable {
    var leading: Double?
    var trailing: Double?
    var top: Double?
    var bottom: Double?

    static let none = CellInsets()

    /// Without the parts that reach past the cells: they only made sense next to one neighbour.
    var inside: CellInsets {
        func keep(_ value: Double?) -> Double? { value.flatMap { $0 > 0 ? $0 : nil } }
        return CellInsets(leading: keep(leading), trailing: keep(trailing), top: keep(top), bottom: keep(bottom))
    }

    /// Values no edit can produce.
    fileprivate var repaired: CellInsets {
        func keep(_ value: Double?) -> Double? { value.flatMap { $0.isFinite && abs($0) < 60 ? $0 : nil } }
        return CellInsets(leading: keep(leading), trailing: keep(trailing), top: keep(top), bottom: keep(bottom))
    }
}

struct RemoteItem: Codable, Hashable, Identifiable {
    var id: String
    var kind: RemoteElementKind
    var rect: GridRect
    var insets = CellInsets.none
    var options: RemoteElementOptions

    init(id: String = UUID().uuidString, _ kind: RemoteElementKind, _ rect: GridRect,
         options: RemoteElementOptions = RemoteElementOptions()) {
        self.id = id
        self.kind = kind
        self.rect = rect
        self.options = options
    }

    private enum CodingKeys: String, CodingKey { case id, kind, rect, insets, options }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        kind = try container.decode(RemoteElementKind.self, forKey: .kind)
        rect = try container.decode(GridRect.self, forKey: .rect)
        insets = ((try? container.decodeIfPresent(CellInsets.self, forKey: .insets)) ?? CellInsets.none).repaired
        options = (try? container.decodeIfPresent(RemoteElementOptions.self, forKey: .options)) ?? RemoteElementOptions()
    }
}
