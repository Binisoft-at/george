import XCTest
@testable import GeorgeCore

/// Hera → George, the device-only scores file (`HeraScoresFormat.swift`, copied verbatim into Hera). The test file is
/// Fixtures/hera/scores.json; all numbers are made up.
final class HeraScoresTests: XCTestCase {
    var group: URL!

    override func setUpWithError() throws {
        group = FileManager.default.temporaryDirectory.appendingPathComponent("group-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: group)
    }

    func fixture() throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/hera/scores.json"))
    }

    func read(_ json: String) -> Result<HeraScoresRead, HeraScoresReadError> { HeraScoresReader.read(Data(json.utf8)) }

    let head = #""v":1,"source":"hera","app":"Hera","appVersion":"1.2.0","generatedAt":"2026-12-23T21:05:00+01:00","timeZone":"Europe/Vienna""#

    func days(_ list: String) -> Result<HeraScoresRead, HeraScoresReadError> { read("{\(head),\"days\":[\(list)]}") }

    // MARK: The test file

    func testTheTestFileReadsWithoutSkipsAndIsWrittenByteForByte() throws {
        let data = try fixture()
        guard case .success(let read) = HeraScoresReader.read(data) else { return XCTFail("the test file") }
        XCTAssertEqual(read.skipped, [])
        let file = read.file
        XCTAssertEqual(file.v, 1)
        XCTAssertEqual(file.source, "hera")
        XCTAssertEqual(file.app, "Hera")
        XCTAssertEqual(file.appVersion, "1.2.0")
        XCTAssertEqual(file.timeZone, "Europe/Vienna")
        XCTAssertEqual(file.generatedDate, ISO8601DateFormatter().date(from: "2026-12-23T20:05:00Z"))
        XCTAssertEqual(file.days.count, 13)
        XCTAssertEqual(file.days.first?.day, "2026-12-10")
        XCTAssertNil(file.day("2026-12-15"), "a gap is unknown, never 0")
        XCTAssertEqual(file.days.map(\.day), file.days.map(\.day).sorted())
        XCTAssertEqual(file.latest, HeraScoresFile.Day(day: "2026-12-23", recovery: 68, sleep: 74, stress: 32, energy: 64, strain: 41,
                                                       nutrition: nil, mood: 3.5, sleepMin: 431, hrvMs: 48, restingHR: 56,
                                                       strainLow: 55, strainHigh: 73, mode: .normal))
        XCTAssertEqual(file.day("2026-12-18")?.mode, .rest)
        XCTAssertEqual(file.day("2026-12-18")?.strainLow, 0, "a rest day's light range starts at 0")
        XCTAssertNil(file.day("2026-12-17")?.mode, "no mode = Hera doesn't say")
        XCTAssertEqual(file.day("2026-12-13")?.mood, nil)
        XCTAssertEqual(file.day("2026-12-12")?.mood, 4)
        XCTAssertEqual(file.latest?.score(.recovery), 68)
        XCTAssertEqual(try file.encoded(), data, "Hera's writer gives exactly these bytes")
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("\n"))
        XCTAssertTrue(text.hasPrefix(#"{"app":"Hera","appVersion":"1.2.0","days":[{"day":"2026-12-10","energy":58,"#), "keys sorted")
    }

    func testConstantsAndPlaces() {
        XCTAssertEqual(HeraScores.version, 1)
        XCTAssertEqual(HeraScores.source, "hera")
        XCTAssertEqual(HeraScores.appGroup, BinisoftExchange.appGroup)
        XCTAssertEqual(HeraScores.appFolderName, "Hera")
        XCTAssertEqual(HeraScores.folderName, "sisters")
        XCTAssertEqual(HeraScores.fileName, "scores.json")
        XCTAssertEqual(HeraScores.changedNotification, "at.binisoft.hera.sisters.changed")
        XCTAssertEqual(HeraScores.keepDays, 14)
        XCTAssertEqual(HeraScores.fileURL(groupFolder: group).path, group.path + "/Hera/sisters/scores.json")
        XCTAssertEqual(HeraScores.fileURL(appFolder: HeraScores.appFolder(groupFolder: group)), HeraScores.fileURL(groupFolder: group))
        XCTAssertEqual(HeraScores.oldestDay(today: "2026-12-23"), "2026-12-10")
        XCTAssertEqual(HeraScores.oldestDay(today: "2026-03-05"), "2026-02-20")
        XCTAssertEqual(HeraScores.day("2028-03-01", adding: -1), "2028-02-29")
        XCTAssertNil(HeraScores.day("2026-02-30", adding: 1))
        XCTAssertTrue(HeraScores.isDay("2026-12-23"))
        for text in ["2026-13-01", "2026-12-32", "26-12-01", "2026-1-01", "2026-12-0a", ""] { XCTAssertFalse(HeraScores.isDay(text), text) }
    }

    func testHeraWritesOnlyWhileAReaderIsSetUp() throws {
        XCTAssertFalse(HeraScores.isReaderSetUp(groupFolder: group))
        try Data("x".utf8).write(to: group.appendingPathComponent("George"))
        XCTAssertFalse(HeraScores.isReaderSetUp(groupFolder: group), "a file named George is no folder")
        try FileManager.default.removeItem(at: group.appendingPathComponent("George"))
        try FileManager.default.createDirectory(at: group.appendingPathComponent("Serena", isDirectory: true), withIntermediateDirectories: true)
        XCTAssertFalse(HeraScores.isReaderSetUp(groupFolder: group), "Serena doesn't read the file")
        try FileManager.default.createDirectory(at: group.appendingPathComponent("Nina", isDirectory: true), withIntermediateDirectories: true)
        XCTAssertTrue(HeraScores.isReaderSetUp(groupFolder: group), "Nina reads it too")
        try FileManager.default.removeItem(at: group.appendingPathComponent("Nina"))
        XCTAssertFalse(HeraScores.isReaderSetUp(groupFolder: group))
        try FileManager.default.createDirectory(at: group.appendingPathComponent("George", isDirectory: true), withIntermediateDirectories: true)
        XCTAssertTrue(HeraScores.isReaderSetUp(groupFolder: group))
        XCTAssertEqual(HeraScores.readerFolderNames, ["George", "Nina"])
    }

    func testReadingTheFileOnDisk() throws {
        let url = HeraScores.fileURL(groupFolder: group)
        XCTAssertNil(HeraScoresReader.read(fileAt: url), "no file: Hera isn't delivering")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fixture().write(to: url, options: .atomic)
        guard case .success(let read)? = HeraScoresReader.read(fileAt: url) else { return XCTFail("the file on disk") }
        XCTAssertEqual(read.file.days.count, 13)
        try Data(repeating: 0x20, count: HeraScores.maxFileSize + 1).write(to: url)
        guard case .failure(.tooLarge)? = HeraScoresReader.read(fileAt: url) else { return XCTFail("too large") }
        XCTAssertEqual(HeraScoresReadError.tooLarge(300 * 1024).reason, "The file is too large (300 KB).")
    }

    // MARK: Refused files

    func testBrokenFilesAreRefusedWithTheirReason() {
        func refused(_ json: String) -> HeraScoresReadError? {
            if case .failure(let error) = read(json) { return error }
            return nil
        }
        XCTAssertEqual(refused(""), .empty)
        XCTAssertEqual(refused(" \n\t"), .empty)
        XCTAssertEqual(refused("{nope"), .notJSON)
        XCTAssertEqual(refused("[]"), .notAnObject)
        XCTAssertEqual(refused(#"{"v":1,"days":[]}"#), .missingField("source"))
        XCTAssertEqual(refused(#"{"v":1,"source":"serena","days":[]}"#), .wrongSource("serena"))
        XCTAssertEqual(refused(#"{"v":0,"source":"hera","days":[]}"#), .unsupportedVersion(0))
        XCTAssertEqual(refused(#"{"v":2,"source":"hera","days":[]}"#), .newerVersion(2))
        XCTAssertEqual(refused(#"{"v":1,"source":"hera"}"#), .missingField("days"))
        XCTAssertEqual(refused(#"{"v":1,"source":"hera","days":{}}"#), .wrongType("days"))
        XCTAssertEqual(refused(String(repeating: " ", count: HeraScores.maxFileSize) + "{}"), .tooLarge(HeraScores.maxFileSize + 2))
        for error: HeraScoresReadError in [.empty, .notJSON, .notAnObject, .missingField("days"), .wrongType("days"), .elementNotAnObject,
                                           .newerVersion(2), .unsupportedVersion(0), .wrongSource("x"), .tooLarge(1)] {
            XCTAssertFalse(error.reason.isEmpty)
        }
        XCTAssertEqual(HeraScoresReadError.newerVersion(2).reason, "The file has a newer format (2). Hera is newer – please update this app.")
        // Tolerated: no app or zone, an empty list, the source in capitals, `v` as text, unknown fields.
        guard case .success(let read) = read(#"{"v":"1","source":"HERA","days":[],"later":{"x":1}}"#) else { return XCTFail("tolerant") }
        XCTAssertEqual(read.file.source, "hera")
        XCTAssertEqual(read.file.days, [])
        XCTAssertEqual(read.file.app, "")
        XCTAssertTrue(read.file.isStale(at: Date()), "no generatedAt: stale")
    }

    // MARK: Skipped days

    func testBrokenDaysAreSkippedWithTheirReasonAndTheRestStays() throws {
        let list = [
            #"{"day":"2026-12-22","recovery":64}"#,
            #"{"recovery":60}"#,
            #"{"day":"2026-13-40","recovery":60}"#,
            #"7"#,
            #"{"day":"2026-12-21","recovery":140}"#,
            #"{"day":"2026-12-20","recovery":"high"}"#,
            #"{"day":"2026-12-19","mood":6}"#,
            #"{"day":"2026-12-18","sleepMin":2000}"#,
            #"{"day":"2026-12-17","hrvMs":0}"#,
            #"{"day":"2026-12-16","restingHR":300}"#,
            #"{"day":"2026-12-22","recovery":10}"#,
            #"{"day":"2026-12-14","stress":-1,"recovery":50}"#,
            #"{"day":"2026-12-13","recovery":true}"#,
            #"{"day":"2026-12-12","recovery":61.6,"sleep":"70","stress":null,"mood":"3,46","sleepMin":412.4,"later":"kept out"}"#,
        ].joined(separator: ",")
        guard case .success(let read) = days(list) else { return XCTFail("the file stays") }
        XCTAssertEqual(read.file.days.map(\.day), ["2026-12-12", "2026-12-22"])
        XCTAssertEqual(read.file.day("2026-12-22")?.recovery, 64, "the first of a repeated day counts")
        XCTAssertEqual(read.file.day("2026-12-12"), HeraScoresFile.Day(day: "2026-12-12", recovery: 62, sleep: 70, mood: 3.5, sleepMin: 412),
                       "decimals rounded, numbers as text, null = no number")
        XCTAssertEqual(read.skipped, [
            "Day 2: The field \u{201C}day\u{201D} is missing.",
            "Day 3: \u{201C}2026-13-40\u{201D} isn't a day (expected YYYY-MM-DD).",
            "Day 4: Not a JSON object.",
            "Day 2026-12-21: recovery 140 is not between 0 and 100.",
            "Day 2026-12-20: recovery isn't a number.",
            "Day 2026-12-19: mood 6.0 is not between 1 and 5.",
            "Day 2026-12-18: sleepMin 2000 is not between 0 and 1440.",
            "Day 2026-12-17: hrvMs 0 is not between 1 and 300.",
            "Day 2026-12-16: restingHR 300 is not between 20 and 250.",
            "Day 2026-12-22: It appears twice; the first one counts.",
            "Day 2026-12-14: stress -1 is not between 0 and 100.",
            "Day 2026-12-13: recovery isn't a number.",
        ])
    }

    func testEdgesOfTheRanges() throws {
        guard case .success(let read) = days(#"{"day":"2026-12-20","recovery":0,"sleep":100,"mood":1,"sleepMin":0,"hrvMs":1,"restingHR":250},"#
                                             + #"{"day":"2026-12-21","recovery":100.4,"mood":5.04,"sleepMin":1440,"hrvMs":300,"restingHR":20}"#) else {
            return XCTFail("edges")
        }
        XCTAssertEqual(read.skipped, [])
        XCTAssertEqual(read.file.days.map(\.recovery), [0, 100])
        XCTAssertEqual(read.file.days.map(\.mood), [1, 5])
        XCTAssertEqual(HeraScores.score(72.5), 73)
        XCTAssertEqual(HeraScores.score(-0.4), 0)
        XCTAssertNil(HeraScores.score(100.6))
        XCTAssertNil(HeraScores.score(.nan))
        XCTAssertNil(HeraScores.score(nil))
        XCTAssertEqual(HeraScores.mood(3.46), 3.5)
        XCTAssertNil(HeraScores.mood(0.9))
        XCTAssertNil(HeraScores.mood(.infinity))
    }

    func testStrainRangeAndModeAreReadTolerantly() throws {
        func day(_ fields: String) -> HeraScoresRead? {
            let data = Data(("{" + head + #","days":[{"day":"2026-12-23","recovery":60"# + fields + "}]}").utf8)
            guard case .success(let read) = HeraScoresReader.read(data) else { return nil }
            return read
        }
        let both = try XCTUnwrap(day(#","strainLow":40,"strainHigh":70,"mode":"SICK""#))
        XCTAssertEqual(both.file.latest?.strainLow, 40)
        XCTAssertEqual(both.file.latest?.strainHigh, 70)
        XCTAssertEqual(both.file.latest?.mode, .sick, "mode is read case-insensitively")
        let unknownMode = try XCTUnwrap(day(#","mode":"holiday""#))
        XCTAssertNil(unknownMode.file.latest?.mode, "a mode from a newer Hera reads as none, the day stays")
        XCTAssertEqual(unknownMode.skipped, [])
        let upsideDown = try XCTUnwrap(day(#","strainLow":80,"strainHigh":20"#))
        XCTAssertNil(upsideDown.file.latest?.strainLow, "a range upside down is no range")
        XCTAssertNil(upsideDown.file.latest?.strainHigh)
        let half = try XCTUnwrap(day(#","strainLow":30"#))
        XCTAssertNil(half.file.latest?.strainLow, "one end alone is no range")
        let outside = try XCTUnwrap(day(#","strainHigh":140"#))
        XCTAssertEqual(outside.file.days.count, 0, "a range end outside 0–100 skips the day like a score does")
        XCTAssertEqual(outside.skipped.count, 1)
        // A day with only a mode is not empty: a sick day without numbers still tells the reader something.
        let sickOnly = HeraScoresFile.Day(day: "2026-12-23", mode: .sick)
        XCTAssertFalse(sickOnly.isEmpty)
        let built = HeraScoresFile(appVersion: "1.2.0", generatedAt: "2026-12-23T21:05:00+01:00", timeZone: "Europe/Vienna",
                                   days: [sickOnly, HeraScoresFile.Day(day: "2026-12-22", strain: 50, strainLow: 90, strainHigh: 10)])
        let trimmed = built.trimmed(today: "2026-12-23")
        XCTAssertEqual(trimmed.days.map(\.day), ["2026-12-22", "2026-12-23"])
        XCTAssertNil(trimmed.days.first?.strainLow, "Hera never writes an upside-down range")
        guard case .success(let back) = HeraScoresReader.read(try trimmed.encoded()) else { return XCTFail("round trip") }
        XCTAssertEqual(back.file.days, trimmed.days)
        XCTAssertEqual(back.skipped, [])
    }

    // MARK: Hera's writing helpers

    func testTrimmedKeepsTheWindowOneDayEachAndNoEmptyDays() {
        let file = HeraScoresFile(appVersion: "1.2.0", generatedAt: "2026-12-23T21:05:00+01:00", timeZone: "Europe/Vienna", days: [
            .init(day: "2026-12-24", recovery: 70), // tomorrow
            .init(day: "2026-12-23", recovery: 60),
            .init(day: "2026-12-23", recovery: 66), // the last one given wins
            .init(day: "2026-12-22"), // nothing
            .init(day: "2026-12-10", sleep: 70), // 13 days before: in
            .init(day: "2026-12-09", sleep: 71), // 14 days before: out
            .init(day: "2026-02-30", sleep: 72), // no day
        ])
        let trimmed = file.trimmed(today: "2026-12-23")
        XCTAssertEqual(trimmed.days.map(\.day), ["2026-12-10", "2026-12-23"])
        XCTAssertEqual(trimmed.day("2026-12-23")?.recovery, 66)
        XCTAssertEqual(trimmed.appVersion, "1.2.0")
        XCTAssertTrue(HeraScoresFile.Day(day: "2026-12-22").isEmpty)
        XCTAssertFalse(HeraScoresFile.Day(day: "2026-12-22", restingHR: 55).isEmpty)
    }

    /// What Hera writes reads back exactly: one odd value is left out on writing instead of the reader skipping the day.
    func testTrimmedNormalizesSoTheReaderSkipsNothing() throws {
        let odd = HeraScoresFile.Day(day: "2026-12-23", recovery: 68, sleep: 101, stress: -3, energy: 64, strain: 41, nutrition: 70,
                                     mood: 3.46, sleepMin: 1500, hrvMs: 320, restingHR: 19)
        XCTAssertEqual(odd.normalized, HeraScoresFile.Day(day: "2026-12-23", recovery: 68, energy: 64, strain: 41, nutrition: 70, mood: 3.5))
        XCTAssertEqual(HeraScoresFile.Day(day: "2026-12-22", mood: 0.4).normalized, HeraScoresFile.Day(day: "2026-12-22"))
        let edges = HeraScoresFile.Day(day: "2026-12-21", recovery: 0, sleep: 100, mood: 5, sleepMin: 0, hrvMs: 300, restingHR: 20)
        XCTAssertEqual(edges.normalized, edges, "the edges stay")

        let built = HeraScoresFile(appVersion: "1.2.0", generatedAt: "2026-12-23T07:00:00+01:00", timeZone: "Europe/Vienna", days: [
            odd, .init(day: "2026-12-22", hrvMs: 0), edges,
        ])
        let file = built.trimmed(today: "2026-12-23")
        XCTAssertEqual(file.days.map(\.day), ["2026-12-21", "2026-12-23"], "a day with only an odd value has nothing left")
        let data = try file.encoded()
        guard case .success(let read) = HeraScoresReader.read(data) else { return XCTFail("Hera's own file") }
        XCTAssertEqual(read.skipped, [])
        XCTAssertEqual(read.file, file, "reads back as written")
        var evening = file
        evening.generatedAt = "2026-12-23T21:00:00+01:00"
        XCTAssertFalse(HeraScores.needsWrite(evening, existing: data), "no rewrite on every pass")
        XCTAssertTrue(HeraScores.needsWrite(built, existing: data), "the raw file differs from what was written")
    }

    func testNeedsWriteWhenTheContentChangesOrOnceADay() throws {
        let morning = HeraScoresFile(appVersion: "1.2.0", generatedAt: "2026-12-23T07:00:00+01:00", timeZone: "Europe/Vienna",
                                     days: [.init(day: "2026-12-23", recovery: 68, sleep: 74)])
        XCTAssertTrue(HeraScores.needsWrite(morning, existing: nil))
        XCTAssertTrue(HeraScores.needsWrite(morning, existing: Data("{".utf8)))
        let written = try morning.encoded()
        var evening = morning
        evening.generatedAt = "2026-12-23T21:00:00+01:00"
        XCTAssertFalse(HeraScores.needsWrite(evening, existing: written), "same content, same day")
        XCTAssertTrue(evening.sameContent(as: morning))
        var changed = evening
        changed.days[0].strain = 40
        XCTAssertTrue(HeraScores.needsWrite(changed, existing: written))
        var newVersion = evening
        newVersion.appVersion = "1.3.0"
        XCTAssertTrue(HeraScores.needsWrite(newVersion, existing: written))
        var nextDay = morning
        nextDay.generatedAt = "2026-12-24T06:00:00+01:00"
        XCTAssertTrue(HeraScores.needsWrite(nextDay, existing: written), "the daily heartbeat")
    }

    func testStaleAfterTwoDays() {
        var file = HeraScoresFile(appVersion: "1.2.0", generatedAt: "2026-12-23T21:05:00+01:00", timeZone: "Europe/Vienna")
        let written = ISO8601DateFormatter().date(from: "2026-12-23T20:05:00Z")!
        XCTAssertFalse(file.isStale(at: written.addingTimeInterval(47 * 3600)))
        XCTAssertTrue(file.isStale(at: written.addingTimeInterval(49 * 3600)))
        file.generatedAt = "2026-12-23T20:05:00.250Z"
        XCTAssertFalse(file.isStale(at: written), "fractions are read")
        file.generatedAt = "yesterday"
        XCTAssertTrue(file.isStale(at: written))
    }

    // MARK: Verbatim copy

    /// The file is copied verbatim into Hera: Foundation only, and every name it declares at the top carries the prefix.
    func testTheFormatFileStandsOnItsOwn() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/GeorgeCore/HeraScoresFormat.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        let lines = text.components(separatedBy: "\n")
        XCTAssertEqual(lines.filter { $0.hasPrefix("import ") }, ["import Foundation"])
        let keywords = ["public enum ", "public struct ", "enum ", "struct ", "extension ", "public extension ", "func ", "public func "]
        var names: [String] = []
        for line in lines {
            guard let keyword = keywords.first(where: { line.hasPrefix($0) }) else { continue }
            names.append(String(line.dropFirst(keyword.count).prefix { $0.isLetter || $0.isNumber }))
        }
        XCTAssertEqual(names, ["HeraScores", "HeraScoresKind", "HeraScoresMode", "HeraScoresFile", "HeraScoresReadError", "HeraScoresRead", "HeraScoresReader",
                               "HeraScoresLossy", "HeraScoresField"])
        let code = lines.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
        for word in ["Exchange", "MuscleGroup", "AIJSON", "George" + "Core", "UIKit", "SwiftUI", "HealthKit"] {
            XCTAssertFalse(code.contains(word), "no \(word) in the reference file's code")
        }
    }
}
