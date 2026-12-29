import Foundation

/// A line that shows what the dragged or resized element is aligned with, in points of the remote.
struct AlignmentGuide: Hashable {
    enum Axis: Hashable { case vertical, horizontal }
    var axis: Axis
    var position: Double
    var start: Double
    var end: Double
    /// The middle of the remote itself.
    var isCentre = false
}

/// Places between the grid lines. The cells say which elements can't overlap; inside them an element
/// has a width and a middle of its own, to the point. Sizes are always worked out from the frame that
/// is drawn, so a change and its opposite cancel out and nothing drifts.
extension RemoteLayout {
    private static let precision = 0.01

    private func rowEnd(_ row: Int) -> Double { rowStart(row) + rows[row].height }
    private func columnEnd(_ column: Int) -> Double { columnStart(column) + columnWidth }

    // MARK: From points to cells

    private func columns(covering left: Double, _ right: Double) -> (first: Int, last: Int)? {
        let pitch = columnWidth + Self.columnGap
        let first = Int(((left + Self.precision - Self.margin) / pitch).rounded(.down))
        let last = Int(((right - Self.precision - Self.margin - columnWidth) / pitch).rounded(.up))
        guard first >= 0, last < columnCount, first <= last else { return nil }
        return (first, last)
    }

    private func rows(covering top: Double, _ bottom: Double) -> (first: Int, last: Int)? {
        guard let first = rows.indices.last(where: { rowStart($0) <= top + Self.precision }),
              let last = rows.indices.first(where: { rowEnd($0) >= bottom - Self.precision }), first <= last else { return nil }
        return (first, last)
    }

    private func insets(of region: CGRect, in rect: GridRect) -> CellInsets {
        let cell = cellFrame(rect), pitch = columnWidth + Self.columnGap
        func part(_ distance: Double, _ whole: Double) -> Double? { abs(distance) < Self.precision ? nil : distance / whole }
        func part(_ distance: Double, of row: Int, gap: Double) -> Double? {
            let height = rows[row].height
            if abs(distance) < Self.precision { return nil }
            return distance <= height || gap <= 0 ? distance / height : 1 + (distance - height) / gap
        }
        return CellInsets(leading: part(region.minX - cell.minX, pitch), trailing: part(cell.maxX - region.maxX, pitch),
                          top: part(region.minY - cell.minY, of: rect.row, gap: gap(after: rect.row)),
                          bottom: part(cell.maxY - region.maxY, of: rect.maxRow - 1, gap: gap(after: rect.maxRow - 2)))
    }

    /// The cells an element needs for this frame. One that stretches may reach into the cells of a
    /// circle, up to the circle itself.
    private func cells(for item: RemoteItem, region: CGRect, drawn: [String: CGRect]) -> (rect: GridRect, insets: CellInsets)? {
        guard var (first, last) = columns(covering: region.minX, region.maxX),
              let (top, bottom) = rows(covering: region.minY, region.maxY) else { return nil }
        if item.kind.stretches {
            let span = GridRect(0, top, 1, bottom - top + 1)
            func clear(_ column: Int, _ isClear: (CGRect) -> Bool) -> Bool {
                let taken = items.filter {
                    $0.id != item.id && $0.rect.overlapsRows(of: span) && column >= $0.rect.column && column < $0.rect.maxColumn
                }
                return !taken.isEmpty && taken.allSatisfy { !$0.kind.stretches && drawn[$0.id].map(isClear) ?? false }
            }
            while first < last, clear(first, { $0.maxX + Self.columnGap <= region.minX + Self.precision }) { first += 1 }
            while last > first, clear(last, { $0.minX - Self.columnGap >= region.maxX - Self.precision }) { last -= 1 }
        }
        let rect = GridRect(first, top, last - first + 1, bottom - top + 1)
        return (rect, insets(of: region, in: rect))
    }

