import Foundation
import Observation

/// The state of the layout editor. It works on a copy of the layouts: the remote changes only with
/// `save`, and `cancel` leaves everything as it was. It has no way to send anything to an Apple TV.
@Observable
final class LayoutEditorModel {
    private(set) var library: LayoutLibrary
    private(set) var saved: LayoutLibrary
    private(set) var history = EditHistory<LayoutLibrary>()
    private(set) var selectedID: String?
    /// The layout while something is dragged, drawn in place of the real one.
    private(set) var draft: RemoteLayout?
    /// The largest remote that fits the user's screen.
    var limit: CGSize

    @ObservationIgnored private let commit: (LayoutLibrary) throws -> Void

    init(library: LayoutLibrary, limit: CGSize = RemoteLayout.largest, commit: @escaping (LayoutLibrary) throws -> Void) {
        self.library = library
        saved = library
        self.limit = limit
        self.commit = commit
    }

    var layout: RemoteLayout { library.active }
    var shown: RemoteLayout { draft ?? layout }
    var selected: RemoteItem? { selectedID.flatMap { shown[$0] } }
    var hasChanges: Bool { library != saved }
    var canReset: Bool { library.isModified(layout.id) }

    func select(_ id: String?) {
        guard selectedID != id else { return }
        selectedID = id
        history.endGroup()
    }

    // MARK: Changes

    /// Every change goes through here: a refused one (nil) changes nothing and can't be undone.
    @discardableResult
    func edit(key: String? = nil, _ change: (RemoteLayout) -> RemoteLayout?) -> Bool {
        draft = nil
        guard let layout = change(layout)?.keepingWidths(of: layout) else { return false }
        guard layout != self.layout else { return true }
        history.record(library, key: key)
        library.update(layout)
        dropStaleSelection()
        return true
    }

    @discardableResult
    func editItem(_ id: String, key: String? = nil, _ change: (inout RemoteElementOptions) -> Void) -> Bool {
        edit(key: key.map { "\($0)-\(id)" }) { layout in
            guard let index = layout.items.firstIndex(where: { $0.id == id }) else { return nil }
            var layout = layout
            change(&layout.items[index].options)
            return layout
        }
    }

    /// Another command for a button. Back is always there, so its command is fixed.
    @discardableResult
    func assign(_ command: RemoteCommand, to id: String) -> Bool {
        edit { layout in
            guard let index = layout.items.firstIndex(where: { $0.id == id }), case .button = layout.items[index].kind,
                  !layout.items[index].kind.isRequired, layout.canAdd(.button(command)) else { return nil }
            var layout = layout
            layout.items[index].kind = .button(command)
            return layout
        }
    }

    func preview(_ layout: RemoteLayout?) {
        let layout = layout?.keepingWidths(of: self.layout)
        guard draft != layout else { return }
        draft = layout
    }

    /// Ends a drag: what was shown becomes the layout, as one step to undo.
    func commitPreview(selecting id: String? = nil) {
        guard let draft else { return }
        history.endGroup()
        edit { _ in draft }
        if let id { select(id) }
    }

    func add(_ kind: RemoteElementKind) -> Bool {
        let id = UUID().uuidString
        guard edit({ $0.adding(kind, id: id, limit: limit) }) else { return false }
        select(id)
        return true
    }

    func removeSelected() -> Bool {
        guard let selectedID else { return false }
        return edit { $0.removing(selectedID) }
    }

    func duplicateSelected() -> Bool {
        guard let selected, !selected.kind.isRequired else { return false }
        let id = UUID().uuidString
        let done = edit { layout in
            guard var copy = layout.adding(selected.kind, id: id, limit: limit),
                  let index = copy.items.firstIndex(where: { $0.id == id }) else { return nil }
            copy.items[index].options = selected.options
            copy.items[index].options.alignment = .center
            return copy
        }
        if done { select(id) }
        return done
    }

    /// Moves the selected element by whole cells, for the arrow keys.
    func nudgeSelected(columns: Int, rows: Int) -> Bool {
        guard let selected else { return false }
        let rect = selected.rect
        let target = layout.clamped(GridRect(rect.column + columns, rect.row + rows, rect.columns, rect.rows))
        guard target != rect else { return false }
        return edit { layout in
            guard let drop = layout.moving(selected.id, to: target), drop.rect == target else { return nil }
            return drop.layout
        }
    }

    // MARK: Layouts

    private func change(_ change: (inout LayoutLibrary) -> Void) {
        draft = nil
        var library = library
        change(&library)
        guard library != self.library else { return }
        history.endGroup()
        history.record(self.library)
        self.library = library
        dropStaleSelection()
    }

    /// Looking at another layout isn't a change of its own, so there is nothing to undo.
    func show(_ id: String) {
        guard id != library.activeID else { return }
        draft = nil
        library.activate(id)
        history.endGroup()
        selectedID = nil
    }

    func create(from template: LayoutTemplate, named name: String) {
        change { $0.create(from: template, named: name) }
        selectedID = nil
    }

    func duplicateLayout(named name: String) {
        change { $0.duplicate(layout.id, named: name) }
        selectedID = nil
    }

    func rename(to name: String) { change { $0.rename(layout.id, to: name) } }
    func deleteLayout() { change { $0.delete(layout.id) } }
    func reset() { change { $0.reset(layout.id) } }

    // MARK: Undo, save, cancel

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    func undo() {
        draft = nil
        guard let previous = history.undo(from: library) else { return }
        library = previous
        dropStaleSelection()
    }

    func redo() {
        draft = nil
        guard let next = history.redo(from: library) else { return }
        library = next
        dropStaleSelection()
    }

    func save() throws {
        draft = nil
        try commit(library)
        saved = library
    }

    func cancel() {
        draft = nil
        library = saved
        history = EditHistory()
        selectedID = nil
    }

    /// The layout was switched from the menu while the editor is open: follow it if nothing is at stake.
    func savedElsewhere(_ library: LayoutLibrary) {
        guard library != saved else { return }
        let hadChanges = hasChanges
        saved = library
        if !hadChanges {
            self.library = library
            selectedID = nil
        }
    }

    private func dropStaleSelection() {
        if let selectedID, layout[selectedID] == nil { self.selectedID = nil }
    }
}
