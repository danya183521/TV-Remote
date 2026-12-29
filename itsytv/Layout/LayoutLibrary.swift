import Foundation
import Observation

/// All layouts and the one the remote shows. The built-in ones are always there and come first.
struct LayoutLibrary: Equatable {
    private(set) var layouts: [RemoteLayout]
    private(set) var activeID: String

    static let standard = LayoutLibrary(layouts: [], activeID: LayoutTemplate.classic.rawValue)

    /// Fills in whatever is missing: a built-in layout, or an active one that no longer exists.
    init(layouts: [RemoteLayout], activeID: String) {
        var seen: Set<String> = []
        let unique = layouts.filter { seen.insert($0.id).inserted }
        let builtIn = LayoutTemplate.builtIn.map { template in
            unique.first { $0.isBuiltIn && $0.id == template.rawValue } ?? template.builtInLayout
        }
        let builtInIDs = Set(builtIn.map(\.id))
        self.layouts = builtIn + unique.filter { !$0.isBuiltIn && !builtInIDs.contains($0.id) }
        self.activeID = self.layouts.contains { $0.id == activeID } ? activeID : LayoutTemplate.classic.rawValue
    }

    var active: RemoteLayout { layouts.first { $0.id == activeID } ?? layouts[0] }

    subscript(id: String) -> RemoteLayout? { layouts.first { $0.id == id } }

    var custom: [RemoteLayout] { layouts.filter { !$0.isBuiltIn } }

    mutating func activate(_ id: String) {
        if self[id] != nil { activeID = id }
    }

    mutating func update(_ layout: RemoteLayout) {
        guard let index = layouts.firstIndex(where: { $0.id == layout.id }) else { return }
        layouts[index] = layout
    }

    /// Adds a layout and shows it.
    @discardableResult
    mutating func create(from template: LayoutTemplate, named name: String, id: String = UUID().uuidString) -> String {
        layouts.append(template.layout(id: id, name: uniqueName(name)))
        activeID = id
        return id
    }

    @discardableResult
    mutating func duplicate(_ id: String, named name: String, newID: String = UUID().uuidString) -> String? {
        guard var copy = self[id] else { return nil }
        copy.id = newID
        copy.name = uniqueName(name)
        copy.isBuiltIn = false
        if let index = layouts.firstIndex(where: { $0.id == id }), !layouts[index].isBuiltIn {
            layouts.insert(copy, at: index + 1)
        } else {
            layouts.append(copy)
        }
        activeID = newID
        return newID
    }

    @discardableResult
    mutating func rename(_ id: String, to name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = layouts.firstIndex(where: { $0.id == id }), !layouts[index].isBuiltIn else { return false }
        layouts[index].name = String(name.prefix(60))
        return true
    }

    /// The built-in layouts stay.
    @discardableResult
    mutating func delete(_ id: String) -> Bool {
        guard let index = layouts.firstIndex(where: { $0.id == id }), !layouts[index].isBuiltIn else { return false }
        layouts.remove(at: index)
        if activeID == id { activeID = layouts[min(index, layouts.count - 1)].id }
        return true
    }

    /// Back to the template: the elements, the grid and the size. The name stays.
    mutating func reset(_ id: String) {
        guard let layout = self[id] else { return }
        update(layout.template.layout(id: id, name: layout.name, isBuiltIn: layout.isBuiltIn))
    }

    func isModified(_ id: String) -> Bool {
        guard let layout = self[id] else { return false }
        return layout != layout.template.layout(id: id, name: layout.name, isBuiltIn: layout.isBuiltIn)
    }

    private func uniqueName(_ name: String) -> String {
        let taken = Set(layouts.map(\.name))
        guard taken.contains(name) else { return name }
        return (2...).lazy.map { "\(name) \($0)" }.first { !taken.contains($0) }!
    }
}

// MARK: - File format

/// The file the layouts are kept in: JSON with a version number.
enum LayoutFile {
    /// 2: places inside the cells, and more room between the touch area and the buttons below it.
    static let version = 2

    enum Failure: Error, Equatable {
        case damaged
        /// Written by a later TV Remote.
        case newer(Int)
    }

    private struct Header: Decodable { var version: Int }

    private struct Envelope: Encodable {
        var version: Int
        var activeID: String
        var layouts: [RemoteLayout]
    }

    private struct Contents: Decodable {
        var activeID: String?
        var layouts: [Lenient<RemoteLayout>]
    }

