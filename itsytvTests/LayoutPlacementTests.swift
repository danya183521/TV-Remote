import XCTest

/// Sizes, middles and alignment to the point: what the inspector and the handles of the editor do.
final class LayoutPlacementTests: XCTestCase {
    private let classic = LayoutTemplate.classic.builtInLayout

    private func id(_ kind: RemoteElementKind, in layout: RemoteLayout) -> String { layout.items.first { $0.kind == kind }!.id }
    private func frame(_ id: String, in layout: RemoteLayout) -> CGRect { layout.frames()[id]! }

    // MARK: The middle stays

    func testTheTouchAreaKeepsItsMiddleAtEveryWidth() throws {
        let pad = id(.touchpad, in: classic)
        for width in stride(from: 120.0, through: 308, by: 1) {
            let layout = try XCTUnwrap(classic.resizing(pad, width: width))
            XCTAssertEqual(frame(pad, in: layout).width, width, accuracy: 0.02)
            XCTAssertEqual(frame(pad, in: layout).midX, 170, accuracy: 0.02, "\(width)")
            XCTAssertEqual(layout.problems, [])
        }
    }

    func testEveryElementOfEveryTemplateKeepsItsMiddle() throws {
        for template in LayoutTemplate.allCases {
            let layout = template.builtInLayout
            for item in layout.items {
                let before = frame(item.id, in: layout), range = layout.widths(of: item.id)
                for part in [0, 0.25, 0.5, 0.75, 1] {
                    let width = range.lowerBound + (range.upperBound - range.lowerBound) * part
                    let resized = try XCTUnwrap(layout.resizing(item.id, width: width), "\(template) \(item.kind) \(width)")
                    let after = frame(item.id, in: resized)
                    XCTAssertEqual(after.width, width, accuracy: 0.02, "\(template) \(item.kind)")
                    XCTAssertEqual(after.midX, before.midX, accuracy: 0.02, "\(template) \(item.kind) at \(width)")
                    XCTAssertEqual(after.midY, before.midY, accuracy: 0.02, "\(template) \(item.kind) at \(width)")
                    XCTAssertEqual(resized.problems, [])
                }
            }
        }
    }

    func testAThousandChangesDontMoveIt() throws {
        for kind in [RemoteElementKind.touchpad, .deviceSelector, .volume, .button(.playPause), .button(.mute)] {
            let id = id(kind, in: classic), start = frame(id, in: classic)
            var layout = classic, seed: UInt64 = 7
            for _ in 0..<1000 {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                layout = try XCTUnwrap(layout.resizing(id, width: 30 + Double(seed >> 33).truncatingRemainder(dividingBy: 300)))
            }
            XCTAssertEqual(frame(id, in: layout).midX, start.midX, accuracy: 0.05, "\(kind)")
            layout = try XCTUnwrap(layout.resizing(id, width: start.width))
            XCTAssertEqual(frame(id, in: layout).minX, start.minX, accuracy: 0.05, "\(kind)")
            XCTAssertEqual(layout.problems, [])
        }
    }

    func testFullWidthAndBackIsTheSameLayout() throws {
        let pad = id(.touchpad, in: classic)
        XCTAssertEqual(try XCTUnwrap(classic.resizing(pad, width: 200)?.resizing(pad, width: 308)), classic)
    }

    func testTheMiddleSurvivesAnotherSizeOfTheRemote() throws {
        let pad = id(.touchpad, in: classic)
        let narrow = try XCTUnwrap(classic.resizing(pad, width: 221))
        for size in [CGSize(width: 520, height: 700), CGSize(width: 300, height: 600), CGSize(width: 900, height: 500)] {
            let layout = narrow.resized(to: size)
            XCTAssertEqual(frame(pad, in: layout).midX, layout.width / 2, accuracy: 0.05)
            XCTAssertEqual(layout.problems, [])
        }
    }

    func testAHeightInARowOfItsOwnChangesTheRow() throws {
        let volume = id(.volume, in: classic)
        let taller = try XCTUnwrap(classic.resizing(volume, height: 58))
        XCTAssertEqual(frame(volume, in: taller).height, 58, accuracy: 0.02)
        XCTAssertEqual(taller.height, classic.height + 20, accuracy: 0.02)
        XCTAssertEqual(try XCTUnwrap(taller.resizing(volume, height: 38)).height, classic.height, accuracy: 0.02)
    }