    /// Next to a circle an edge without an inset goes as far as it can. Where that isn't meant, the
    /// inset is written down even if it is zero; where it is, it is left out, so that it keeps adapting.
    private func settled(_ id: String, at region: CGRect) -> RemoteLayout {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].kind.stretches else { return self }
        var layout = self
        let own = items[index].insets
        layout.items[index].insets.leading = nil
        layout.items[index].insets.trailing = nil
        guard let widest = layout.frames()[id] else { return self }
        if abs(widest.minX - region.minX) > Self.precision { layout.items[index].insets.leading = own.leading ?? 0 }
        if abs(widest.maxX - region.maxX) > Self.precision { layout.items[index].insets.trailing = own.trailing ?? 0 }
        return layout
    }

    /// Gives an element exactly this frame, without touching any other.
    private func placing(_ id: String, at region: CGRect) -> RemoteLayout? {
        guard let index = items.firstIndex(where: { $0.id == id }),
              let (rect, insets) = cells(for: items[index], region: region, drawn: frames()),
              isFree(rect, ignoring: [id]), fits(items[index].kind, in: rect, insets: insets) else { return nil }
        var layout = self
        layout.items[index].rect = rect
        layout.items[index].insets = insets
        return layout.settled(id, at: region)
    }

    /// A circle keeps the height of its row and the widest room around its middle, so that it keeps its
    /// size when the remote gets narrower.
    private func placingCircle(_ id: String, middle: Double, diameter: Double) -> RemoteLayout? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        let height = region(items[index]).height
        let radius = min(diameter, height) / 2
        var rect = items[index].rect
        var cell = cellFrame(rect)
        if middle - radius < cell.minX - Self.precision || middle + radius > cell.maxX + Self.precision {
            guard let (first, last) = columns(covering: middle - radius, middle + radius) else { return nil }
            rect = GridRect(first, rect.row, last - first + 1, rect.rows)
            cell = cellFrame(rect)
            guard isFree(rect, ignoring: [id]) else { return nil }
        }
        let room = max(radius, min(middle - cell.minX, cell.maxX - middle))
        var layout = self
        let old = items[index].insets
        layout.items[index].rect = rect
        layout.items[index].insets = insets(of: CGRect(x: middle - room, y: cell.minY, width: room * 2, height: cell.height), in: rect)
        layout.items[index].insets.top = old.top
        layout.items[index].insets.bottom = old.bottom
        layout.items[index].options.alignment = .center
        layout.items[index].options.diameter = radius * 2 >= height - Self.precision ? nil : radius * 2
        return layout.fits(items[index].kind, in: rect, insets: layout.items[index].insets) ? layout : nil
    }

    private func moving(_ id: String, toMiddle middle: Double) -> RemoteLayout? {
        guard let item = self[id], let frame = frames()[id] else { return nil }
        if item.isCircle { return placingCircle(id, middle: middle, diameter: frame.width) }
        let region = region(item)
        return placing(id, at: CGRect(x: middle - frame.width / 2, y: region.minY, width: frame.width, height: region.height))
    }

    /// An element next to a circle takes the room beside it, so another circle there – or none – would
    /// change its width as well. After an edit everything that wasn't edited stays as it was drawn.
    func keepingWidths(of old: RemoteLayout) -> RemoteLayout {
        guard columnCount == old.columnCount, abs(columnWidth - old.columnWidth) < Self.precision else { return self }
        let before = old.frames()
        var layout = self
        for item in items where item.kind.stretches && old[item.id]?.rect == item.rect && old[item.id]?.insets == item.insets {
            guard let was = before[item.id], let now = layout.frames()[item.id],
                  abs(was.minX - now.minX) > Self.precision || abs(was.maxX - now.maxX) > Self.precision else { continue }
            layout = layout.placing(item.id, at: CGRect(x: was.minX, y: now.minY, width: was.width, height: now.height)) ?? layout
        }
        return layout
    }

    // MARK: Room

    /// How far an element can reach to either side before it meets another one or the margin.
    func horizontalRoom(of id: String) -> ClosedRange<Double> {
        guard let item = self[id], let frame = frames()[id] else { return 0...0 }
        let drawn = frames()
        var left = Self.margin, right = width - Self.margin
        for other in items where other.id != id && other.rect.overlapsRows(of: item.rect) {
            let own = item.kind.stretches && !other.kind.stretches ? drawn[other.id] : nil
            if other.rect.maxColumn <= item.rect.column {
                left = max(left, own.map { $0.maxX + Self.columnGap } ?? columnStart(other.rect.maxColumn))
            } else if other.rect.column >= item.rect.maxColumn {
                right = min(right, own.map { $0.minX - Self.columnGap } ?? columnEnd(other.rect.column - 1))
            }
        }
        return min(left, frame.minX)...max(right, frame.maxX)
    }

    private func verticalRoom(of id: String) -> ClosedRange<Double> {
        guard let item = self[id] else { return 0...0 }
        let own = region(item)
        var top = Self.margin, bottom = height - Self.margin
        for other in items where other.id != id && other.rect.column < item.rect.maxColumn && item.rect.column < other.rect.maxColumn {
            if other.rect.maxRow <= item.rect.row { top = max(top, rowStart(other.rect.maxRow)) }
            else if other.rect.row >= item.rect.maxRow { bottom = min(bottom, rowEnd(other.rect.row - 1)) }
        }
        return min(top, own.minY)...max(bottom, own.maxY)
    }

    /// Nothing else lies in its rows, so their height is its height.
    func hasRowsToItself(_ id: String) -> Bool {
        guard let item = self[id] else { return false }
        return !items.contains { $0.id != id && $0.rect.overlapsRows(of: item.rect) }
    }

    // MARK: Sizes in points

    private func minimum(of item: RemoteItem, frame: CGRect) -> CGSize {
        item.kind.minimumSize(vertical: frame.height > frame.width)
    }

    /// The widths an element can have around its middle.
    func widths(of id: String) -> ClosedRange<Double> {
        guard let item = self[id], let frame = frames()[id] else { return 0...0 }
        let room = horizontalRoom(of: id)
        var largest = 2 * min(frame.midX - room.lowerBound, room.upperBound - frame.midX)
        if item.isCircle { largest = min(largest, region(item).height) }
        largest = max(largest, frame.width)
        return min(minimum(of: item, frame: frame).width, largest)...largest
    }

    func heights(of id: String, limit: CGSize = RemoteLayout.largest) -> ClosedRange<Double> {
        guard let item = self[id] else { return 0...0 }
        let own = region(item)
        let smallest = min(minimum(of: item, frame: own).height, own.height)
        guard hasRowsToItself(id) else {
            let room = verticalRoom(of: id)
            return smallest...max(own.height, 2 * min(own.midY - room.lowerBound, room.upperBound - own.midY))
        }
        var spare = max(0, limit.height - height)
        if item.kind != .touchpad, let pad = items.first(where: { $0.kind == .touchpad }) {
            spare = min(spare + max(0, region(pad).height - RemoteElementKind.touchpad.minimumSize().height), 300)
        }
        return smallest...(own.height + spare)
    }

    /// Another width around the same middle. More than there is room for gives the widest that fits.
    func resizing(_ id: String, width: Double) -> RemoteLayout? {
        guard let item = self[id], let frame = frames()[id], width.isFinite else { return nil }
        let range = widths(of: id)
        let width = min(max(width, range.lowerBound), range.upperBound)
        guard abs(width - frame.width) > Self.precision else { return self }
        if item.isCircle { return placingCircle(id, middle: frame.midX, diameter: width) }
        let region = region(item)
        return placing(id, at: CGRect(x: frame.midX - width / 2, y: region.minY, width: width, height: region.height))
    }

    /// Another height: that of its rows where it is alone in them, otherwise around the same middle.
    func resizing(_ id: String, height: Double, limit: CGSize = RemoteLayout.largest) -> RemoteLayout? {
        guard let index = items.firstIndex(where: { $0.id == id }), let frame = frames()[id], height.isFinite else { return nil }
        let item = items[index]
        let range = heights(of: id, limit: limit)
        let height = min(max(height, range.lowerBound), range.upperBound)
        let own = region(item)
        guard abs(height - own.height) > Self.precision else { return self }
        guard hasRowsToItself(id) else {
            return placing(id, at: CGRect(x: frame.minX, y: own.midY - height / 2, width: frame.width, height: height))
        }
        var layout = self
        layout.items[index].insets.top = nil
        layout.items[index].insets.bottom = nil
        let range2 = item.rect.row..<item.rect.maxRow
        let before = range2.reduce(0) { $0 + rows[$1].height }
        let gaps = cellFrame(item.rect).height - before
        for row in range2 { layout.rows[row].height *= max(height - gaps, 1) / before }
        return layout.withinLimit(limit)
    }

    // MARK: Alignment

    private func middle(_ place: RemoteElementOptions.Alignment, of id: String) -> Double? {
        guard let frame = frames()[id] else { return nil }
        let room = horizontalRoom(of: id), half = frame.width / 2
        switch place {
        case .leading: return room.lowerBound + half
        case .trailing: return room.upperBound - half
        case .center:
            // The middle of the remote, or, where another element is in the way, of the room there is.
            let centre = width / 2
            let fits = centre - half >= room.lowerBound - Self.precision && centre + half <= room.upperBound + Self.precision
            return fits ? centre : (room.lowerBound + room.upperBound) / 2
        }
    }

    /// Whether there is anywhere to go to the left or the right.
    func canAlign(_ id: String) -> Bool {
        guard let frame = frames()[id] else { return false }
        let room = horizontalRoom(of: id)
        return room.upperBound - room.lowerBound - frame.width > 1
    }

    func alignment(of id: String) -> RemoteElementOptions.Alignment? {
        guard let frame = frames()[id] else { return nil }
        return [.center, .leading, .trailing].first { place in middle(place, of: id).map { abs($0 - frame.midX) < 0.5 } ?? false }
    }

    func aligning(_ id: String, _ place: RemoteElementOptions.Alignment) -> RemoteLayout? {
        guard let target = middle(place, of: id), let frame = frames()[id] else { return nil }
        return abs(target - frame.midX) < Self.precision ? self : moving(id, toMiddle: target)
    }

    // MARK: Pulling an edge

    struct Pull {
        var layout: RemoteLayout
        /// Another element or the smallest size doesn't let it go further.
        var isBlocked = false
    }

    /// Pulls the edges of an element. The opposite ones stay where they are. In free room the edge
    /// follows the pointer and catches at the middle of the remote and at its neighbours; past a
    /// neighbour it takes whole cells from it.
    func pulling(_ id: String, _ edges: RemoteEdges, by translation: CGSize, snap: Double = 0) -> Pull? {
        guard let item = self[id], let frame = frames()[id] else { return nil }
        let room = horizontalRoom(of: id), least = minimum(of: item, frame: frame)

        if item.isCircle {
            let grows = edges.contains(.trailing) ? 1.0 : -1.0
            guard !edges.isDisjoint(with: [.leading, .trailing]) else { return Pull(layout: self) }
            let fixed = grows > 0 ? frame.minX : frame.maxX
            let edge = snapped(edge: fixed + grows * frame.width + translation.width, opposite: fixed, id: id, within: snap, vertical: false)
            let wanted = (edge - fixed) * grows
            let largest = min(region(item).height, grows > 0 ? room.upperBound - fixed : fixed - room.lowerBound)
            let diameter = max(least.width, min(wanted, largest))
            guard let layout = placingCircle(id, middle: fixed + grows * diameter / 2, diameter: diameter) else { return nil }
            return Pull(layout: layout, isBlocked: wanted > largest + 6 || wanted < least.width - 6)
        }

        let own = region(item), tall = verticalRoom(of: id)
        var left = frame.minX, right = frame.maxX, top = own.minY, bottom = own.maxY
        var isPast = false, isBlocked = false
        let pitch = columnWidth + Self.columnGap

        if edges.contains(.trailing) {
            let wanted = snapped(edge: right + translation.width, opposite: left, id: id, within: snap, vertical: false)
            isBlocked = isBlocked || wanted < left + least.width - 6
            right = max(wanted, left + least.width)
            if right > room.upperBound {
                let taken = (0..<columnCount).map(columnEnd).last { $0 - pitch / 2 <= right && $0 > room.upperBound + Self.precision }
                right = taken ?? room.upperBound
                isPast = isPast || taken != nil
            }
        } else if edges.contains(.leading) {
            let wanted = snapped(edge: left + translation.width, opposite: right, id: id, within: snap, vertical: false)
            isBlocked = isBlocked || wanted > right - least.width + 6
            left = min(wanted, right - least.width)
            if left < room.lowerBound {
                let taken = (0..<columnCount).map(columnStart).first { $0 + pitch / 2 >= left && $0 < room.lowerBound - Self.precision }
                left = taken ?? room.lowerBound
                isPast = isPast || taken != nil
            }
        }
        if edges.contains(.bottom) {
            let wanted = snapped(edge: bottom + translation.height, opposite: top, id: id, within: snap, vertical: true)
            isBlocked = isBlocked || wanted < top + least.height - 6
            bottom = max(wanted, top + least.height)
            if bottom > tall.upperBound {
                let taken = rows.indices.last { rowEnd($0) - rows[$0].height / 2 <= bottom && rowEnd($0) > tall.upperBound + Self.precision }
                bottom = taken.map(rowEnd) ?? tall.upperBound
                isPast = isPast || taken != nil
            }
        } else if edges.contains(.top) {
            let wanted = snapped(edge: top + translation.height, opposite: bottom, id: id, within: snap, vertical: true)
            isBlocked = isBlocked || wanted > bottom - least.height + 6
            top = min(wanted, bottom - least.height)
            if top < tall.lowerBound {
                let taken = rows.indices.first { rowStart($0) + rows[$0].height / 2 >= top && rowStart($0) < tall.lowerBound - Self.precision }
                top = taken.map(rowStart) ?? tall.lowerBound
                isPast = isPast || taken != nil
            }
        }

        func result(_ region: CGRect) -> RemoteLayout? {
            guard let (rect, insets) = cells(for: item, region: region, drawn: frames()) else { return nil }
            return resizing(id, to: rect, insets: insets)?.settled(id, at: region)
        }
        if let layout = result(CGRect(x: left, y: top, width: right - left, height: bottom - top)) {
            return Pull(layout: layout, isBlocked: isBlocked)
        }
        guard isPast else { return nil }
        // The neighbour can't give way: as far as it goes without it.
        left = max(left, room.lowerBound)
        right = min(right, room.upperBound)
        top = max(top, tall.lowerBound)
        bottom = min(bottom, tall.upperBound)
        return result(CGRect(x: left, y: top, width: right - left, height: bottom - top)).map { Pull(layout: $0, isBlocked: true) }
    }

    // MARK: Snapping

    /// Where a pulled edge catches: symmetric to the middle of the remote, or in line with the same
    /// edge of another element.
    private func snapped(edge: Double, opposite: Double, id: String, within distance: Double, vertical: Bool) -> Double {
        guard distance > 0 else { return edge }
        let extent = vertical ? height : width
        var targets = [Self.margin, extent - Self.margin]
        if vertical {
            targets += rows.indices.map { edge > opposite ? rowEnd($0) : rowStart($0) }
        }
        for (other, frame) in frames() where other != id {
            let (low, high) = vertical ? (frame.minY, frame.maxY) : (frame.minX, frame.maxX)
            targets.append(edge > opposite ? high : low)
        }
        // The middle of the remote pulls stronger than anything else.
        let centred = extent - opposite
        if abs(centred - edge) <= distance, (centred > opposite) == (edge > opposite) { return centred }
        let nearest = targets.filter { ($0 > opposite) == (edge > opposite) }.min { abs($0 - edge) < abs($1 - edge) }
        return nearest.flatMap { abs($0 - edge) <= distance ? $0 : nil } ?? edge
    }

    /// Lets a dropped element catch at the middle of the remote or in line with others, where it lies
    /// between the grid lines.
    func snapping(_ drop: Drop, wantedMiddle: Double, within distance: Double) -> Drop {
        guard distance > 0, drop.effect == .place else { return drop }
        let layout = drop.layout, drawn = layout.frames()
        guard let frame = drawn[drop.itemID] else { return drop }
        let half = frame.width / 2
        // The middle of the remote pulls twice as far.
        var targets: [(middle: Double, distance: Double)] = [(layout.width / 2, abs(layout.width / 2 - wantedMiddle) / 2)]
        for (id, other) in drawn where id != drop.itemID {
            for middle in [other.midX, other.minX + half, other.maxX - half] { targets.append((middle, abs(middle - wantedMiddle))) }
        }
        for target in targets.filter({ $0.distance <= distance }).sorted(by: { ($0.distance, $0.middle) < ($1.distance, $1.middle) }) {
            if abs(target.middle - frame.midX) < 0.75 { return drop }
            if let moved = layout.moving(drop.itemID, toMiddle: target.middle) {
                return Drop(layout: moved, itemID: drop.itemID, effect: .place)
            }
        }
        return drop
    }

    // MARK: Guides

    /// What an element is in line with. While it is resized only the edges that move count.
    func guides(for id: String, moving edges: RemoteEdges? = nil) -> [AlignmentGuide] {
        let drawn = frames()
        guard let frame = drawn[id] else { return [] }
        let others = drawn.filter { $0.key != id }.map(\.value)
        func same(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.3 }
        var guides: [AlignmentGuide] = []

        let fillsWidth = frame.width > width - Self.margin * 2 - 1
        let movesAcross = edges.map { !$0.isDisjoint(with: [.leading, .trailing]) } ?? true
        if movesAcross, !fillsWidth, same(frame.midX, width / 2) {
            guides.append(AlignmentGuide(axis: .vertical, position: width / 2, start: 0, end: height, isCentre: true))
        }
        /// The line through the nearest of the elements it is aligned with.
        func line(_ axis: AlignmentGuide.Axis, _ position: Double, _ matches: [CGRect]) {
            let ends: (CGRect) -> (Double, Double) = { axis == .vertical ? ($0.minY, $0.maxY) : ($0.minX, $0.maxX) }
            let own = ends(frame)
            func distance(_ other: CGRect) -> Double { max(ends(other).0 - own.1, own.0 - ends(other).1) }
            guard let nearest = matches.filter({ distance($0) > 0 }).min(by: { distance($0) < distance($1) }) else { return }
            guides.append(AlignmentGuide(axis: axis, position: position, start: min(own.0, ends(nearest).0), end: max(own.1, ends(nearest).1)))
        }
        if edges == nil, guides.isEmpty, !fillsWidth { line(.vertical, frame.midX, others.filter { same($0.midX, frame.midX) }) }
        if !fillsWidth, edges.map({ $0.contains(.leading) }) ?? guides.isEmpty {
            line(.vertical, frame.minX, others.filter { same($0.minX, frame.minX) })
        }
        if !fillsWidth, edges.map({ $0.contains(.trailing) }) ?? guides.isEmpty {
            line(.vertical, frame.maxX, others.filter { same($0.maxX, frame.maxX) })
        }
        if edges == nil { line(.horizontal, frame.midY, others.filter { same($0.midY, frame.midY) }) }
        if edges?.contains(.top) == true { line(.horizontal, frame.minY, others.filter { same($0.minY, frame.minY) }) }
        if edges?.contains(.bottom) == true { line(.horizontal, frame.maxY, others.filter { same($0.maxY, frame.maxY) }) }
        return guides
    }

    // MARK: Drop zones

    /// The free room an element could be dropped into, as few large blocks instead of single cells.
    func dropZones(for kind: RemoteElementKind, ignoring id: String? = nil) -> [GridRect] {
        func runs(_ row: Int) -> [Range<Int>] {
            var runs: [Range<Int>] = []
            for column in 0..<columnCount where isFree(GridRect(column, row, 1, 1), ignoring: id.map { [$0] } ?? []) {
                if let last = runs.last, last.upperBound == column { runs[runs.count - 1] = last.lowerBound..<(column + 1) }
                else { runs.append(column..<(column + 1)) }
            }
            return runs
        }
        var zones: [GridRect] = []
        for row in rows.indices {
            for run in runs(row) {
                if let above = zones.firstIndex(where: { $0.maxRow == row && $0.column == run.lowerBound && $0.columns == run.count }) {
                    zones[above].rows += 1
                } else {
                    zones.append(GridRect(run.lowerBound, row, run.count, 1))
                }
            }
        }
        return zones.filter { fits(kind, in: $0) }
    }
}

extension RemoteItem {
    /// Drawn as a circle, with one size for both directions.
    var isCircle: Bool {
        if case .button = kind { options.shape == .circle } else { false }
    }
}
