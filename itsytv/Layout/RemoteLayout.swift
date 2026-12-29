import Foundation

/// A block of cells: `column`, `row` is the top-left one.
struct GridRect: Codable, Hashable {
    var column: Int
    var row: Int
    var columns: Int
    var rows: Int

    init(_ column: Int, _ row: Int, _ columns: Int, _ rows: Int) {
        self.column = column
        self.row = row
        self.columns = columns
        self.rows = rows
    }

    /// Numbers from a damaged file are brought into a range that can be added up without overflowing;
    /// `repaired` then finds the element a place.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value(_ key: CodingKeys) throws -> Int { min(max(try container.decode(Int.self, forKey: key), -1000), 1000) }
        self.init(try value(.column), try value(.row), try value(.columns), try value(.rows))
    }

    var maxColumn: Int { column + columns }
    var maxRow: Int { row + rows }

    func intersects(_ other: GridRect) -> Bool {
        column < other.maxColumn && other.column < maxColumn && row < other.maxRow && other.row < maxRow
    }

    func contains(column: Int, row: Int) -> Bool {
        column >= self.column && column < maxColumn && row >= self.row && row < maxRow
    }

    func overlapsRows(of other: GridRect) -> Bool { row < other.maxRow && other.row < maxRow }
}

struct GridRow: Codable, Hashable {
    var height: Double
    /// The gap below this row where it differs from the usual one.
    var gapAfter: Double?

    init(_ height: Double, gapAfter: Double? = nil) {
        self.height = height
        self.gapAfter = gapAfter
    }
}

