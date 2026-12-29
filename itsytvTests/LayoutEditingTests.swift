import XCTest

final class LayoutEditingTests: XCTestCase {
    private let classic = LayoutTemplate.classic.builtInLayout

    private func id(_ kind: RemoteElementKind, in layout: RemoteLayout? = nil) -> String {
        (layout ?? classic).items.first { $0.kind == kind }!.id
    }

    private func rect(_ kind: RemoteElementKind, in layout: RemoteLayout) -> GridRect {
        layout.items.first { $0.kind == kind }!.rect
    }

    private func command(_ command: RemoteCommand) -> String { id(.button(command)) }

    // MARK: Moving

    func testMovingToFreeCells() throws {
        let roomy = try XCTUnwrap(classic.addingRow())
        let drop = try XCTUnwrap(roomy.moving(command(.mute), to: GridRect(5, 10, 2, 1)))
        XCTAssertEqual(drop.effect, .place)
        XCTAssertEqual(drop.rect, GridRect(5, 10, 2, 1))
        XCTAssertEqual(drop.layout.problems, [])
    }

    func testMovingPastTheEdgeStaysInside() throws {
        let roomy = try XCTUnwrap(classic.addingRow())
        let drop = try XCTUnwrap(roomy.moving(command(.mute), to: GridRect(40, 90, 2, 1)))
        XCTAssertEqual(drop.rect, GridRect(10, 10, 2, 1))
    }

    func testDroppingOnAnElementSwapsThem() throws {
        let play = rect(.button(.playPause), in: classic), home = rect(.button(.home), in: classic)
        let drop = try XCTUnwrap(classic.moving(command(.playPause), to: home, pointer: (home.column + 1, home.row)))
        XCTAssertEqual(drop.effect, .swap(command(.home)))
        XCTAssertEqual(rect(.button(.playPause), in: drop.layout), home)
        XCTAssertEqual(rect(.button(.home), in: drop.layout), play)
        // The circles lean towards Back from either side, as they did before the swap.
        XCTAssertEqual(drop.layout[command(.playPause)]?.options.alignment, .leading)
        XCTAssertEqual(drop.layout[command(.home)]?.options.alignment, .trailing)
        XCTAssertEqual(drop.layout.problems, [])
    }

    func testElementsInTheWayMoveToFreeCells() throws {
        let roomy = try XCTUnwrap(classic.addingRow())
        // Volume, the whole row, onto the row of tools.
        let drop = try XCTUnwrap(roomy.moving(id(.volume), to: GridRect(0, 9, 12, 1)))
        XCTAssertEqual(drop.layout.problems, [])
        XCTAssertEqual(rect(.volume, in: drop.layout), GridRect(0, 9, 12, 1))
        XCTAssertEqual(drop.layout.items.count, classic.items.count)
    }

    func testAMoveWithNowhereToGoIsRefused() {
        // The remote is full: Volume can't sit on the touch area, and the touch area has no other place.
        XCTAssertNil(classic.moving(id(.volume), to: GridRect(0, 3, 12, 1), pointer: (4, 3)))
    }

    func testRequiredElementsCanBeMoved() throws {
        let roomy = try XCTUnwrap(classic.addingRow(height: 60))
        let drop = try XCTUnwrap(roomy.moving(command(.back), to: GridRect(4, 10, 4, 1)))
        XCTAssertEqual(rect(.button(.back), in: drop.layout), GridRect(4, 10, 4, 1))
    }

    func testNoMoveEverBreaksTheLayout() {
        for template in LayoutTemplate.allCases {
            let layout = template.builtInLayout
            for item in layout.items {
                for row in 0..<layout.rows.count {
                    for column in 0..<layout.columnCount {
                        let target = GridRect(column, row, item.rect.columns, item.rect.rows)
                        for pointer in [nil, (column, row)] as [(Int, Int)?] {
                            guard let drop = layout.moving(item.id, to: target, pointer: pointer) else { continue }
                            XCTAssertEqual(drop.layout.problems, [], "\(template): \(item.kind) to \(column),\(row)")
                            XCTAssertEqual(drop.layout.items.count, layout.items.count)
                        }
                    }
                }
            }
        }
    }

    // MARK: Adding and replacing

    func testDroppingFromTheCatalogueOnFreeCells() throws {
        let roomy = try XCTUnwrap(classic.addingRow())
        let drop = try XCTUnwrap(roomy.inserting(.button(.nextTrack), column: 6, row: 10, id: "new"))
        XCTAssertEqual(drop.effect, .place)
        XCTAssertTrue(drop.rect.contains(column: 6, row: 10))
        XCTAssertEqual(drop.layout.problems, [])
    }

