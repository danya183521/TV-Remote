import Foundation

/// The edits of the layout editor. Each returns a new, valid layout, or nil when there is no way to do
/// it without an overlap, an element cut off, or one too small to use. Nothing changes half-way.
extension RemoteLayout {

    /// What letting go of a dragged element does.
    enum DropEffect: Equatable {
        case place
        /// Changes places with the element under the pointer.
        case swap(String)
        /// Takes the place of the element under the pointer.
        case replace(String)
        /// Moves the elements in the way to free cells.
        case push
    }

    struct Drop: Equatable {
        var layout: RemoteLayout
        var itemID: String
        var effect: DropEffect
        var rect: GridRect { layout[itemID]?.rect ?? GridRect(0, 0, 1, 1) }
    }

    // MARK: Cells for an element

    /// The cells an element of `size` points takes from this corner on, moved inside the grid.
    func rect(for kind: RemoteElementKind, column: Int, row: Int) -> GridRect {
        let size = kind.preferredSize
        var columns = 1
        while columns < columnCount, cellFrame(GridRect(0, 0, columns, 1)).width < size.width - 1 { columns += 1 }
        var top = min(max(row, 0), rows.count - 1)
        var count = 1
        // Rows differ in height: take as many as it needs, downwards, then upwards at the bottom.
        while cellFrame(GridRect(0, top, 1, count)).height < size.height - 1, count < rows.count {
            if top + count < rows.count { count += 1 } else { top -= 1; count += 1 }
        }
        return clamped(GridRect(column, top, columns, count))
    }

    func clamped(_ rect: GridRect) -> GridRect {
        let columns = min(max(rect.columns, 1), columnCount)
        let count = min(max(rect.rows, 1), rows.count)
        return GridRect(min(max(rect.column, 0), columnCount - columns), min(max(rect.row, 0), rows.count - count), columns, count)
    }

    /// The free block of this size closest to `rect`, no further than `distance` cells away.
    private func nearestFree(_ kind: RemoteElementKind, to rect: GridRect, ignoring ids: Set<String> = [],
                             within distance: Int = .max) -> GridRect? {
        var best: (rect: GridRect, distance: Double)?
        guard rect.rows <= rows.count, rect.columns <= columnCount else { return nil }
        for row in 0...(rows.count - rect.rows) {
            for column in 0...(columnCount - rect.columns) {
                let candidate = GridRect(column, row, rect.columns, rect.rows)
                let dx = abs(column - rect.column), dy = abs(row - rect.row)
                guard max(dx, dy) <= distance else { continue }
                // Measured in points: a row is several columns tall.
                let far = hypot(Double(dx) * (columnWidth + Self.columnGap), abs(rowStart(row) - rowStart(rect.row)))
                if let best, best.distance <= far { continue }
                guard isFree(candidate, ignoring: ids), fits(kind, in: candidate) else { continue }
                best = (candidate, far)
            }
        }
        return best?.rect
    }

    // MARK: Moving and adding

    /// - Parameter pointer: The cell under the pointer; it picks the element to swap with.
    func moving(_ id: String, to target: GridRect, pointer: (column: Int, row: Int)? = nil) -> Drop? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        let item = items[index]
        let rect = clamped(GridRect(target.column, target.row, item.rect.columns, item.rect.rows))
        if rect == item.rect { return Drop(layout: self, itemID: id, effect: .place) }