    func testAHeightNextToOthersKeepsTheMiddle() throws {
        let layout = LayoutTemplate.horizontal.builtInLayout, pad = id(.touchpad, in: layout)
        let lower = try XCTUnwrap(layout.resizing(pad, height: 150))
        XCTAssertEqual(frame(pad, in: lower).height, 150, accuracy: 0.02)
        XCTAssertEqual(frame(pad, in: lower).midY, frame(pad, in: layout).midY, accuracy: 0.02)
        XCTAssertEqual(lower.size, layout.size)
    }

    // MARK: Pulling an edge

    func testTheOppositeEdgeStays() throws {
        for template in LayoutTemplate.allCases {
            let layout = template.builtInLayout
            for item in layout.items {
                let before = frame(item.id, in: layout)
                for edges in [RemoteEdges.leading, .trailing, .top, .bottom] {
                    for distance in stride(from: -60.0, through: 60, by: 7) {
                        guard let pull = layout.pulling(item.id, edges, by: CGSize(width: distance, height: distance), snap: 5) else { continue }
                        let after = frame(item.id, in: pull.layout), context = "\(template) \(item.kind) \(edges) \(distance)"
                        XCTAssertEqual(pull.layout.problems, [], context)
                        if edges != .leading, !(item.isCircle && edges != .trailing) { XCTAssertEqual(after.minX, before.minX, accuracy: 0.02, context) }
                        if edges != .trailing, !(item.isCircle && edges != .leading) { XCTAssertEqual(after.maxX, before.maxX, accuracy: 0.02, context) }
                        if !item.isCircle, item.kind.stretches {
                            if edges != .top { XCTAssertEqual(after.minY, before.minY, accuracy: 0.02, context) }
                            if edges != .bottom { XCTAssertEqual(after.maxY, before.maxY, accuracy: 0.02, context) }
                        }
                    }
                }
            }
        }
    }

    func testAnEdgeFollowsThePointerInFreeRoom() throws {
        let pad = id(.touchpad, in: classic)
        let pull = try XCTUnwrap(classic.pulling(pad, .trailing, by: CGSize(width: -73, height: 0)))
        XCTAssertEqual(frame(pad, in: pull.layout), CGRect(x: 16, y: 66, width: 235, height: 352), accuracy: 0.02)
        XCTAssertFalse(pull.isBlocked)
    }

    func testAnEdgeCatchesWhereTheElementIsCentred() throws {
        let pad = id(.touchpad, in: classic)
        // The left edge at 60, the right one near 280, the mirror image of it.
        let first = try XCTUnwrap(classic.pulling(pad, .leading, by: CGSize(width: 44, height: 0))).layout
        let pull = try XCTUnwrap(first.pulling(pad, .trailing, by: CGSize(width: -41, height: 0), snap: 5))
        XCTAssertEqual(frame(pad, in: pull.layout).midX, 170, accuracy: 0.02)
        XCTAssertTrue(pull.layout.guides(for: pad, moving: .trailing).contains { $0.isCentre && $0.position == pull.layout.width / 2 })
    }

    func testPullingIntoANeighbourTakesItsCells() throws {
        let keyboard = id(.button(.keyboard), in: classic), apps = id(.button(.apps), in: classic)
        let layout = try XCTUnwrap(classic.pulling(keyboard, .trailing, by: CGSize(width: 24, height: 0))).layout
        XCTAssertEqual(layout[keyboard]?.rect, GridRect(0, 9, 4, 1))
        XCTAssertEqual(layout[apps]?.rect, GridRect(4, 9, 2, 1))
        let blocked = try XCTUnwrap(classic.pulling(keyboard, .trailing, by: CGSize(width: 200, height: 0)))
        XCTAssertEqual(blocked.layout.problems, [])
    }

    func testTheSmallestSizeStopsAnEdge() throws {
        let pad = id(.touchpad, in: classic)
        let pull = try XCTUnwrap(classic.pulling(pad, .trailing, by: CGSize(width: -300, height: 0)))
        XCTAssertTrue(pull.isBlocked)
        XCTAssertEqual(frame(pad, in: pull.layout).width, 120, accuracy: 0.02)
    }

    func testOnlyTheEditedElementChanges() throws {
        for template in LayoutTemplate.allCases {
            let layout = template.builtInLayout, before = layout.frames()
            for item in layout.items where !item.kind.isRequired {
                let after = try XCTUnwrap(layout.removing(item.id)).keepingWidths(of: layout)
                XCTAssertEqual(after.problems, [])
                for (id, frame) in after.frames() { XCTAssertEqual(frame, before[id]!, accuracy: 0.02) }
            }
            for item in layout.items where item.isCircle {
                let after = try XCTUnwrap(layout.resizing(item.id, width: 30)).keepingWidths(of: layout)
                XCTAssertEqual(after.problems, [])
                for (id, frame) in after.frames() where id != item.id { XCTAssertEqual(frame, before[id]!, accuracy: 0.02) }
            }
        }
    }

