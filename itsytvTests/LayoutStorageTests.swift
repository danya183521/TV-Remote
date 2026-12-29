import XCTest

final class LayoutStorageTests: XCTestCase {
    private var directory: URL!
    private var storage: LayoutStorage { LayoutStorage(directory: directory) }

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("layouts-\(UUID().uuidString)")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func edited() -> LayoutLibrary {
        var library = LayoutLibrary.standard
        let id = library.create(from: .media, named: "Living room", id: "custom")
        library.update(library[id]!.adding(.app(RemoteApp(bundleID: "com.example.tv", name: "Пример")), id: "app")!)
        return library
    }

    // MARK: Library

    func testTheStandardLibraryHasTheFourLayoutsAndShowsClassic() {
        let library = LayoutLibrary.standard
        XCTAssertEqual(library.layouts.map(\.template), [.classic, .compact, .horizontal, .media])
        XCTAssertEqual(library.active, LayoutTemplate.classic.builtInLayout)
    }

    func testCreateRenameDuplicateDelete() throws {
        var library = LayoutLibrary.standard
        library.create(from: .classic, named: "Mine", id: "a")
        XCTAssertEqual(library.activeID, "a")
        XCTAssertTrue(library.rename("a", to: "  Bedroom  "))
        XCTAssertEqual(library["a"]?.name, "Bedroom")
        XCTAssertFalse(library.rename("a", to: "   "))
        library.duplicate("a", named: "Bedroom", newID: "b")
        XCTAssertEqual(library["b"]?.name, "Bedroom 2")
        XCTAssertEqual(library["b"]?.items, library["a"]?.items)
        XCTAssertTrue(library.delete("b"))
        XCTAssertEqual(library.activeID, "a")
        XCTAssertTrue(library.delete("a"))
        XCTAssertNotNil(library[library.activeID])
    }

    func testBuiltInLayoutsStay() {
        var library = LayoutLibrary.standard
        XCTAssertFalse(library.delete("classic"))
        XCTAssertFalse(library.rename("classic", to: "Mine"))
        XCTAssertEqual(library, .standard)
    }

    func testResetBringsTheStandardLayoutBack() {
        var library = LayoutLibrary.standard
        library.update(library["classic"]!.resized(to: CGSize(width: 500, height: 500)))
        XCTAssertTrue(library.isModified("classic"))
        library.reset("classic")
        XCTAssertEqual(library, .standard)
        XCTAssertFalse(library.isModified("classic"))
    }

    // MARK: Files

    func testNothingSavedYet() {
        let (library, outcome) = storage.load()
        XCTAssertEqual(library, .standard)
        XCTAssertEqual(outcome, .empty)
    }

    func testSavedLayoutsComeBack() throws {
        try storage.save(edited())
        let (library, outcome) = storage.load()
        XCTAssertEqual(library, edited())
        XCTAssertEqual(outcome, .loaded)
    }

    func testEveryOptionSurvivesSaving() throws {
        var library = LayoutLibrary.standard
        var layout = library.active
        layout.items[0].options.shape = .capsule
        layout.items[0].options.showsLabel = true
        layout.items[0].options.iconScale = 1.3
        layout.items[1].options.skipSeconds = 30
        layout.items[2].options.diameter = 30
        library.update(layout)
        XCTAssertEqual(try LayoutFile.decode(LayoutFile.encode(library)), library)
    }

    func testTheFileCarriesItsVersion() throws {
        let object = try JSONSerialization.jsonObject(with: LayoutFile.encode(.standard)) as? [String: Any]
        XCTAssertEqual(object?["version"] as? Int, LayoutFile.version)
    }