        if isFree(rect, ignoring: [id]), fits(item.kind, in: rect, insets: item.insets.inside) {
            return placed(index, at: rect, effect: .place)
        }
        if let pointer, let other = self.item(at: pointer.column, pointer.row), other.id != id,
           let swapped = swapping(id, with: other.id) {
            return Drop(layout: swapped, itemID: id, effect: .swap(other.id))
        }
        // Dragged a little past a gap: it snaps into it. The arrow keys ask for exactly these cells.
        if let pointer, let near = nearestFree(item.kind, to: rect, ignoring: [id], within: 2), near != item.rect,
           near.contains(column: pointer.column, row: pointer.row) {
            return placed(index, at: near, effect: .place)
        }
        guard fits(item.kind, in: rect) else { return nil }
        var layout = self
        layout.items[index].rect = rect
        guard let pushed = layout.pushingAside(from: id) else { return nil }
        return pushed.placed(index, at: rect, effect: .push)
    }

    private func placed(_ index: Int, at rect: GridRect, effect: DropEffect) -> Drop {
        var layout = self
        // Leaning to one side made sense next to its old neighbours only.
        if layout.items[index].options.alignment != .center { layout.items[index].options.alignment = .center }
        layout.items[index].rect = rect
        layout.items[index].insets = items[index].insets.inside
        // Its own place inside the cells may be too small in lower rows.
        if !layout.fits(items[index].kind, in: rect, insets: layout.items[index].insets) { layout.items[index].insets = .none }
        return Drop(layout: layout, itemID: items[index].id, effect: effect)
    }

    /// Each takes the other's cells, along with how a circle sits in them.
    func swapping(_ first: String, with second: String) -> RemoteLayout? {
        guard let a = items.firstIndex(where: { $0.id == first }),
              let b = items.firstIndex(where: { $0.id == second }), a != b else { return nil }
        guard fits(items[a].kind, in: items[b].rect), fits(items[b].kind, in: items[a].rect) else { return nil }
        var layout = self
        layout.items[a].rect = items[b].rect
        layout.items[b].rect = items[a].rect
        for (mine, other) in [(a, b), (b, a)] {
            let insets = items[other].insets.inside
            layout.items[mine].insets = fits(items[mine].kind, in: items[other].rect, insets: insets) ? insets : .none
        }
        layout.items[a].options.takePlacement(from: items[b])
        layout.items[b].options.takePlacement(from: items[a])
        return layout
    }

    /// Moves everything that overlaps `id` to the nearest free cells.
    private func pushingAside(from id: String) -> RemoteLayout? {
        guard let rect = self[id]?.rect else { return nil }
        var layout = self
        let inTheWay = items.filter { $0.id != id && $0.rect.intersects(rect) }
        // The largest first: they have the fewest places to go.
        for other in inTheWay.sorted(by: { $0.rect.columns * $0.rect.rows > $1.rect.columns * $1.rect.rows }) {
            guard let index = layout.items.firstIndex(where: { $0.id == other.id }) else { return nil }
            let waiting = Set(inTheWay.map(\.id)).filter { layout[$0]?.rect.intersects(rect) == true }
            guard let free = layout.nearestFree(other.kind, to: other.rect, ignoring: waiting) else { return nil }
            layout.items[index].rect = free
            layout.items[index].options.alignment = .center
            layout.items[index].insets = .none
        }
        return layout
    }

    /// Drops a new element from the catalogue.
    func inserting(_ kind: RemoteElementKind, column: Int, row: Int, id: String = UUID().uuidString) -> Drop? {
        guard canAdd(kind) else { return nil }
        let wanted = rect(for: kind, column: column, row: row)
        // The pointer holds the element by its middle.
        let rect = clamped(GridRect(column - (wanted.columns - 1) / 2, wanted.row, wanted.columns, wanted.rows))

        if let under = item(at: column, row) {
            if !under.kind.isRequired, let replaced = replacing(under.id, with: kind, newID: id) {
                return Drop(layout: replaced, itemID: id, effect: .replace(under.id))
            }
            if under.kind.isRequired { return nil }
        }
        var layout = self
        let item = RemoteItem(id: id, kind, rect, options: RemoteElementOptions.standard(for: kind))
        layout.items.append(item)
        if isFree(rect), fits(kind, in: rect) { return Drop(layout: layout, itemID: id, effect: .place) }
        if let near = nearestFree(kind, to: rect, within: 2) {
            layout.items[layout.items.count - 1].rect = near
            return Drop(layout: layout, itemID: id, effect: .place)
        }
        guard fits(kind, in: rect), let pushed = layout.pushingAside(from: id) else { return nil }
        return Drop(layout: pushed, itemID: id, effect: .push)
    }

    /// Adds an element without dragging: in the first free cells, or in a new row at the bottom.
    func adding(_ kind: RemoteElementKind, id: String = UUID().uuidString, limit: CGSize = RemoteLayout.largest) -> RemoteLayout? {
        guard canAdd(kind) else { return nil }
        for row in rows.indices {
            let rect = rect(for: kind, column: 0, row: row)
            guard rect.row == row else { continue }
            for column in 0...(columnCount - rect.columns) {
                let candidate = GridRect(column, row, rect.columns, rect.rows)
                guard isFree(candidate), fits(kind, in: candidate) else { continue }
                var layout = self
                layout.items.append(RemoteItem(id: id, kind, candidate, options: .standard(for: kind)))
                return layout
            }
        }
        guard let taller = addingRow(height: max(Self.newRowHeight, kind.preferredSize.height), limit: limit) else { return nil }
        let wanted = taller.rect(for: kind, column: 0, row: taller.rows.count - 1)
        let rect = GridRect(0, taller.rows.count - 1, wanted.columns, 1)
        guard taller.fits(kind, in: rect) else { return nil }
        var layout = taller
        layout.items.append(RemoteItem(id: id, kind, rect, options: .standard(for: kind)))
        return layout
    }

    /// The required elements are there once and stay so.
    func canAdd(_ kind: RemoteElementKind) -> Bool {
        !kind.isRequired || !items.contains { $0.kind == kind }
    }

    func replacing(_ id: String, with kind: RemoteElementKind, newID: String? = nil) -> RemoteLayout? {
        guard let index = items.firstIndex(where: { $0.id == id }), !items[index].kind.isRequired,
              canAdd(kind), fits(kind, in: items[index].rect) else { return nil }
        var layout = self
        var options = RemoteElementOptions.standard(for: kind)
        if case .button = kind, case .button = items[index].kind {
            options.shape = items[index].options.shape
            options.iconScale = items[index].options.iconScale
        }
        options.takePlacement(from: items[index])
        layout.items[index] = RemoteItem(id: newID ?? id, kind, items[index].rect, options: options)
        let insets = items[index].insets.inside
        if fits(kind, in: items[index].rect, insets: insets) { layout.items[index].insets = insets }
        return layout
    }

    func removing(_ id: String) -> RemoteLayout? {
        guard let item = self[id], !item.kind.isRequired else { return nil }
        var layout = self
        layout.items.removeAll { $0.id == id }
        return layout
    }

    // MARK: Resizing an element

    /// Neighbours in the way give up the cells, as in a split view, move aside, or stop the resize.
    func resizing(_ id: String, to target: GridRect, insets: CellInsets = .none) -> RemoteLayout? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        guard isInside(target), fits(items[index].kind, in: target, insets: insets) else { return nil }
        let old = items[index].rect
        if target == old, insets == items[index].insets { return self }
        var layout = self
        layout.items[index].rect = target
        layout.items[index].insets = insets
        if target.columns > old.columns || target.rows > old.rows { layout.items[index].options.diameter = nil }
        for other in items where other.id != id && other.rect.intersects(target) {
            guard let smaller = other.rect.trimmed(by: target), fits(other.kind, in: smaller),
                  let place = layout.items.firstIndex(where: { $0.id == other.id }) else { continue }
            layout.items[place].rect = smaller
            // The edge that gave way goes to its new cells; the others stay.
            var kept = other.insets
            if smaller.column != other.rect.column { kept.leading = nil }
            if smaller.maxColumn != other.rect.maxColumn { kept.trailing = nil }
            if smaller.row != other.rect.row { kept.top = nil }
            if smaller.maxRow != other.rect.maxRow { kept.bottom = nil }
            layout.items[place].insets = fits(other.kind, in: smaller, insets: kept) ? kept : .none
        }
        return layout.pushingAside(from: id)
    }

    // MARK: Rows and columns

    enum Side { case leading, trailing }

    /// Adds a row at the bottom. On a full screen the touch area makes room for it.
    func addingRow(height: Double = RemoteLayout.newRowHeight, limit: CGSize = RemoteLayout.largest) -> RemoteLayout? {
        guard rows.count < Self.rowRange.upperBound else { return nil }
        var layout = self
        layout.rows.append(GridRow(height))
        return layout.withinLimit(limit)
    }

    func addingColumns(_ side: Side, limit: CGSize = RemoteLayout.largest) -> RemoteLayout? {
        guard columnCount + Self.columnStep <= Self.columnRange.upperBound else { return nil }
        var layout = self
        layout.columnCount += Self.columnStep
        if side == .leading {
            for index in layout.items.indices { layout.items[index].rect.column += Self.columnStep }
        }
        return layout.withinLimit(limit)
    }

    /// Takes a row out. Elements that span it shrink; one that has only this row keeps it there.
    func removingRow(_ row: Int) -> RemoteLayout? {
        guard rows.indices.contains(row), rows.count > Self.rowRange.lowerBound else { return nil }
        var layout = self
        layout.rows.remove(at: row)
        for index in layout.items.indices {
            if layout.items[index].rect.row == row { layout.items[index].insets.top = nil }
            if layout.items[index].rect.maxRow == row + 1 { layout.items[index].insets.bottom = nil }
        }
        for index in layout.items.indices {
            let rect = layout.items[index].rect
            if rect.row > row { layout.items[index].rect.row -= 1 }
            else if rect.maxRow > row { layout.items[index].rect.rows -= 1 }
        }
        return layout.validOrGrown(from: self)
    }

    /// The lowest row that can go: an empty one, or one of an element that spans several.
    func removingLastPossibleRow() -> RemoteLayout? {
        let empty = rows.indices.reversed().filter { row in !items.contains { $0.rect.row <= row && $0.rect.maxRow > row } }
        return (empty + rows.indices.reversed()).lazy.compactMap { removingRow($0) }.first
    }

    func removingColumns(_ side: Side) -> RemoteLayout? {
        guard columnCount - Self.columnStep >= Self.columnRange.lowerBound else { return nil }
        var layout = self
        for _ in 0..<Self.columnStep {
            let column = side == .leading ? 0 : layout.columnCount - 1
            for index in layout.items.indices {
                if layout.items[index].rect.column == column { layout.items[index].insets.leading = nil }
                if layout.items[index].rect.maxColumn == column + 1 { layout.items[index].insets.trailing = nil }
            }
            layout.columnCount -= 1
            for index in layout.items.indices {
                let rect = layout.items[index].rect
                if rect.column > column { layout.items[index].rect.column -= 1 }
                else if rect.maxColumn > column { layout.items[index].rect.columns -= 1 }
            }
        }
        return layout.validOrGrown(from: self)
    }

    func settingRowHeight(_ row: Int, to height: Double, limit: CGSize = RemoteLayout.largest) -> RemoteLayout? {
        guard rows.indices.contains(row) else { return nil }
        var layout = self
        layout.rows[row].height = max(minimumRowHeight(row), min(height, 400))
        return layout.withinLimit(limit)
    }

    private func minimumRowHeight(_ row: Int) -> Double {
        items.filter { $0.rect.row == row && $0.rect.rows == 1 }
            .reduce(16) { max($0, $1.kind.minimumSize().height) }
    }

    func withinLimit(_ limit: CGSize) -> RemoteLayout? {
        let layout = resized(to: size, limit: limit)
        return layout.width <= limit.width + 0.5 && layout.height <= limit.height + 0.5 && layout.problems.isEmpty ? layout : nil
    }

    /// With a row or a column gone, everything must still have cells and be large enough.
    private func validOrGrown(from old: RemoteLayout) -> RemoteLayout? {
        guard items.allSatisfy({ $0.rect.columns > 0 && $0.rect.rows > 0 }) else { return nil }
        let layout = resized(to: size)
        return layout.problems.isEmpty ? layout : nil
    }

    // MARK: Repair

    /// A layout read from a file, made valid: whatever can't stay is moved, or left out if it isn't
    /// required. Nil when not even the required elements can be placed.
    func repaired() -> RemoteLayout? {
        guard Self.columnRange.contains(columnCount), Self.rowRange.contains(rows.count),
              columnWidth.isFinite, columnWidth > 0, columnWidth < 1000,
              rows.allSatisfy({ $0.height.isFinite && $0.height > 0 && $0.height < 2000
                      && ($0.gapAfter.map { $0.isFinite && $0 >= 0 && $0 <= 100 } ?? true) }) else { return nil }
        if problems.isEmpty, width <= Self.largest.width + 0.5, height <= Self.largest.height + 0.5 { return self }

        var layout = self
        var waiting: [RemoteItem] = []
        var ids: Set<String> = []
        layout.items = []
        // The required elements choose first.
        for var item in items.filter(\.kind.isRequired) + items.filter({ !$0.kind.isRequired }) {
            if isInside(item.rect), !fits(item.kind, in: item.rect, insets: item.insets) { item.insets = .none }
            if item.kind.isRequired, layout.items.contains(where: { $0.kind == item.kind }) { continue }
            if !ids.insert(item.id).inserted {
                item.id = UUID().uuidString
                ids.insert(item.id)
            }
            if layout.isFree(item.rect), layout.fits(item.kind, in: item.rect, insets: item.insets) {
                layout.items.append(item)
            } else {
                waiting.append(item)
            }
        }
        for item in waiting {
            let rect = GridRect(item.rect.column, item.rect.row, max(1, item.rect.columns), max(1, item.rect.rows))
            if item.rect.columns < 1000, item.rect.rows < 1000,
               let free = layout.nearestFree(item.kind, to: layout.clamped(rect)) {
                layout.items.append(RemoteItem(id: item.id, item.kind, free, options: item.options))
            } else if let added = layout.adding(item.kind, id: item.id) {
                layout = added
            } else if item.kind.isRequired {
                return nil
            }
        }
        for kind in RemoteElementKind.required where !layout.items.contains(where: { $0.kind == kind }) {
            guard let added = layout.adding(kind) else { return nil }
            layout = added
        }
        layout = layout.resized(to: layout.size)
        return layout.problems.isEmpty ? layout : nil
    }
}