    // MARK: Alignment

    func testAligningInARowOfItsOwn() throws {
        let volume = id(.volume, in: classic)
        XCTAssertFalse(classic.canAlign(volume))
        let narrow = try XCTUnwrap(classic.resizing(volume, width: 151))
        XCTAssertEqual(narrow.alignment(of: volume), .center)
        let left = try XCTUnwrap(narrow.aligning(volume, .leading))
        XCTAssertEqual(frame(volume, in: left).minX, 16, accuracy: 0.02)
        XCTAssertEqual(left.alignment(of: volume), .leading)
        let right = try XCTUnwrap(left.aligning(volume, .trailing))
        XCTAssertEqual(frame(volume, in: right).maxX, 324, accuracy: 0.02)
        let back = try XCTUnwrap(right.aligning(volume, .center))
        XCTAssertEqual(frame(volume, in: back).midX, 170, accuracy: 0.02)
        XCTAssertEqual(frame(volume, in: back).width, 151, accuracy: 0.02)
    }

    func testAligningNeverRunsIntoANeighbour() {
        for template in LayoutTemplate.allCases {
            let layout = template.builtInLayout
            for item in layout.items {
                for place in RemoteElementOptions.Alignment.allCases {
                    guard let aligned = layout.aligning(item.id, place) else { XCTFail("\(template) \(item.kind) \(place)"); continue }
                    XCTAssertEqual(aligned.problems, [])
                    XCTAssertEqual(frame(item.id, in: aligned).width, frame(item.id, in: layout).width, accuracy: 0.02)
                    XCTAssertEqual(aligned.alignment(of: item.id) != nil, true)
                }
            }
        }
    }

    // MARK: Dropping

    func testADraggedElementCatchesTheMiddleBetweenTheGridLines() throws {
        // Three columns can't be in the middle of twelve; the element still can.
        let roomy = try XCTUnwrap(classic.addingRow()), pin = id(.button(.pin), in: roomy)
        let from = frame(pin, in: roomy)
        let translation = CGSize(width: 170 - from.midX + 3, height: 48)
        let drop = try XCTUnwrap(roomy.dragging(pin, by: translation, pointer: CGPoint(x: 173, y: from.midY + 48), snap: 6))
        XCTAssertEqual(drop.effect, .place)
        XCTAssertEqual(frame(pin, in: drop.layout).midX, 170, accuracy: 0.02)
        XCTAssertEqual(frame(pin, in: drop.layout).width, from.width, accuracy: 0.02)
        XCTAssertTrue(drop.layout.guides(for: pin).contains(where: \.isCentre))
        XCTAssertEqual(drop.layout.problems, [])
    }

    func testDraggingThereAndBackChangesNothing() throws {
        let pad = id(.touchpad, in: classic)
        let layout = try XCTUnwrap(classic.resizing(pad, width: 180))
        XCTAssertEqual(layout.dragging(pad, by: .zero, pointer: CGPoint(x: 170, y: 200), snap: 6)?.layout, layout)
    }

    func testDropZonesAreWholeBlocksOfFreeRoom() throws {
        XCTAssertEqual(classic.dropZones(for: .button(.mute)), [])
        let roomy = try XCTUnwrap(classic.addingRow()?.addingRow())
        XCTAssertEqual(roomy.dropZones(for: .button(.mute)), [GridRect(0, 10, 12, 2)])
        let pin = id(.button(.pin), in: classic)
        XCTAssertEqual(classic.dropZones(for: .button(.pin), ignoring: pin), [GridRect(6, 9, 3, 1)])
        XCTAssertEqual(classic.dropZones(for: .touchpad, ignoring: pin), [], "too small for it")
    }

    // MARK: Nothing breaks

