import XCTest

final class LayoutEditorModelTests: XCTestCase {
    private var committed: LayoutLibrary?

    private func model(_ library: LayoutLibrary = .standard) -> LayoutEditorModel {
        LayoutEditorModel(library: library) { [weak self] in self?.committed = $0 }
    }

    private func id(_ command: RemoteCommand, in model: LayoutEditorModel) -> String {
        model.layout.items.first { $0.kind == .button(command) }!.id
    }

    // MARK: History

    func testUndoAndRedo() {
        var history = EditHistory<Int>()
        history.record(1)
        history.record(2)
        XCTAssertEqual(history.undo(from: 3), 2)
        XCTAssertEqual(history.undo(from: 2), 1)
        XCTAssertNil(history.undo(from: 1))
        XCTAssertEqual(history.redo(from: 1), 2)
        XCTAssertEqual(history.redo(from: 2), 3)
        XCTAssertNil(history.redo(from: 3))
    }

    func testAChangeAfterUndoDropsTheRedo() {
        var history = EditHistory<Int>()
        history.record(1)
        _ = history.undo(from: 2)
        history.record(1)
        XCTAssertFalse(history.canRedo)
    }

    func testASliderIsOneStep() {
        var history = EditHistory<Int>()
        for value in 1...5 { history.record(value, key: "size") }
        XCTAssertEqual(history.past, [1])
        history.endGroup()
        history.record(6, key: "size")
        XCTAssertEqual(history.past, [1, 6])
    }

    func testTheHistoryIsLimited() {
        var history = EditHistory<Int>(limit: 3)
        for value in 1...10 { history.record(value) }
        XCTAssertEqual(history.past, [8, 9, 10])
    }

    // MARK: Editing

    func testEditingUndoingAndRedoingALayout() {
        let model = model()
        let before = model.layout
        model.select(id(.mute, in: model))
        XCTAssertTrue(model.removeSelected())
        let after = model.layout
        XCTAssertNil(model.selectedID)
        model.undo()
        XCTAssertEqual(model.layout, before)
        XCTAssertFalse(model.hasChanges)
        model.redo()
        XCTAssertEqual(model.layout, after)
    }

    func testARefusedChangeLeavesNoTrace() {
        let model = model()
        model.select(id(.back, in: model))
        XCTAssertFalse(model.removeSelected())
        XCTAssertFalse(model.canUndo)
        XCTAssertFalse(model.hasChanges)
    }

    func testADragIsOneStepAndCanBeAbandoned() throws {
        let model = model()
        let before = model.layout
        let play = id(.playPause, in: model), home = id(.home, in: model)
        let target = model.layout[home]!.rect
        model.preview(before.moving(play, to: target, pointer: (target.column, target.row))?.layout)
        XCTAssertNotEqual(model.shown, before)
        XCTAssertEqual(model.layout, before)
        model.preview(nil)
        XCTAssertEqual(model.shown, before)
        XCTAssertFalse(model.canUndo)

        model.preview(before.swapping(play, with: home))
        model.commitPreview(selecting: play)
        XCTAssertEqual(model.selectedID, play)
        model.undo()
        XCTAssertEqual(model.layout, before)
        XCTAssertFalse(model.canUndo)
    }

    func testAssigningACommand() {
        let model = model()
        let mute = id(.mute, in: model)
        XCTAssertTrue(model.assign(.nextTrack, to: mute))
        XCTAssertEqual(model.layout[mute]?.kind, .button(.nextTrack))
        XCTAssertFalse(model.assign(.mute, to: id(.back, in: model)))
        XCTAssertFalse(model.assign(.back, to: mute))
    }

    func testAddingSelectsTheNewElement() {
        let model = model()
        XCTAssertTrue(model.add(.nowPlaying))
        XCTAssertEqual(model.selected?.kind, .nowPlaying)
        XCTAssertFalse(model.add(.touchpad))
    }

    func testLayoutCommandsAreUndone() {
        let model = model()
        model.create(from: .media, named: "Mine")
        XCTAssertEqual(model.layout.name, "Mine")
        model.rename(to: "Yours")
        model.deleteLayout()
        XCTAssertEqual(model.library.custom, [])
        model.undo()
        XCTAssertEqual(model.layout.name, "Yours")
        model.undo()
        model.undo()
        XCTAssertEqual(model.library, .standard)
    }

    // MARK: Save and cancel

    func testCancelBringsEverythingBack() {
        let model = model()
        model.create(from: .blank, named: "Mine")
        _ = model.add(.volume)
        model.show("classic")
        model.reset()
        model.cancel()
        XCTAssertEqual(model.library, .standard)
        XCTAssertNil(committed)
        XCTAssertFalse(model.canUndo)
    }

    func testOnlySavingChangesTheRemote() throws {
        let model = model()
        _ = model.add(.button(.nextTrack))
        XCTAssertNil(committed)
        try model.save()
        XCTAssertEqual(committed, model.library)
        XCTAssertFalse(model.hasChanges)
        _ = model.add(.button(.previousTrack))
        model.cancel()
        XCTAssertEqual(model.library, committed)
    }

    func testAFailedSaveKeepsTheChanges() {
        struct Full: Error {}
        let model = LayoutEditorModel(library: .standard) { _ in throw Full() }
        _ = model.add(.volume)
        XCTAssertThrowsError(try model.save())
        XCTAssertTrue(model.hasChanges)
    }

    func testSwitchingFromTheMenuWhileEditing() {
        var other = LayoutLibrary.standard
        other.activate("media")
        let idle = model()
        idle.savedElsewhere(other)
        XCTAssertEqual(idle.layout.template, .media)
        let busy = model()
        _ = busy.add(.volume)
        let work = busy.library
        busy.savedElsewhere(other)
        XCTAssertEqual(busy.library, work)
    }
}