extension GridRect {
    /// What is left of this block once `other` took its cells, if that is still one block.
    func trimmed(by other: GridRect) -> GridRect? {
        let coversColumns = other.column <= column && other.maxColumn >= maxColumn
        let coversRows = other.row <= row && other.maxRow >= maxRow
        if coversRows, !coversColumns {
            if other.column <= column { return GridRect(other.maxColumn, row, maxColumn - other.maxColumn, rows) }
            if other.maxColumn >= maxColumn { return GridRect(column, row, other.column - column, rows) }
        }
        if coversColumns, !coversRows {
            if other.row <= row { return GridRect(column, other.maxRow, columns, maxRow - other.maxRow) }
            if other.maxRow >= maxRow { return GridRect(column, row, columns, other.row - row) }
        }
        return nil
    }
}

extension RemoteElementOptions {
    static func standard(for kind: RemoteElementKind) -> RemoteElementOptions {
        var options = RemoteElementOptions()
        if case .button(let command) = kind, command.isToggle || command == .settings { options.shape = .capsule }
        return options
    }

    /// How a circle sits in its cells belongs to the place, not to the element.
    mutating func takePlacement(from item: RemoteItem) {
        if case .button = item.kind {
            alignment = item.options.alignment
            diameter = item.options.diameter
        } else {
            alignment = .center
            diameter = nil
        }
    }
}
