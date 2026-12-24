import XCTest
import BinisoftKitCore
@testable import GeorgeCore

/// Thalia's `planbasis.json` (ThaliaPlanBasis.swift): a tolerant reader. All text is made up.
final class ThaliaPlanBasisTests: XCTestCase {
    func fixture() throws -> Data {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/thalia/planbasis.json")
        return try Data(contentsOf: url)
    }

    func read(_ text: String) -> Result<ThaliaPlanBasisFile, ThaliaPlanBasisError> {
        ThaliaPlanBasis.read(Data(text.utf8))
    }

    func file(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> ThaliaPlanBasisFile? {
        switch read(text) {
        case .success(let value): return value
        case .failure(let error):
            XCTFail("unexpected failure: \(error)", file: file, line: line)
            return nil
        }
    }

    // MARK: The fixture

    func testFixtureReadsInOrder() throws {
        let read = try ThaliaPlanBasis.read(try fixture()).get()
        XCTAssertEqual(read.version, 1)
        XCTAssertEqual(read.source, "thalia")
        XCTAssertEqual(read.entries.map(\.id), ["A1", "B2", "C3"])
        XCTAssertEqual(read.entries[0].title, "Sport")
        XCTAssertEqual(read.entries[0].kind, .regel)
        XCTAssertEqual(read.entries[1].kind, .progression)
        XCTAssertEqual(read.entries[1].from, "2026-12-01")
        XCTAssertEqual(read.entries[1].to, "2027-03-31")
        XCTAssertNil(read.entries[0].from)
        XCTAssertEqual(read.entries[2].kind, .hinweis)
        XCTAssertEqual(read.generatedAt, ExchangeDate.parse("2026-12-24T09:00:00+01:00"))
        XCTAssertEqual(read.entries[0].modifiedAt, ExchangeDate.parse("2026-12-20T18:00:00+01:00"))
        XCTAssertTrue(read.skipped.isEmpty)
    }

    func testThreeSectionsOneDeletedGivesTheLiveOnesInOrder() {
        let text = """
        {"v":1,"source":"thalia","entries":[
         {"id":"z","title":"Last","text":"x","order":5},
         {"id":"gone","title":"Old","text":"y","order":1,"deletedAt":"2026-12-01T10:00:00+01:00"},
         {"id":"a","title":"First","text":"z","order":0}]}
        """
        XCTAssertEqual(file(text)?.entries.map(\.id), ["a", "z"])
        XCTAssertEqual(file(text)?.skipped, [])
        let flagged = #"{"entries":[{"id":"a","title":"T","deleted":true},{"id":"b","title":"U"}]}"#
        XCTAssertEqual(file(flagged)?.entries.map(\.id), ["b"])
    }

    // MARK: Tolerance

    func testMissingVersionAndEntriesAreFineUnknownFieldsIgnored() {
        XCTAssertEqual(file(#"{"source":"thalia"}"#)?.entries, [])
        XCTAssertEqual(file(#"{}"#)?.version, 1)
        let extra = #"{"v":1,"future":{"a":[1,2]},"entries":[{"id":"a","title":"Sport","color":"red","tags":["x"],"order":"first"}]}"#
        let read = file(extra)
        XCTAssertEqual(read?.entries.count, 1)
        XCTAssertEqual(read?.entries.first?.order, 0, "an order that isn't a number falls back to the position")
        XCTAssertEqual(read?.entries.first?.kindRaw, "")
        XCTAssertNil(read?.entries.first?.kind)
    }

    func testUnknownKindIsKeptRaw() {
        let read = file(#"{"entries":[{"id":"a","title":"Sport","kind":"Ziel"}]}"#)
        XCTAssertEqual(read?.entries.first?.kindRaw, "Ziel")
        XCTAssertNil(read?.entries.first?.kind)
        XCTAssertEqual(file(#"{"entries":[{"id":"a","title":"S","kind":"REGEL"}]}"#)?.entries.first?.kind, .regel)
    }

    func testBadEntriesAreSkippedWithReasons() {
        let text = """
        {"entries":[
         {"id":"ok","title":"Sport","text":"Dreimal pro Woche"},
         "just text",
         {"id":"empty","title":"  ","text":""},
         {"id":"day","title":"Sport","from":"2026-13-01"},
         {"id":"order","title":"Sport","from":"2026-12-10","to":"2026-12-01"},
         {"id":"type","title":5},
         {"id":"ok","title":"Again"},
         {"id":true,"title":"Bad id"}]}
        """
        let read = file(text)
        XCTAssertEqual(read?.entries.map(\.id), ["ok"])
        XCTAssertEqual(read?.skipped, [
            "Section 2: Not a JSON object.",
            "Section 3: It has neither a title nor a text.",
            "Section 4: \u{201C}2026-13-01\u{201D} in \u{201C}from\u{201D} isn't a day (expected YYYY-MM-DD).",
            "Section 5: It ends before it starts.",
            "Section 6: The field \u{201C}title\u{201D} has the wrong type.",
            "Section 7: The id \u{201C}ok\u{201D} appears twice; the first one counts.",
            "Section 8: The field \u{201C}id\u{201D} has the wrong type.",
        ])
    }

    func testMissingIDGetsAPositionIDAndNumbersWork() {
        let read = file(#"{"entries":[{"title":"Sport"},{"id":42,"text":"Gym"},{"id":"","title":"Run"}]}"#)
        XCTAssertEqual(read?.entries.map(\.id), ["section-1", "42", "section-3"])
    }

    func testEmptyDaysAreOpen() {
        let read = file(#"{"entries":[{"id":"a","title":"Sport","from":"","to":" "}]}"#)
        XCTAssertNil(read?.entries.first?.from)
        XCTAssertNil(read?.entries.first?.to)
    }

    func testFilesThatArentAPlanbasis() {
        XCTAssertEqual(ThaliaPlanBasis.read(Data()), .failure(.empty))
        XCTAssertEqual(read("not json"), .failure(.notJSON))
        XCTAssertEqual(read("[1,2]"), .failure(.notAnObject))
        XCTAssertEqual(read(#"{"v":2,"entries":[]}"#), .failure(.newerVersion(2)))
        XCTAssertEqual(read(#"{"v":0}"#), .failure(.unsupportedVersion("0")))
        XCTAssertEqual(read(#"{"v":1.5}"#), .failure(.unsupportedVersion("1.5")))
        XCTAssertEqual(read(#"{"v":"1"}"#), .failure(.wrongType("v")))
        XCTAssertEqual(read(#"{"source":"nina"}"#), .failure(.wrongSource("nina")))
        XCTAssertEqual(read(#"{"source":7}"#), .failure(.wrongType("source")))
        XCTAssertEqual(read(#"{"entries":{"a":1}}"#), .failure(.wrongType("entries")))
        XCTAssertNoThrow(try read(#"{"source":"Thalia"}"#).get(), "the source matches the folder in any case")
        let big = Data(repeating: 0x20, count: ThaliaPlanBasis.maxFileSize + 1)
        XCTAssertEqual(ThaliaPlanBasis.read(big), .failure(.tooLarge))
        for error in [ThaliaPlanBasisError.empty, .tooLarge, .notJSON, .notAnObject, .wrongType("v"), .newerVersion(2),
                      .unsupportedVersion("0"), .wrongSource("x")] {
            XCTAssertFalse(error.englishReason.isEmpty)
            XCTAssertTrue(error.englishReason.hasSuffix("."))
        }
    }

    // MARK: Active range

    func testActiveRangeIsInclusive() {
        let entry = ThaliaPlanBasisEntry(id: "a", title: "Sport", from: "2026-12-01", to: "2026-12-31")
        XCTAssertFalse(entry.isActive(on: "2026-11-30"))
        XCTAssertTrue(entry.isActive(on: "2026-12-01"))
        XCTAssertTrue(entry.isActive(on: "2026-12-31"))
        XCTAssertFalse(entry.isActive(on: "2027-01-01"))
        XCTAssertTrue(ThaliaPlanBasisEntry(id: "b", title: "x").isActive(on: "1999-01-01"))
        let file = ThaliaPlanBasisFile(entries: [entry, ThaliaPlanBasisEntry(id: "b", title: "x", to: "2026-11-01")])
        XCTAssertEqual(file.active(on: "2026-12-24").map(\.id), ["a"])
    }

    func testHeadingAndStartDay() {
        XCTAssertEqual(ThaliaPlanBasisEntry(id: "a", title: " Sport ", text: "x").heading, "Sport")
        XCTAssertEqual(ThaliaPlanBasisEntry(id: "a", text: "- Dreimal pro Woche\nmehr").heading, "Dreimal pro Woche")
        let vienna = TimeZone(identifier: "Europe/Vienna")!
        let changed = ExchangeDate.parse("2026-12-20T23:30:00Z")
        XCTAssertEqual(ThaliaPlanBasisEntry(id: "a", title: "x", modifiedAt: changed).startDay(timeZone: vienna), "2026-12-21")
        XCTAssertEqual(ThaliaPlanBasisEntry(id: "a", title: "x", from: "2026-12-01", modifiedAt: changed).startDay(timeZone: vienna), "2026-12-01")
        XCTAssertNil(ThaliaPlanBasisEntry(id: "a", title: "x").startDay())
        XCTAssertEqual(ThaliaPlanBasisEntry.Kind.progression.label, "Progression")
    }

    // MARK: The folder

    func testReadFromTheGroupFolder() throws {
        let group = FileManager.default.temporaryDirectory.appendingPathComponent("planbasis-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: group) }
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)

        var read = ThaliaPlanBasis.read(groupFolder: group)
        XCTAssertEqual(read.state, .notShared)
        XCTAssertFalse(read.hasThalia)
        XCTAssertTrue(read.problems.isEmpty, "no file is not a problem")

        let url = ThaliaPlanBasis.fileURL(groupFolder: group)
        XCTAssertEqual(url.path, group.appendingPathComponent("Thalia/exchange/planbasis.json").path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        read = ThaliaPlanBasis.read(groupFolder: group)
        XCTAssertEqual(read.state, .notShared)
        XCTAssertTrue(read.hasThalia)

        try fixture().write(to: url)
        read = ThaliaPlanBasis.read(groupFolder: group)
        XCTAssertEqual(read.state, .shared)
        XCTAssertEqual(read.file?.entries.count, 3)
        XCTAssertTrue(read.problems.isEmpty)

        try Data("{".utf8).write(to: url)
        read = ThaliaPlanBasis.read(groupFolder: group)
        XCTAssertEqual(read.state, .unreadable)
        XCTAssertNil(read.file)
        XCTAssertEqual(read.problems, ["planbasis.json: The file isn't readable JSON."])

        try Data(#"{"entries":[{"id":"a"},{"id":"b","title":"Sport"}]}"#.utf8).write(to: url)
        read = ThaliaPlanBasis.read(groupFolder: group)
        XCTAssertEqual(read.state, .shared)
        XCTAssertEqual(read.problems, ["planbasis.json: Section 1: It has neither a title nor a text."])
        XCTAssertEqual(ThaliaPlanBasisRead.notSharedLine, "Thalia doesn't share your Planbasis yet.")
    }
}