    func testDroppingOnAnElementReplacesIt() throws {
        let pin = rect(.button(.pin), in: classic)
        let drop = try XCTUnwrap(classic.inserting(.button(.nextTrack), column: pin.column + 1, row: pin.row, id: "new"))
        XCTAssertEqual(drop.effect, .replace(command(.pin)))
        XCTAssertEqual(drop.rect, pin)
        XCTAssertNil(drop.layout[command(.pin)])
    }

    func testRequiredElementsAreNeverReplaced() {
        for kind in RemoteElementKind.required {
            let place = rect(kind, in: classic)
            XCTAssertNil(classic.inserting(.button(.nextTrack), column: place.column, row: place.row))
            XCTAssertNil(classic.replacing(id(kind), with: .button(.nextTrack)))
        }
    }

    func testAnAppTakesThePlaceOfAButton() throws {
        let app = RemoteElementKind.app(RemoteApp(bundleID: "com.example.tv", name: "Example"))
        let layout = try XCTUnwrap(classic.replacing(command(.apps), with: app))
        XCTAssertEqual(layout.problems, [])
        XCTAssertEqual(rect(app, in: layout), rect(.button(.apps), in: classic))
    }

    func testAddingToAFullRemoteAddsARow() throws {
        let layout = try XCTUnwrap(classic.adding(.nowPlaying, id: "new"))
        XCTAssertEqual(layout.rows.count, classic.rows.count + 1)
        XCTAssertGreaterThan(layout.height, classic.height)
        XCTAssertEqual(layout.problems, [])
    }

    func testAddingUsesFreeCellsFirst() throws {
        let gap = try XCTUnwrap(classic.removing(command(.pin)))
        let layout = try XCTUnwrap(gap.adding(.button(.mute), id: "new"))
        XCTAssertEqual(layout.rows.count, classic.rows.count)
        XCTAssertEqual(layout["new"]?.rect.row, 9)
    }

    func testOnAFullScreenTheTouchAreaMakesRoom() throws {
        let layout = try XCTUnwrap(classic.adding(.volume, id: "new", limit: CGSize(width: 340, height: 637)))
        XCTAssertLessThanOrEqual(layout.height, 637.5)
        XCTAssertEqual(layout.problems, [])
        XCTAssertLessThan(layout.frames()[id(.touchpad)]!.height, 359)
    }

    func testEveryElementCanBeAddedToEveryTemplate() {
        let kinds: [RemoteElementKind] = RemoteCommand.allCases.filter { $0 != .back }.map { .button($0) }
            + [.volume, .nowPlaying, .app(RemoteApp(bundleID: "a.b", name: "A"))]
        for template in LayoutTemplate.allCases {
            for kind in kinds {
                XCTAssertEqual(template.builtInLayout.adding(kind)?.problems, [], "\(kind) on \(template)")
            }
        }
    }

    // MARK: Required elements

    func testRequiredElementsCantBeRemovedOrDoubled() {
        for template in LayoutTemplate.allCases {
            let layout = template.builtInLayout
            for kind in RemoteElementKind.required {
                XCTAssertNil(layout.removing(id(kind, in: layout)))
                XCTAssertNil(layout.adding(kind))
                XCTAssertFalse(layout.canAdd(kind))
            }
        }
    }

    func testEverythingElseCanBeRemoved() {
        var layout = classic
        for item in classic.items where !item.kind.isRequired { layout = layout.removing(item.id)! }
        XCTAssertEqual(Set(layout.items.map(\.kind)), Set(RemoteElementKind.required))
        XCTAssertEqual(layout.problems, [])
    }

    // MARK: Resizing an element

    func testResizingIntoFreeCells() throws {
        let gap = try XCTUnwrap(classic.removing(command(.pin)))
        let layout = try XCTUnwrap(gap.resizing(command(.apps), to: GridRect(3, 9, 6, 1)))
        XCTAssertEqual(layout[command(.apps)]?.rect, GridRect(3, 9, 6, 1))
        XCTAssertEqual(layout.problems, [])
    }

    func testTheNeighbourGivesUpItsCells() throws {
        let layout = try XCTUnwrap(classic.resizing(command(.keyboard), to: GridRect(0, 9, 4, 1)))
        XCTAssertEqual(layout[command(.apps)]?.rect, GridRect(4, 9, 2, 1))
        XCTAssertEqual(layout.problems, [])
    }

