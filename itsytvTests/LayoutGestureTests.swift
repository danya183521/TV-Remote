import XCTest

final class LayoutGestureTests: XCTestCase {
    private let classic = LayoutTemplate.classic.builtInLayout
    private func item(_ command: RemoteCommand) -> RemoteItem { classic.items.first { $0.kind == .button(command) }! }

    func testPullingAHandleSnapsToCells() {
        let rect = GridRect(3, 9, 3, 1)
        let pitch = classic.columnWidth + RemoteLayout.columnGap
        XCTAssertEqual(classic.rect(rect, pulling: .trailing, by: CGSize(width: pitch * 0.4, height: 0)), rect)
        XCTAssertEqual(classic.rect(rect, pulling: .trailing, by: CGSize(width: pitch * 0.6, height: 0)), GridRect(3, 9, 4, 1))
        XCTAssertEqual(classic.rect(rect, pulling: .leading, by: CGSize(width: -pitch * 2, height: 0)), GridRect(1, 9, 5, 1))
        XCTAssertEqual(classic.rect(rect, pulling: .top, by: CGSize(width: 0, height: -50)), GridRect(3, 8, 3, 2))
    }

    func testAHandleNeverTurnsAnElementInsideOut() {
        let rect = GridRect(3, 9, 3, 1)
        for edges in RemoteEdges.handles {
            for x in [-5000.0, 5000] {
                for y in [-5000.0, 5000] {
                    let result = classic.rect(rect, pulling: edges, by: CGSize(width: x, height: y))
                    XCTAssertTrue(classic.isInside(result), "\(edges) \(x) \(y): \(result)")
                }
            }
        }
    }

    func testTheRemoteFollowsThePointer() {
        let size = classic.size(pulling: [.bottom, .trailing], by: CGSize(width: 10, height: 20))
        XCTAssertEqual(size.width, 360, accuracy: 0.001)
        XCTAssertEqual(size.height, 677, accuracy: 0.001)
        XCTAssertEqual(classic.size(pulling: .leading, by: CGSize(width: 10, height: 20)).width, 320, accuracy: 0.001)
    }

    func testDraggingOntoANeighbourSwaps() throws {
        let from = classic.cellFrame(item(.playPause).rect), to = classic.cellFrame(item(.home).rect)
        let drop = try XCTUnwrap(classic.dragging(item(.playPause).id, by: CGSize(width: to.minX - from.minX, height: 0),
                                                  pointer: CGPoint(x: to.midX, y: to.midY)))
        XCTAssertEqual(drop.effect, .swap(item(.home).id))
    }

    func testDraggingBelowTheRemoteMakesARow() throws {
        let drop = try XCTUnwrap(classic.dragging(item(.mute).id, by: CGSize(width: 0, height: 640), pointer: CGPoint(x: 30, y: 660)))
        XCTAssertEqual(drop.layout.rows.count, classic.rows.count + 1)
        XCTAssertEqual(drop.rect.row, 10)
        XCTAssertEqual(drop.layout.problems, [])
        let new = try XCTUnwrap(classic.dragging(.nowPlaying, id: "new", pointer: CGPoint(x: 170, y: 660)))
        XCTAssertEqual(new.rect.row, 10)
        XCTAssertEqual(new.layout.problems, [])
    }

    func testFarFromTheRemoteNothingIsDropped() {
        XCTAssertNil(classic.dragging(.nowPlaying, id: "new", pointer: CGPoint(x: -200, y: 100)))
    }
}