    func testADamagedFileFallsBackToTheBackup() throws {
        try storage.save(edited())
        var later = edited()
        later.activate("compact")
        try storage.save(later)
        try write("{ not json", to: storage.file)
        let (library, outcome) = storage.load()
        XCTAssertEqual(outcome, .restoredFromBackup)
        XCTAssertEqual(library, edited())
        // Set aside, not deleted.
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("layouts.damaged.json").path))
    }

    func testWithoutABackupItStartsOver() throws {
        for text in ["", "null", "[]", "{}", #"{"version":1}"#, #"{"version":0,"layouts":[]}"#, #"{"version":1,"layouts":[{"id":"x"}]}"#] {
            try write(text, to: storage.file)
            let (library, outcome) = storage.load()
            XCTAssertEqual(library, .standard, text)
            XCTAssertEqual(outcome, .startedOver, text)
        }
    }

    func testAFileOfALaterVersionIsKept() throws {
        try write(#"{"version":99,"layouts":[]}"#, to: storage.file)
        XCTAssertEqual(storage.load().outcome, .startedOver)
        try storage.save(edited())
        let kept = try String(contentsOf: directory.appendingPathComponent("layouts.v99.json"), encoding: .utf8)
        XCTAssertTrue(kept.contains("99"))
    }

    func testOneDamagedLayoutDoesntTakeTheOthers() throws {
        var object = try JSONSerialization.jsonObject(with: LayoutFile.encode(edited())) as! [String: Any]
        var layouts = object["layouts"] as! [[String: Any]]
        layouts[0]["rows"] = "broken"
        object["layouts"] = layouts
        let library = try LayoutFile.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(library, edited())
    }

    func testAnUnknownElementIsLeftOut() throws {
        var object = try JSONSerialization.jsonObject(with: LayoutFile.encode(edited())) as! [String: Any]
        var layouts = object["layouts"] as! [[String: Any]]
        var items = layouts[4]["items"] as! [[String: Any]]
        items[0]["kind"] = ["type": "button", "command": "teleport"]
        layouts[4]["items"] = items
        object["layouts"] = layouts
        let library = try LayoutFile.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(library["custom"]?.items.count, edited()["custom"]!.items.count - 1)
        XCTAssertEqual(library["custom"]?.problems, [])
    }

    func testAbsurdNumbersDontCrash() throws {
        for number in [Int.max, Int.min, 5_000_000_000, -1] {
            for key in ["column", "row", "columns", "rows"] {
                var object = try JSONSerialization.jsonObject(with: LayoutFile.encode(edited())) as! [String: Any]
                var layouts = object["layouts"] as! [[String: Any]]
                var items = layouts[4]["items"] as! [[String: Any]]
                for index in items.indices {
                    var rect = items[index]["rect"] as! [String: Any]
                    rect[key] = number
                    items[index]["rect"] = rect
                }
                layouts[4]["items"] = items
                object["layouts"] = layouts
                let library = try LayoutFile.decode(JSONSerialization.data(withJSONObject: object))
                for layout in library.layouts { XCTAssertEqual(layout.problems, [], "\(key) \(number)") }
            }
        }
    }

    func testADamagedFileIsNotTakenForABackup() throws {
        try storage.save(edited())
        try write("garbage", to: storage.file)
        try storage.save(.standard)
        XCTAssertFalse(FileManager.default.fileExists(atPath: storage.backup.path))
    }

    // MARK: Store

    func testTheStoreSavesAndTells() throws {
        let store = LayoutStore(storage: storage)
        var changes = 0
        store.onChange = { changes += 1 }
        try store.activate("horizontal")
        try store.activate("horizontal")
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(LayoutStore(storage: storage).active.template, .horizontal)
    }

    // MARK: Apps

    func testAppsAreRememberedPerAppleTV() {
        let file = directory.appendingPathComponent("apps.json")
        var cache = InstalledAppsCache(file: file)
        let first = [RemoteApp(bundleID: "a", name: "A")], second = [RemoteApp(bundleID: "b", name: "B")]
        cache.store(first, for: "living-room")
        cache.store(second, for: "bedroom")
        cache.store([], for: "bedroom")
        let read = InstalledAppsCache(file: file)
        XCTAssertEqual(read.apps(for: "living-room"), first)
        XCTAssertEqual(read.apps(for: "bedroom"), second)
        XCTAssertEqual(read.apps(for: nil), second)
        XCTAssertEqual(read.apps(for: "attic"), [])
    }

    func testAppAvailability() {
        XCTAssertEqual(AppAvailability.of("a", installed: ["a"], connected: true), .available)
        XCTAssertEqual(AppAvailability.of("a", installed: ["b"], connected: true), .missing)
        XCTAssertEqual(AppAvailability.of("a", installed: [], connected: true), .unknown)
        XCTAssertEqual(AppAvailability.of("a", installed: ["b"], connected: false), .unknown)
    }

    func testIconFilesStayInTheirFolder() {
        XCTAssertEqual(InstalledAppsCache.iconFileName(for: "com.example.tv"), "com.example.tv.icon")
        for bad in ["", "../x", "a/b", ".hidden", "a b", String(repeating: "a", count: 300)] {
            XCTAssertNil(InstalledAppsCache.iconFileName(for: bad), bad)
        }
    }
}