    static func encode(_ library: LayoutLibrary) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Envelope(version: version, activeID: library.activeID, layouts: library.layouts))
    }

    /// One damaged layout doesn't take the others with it: a built-in one comes back as it was
    /// delivered, a custom one is repaired, or left out when nothing can be made of it.
    static func decode(_ data: Data) throws -> LayoutLibrary {
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.version >= 1 else { throw Failure.damaged }
        guard header.version <= version else { throw Failure.newer(header.version) }
        guard let contents = try? JSONDecoder().decode(Contents.self, from: data) else { throw Failure.damaged }
        let layouts = contents.layouts.compactMap { $0.value?.repaired() }
            .map { header.version < 2 ? $0.withRoomBelowTouchArea() : $0 }
        guard !layouts.isEmpty || contents.layouts.isEmpty else { throw Failure.damaged }
        return LayoutLibrary(layouts: layouts, activeID: contents.activeID ?? "")
    }
}

extension RemoteLayout {
    /// Version 1 had 10 points between the touch area of Classic and its buttons. The touch area gives
    /// up the difference, so the remote keeps its size and everything else its place. A layout the user
    /// never changed becomes the new template, also of the other built-in ones.
    func withRoomBelowTouchArea() -> RemoteLayout {
        guard let gap = LayoutTemplate.gapBelowTouchArea[template],
              let pad = items.first(where: { $0.kind == .touchpad })?.rect, pad.maxRow < rows.count else { return self }
        let old = rows[pad.maxRow - 1].gapAfter
        guard old == nil || old == 10 else { return self }
        var layout = self
        let taken = (gap - (old ?? Self.rowGap)) / Double(pad.rows)
        for row in pad.row..<pad.maxRow { layout.rows[row].height -= taken }
        layout.rows[pad.maxRow - 1].gapAfter = gap

        let standard = template.layout(id: id, name: name, isBuiltIn: isBuiltIn)
        if layout.items == standard.items, layout.columnCount == standard.columnCount,
           abs(layout.columnWidth - standard.columnWidth) < 0.001, layout.rows.count == standard.rows.count,
           zip(layout.rows, standard.rows).allSatisfy({ abs($0.height - $1.height) < 0.001 && $0.gapAfter == $1.gapAfter }) {
            return standard
        }
        return old == 10 && layout.rows.allSatisfy({ $0.height > 0 }) && layout.problems.isEmpty ? layout : self
    }
}

// MARK: - Storage

/// Reads and writes the layouts, with a copy of the previous version next to them.
struct LayoutStorage {
    enum Outcome: Equatable { case loaded, empty, restoredFromBackup, startedOver }

    let directory: URL

    var file: URL { directory.appendingPathComponent("layouts.json") }
    var backup: URL { directory.appendingPathComponent("layouts.backup.json") }

    /// Never fails: a file that can't be read is set aside, not deleted, and the backup or the
    /// standard layouts take its place.
    func load() -> (library: LayoutLibrary, outcome: Outcome) {
        let data = try? Data(contentsOf: file)
        if let data {
            do {
                return (try LayoutFile.decode(data), .loaded)
            } catch LayoutFile.Failure.newer(let version) {
                setAside(as: "layouts.v\(version).json")
            } catch {
                setAside(as: "layouts.damaged.json")
            }
        }
        if let data = try? Data(contentsOf: backup), let library = try? LayoutFile.decode(data) {
            return (library, .restoredFromBackup)
        }
        return (.standard, data == nil ? .empty : .startedOver)
    }

    private func setAside(as name: String) {
        let target = directory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.moveItem(at: file, to: target)
    }

    func save(_ library: LayoutLibrary) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try LayoutFile.encode(library)
        // Only a file that can be read is worth keeping as the backup.
        if let previous = try? Data(contentsOf: file), previous != data, (try? LayoutFile.decode(previous)) != nil {
            try? previous.write(to: backup, options: .atomic)
        }
        try data.write(to: file, options: .atomic)
    }
}

// MARK: - Store

/// The saved layouts, shared by the remote, the menu and the editor.
@Observable
final class LayoutStore {
    private(set) var library: LayoutLibrary
    private(set) var outcome: LayoutStorage.Outcome
    @ObservationIgnored private let storage: LayoutStorage
    /// After every save, on the caller's thread.
    @ObservationIgnored var onChange: (() -> Void)?

    init(storage: LayoutStorage) {
        self.storage = storage
        (library, outcome) = storage.load()
    }

    var active: RemoteLayout { library.active }

    func save(_ library: LayoutLibrary) throws {
        guard library != self.library else { return }
        try storage.save(library)
        self.library = library
        onChange?()
    }

    func activate(_ id: String) throws {
        var library = library
        library.activate(id)
        try save(library)
    }
}