    func testANeighbourAtItsMinimumStopsTheResize() {
        XCTAssertNil(classic.resizing(command(.keyboard), to: GridRect(0, 9, 5, 1)))
    }

    func testAnElementCantBecomeTooSmall() {
        XCTAssertNil(classic.resizing(id(.touchpad), to: GridRect(0, 1, 3, 6)))
        XCTAssertNil(classic.resizing(command(.mute), to: GridRect(0, 0, 1, 1)))
        XCTAssertNil(classic.resizing(command(.mute), to: GridRect(0, 0, 0, 1)))
    }

    func testResizingPastTheEdgeIsRefused() {
        XCTAssertNil(classic.resizing(id(.volume), to: GridRect(0, 8, 13, 1)))
        XCTAssertNil(classic.resizing(id(.volume), to: GridRect(-1, 8, 12, 1)))
    }

    func testNoResizeEverBreaksTheLayout() {
        for item in classic.items {
            for columns in 0...13 {
                for rows in 0...6 {
                    let target = GridRect(item.rect.column, item.rect.row, columns, rows)
                    guard let layout = classic.resizing(item.id, to: target) else { continue }
                    XCTAssertEqual(layout.problems, [], "\(item.kind) to \(target)")
                }
            }
        }
    }

    // MARK: Rows and columns

    func testColumnsAreAddedOnEitherSide() throws {
        let trailing = try XCTUnwrap(classic.addingColumns(.trailing))
        XCTAssertEqual(trailing.columnCount, 14)
        XCTAssertEqual(rect(.touchpad, in: trailing), rect(.touchpad, in: classic))
        let leading = try XCTUnwrap(classic.addingColumns(.leading))
        XCTAssertEqual(rect(.touchpad, in: leading).column, 2)
        XCTAssertEqual(leading.width, classic.width + 2 * (classic.columnWidth + RemoteLayout.columnGap), accuracy: 0.001)
        XCTAssertTrue(leading.isFree(GridRect(0, 0, 2, 10)))
    }

    func testAnEmptyRowOrColumnComesOutAgain() throws {
        XCTAssertEqual(try XCTUnwrap(classic.addingRow()).removingRow(10), classic)
        let columns = try XCTUnwrap(classic.addingColumns(.leading)?.removingColumns(.leading))
        XCTAssertEqual(columns.items, classic.items)
        XCTAssertEqual(columns.width, classic.width, accuracy: 0.001)
    }

    func testARowWithElementsStays() {
        XCTAssertNil(classic.removingRow(9))
        XCTAssertNil(classic.removingRow(0))
    }

    func testARowOfTheTouchAreaCanGo() throws {
        let layout = try XCTUnwrap(classic.removingRow(3))
        XCTAssertEqual(rect(.touchpad, in: layout).rows, 5)
        XCTAssertEqual(layout.problems, [])
    }

    func testGrowthStopsAtTheScreen() {
        let screen = CGSize(width: 340, height: 330)
        XCTAssertNil(LayoutTemplate.media.builtInLayout.addingRow(limit: screen))
    }

    // MARK: Repair

    func testAValidLayoutIsLeftAlone() {
        for template in LayoutTemplate.allCases { XCTAssertEqual(template.builtInLayout.repaired(), template.builtInLayout) }
    }

    func testOverlapsAreSeparated() throws {
        var layout = try XCTUnwrap(classic.addingRow())
        let index = try XCTUnwrap(layout.items.firstIndex { $0.id == command(.pin) })
        layout.items[index].rect = GridRect(0, 9, 3, 1)
        let repaired = try XCTUnwrap(layout.repaired())
        XCTAssertEqual(repaired.problems, [])
        XCTAssertEqual(repaired.items.count, classic.items.count)
    }

    func testMissingRequiredElementsComeBack() throws {
        var layout = classic
        layout.items.removeAll { $0.kind.isRequired }
        let repaired = try XCTUnwrap(layout.repaired())
        XCTAssertEqual(repaired.problems, [])
    }

    func testNonsenseIsRejected() {
        var layout = classic
        layout.columnCount = 0
        XCTAssertNil(layout.repaired())
        layout = classic
        layout.columnWidth = .nan
        XCTAssertNil(layout.repaired())
        layout = classic
        layout.rows = []
        XCTAssertNil(layout.repaired())
    }
}
