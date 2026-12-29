import Foundation

/// The layouts TV Remote comes with, and the bare one a new layout can start from.
enum LayoutTemplate: String, Codable, CaseIterable {
    case classic, compact, horizontal, media, blank

    static let gapBelowTouchArea: [LayoutTemplate: Double] = [.classic: 17, .compact: 18, .media: 18, .blank: 18]

    static let builtIn: [LayoutTemplate] = [.classic, .compact, .horizontal, .media]

    /// The template itself, as one of the layouts the app comes with.
    var builtInLayout: RemoteLayout { layout(id: rawValue, name: rawValue, isBuiltIn: true) }

    func layout(id: String, name: String, isBuiltIn: Bool = false) -> RemoteLayout {
        let spec = spec
        return RemoteLayout(
            id: id, name: name, template: self, isBuiltIn: isBuiltIn,
            columnCount: spec.columns,
            columnWidth: (spec.width - RemoteLayout.margin * 2 - RemoteLayout.columnGap * Double(spec.columns - 1)) / Double(spec.columns),
            rows: spec.rows,
            // Fixed names, so that the same template is always the same layout.
            items: spec.items.enumerated().map { index, item in
                RemoteItem(id: "\(rawValue)-\(index)", item.kind, item.rect, options: item.options)
            })
    }

    private struct Spec {
        var width: Double
        var columns: Int
        var rows: [GridRow]
        var items: [RemoteItem]
    }

    private static func button(_ command: RemoteCommand, _ rect: GridRect,
                               _ shape: RemoteElementOptions.Shape = .circle,
                               _ alignment: RemoteElementOptions.Alignment = .center,
                               diameter: Double? = nil) -> RemoteItem {
        var options = RemoteElementOptions()
        options.shape = shape
        options.alignment = alignment
        options.diameter = diameter
        return RemoteItem(.button(command), rect, options: options)
    }

    private static func item(_ kind: RemoteElementKind, _ rect: GridRect) -> RemoteItem { RemoteItem(kind, rect) }

