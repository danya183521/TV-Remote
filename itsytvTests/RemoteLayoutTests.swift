import XCTest

final class RemoteLayoutTests: XCTestCase {
    private func item(_ kind: RemoteElementKind, in layout: RemoteLayout) -> RemoteItem {
        layout.items.first { $0.kind == kind }!
    }

    private func assertFrame(_ kind: RemoteElementKind, _ expected: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        let layout = LayoutTemplate.classic.builtInLayout
        let frame = layout.frames()[item(kind, in: layout).id]!
        XCTAssertEqual(frame.minX, expected.minX, accuracy: 0.001, "x", file: file, line: line)
        XCTAssertEqual(frame.minY, expected.minY, accuracy: 0.001, "y", file: file, line: line)
        XCTAssertEqual(frame.width, expected.width, accuracy: 0.001, "width", file: file, line: line)
        XCTAssertEqual(frame.height, expected.height, accuracy: 0.001, "height", file: file, line: line)
    }

    /// Drawn frames: inside the remote, never on top of each other.
    private func assertSound(_ layout: RemoteLayout, _ context: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(layout.problems, [], context, file: file, line: line)
        let bounds = CGRect(origin: .zero, size: layout.size).insetBy(dx: RemoteLayout.margin - 0.01, dy: RemoteLayout.margin - 0.01)
        let frames = layout.frames()
        XCTAssertEqual(frames.count, layout.items.count, context, file: file, line: line)
        for (index, item) in layout.items.enumerated() {
            let frame = frames[item.id]!
            XCTAssertTrue(bounds.contains(frame), "\(context): \(item.kind) is cut off: \(frame) in \(bounds)", file: file, line: line)
            for other in layout.items[(index + 1)...] {
                let overlap = frame.insetBy(dx: 0.01, dy: 0.01).intersection(frames[other.id]!)
                XCTAssertTrue(overlap.isNull || overlap.isEmpty, "\(context): \(item.kind) covers \(other.kind)", file: file, line: line)
            }
        }
    }

    // MARK: Classic is the approved 340 × 637 remote

    func testClassicKeepsTheApprovedSize() {
        let layout = LayoutTemplate.classic.builtInLayout
        XCTAssertEqual(layout.width, 340, accuracy: 0.001)
        XCTAssertEqual(layout.height, 637, accuracy: 0.001)
    }

    func testClassicPutsEveryControlWhereItWas() {
        // Measured from the fixed layout of 1.0.0; since then the touch area ends 7 points higher.
        assertFrame(.button(.mute), CGRect(x: 16, y: 16, width: 38, height: 38))
        assertFrame(.deviceSelector, CGRect(x: 64, y: 16, width: 212, height: 38))
        assertFrame(.button(.power), CGRect(x: 286, y: 16, width: 38, height: 38))
        assertFrame(.touchpad, CGRect(x: 16, y: 66, width: 308, height: 352))
        assertFrame(.button(.playPause), CGRect(x: 52, y: 449, width: 60, height: 60))
        assertFrame(.button(.back), CGRect(x: 126, y: 435, width: 88, height: 88))
        assertFrame(.button(.home), CGRect(x: 228, y: 449, width: 60, height: 60))
        assertFrame(.volume, CGRect(x: 16, y: 535, width: 308, height: 38))
        assertFrame(.button(.keyboard), CGRect(x: 16, y: 585, width: 69.5, height: 36))
        assertFrame(.button(.apps), CGRect(x: 95.5, y: 585, width: 69.5, height: 36))
        assertFrame(.button(.pin), CGRect(x: 175, y: 585, width: 69.5, height: 36))
        assertFrame(.button(.settings), CGRect(x: 254.5, y: 585, width: 69.5, height: 36))
    }

    // MARK: Templates and sizes

    func testEveryTemplateIsSound() {
        for template in LayoutTemplate.allCases {
            assertSound(template.builtInLayout, template.rawValue)
        }
    }

    func testTemplatesCoverTallWideAndNearlySquare() {
        XCTAssertGreaterThan(LayoutTemplate.classic.builtInLayout.height, LayoutTemplate.classic.builtInLayout.width)
        XCTAssertLessThan(LayoutTemplate.compact.builtInLayout.width, 260)
        XCTAssertGreaterThan(LayoutTemplate.horizontal.builtInLayout.width, LayoutTemplate.horizontal.builtInLayout.height * 2)
    }

    func testEveryTemplateAdaptsToAnyProportion() {
        for template in LayoutTemplate.allCases {
            let layout = template.builtInLayout
            for width in stride(from: 100.0, through: 1300, by: 75) {
                for height in stride(from: 100.0, through: 900, by: 75) {
                    let resized = layout.resized(to: CGSize(width: width, height: height))
                    assertSound(resized, "\(template) at \(width)×\(height)")
                    let minimum = layout.minimumSize
                    XCTAssertEqual(resized.width, max(width, minimum.width), accuracy: 0.01)
                    XCTAssertEqual(resized.height, max(height, resized.minimumSize.height), accuracy: 0.6)
                }
            }
        }
    }