    func testRandomEditingStaysValid() throws {
        for seed in [1, 2, 59] as [UInt64] { for template in LayoutTemplate.allCases {
            var random = Seeded(state: seed)
            var layout = try XCTUnwrap(template.builtInLayout.addingRow())
            for step in 0..<400 {
                let item = layout.items.randomElement(using: &random)!
                let x = Double.random(in: -150...150, using: &random), y = Double.random(in: -150...150, using: &random)
                let next: RemoteLayout? = switch step % 6 {
                case 0: layout.resizing(item.id, width: 100 + x)
                case 1: layout.resizing(item.id, height: 100 + y, limit: CGSize(width: 900, height: 900))
                case 2: layout.pulling(item.id, RemoteEdges.handles.randomElement(using: &random)!, by: CGSize(width: x, height: y), snap: 6)?.layout
                case 3: layout.aligning(item.id, RemoteElementOptions.Alignment.allCases.randomElement(using: &random)!)
                case 4: layout.resized(to: CGSize(width: 400 + x, height: 600 + y))
                default:
                    layout.dragging(item.id, by: CGSize(width: x, height: y), pointer: CGPoint(x: frame(item.id, in: layout).midX + x, y: frame(item.id, in: layout).midY + y), snap: 6)?.layout
                }
                guard let next = next?.keepingWidths(of: layout) else { continue }
                XCTAssertEqual(next.problems, [], "\(template) step \(step % 6) \(item.kind) \(x) \(y)")
                XCTAssertEqual(next.items.count, layout.items.count)
                let bounds = CGRect(origin: .zero, size: next.size).insetBy(dx: 15.9, dy: 15.9)
                let frames = next.frames().map { $0 }
                for (index, one) in frames.enumerated() {
                    XCTAssertTrue(bounds.contains(one.value), "\(template) step \(step % 6): \(next[one.key]!.kind) cut off \(one.value)")
                    for other in frames[(index + 1)...] {
                        let overlap = one.value.insetBy(dx: 0.05, dy: 0.05).intersection(other.value)
                        XCTAssertTrue(overlap.isNull || overlap.isEmpty, "\(template) step \(step % 6): \(next[one.key]!.kind) covers \(next[other.key]!.kind)")
                    }
                }
                layout = next
            }
        } }
    }

    // MARK: Files

    func testPlacesSurviveSaving() throws {
        var library = LayoutLibrary.standard
        library.update(try XCTUnwrap(classic.resizing(id(.touchpad, in: classic), width: 201)))
        XCTAssertEqual(try LayoutFile.decode(LayoutFile.encode(library)), library)
    }

    /// A file as 1.1.0 wrote it at first: version 1, 10 points below the touch area, no insets.
    private func oldFile(_ change: (inout RemoteLayout) -> Void = { _ in }) throws -> Data {
        var old = classic
        for row in 1...6 { old.rows[row].height = (359 - 60) / 6 }
        old.rows[6].gapAfter = 10
        change(&old)
        var library = LayoutLibrary.standard
        library.update(old)
        var object = try JSONSerialization.jsonObject(with: LayoutFile.encode(library)) as! [String: Any]
        object["version"] = 1
        object["layouts"] = (object["layouts"] as! [[String: Any]]).map { layout in
            var layout = layout
            layout["items"] = (layout["items"] as! [[String: Any]]).map { $0.filter { $0.key != "insets" } }
            return layout
        }
        return try JSONSerialization.data(withJSONObject: object)
    }

    func testAnUnchangedOldLayoutGetsTheNewSpacing() throws {
        let library = try LayoutFile.decode(oldFile())
        XCTAssertEqual(library["classic"], classic)
        XCTAssertFalse(library.isModified("classic"))
    }

    func testAChangedOldLayoutKeepsEverythingButTheSpacing() throws {
        let library = try LayoutFile.decode(oldFile { old in
            old.items.removeAll { $0.kind == .button(.pin) }
            old = old.resized(to: CGSize(width: 420, height: 700))
        })
        let layout = try XCTUnwrap(library["classic"])
        XCTAssertEqual(layout.width, 420, accuracy: 0.01)
        XCTAssertEqual(layout.height, 700, accuracy: 0.01)
        XCTAssertEqual(layout.items.count, classic.items.count - 1)
        let frames = layout.frames()
        XCTAssertEqual(frames[id(.button(.back), in: layout)]!.minY - frames[id(.touchpad, in: layout)]!.maxY, 17, accuracy: 0.01)
        XCTAssertEqual(layout.problems, [])
    }

    func testNonsenseInsetsAreRepaired() throws {
        var library = LayoutLibrary.standard
        var layout = classic
        layout.items[3].insets = CellInsets(leading: 30, trailing: 30)
        library.update(layout)
        let repaired = try XCTUnwrap(LayoutFile.decode(LayoutFile.encode(library))["classic"])
        XCTAssertEqual(repaired.problems, [])
        XCTAssertEqual(repaired.items.count, classic.items.count)
    }
}

/// The same sequence in every run, so that a failure can be repeated.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

private func XCTAssertEqual(_ a: CGRect, _ b: CGRect, accuracy: Double, file: StaticString = #filePath, line: UInt = #line) {
    for (x, y) in [(a.minX, b.minX), (a.minY, b.minY), (a.width, b.width), (a.height, b.height)] {
        XCTAssertEqual(x, y, accuracy: accuracy, "\(a) – \(b)", file: file, line: line)
    }
}