    private var spec: Spec {
        let button = Self.button, item = Self.item
        /// The touch area of the 340 × 637 remote is 352 pt tall: six rows.
        let pad = (352 - 5 * RemoteLayout.rowGap) / 6
        /// The main buttons keep a little more distance from the touch area than rows usually do.
        let padGap = Self.gapBelowTouchArea[self]
        switch self {
        case .classic:
            return Spec(
                width: 340, columns: 12,
                rows: [GridRow(38)] + Array(repeating: GridRow(pad), count: 5) + [GridRow(pad, gapAfter: padGap)]
                    + [GridRow(88), GridRow(38), GridRow(36)],
                items: [
                    button(.mute, GridRect(0, 0, 2, 1), .circle, .leading, nil),
                    item(.deviceSelector, GridRect(2, 0, 8, 1)),
                    button(.power, GridRect(10, 0, 2, 1), .circle, .trailing, nil),
                    item(.touchpad, GridRect(0, 1, 12, 6)),
                    button(.playPause, GridRect(0, 7, 4, 1), .circle, .trailing, 60),
                    button(.back, GridRect(4, 7, 4, 1), .circle, .center, nil),
                    button(.home, GridRect(8, 7, 4, 1), .circle, .leading, 60),
                    item(.volume, GridRect(0, 8, 12, 1)),
                    button(.keyboard, GridRect(0, 9, 3, 1), .capsule, .center, nil),
                    button(.apps, GridRect(3, 9, 3, 1), .capsule, .center, nil),
                    button(.pin, GridRect(6, 9, 3, 1), .capsule, .center, nil),
                    button(.settings, GridRect(9, 9, 3, 1), .capsule, .center, nil),
                ])
        case .compact:
            return Spec(
                width: 240, columns: 8,
                rows: [GridRow(34)] + Array(repeating: GridRow(40.5), count: 3) + [GridRow(40.5, gapAfter: padGap)] + [GridRow(60), GridRow(34), GridRow(32)],
                items: [
                    item(.deviceSelector, GridRect(0, 0, 6, 1)),
                    button(.power, GridRect(6, 0, 2, 1), .circle, .trailing, nil),
                    item(.touchpad, GridRect(0, 1, 8, 4)),
                    button(.playPause, GridRect(0, 5, 2, 1), .circle, .center, nil),
                    button(.back, GridRect(2, 5, 4, 1), .circle, .center, nil),
                    button(.home, GridRect(6, 5, 2, 1), .circle, .center, nil),
                    item(.volume, GridRect(0, 6, 8, 1)),
                    button(.keyboard, GridRect(0, 7, 2, 1), .capsule, .center, nil),
                    button(.apps, GridRect(2, 7, 2, 1), .capsule, .center, nil),
                    button(.pin, GridRect(4, 7, 2, 1), .capsule, .center, nil),
                    button(.settings, GridRect(6, 7, 2, 1), .capsule, .center, nil),
                ])
        case .horizontal:
            // The controls of Classic next to the touch area instead of around it.
            return Spec(
                width: 658, columns: 24,
                rows: [GridRow(38), GridRow(88), GridRow(38), GridRow(36)],
                items: [
                    item(.touchpad, GridRect(0, 0, 12, 4)),
                    button(.mute, GridRect(12, 0, 2, 1), .circle, .leading, nil),
                    item(.deviceSelector, GridRect(14, 0, 8, 1)),
                    button(.power, GridRect(22, 0, 2, 1), .circle, .trailing, nil),
                    button(.playPause, GridRect(12, 1, 4, 1), .circle, .trailing, 60),
                    button(.back, GridRect(16, 1, 4, 1), .circle, .center, nil),
                    button(.home, GridRect(20, 1, 4, 1), .circle, .leading, 60),
                    item(.volume, GridRect(12, 2, 12, 1)),
                    button(.keyboard, GridRect(12, 3, 3, 1), .capsule, .center, nil),
                    button(.apps, GridRect(15, 3, 3, 1), .capsule, .center, nil),
                    button(.pin, GridRect(18, 3, 3, 1), .capsule, .center, nil),
                    button(.settings, GridRect(21, 3, 3, 1), .capsule, .center, nil),
                ])
        case .media:
            var playing = item(.nowPlaying, GridRect(0, 1, 12, 2))
            playing.options.showsControls = false
            var surface = item(.touchpad, GridRect(0, 4, 12, 4))
            // The skip buttons have a place of their own here.
            surface.options.showsSkipButtons = false
            return Spec(
                width: 360, columns: 12,
                rows: [GridRow(38), GridRow(48), GridRow(48), GridRow(60)] + Array(repeating: GridRow(42.5), count: 3)
                    + [GridRow(42.5, gapAfter: padGap), GridRow(56), GridRow(36)],
                items: [
                    button(.mute, GridRect(0, 0, 2, 1), .circle, .leading, nil),
                    item(.deviceSelector, GridRect(2, 0, 8, 1)),
                    button(.power, GridRect(10, 0, 2, 1), .circle, .trailing, nil),
                    playing,
                    button(.previousTrack, GridRect(0, 3, 2, 1), .circle, .center, 44),
                    button(.skipBackward, GridRect(2, 3, 2, 1), .circle, .center, 44),
                    button(.playPause, GridRect(4, 3, 4, 1), .circle, .center, nil),
                    button(.skipForward, GridRect(8, 3, 2, 1), .circle, .center, 44),
                    button(.nextTrack, GridRect(10, 3, 2, 1), .circle, .center, 44),
                    surface,
                    button(.back, GridRect(0, 8, 3, 1), .circle, .leading, nil),
                    item(.volume, GridRect(3, 8, 6, 1)),
                    button(.home, GridRect(9, 8, 3, 1), .circle, .trailing, nil),
                    button(.keyboard, GridRect(0, 9, 3, 1), .capsule, .center, nil),
                    button(.apps, GridRect(3, 9, 3, 1), .capsule, .center, nil),
                    button(.pin, GridRect(6, 9, 3, 1), .capsule, .center, nil),
                    button(.settings, GridRect(9, 9, 3, 1), .capsule, .center, nil),
                ])
        case .blank:
            return Spec(
                width: 340, columns: 12,
                rows: [GridRow(38)] + Array(repeating: GridRow(42.8), count: 4) + [GridRow(42.8, gapAfter: padGap), GridRow(64), GridRow(38)],
                items: [
                    item(.deviceSelector, GridRect(0, 0, 12, 1)),
                    item(.touchpad, GridRect(0, 1, 12, 5)),
                    button(.back, GridRect(4, 6, 4, 1), .circle, .center, nil),
                ])
        }
    }
}
