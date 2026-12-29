import Foundation

/// The edges a resize handle pulls.
struct RemoteEdges: OptionSet, Hashable {
    let rawValue: Int
    static let top = RemoteEdges(rawValue: 1)
    static let bottom = RemoteEdges(rawValue: 2)
    static let leading = RemoteEdges(rawValue: 4)
    static let trailing = RemoteEdges(rawValue: 8)

    static let handles: [RemoteEdges] = [
        [.top, .leading], .top, [.top, .trailing], .leading, .trailing, [.bottom, .leading], .bottom, [.bottom, .trailing],
    ]
}

/// From the pointer, in points of the remote, to cells and sizes.
extension RemoteLayout {
    /// How far below the remote a dragged element makes a new row appear.
    static let newRowDistance: Double = 6

    /// The cell whose top-left corner is closest to a point.
    func nearestOrigin(to point: CGPoint) -> (column: Int, row: Int) {
        let column = Int(((point.x - Self.margin) / (columnWidth + Self.columnGap)).rounded())
        let row = rows.indices.min { abs(rowStart($0) - point.y) < abs(rowStart($1) - point.y) } ?? 0
        return (min(max(column, 0), columnCount - 1), row)
    }

    /// The block of cells after a handle was pulled by `translation`; always at least one cell.
    func rect(_ rect: GridRect, pulling edges: RemoteEdges, by translation: CGSize) -> GridRect {
        let frame = cellFrame(rect)
        let pitch = columnWidth + Self.columnGap
        var left = rect.column, right = rect.maxColumn, top = rect.row, bottom = rect.maxRow
        if edges.contains(.leading) {
            left = Int(((frame.minX + translation.width - Self.margin) / pitch).rounded())
            left = min(max(left, 0), right - 1)
        }
        if edges.contains(.trailing) {
            right = Int(((frame.maxX + translation.width - Self.margin + Self.columnGap) / pitch).rounded())
            right = min(max(right, left + 1), columnCount)
        }
        if edges.contains(.top) {
            let y = frame.minY + translation.height
            top = (0..<bottom).min { abs(rowStart($0) - y) < abs(rowStart($1) - y) } ?? top
        }
        if edges.contains(.bottom) {
            let y = frame.maxY + translation.height
            func end(_ row: Int) -> Double { rowStart(row) + rows[row].height }
            bottom = ((top..<rows.count).min { abs(end($0) - y) < abs(end($1) - y) } ?? bottom - 1) + 1
        }
        return GridRect(left, top, right - left, bottom - top)
    }

    /// The remote's size after its own handle was pulled. It sits in the middle of the editor, so an
    /// edge follows the pointer when the size changes by twice as much.
    func size(pulling edges: RemoteEdges, by translation: CGSize) -> CGSize {
        var size = size
        if edges.contains(.trailing) { size.width += translation.width * 2 }
        if edges.contains(.leading) { size.width -= translation.width * 2 }
        if edges.contains(.bottom) { size.height += translation.height * 2 }
        if edges.contains(.top) { size.height -= translation.height * 2 }
        return size
    }

    /// Dragging an element that is on the remote.
    func dragging(_ id: String, by translation: CGSize, pointer: CGPoint, limit: CGSize = RemoteLayout.largest,
                  snap: Double = 0) -> Drop? {
        guard let item = self[id], let drawn = frames()[id] else { return nil }
        if pointer.y > height + Self.newRowDistance {
            // Below the remote: into a new row.
            guard item.rect.rows == 1, let taller = addingRow(height: max(rows[item.rect.row].height, Self.newRowHeight), limit: limit) else { return nil }
            let frame = cellFrame(item.rect)
            let column = nearestOrigin(to: CGPoint(x: frame.minX + translation.width, y: 0)).column
            return taller.moving(id, to: GridRect(column, taller.rows.count - 1, item.rect.columns, 1))
                .map { $0.layout.snapping($0, wantedMiddle: drawn.midX + translation.width, within: snap) }
        }
        let frame = cellFrame(item.rect)
        let origin = nearestOrigin(to: CGPoint(x: frame.minX + translation.width, y: frame.minY + translation.height))
        return moving(id, to: GridRect(origin.column, origin.row, item.rect.columns, item.rect.rows), pointer: cell(at: pointer))
            .map { $0.layout.snapping($0, wantedMiddle: drawn.midX + translation.width, within: snap) }
    }

    /// Dragging a new element in from the catalogue.
    func dragging(_ kind: RemoteElementKind, id: String, pointer: CGPoint, limit: CGSize = RemoteLayout.largest,
                  snap: Double = 0) -> Drop? {
        guard pointer.x > -40, pointer.x < width + 40, pointer.y > -40, pointer.y < height + 120 else { return nil }
        if pointer.y > height + Self.newRowDistance {
            guard let taller = addingRow(height: max(kind.preferredSize.height, Self.newRowHeight), limit: limit) else { return nil }
            return taller.inserting(kind, column: cell(at: pointer).column, row: taller.rows.count - 1, id: id)
                .map { $0.layout.snapping($0, wantedMiddle: pointer.x, within: snap) }
        }
        let cell = cell(at: pointer)
        return inserting(kind, column: cell.column, row: cell.row, id: id)
            .map { $0.layout.snapping($0, wantedMiddle: pointer.x, within: snap) }
    }
}