    func testWidthAndHeightChangeIndependently() {
        let layout = LayoutTemplate.classic.builtInLayout
        let wider = layout.resized(to: CGSize(width: 500, height: 637))
        XCTAssertEqual(wider.rows, layout.rows)
        let taller = layout.resized(to: CGSize(width: 340, height: 800))
        XCTAssertEqual(taller.columnWidth, layout.columnWidth, accuracy: 1e-9)
    }

    func testOnlyTheTouchAreaGrowsWithTheHeight() {
        let layout = LayoutTemplate.classic.builtInLayout
        let taller = layout.resized(to: CGSize(width: 340, height: 737))
        let before = layout.frames(), after = taller.frames()
        XCTAssertEqual(after[item(.touchpad, in: layout).id]!.height, before[item(.touchpad, in: layout).id]!.height + 100, accuracy: 0.001)
        XCTAssertEqual(after[item(.button(.back), in: layout).id]!.size, before[item(.button(.back), in: layout).id]!.size)
    }

    func testAMadeSquareRemote() {
        let square = LayoutTemplate.classic.builtInLayout.resized(to: CGSize(width: 480, height: 480))
        XCTAssertEqual(square.width, 480, accuracy: 0.01)
        XCTAssertEqual(square.height, 480, accuracy: 0.01)
        assertSound(square, "square")
    }

    func testItNeverGrowsPastTheScreen() {
        let screen = CGSize(width: 900, height: 700)
        let layout = LayoutTemplate.classic.builtInLayout.resized(to: CGSize(width: 5000, height: 5000), limit: screen)
        XCTAssertEqual(layout.size.width, 900, accuracy: 0.01)
        XCTAssertEqual(layout.size.height, 700, accuracy: 0.01)
    }

    func testOnAShortScreenEverythingStaysReachable() {
        let small = CGSize(width: 1024, height: 420)
        let layout = LayoutTemplate.media.builtInLayout.fitting(small)
        XCTAssertLessThanOrEqual(layout.height, 420.01)
        let frames = layout.frames()
        XCTAssertTrue(frames.values.allSatisfy { $0.maxY <= 420 && $0.height > 10 })
        XCTAssertEqual(LayoutTemplate.compact.builtInLayout.fitting(CGSize(width: 2000, height: 2000)), LayoutTemplate.compact.builtInLayout)
    }

    func testResizingBackAndForthKeepsTheLayoutUsable() {
        var layout = LayoutTemplate.media.builtInLayout
        for size in [CGSize(width: 1000, height: 300), CGSize(width: 200, height: 1000), CGSize(width: 600, height: 600), CGSize(width: 360, height: 640)] {
            layout = layout.resized(to: size)
            assertSound(layout, "\(size)")
        }
    }

    // MARK: Solver

    func testDistributeShrinksTheFlexibleRowsFirst() {
        XCTAssertEqual(RemoteLayout.distribute(200, over: [50, 150, 50], minimums: [30, 60, 30], flexible: [1]), [50, 100, 50])
        XCTAssertEqual(RemoteLayout.distribute(140, over: [50, 150, 50], minimums: [30, 60, 30], flexible: [1]), [40, 60, 40])
    }

    func testDistributeGrowsAllRowsWithoutAFlexibleOne() {
        XCTAssertEqual(RemoteLayout.distribute(300, over: [50, 100], minimums: [0, 0], flexible: []), [100, 200])
    }

    func testDistributeBelowTheMinimumStillFits() {
        let heights = RemoteLayout.distribute(60, over: [50, 150, 50], minimums: [30, 60, 30], flexible: [1])
        XCTAssertEqual(heights.reduce(0, +), 60, accuracy: 0.001)
        XCTAssertTrue(heights.allSatisfy { $0 > 0 })
    }

    func testCellsAreFoundUnderAPoint() {
        let layout = LayoutTemplate.classic.builtInLayout
        for rect in [GridRect(0, 0, 1, 1), GridRect(11, 9, 1, 1), GridRect(5, 4, 1, 1)] {
            let frame = layout.cellFrame(rect)
            let cell = layout.cell(at: CGPoint(x: frame.midX, y: frame.midY))
            XCTAssertEqual(cell.column, rect.column)
            XCTAssertEqual(cell.row, rect.row)
        }
        XCTAssertEqual(layout.cell(at: CGPoint(x: -500, y: -500)).column, 0)
        XCTAssertEqual(layout.cell(at: CGPoint(x: 5000, y: 5000)).row, 9)
    }
}
