import XCTest

final class PanelPlacementTests: XCTestCase {
    private let size = CGSize(width: 260, height: 487)
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 875) // 900 pt screen, 25 pt menu bar

    private func icon(midX: CGFloat) -> CGRect { CGRect(x: midX - 12, y: 876, width: 24, height: 24) }

    func testItOpensCentredUnderTheIcon() {
        let origin = PanelPlacement.origin(below: icon(midX: 900), panelSize: size, visibleFrame: screen)
        XCTAssertEqual(origin.x, 770)
        XCTAssertEqual(origin.y + size.height, 875)
    }

    func testNearTheRightEdgeItStaysOnScreen() {
        let origin = PanelPlacement.origin(below: icon(midX: 1425), panelSize: size, visibleFrame: screen)
        XCTAssertEqual(origin.x + size.width, 1440 - PanelPlacement.edgeMargin)
    }

    func testNearTheLeftEdgeItStaysOnScreen() {
        let origin = PanelPlacement.origin(below: icon(midX: 20), panelSize: size, visibleFrame: screen)
        XCTAssertEqual(origin.x, PanelPlacement.edgeMargin)
    }

    func testOnASecondScreenItUsesThatScreensEdges() {
        let second = CGRect(x: 1440, y: 0, width: 1920, height: 1055)
        let origin = PanelPlacement.origin(
            below: CGRect(x: 1445, y: 1056, width: 24, height: 24), panelSize: size, visibleFrame: second)
        XCTAssertEqual(origin.x, 1440 + PanelPlacement.edgeMargin)
    }

    func testOnAShortScreenTheTopStaysUnderTheMenuBar() {
        let short = CGRect(x: 0, y: 0, width: 1024, height: 400)
        let origin = PanelPlacement.origin(below: CGRect(x: 500, y: 401, width: 24, height: 24), panelSize: size, visibleFrame: short)
        XCTAssertEqual(origin.y + size.height, 400)
    }

    func testWithoutAScreenItStillOpensUnderTheIcon() {
        let origin = PanelPlacement.origin(below: icon(midX: 900), panelSize: size, visibleFrame: nil)
        XCTAssertEqual(origin, CGPoint(x: 770, y: 876 - 487))
    }
}
