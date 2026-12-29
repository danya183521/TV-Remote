import Foundation

/// Undo and redo by keeping whole states: they are small, and nothing can be undone only in part.
struct EditHistory<State: Equatable>: Equatable {
    private(set) var past: [State] = []
    private(set) var future: [State] = []
    private var lastKey: String?
    let limit: Int

    init(limit: Int = 200) { self.limit = limit }

    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    /// Call before a change, with the state it changes.
    /// - Parameter key: Changes in a row with the same key, such as the steps of a slider, are undone at once.
    mutating func record(_ state: State, key: String? = nil) {
        future.removeAll()
        if let key, key == lastKey, !past.isEmpty { return }
        lastKey = key
        past.append(state)
        if past.count > limit { past.removeFirst(past.count - limit) }
    }

    /// The next change starts an undo step of its own, whatever its key.
    mutating func endGroup() { lastKey = nil }

    mutating func undo(from state: State) -> State? {
        guard let previous = past.popLast() else { return nil }
        lastKey = nil
        future.append(state)
        return previous
    }

    mutating func redo(from state: State) -> State? {
        guard let next = future.popLast() else { return nil }
        lastKey = nil
        past.append(state)
        return next
    }
}