/// A remote: its elements on a grid of equal columns and of rows with heights of their own.
///
/// The grid *is* the size: the window measures exactly the columns, the rows, the gaps and the
/// margins, so nothing can be cut off or overlap at any size. Making the window taller grows the
/// rows of the touch area and leaves the buttons alone; making it wider widens every column.
struct RemoteLayout: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    /// What `reset` goes back to.
    var template: LayoutTemplate
    /// One of the layouts the app comes with: it can be changed and reset, not renamed or deleted.
    var isBuiltIn: Bool
    var columnCount: Int
    var columnWidth: Double
    var rows: [GridRow]
    var items: [RemoteItem]

    static let margin: Double = 16
    static let columnGap: Double = 10
    static let rowGap: Double = 12

    static let columnRange = 4...60
    static let rowRange = 1...30
    static let smallest = CGSize(width: 200, height: 180)
    static let largest = CGSize(width: 1600, height: 1200)
    static let newRowHeight: Double = 38
    /// One grid column is too narrow for a button, so columns are added in pairs.
    static let columnStep = 2
    private static let emptyRowMinimum: Double = 16
    private static let tolerance = 0.01

    // MARK: Geometry

    var width: Double { Self.margin * 2 + columnWidth * Double(columnCount) + Self.columnGap * Double(columnCount - 1) }

    var height: Double { Self.margin * 2 + rows.reduce(0) { $0 + $1.height } + totalRowGap }

    var size: CGSize { CGSize(width: width, height: height) }

    private var totalRowGap: Double { rows.dropLast().reduce(0) { $0 + ($1.gapAfter ?? Self.rowGap) } }

    func columnStart(_ column: Int) -> Double { Self.margin + Double(column) * (columnWidth + Self.columnGap) }

    func rowStart(_ row: Int) -> Double {
        rows.prefix(row).reduce(Self.margin) { $0 + $1.height + ($1.gapAfter ?? Self.rowGap) }
    }

    /// The cells of a block, in points from the top-left corner of the remote.
    func cellFrame(_ rect: GridRect) -> CGRect {
        let x = columnStart(rect.column)
        let y = rowStart(rect.row)
        let width = Double(rect.columns) * columnWidth + Double(rect.columns - 1) * Self.columnGap
        let last = min(rect.maxRow, rows.count) - 1
        let height = last >= rect.row ? rowStart(last) + rows[last].height - y : 0
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// The part of its cells an element uses.
    func region(_ item: RemoteItem) -> CGRect { region(item.rect, item.insets) }

    func region(_ rect: GridRect, _ insets: CellInsets) -> CGRect {
        let cell = cellFrame(rect)
        guard insets != .none, isInside(rect) else { return cell }
        let pitch = columnWidth + Self.columnGap
        let left = cell.minX + (insets.leading ?? 0) * pitch
        let right = cell.maxX - (insets.trailing ?? 0) * pitch
        let top = cell.minY + inset(insets.top, from: rect.row, gap: gap(after: rect.row))
        let bottom = cell.maxY - inset(insets.bottom, from: rect.maxRow - 1, gap: gap(after: rect.maxRow - 2))
        return CGRect(x: left, y: top, width: max(0, right - left), height: max(0, bottom - top))
    }

    func gap(after row: Int) -> Double { rows.indices.contains(row) ? rows[row].gapAfter ?? Self.rowGap : 0 }

    /// Up to 1 a part of the row, which grows with it; from there on a part of the gap, which doesn't.
    private func inset(_ part: Double?, from row: Int, gap: Double) -> Double {
        guard let part else { return 0 }
        return min(part, 1) * rows[row].height + max(part - 1, 0) * gap
    }

    /// The cell under a point; outside the remote, the nearest one.
    func cell(at point: CGPoint) -> (column: Int, row: Int) {
        let pitch = columnWidth + Self.columnGap
        let column = Int(((point.x - Self.margin + Self.columnGap / 2) / pitch).rounded(.down))
        var row = 0
        while row < rows.count - 1, point.y >= rowStart(row + 1) - Self.rowGap / 2 { row += 1 }
        return (min(max(column, 0), columnCount - 1), row)
    }

    /// Where every element is drawn. Circles sit inside their cells; an element that stretches takes
    /// the room a circle next to it leaves free, so the gaps between neighbours stay even.
    func frames() -> [String: CGRect] {
        var frames: [String: CGRect] = [:]
        for item in items where !item.kind.stretches { frames[item.id] = drawnFrame(item) }
        for item in items where item.kind.stretches { frames[item.id] = stretchedFrame(item, around: frames) }
        return frames
    }

    private func drawnFrame(_ item: RemoteItem) -> CGRect {
        let cell = region(item)
        switch item.kind {
        case .button where item.options.shape == .circle:
            let side = min(cell.width, cell.height, item.options.diameter ?? .infinity)
            let x = switch item.options.alignment {
            case .leading: cell.minX
            case .center: cell.midX - side / 2
            case .trailing: cell.maxX - side
            }
            return CGRect(x: x, y: cell.midY - side / 2, width: side, height: side)
        case .app:
            // An app's icon is wider than it is tall, never the other way round.
            let height = min(cell.height, cell.width)
            return CGRect(x: cell.minX, y: cell.midY - height / 2, width: cell.width, height: height)
        default:
            return cell
        }
    }

    private func stretchedFrame(_ item: RemoteItem, around drawn: [String: CGRect]) -> CGRect {
        let cell = cellFrame(item.rect), region = region(item)
        var left = cell.minX, right = cell.maxX
        var roomLeft = Double.infinity, roomRight = Double.infinity
        var touchesLeft = false, touchesRight = false
        for other in items where other.id != item.id && other.rect.overlapsRows(of: item.rect) {
            let frame = drawn[other.id] ?? cellFrame(other.rect)
            if other.rect.maxColumn <= item.rect.column {
                roomLeft = min(roomLeft, left - Self.columnGap - frame.maxX)
                if other.rect.maxColumn == item.rect.column { touchesLeft = true }
            } else if other.rect.column >= item.rect.maxColumn {
                roomRight = min(roomRight, frame.minX - Self.columnGap - right)
                if other.rect.column == item.rect.maxColumn { touchesRight = true }
            }
        }
        if touchesLeft, roomLeft.isFinite, roomLeft > 0 { left -= roomLeft }
        if touchesRight, roomRight.isFinite, roomRight > 0 { right += roomRight }
        // An edge with a place of its own stays there; the others go as far as they can.
        if item.insets.leading != nil { left = max(left, region.minX) }
        if item.insets.trailing != nil { right = min(right, region.maxX) }
        return CGRect(x: left, y: region.minY, width: max(0, right - left), height: region.height)
    }

    // MARK: Minimum size

    private func minimumSize(of item: RemoteItem) -> CGSize {
        let cell = region(item.rect, item.insets.inside)
        return item.kind.minimumSize(vertical: cell.height > cell.width)
    }

    private var minimumColumnWidth: Double {
        let floor = (Self.smallest.width - Self.margin * 2 - Self.columnGap * Double(columnCount - 1)) / Double(columnCount)
        return items.reduce(max(floor, 1)) { result, item in
            let gaps = Self.columnGap * Double(item.rect.columns - 1)
            // What the insets take grows with the columns.
            let unused = max(0, item.insets.leading ?? 0) + max(0, item.insets.trailing ?? 0)
            let used = max(Double(item.rect.columns) - unused, 0.1)
            return max(result, (minimumSize(of: item).width - gaps + unused * Self.columnGap) / used)
        }
    }

    private var minimumRowHeights: [Double] {
        // A row that is lower already stays valid as it is.
        var heights = rows.map { min($0.height, Self.emptyRowMinimum) }
        for item in items.sorted(by: { $0.rect.rows < $1.rect.rows }) {
            let range = item.rect.row..<min(item.rect.maxRow, rows.count)
            guard !range.isEmpty else { continue }
            let gaps = range.dropLast().reduce(0) { $0 + (rows[$1].gapAfter ?? Self.rowGap) }
            func used(_ row: Int) -> Double {
                max(0, 1 - (row == range.first ? min(item.insets.top ?? 0, 1) : 0) - (row == range.last ? min(item.insets.bottom ?? 0, 1) : 0))
            }
            let unusedGaps = max(0, (item.insets.top ?? 0) - 1) * self.gap(after: item.rect.row)
                + max(0, (item.insets.bottom ?? 0) - 1) * self.gap(after: item.rect.maxRow - 2)
            let missing = minimumSize(of: item).height - gaps + unusedGaps - range.reduce(0) { $0 + heights[$1] * used($1) }
            guard missing > 0 else { continue }
            // From the rows that are taller than they have to be first: as they are now, they are enough.
            let room = range.reduce(0) { $0 + max(0, rows[$1].height - heights[$1]) * used($1) }
            let part = room > 0 ? min(1, missing / room) : 0
            let share = max(range.reduce(0) { $0 + used($1) }, 0.1)
            for row in range { heights[row] += max(0, rows[row].height - heights[row]) * part + max(0, missing - room) / share }
        }
        return heights
    }

    /// The smallest window in which every element can still be used.
    var minimumSize: CGSize {
        CGSize(width: Self.margin * 2 + minimumColumnWidth * Double(columnCount) + Self.columnGap * Double(columnCount - 1),
               height: max(Self.smallest.height, Self.margin * 2 + minimumRowHeights.reduce(0, +) + totalRowGap))
    }

    // MARK: Resizing the remote

    /// The rows that take up a change of height: those of the touch area.
    private var flexibleRows: Set<Int> {
        guard let pad = items.first(where: { $0.kind == .touchpad }) else { return [] }
        return Set(pad.rect.row..<min(pad.rect.maxRow, rows.count))
    }

    /// The same remote at another size, never smaller than its elements allow nor larger than `limit`.
    func resized(to target: CGSize, limit: CGSize = RemoteLayout.largest) -> RemoteLayout {
        let width = max(minimumSize.width, min(target.width, limit.width))
        // Volume stands upright once it is taller than it is wide, and needs more height then.
        var reshaped = self
        reshaped.columnWidth = columnWidth(for: width)
        return fitted(CGSize(width: width, height: max(reshaped.minimumSize.height, min(target.height, limit.height))))
    }

    /// For a screen smaller than the remote: shrinks it to fit, below the usual minimum if it has to.
    func fitting(_ available: CGSize) -> RemoteLayout {
        guard width > available.width + Self.tolerance || height > available.height + Self.tolerance else { return self }
        return fitted(CGSize(width: min(width, available.width), height: min(height, available.height)))
    }

    private func columnWidth(for width: Double) -> Double {
        max(1, (width - Self.margin * 2 - Self.columnGap * Double(columnCount - 1)) / Double(columnCount))
    }

    private func fitted(_ size: CGSize) -> RemoteLayout {
        var layout = self
        layout.columnWidth = columnWidth(for: size.width)
        let heights = Self.distribute(size.height - Self.margin * 2 - totalRowGap, over: rows.map(\.height),
                                      minimums: layout.minimumRowHeights, flexible: flexibleRows)
        for (index, height) in heights.enumerated() { layout.rows[index].height = height }
        return layout
    }

    /// Growing goes to the flexible rows. Shrinking takes from them first, then from the others, and
    /// only below everybody's minimum from all alike.
    static func distribute(_ total: Double, over heights: [Double], minimums: [Double], flexible: Set<Int>) -> [Double] {
        var result = heights
        let sum = heights.reduce(0, +)
        guard sum > 0, abs(total - sum) > 1e-9 else { return heights }
        if total > sum {
            let growing = flexible.isEmpty ? Set(heights.indices) : flexible
            let base = growing.reduce(0) { $0 + heights[$1] }
            for row in growing { result[row] += (total - sum) * (base > 0 ? heights[row] / base : 1 / Double(growing.count)) }
            return result
        }
        var missing = sum - total
        for group in [flexible, Set(heights.indices).subtracting(flexible)] where missing > 0 {
            let room = group.reduce(0) { $0 + max(0, result[$1] - minimums[$1]) }
            guard room > 0 else { continue }
            let taken = min(missing, room)
            for row in group { result[row] -= max(0, result[row] - minimums[row]) * taken / room }
            missing -= taken
        }
        if missing > 1e-9 {
            let left = result.reduce(0, +)
            let scale = max(0, total) / left
            result = result.map { max(1, $0 * scale) }
        }
        return result
    }

    // MARK: Validity

    enum Problem: Equatable {
        case missing(RemoteElementKind)
        case duplicate(RemoteElementKind)
        case outOfBounds(String)
        case overlap(String, String)
        case tooSmall(String)
        case duplicateID(String)
    }

    var problems: [Problem] {
        var problems: [Problem] = []
        for kind in RemoteElementKind.required {
            let count = items.filter { $0.kind == kind }.count
            if count == 0 { problems.append(.missing(kind)) }
            if count > 1 { problems.append(.duplicate(kind)) }
        }
        for (index, item) in items.enumerated() {
            if !isInside(item.rect) {
                problems.append(.outOfBounds(item.id))
            } else if !fits(item.kind, in: item.rect, insets: item.insets) {
                problems.append(.tooSmall(item.id))
            }
            for other in items[(index + 1)...] {
                if other.id == item.id { problems.append(.duplicateID(item.id)) }
                if other.rect.intersects(item.rect) { problems.append(.overlap(item.id, other.id)) }
            }
        }
        return problems
    }

    func isInside(_ rect: GridRect) -> Bool {
        rect.column >= 0 && rect.row >= 0 && rect.columns > 0 && rect.rows > 0
            && rect.maxColumn <= columnCount && rect.maxRow <= rows.count
    }

    func fits(_ kind: RemoteElementKind, in rect: GridRect, insets: CellInsets = .none) -> Bool {
        // What it gets beside a circle can be taken back, so its own cells have to be enough.
        let cell = region(rect, insets.inside)
        let minimum = kind.minimumSize(vertical: cell.height > cell.width)
        return cell.width >= minimum.width - Self.tolerance && cell.height >= minimum.height - Self.tolerance
    }

    func isFree(_ rect: GridRect, ignoring ids: Set<String> = []) -> Bool {
        isInside(rect) && !items.contains { !ids.contains($0.id) && $0.rect.intersects(rect) }
    }

    func item(at column: Int, _ row: Int) -> RemoteItem? {
        items.first { $0.rect.contains(column: column, row: row) }
    }

    subscript(id: String) -> RemoteItem? { items.first { $0.id == id } }

    // MARK: Decoding

    init(id: String, name: String, template: LayoutTemplate, isBuiltIn: Bool,
         columnCount: Int, columnWidth: Double, rows: [GridRow], items: [RemoteItem]) {
        self.id = id
        self.name = name
        self.template = template
        self.isBuiltIn = isBuiltIn
        self.columnCount = columnCount
        self.columnWidth = columnWidth
        self.rows = rows
        self.items = items
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, template, isBuiltIn, columnCount, columnWidth, rows, items
    }

    /// An element this version doesn't know, or a damaged one, is left out; the rest of the layout stays.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        template = (try? container.decode(LayoutTemplate.self, forKey: .template)) ?? .classic
        isBuiltIn = (try? container.decode(Bool.self, forKey: .isBuiltIn)) ?? false
        columnCount = try container.decode(Int.self, forKey: .columnCount)
        columnWidth = try container.decode(Double.self, forKey: .columnWidth)
        rows = try container.decode([GridRow].self, forKey: .rows)
        items = try container.decode([Lenient<RemoteItem>].self, forKey: .items).compactMap(\.value)
    }
}

/// Decodes to nil instead of failing the whole list.
struct Lenient<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}
