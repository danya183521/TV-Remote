import XCTest

/// Reads the sources and the string catalog, so a new text cannot ship without its Russian version.
final class LocalizationTests: XCTestCase {
    private let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("itsytv")

    private func catalog() throws -> [String: String] {
        struct Catalog: Decodable {
            struct Entry: Decodable { var localizations: [String: Localization]? }
            struct Localization: Decodable { var stringUnit: Unit? }
            struct Unit: Decodable { var value: String }
            var strings: [String: Entry]
        }
        let data = try Data(contentsOf: sources.appendingPathComponent("Resources/Localizable.xcstrings"))
        return try JSONDecoder().decode(Catalog.self, from: data).strings.compactMapValues { $0.localizations?["ru"]?.stringUnit?.value }
    }

    private func usedKeys() throws -> Set<String> {
        let calls = #"(?:\bL|\bText|\bButton|\bLabel|\bToggle|\bSection|\bsection|\bwaiting|\bPicker|\bskipPicker|\bMenu|\bTextField|\bLabeledContent|\bdimension|\.help|\.alert|title:|\bCategory\(id:|\bAddLineButton\(title:|\bInspector(?:Section|Row|Switch|Note|Slider|Button)|\bMeasureField|\bproportion|detail:|\bPictureTile\(title:)"#
        let literal = try NSRegularExpression(pattern: calls + #"[\( ]\s*(?:[^"()]*\? )?"((?:[^"\\]|\\.)*)"(?: : "((?:[^"\\]|\\.)*)")?"#)
        let titles = try NSRegularExpression(pattern: #"case \.\w+: "([A-Z](?:[^"\\]|\\.)*)""#)
        var keys: Set<String> = []
        for folder in ["Editor", "Layout"] {
            for file in try FileManager.default.contentsOfDirectory(at: sources.appendingPathComponent(folder), includingPropertiesForKeys: nil) {
                keys.formUnion(try matches([literal, titles], in: file))
            }
        }
        for file in ["RemoteElements", "RemoteScreenView"] {
            keys.formUnion(try matches([literal, titles], in: sources.appendingPathComponent("UI/\(file).swift")))
        }
        return keys.filter { !$0.contains("\\(") && $0.contains(where: \.isLetter) }
    }

    private func matches(_ patterns: [NSRegularExpression], in file: URL) throws -> [String] {
        let text = try String(contentsOf: file, encoding: .utf8)
        return patterns.flatMap { pattern in
            pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).flatMap { match in
                (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
            }
        }
    }

    func testEveryTextOfTheEditorAndTheRemoteIsTranslated() throws {
        let catalog = try catalog(), keys = try usedKeys()
        XCTAssertGreaterThan(keys.count, 100, "the search in the sources is broken")
        XCTAssertEqual(keys.filter { catalog[$0] == nil && $0 != "Apple TV" }.sorted(), [])
    }

    func testTranslationsKeepTheirPlaceholders() throws {
        func placeholders(_ text: String) -> Int { text.components(separatedBy: "%").count }
        for (key, value) in try catalog() { XCTAssertEqual(placeholders(key), placeholders(value), key) }
    }
}
