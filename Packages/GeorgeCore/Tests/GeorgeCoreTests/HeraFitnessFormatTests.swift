import XCTest
@testable import GeorgeCore

/// The George → Hera fitness file (HeraFitnessFormat.swift, copied verbatim into Hera): the fixture, the
/// builder, round trips, the tolerant reader and the writer's Hera gate. Inline JSON with invented values.
final class HeraFitnessFormatTests: XCTestCase {
    typealias FS = FitnessScore
    let vienna = TimeZone(identifier: "Europe/Vienna")!

    func fixture() throws -> Data {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/hera/fitness.json")
        var data = try Data(contentsOf: url)
        if data.last == 0x0A { data.removeLast() }
        return data
    }

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = vienna
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    static func result(_ score: Double?, coverage: Double, parts: [FS.Part: Double], variant: FS.Variant = .full,
                       goal: TrainingGoal = .fitness) -> FS.Result {
        let partResults = FS.Part.allCases.map { part in
            FS.PartResult(part: part, points: parts[part], confidence: parts[part] == nil ? 0 : 1, weight: FS.weights(for: goal)[part] ?? 0)
        }
        return FS.Result(variant: variant, goal: goal, score: score.map { Int($0.rounded()) }, exactScore: score, coverage: coverage,
                         parts: partResults)
    }

    /// The fixture's three days.
    static var fixtureDays: [FS.DayResult] {
        let noBody: [FS.Part: Double] = [.cardio: 66.2, .strength: 70.8, .consistency: 88, .recovery: 73.6]
        var withBody = noBody
        withBody[.body] = 70.4
        return [
            FS.DayResult(day: "2026-12-20", result: result(71, coverage: 0.80, parts: noBody)),
            FS.DayResult(day: "2026-12-21", result: result(72, coverage: 0.85, parts: withBody)),
            FS.DayResult(day: "2026-12-22", result: result(74, coverage: 0.85, parts: withBody)),
        ]
    }

    // MARK: The fixture

    func testTheBuilderWritesTheFixtureByteForByte() throws {
        let baseline = FS.Baseline(score: 68.2, firstDay: "2026-10-01", lastDay: "2026-10-28", days: 28)
        let file = FS.heraFile(days: Self.fixtureDays, today: "2026-12-22", appVersion: "2.0.0",
                               generatedAt: date(2026, 12, 22, 19, 5), timeZone: vienna, baseline: baseline)
        let written = try file.encoded()
        XCTAssertEqual(String(decoding: written, as: UTF8.self), String(decoding: try fixture(), as: UTF8.self))
        XCTAssertEqual(written, try fixture())
    }

    func testTheFixtureReads() throws {
        let read = try HeraFitnessReader.read(try fixture()).get()
        XCTAssertEqual(read.skipped, [])
        let file = read.file
        XCTAssertEqual(file.v, 1)
        XCTAssertEqual(file.source, "george")
        XCTAssertEqual(file.app, "George")
        XCTAssertEqual(file.appVersion, "2.0.0")
        XCTAssertEqual(file.scoreVersion, "gfs-1")
        XCTAssertEqual(file.goal, "fitness")
        XCTAssertEqual(file.timeZone, "Europe/Vienna")
        XCTAssertEqual(file.generatedDate, date(2026, 12, 22, 19, 5))
        XCTAssertEqual(file.days.map(\.day), ["2026-12-20", "2026-12-21", "2026-12-22"])
        XCTAssertEqual(file.days.map(\.score), [71, 71, 72])
        XCTAssertEqual(file.day("2026-12-20")?.parts, HeraFitnessFile.Parts(cardio: 66, strength: 71, consistency: 88, recovery: 74))
        XCTAssertNil(file.day("2026-12-20")?.parts.body, "no data is missing, never 0")
        let current = try XCTUnwrap(file.current)
        XCTAssertEqual(current.day, "2026-12-22")
        XCTAssertEqual(current.score, 72)
        XCTAssertEqual(current.bandValue, .strong)
        XCTAssertEqual(current.bandValue.title, "Stark")
        XCTAssertEqual(current.baseline, 68)
        XCTAssertEqual(current.change, 4)
        XCTAssertEqual(current.coverage, 85)
        // Decoding the type directly gives the same.
        XCTAssertEqual(try JSONDecoder().decode(HeraFitnessFile.self, from: try fixture()), file)
    }

    func testRoundTrip() throws {
        let files = [
            HeraFitnessFile(appVersion: "2.0.0", generatedAt: "2026-12-22T07:00:00+01:00", timeZone: "Europe/Vienna",
                            scoreVersion: "gfs-1", goal: "strength"),
            HeraFitnessFile(appVersion: "2.0.1", generatedAt: "2026-06-22T07:00:00+02:00", timeZone: "Europe/Vienna",
                            scoreVersion: "gfs-1", goal: "endurance",
                            current: HeraFitnessFile.Current(day: "2026-06-22", score: 39, coverage: 51, parts: HeraFitnessFile.Parts(strength: 0)),
                            days: [HeraFitnessFile.Day(day: "2026-06-21", score: 100, coverage: 100,
                                                       parts: HeraFitnessFile.Parts(cardio: 100, strength: 100, consistency: 100, body: 100, recovery: 100)),
                                   HeraFitnessFile.Day(day: "2026-06-22", score: 39, coverage: 51, parts: HeraFitnessFile.Parts(strength: 0))]),
        ]
        for file in files {
            let data = try file.encoded()
            XCTAssertEqual(try HeraFitnessReader.read(data).get(), HeraFitnessRead(file: file))
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("\\/"))
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("null"), "missing values are left out")
        }
        XCTAssertEqual(files[1].current?.band, "gettingStarted")
        XCTAssertEqual(files[1].days.first?.band, "excellent")
    }

    // MARK: Reading

    static func entry(day: String? = #""2026-12-21""#, score: String? = "72", coverage: String? = "85", band: String? = nil,
                    parts: String? = nil) -> String {
        var members: [String] = []
        if let day { members.append(#""day":\#(day)"#) }
        if let score { members.append(#""score":\#(score)"#) }
        if let coverage { members.append(#""coverage":\#(coverage)"#) }
        if let band { members.append(#""band":\#(band)"#) }
        if let parts { members.append(#""parts":\#(parts)"#) }
        return "{" + members.joined(separator: ",") + "}"
    }

    static func read(_ days: [String], current: String? = nil) throws -> HeraFitnessRead {
        let currentMember = current.map { #","current":\#($0)"# } ?? ""
        return try HeraFitnessReader.read(Data(#"{"v":1,"source":"george","days":[\#(days.joined(separator: ","))]\#(currentMember)}"#.utf8)).get()
    }

    static func failure(_ text: String) -> HeraFitnessReadError? {
        if case .failure(let error) = HeraFitnessReader.read(Data(text.utf8)) { return error }
        return nil
    }

    func testBrokenFilesAreRefusedWithAReason() {
        XCTAssertEqual(Self.failure(""), .empty)
        XCTAssertEqual(Self.failure(" \n\t"), .empty)
        XCTAssertEqual(Self.failure("{"), .notJSON)
        XCTAssertEqual(Self.failure("[1]"), .notAnObject)
        XCTAssertEqual(Self.failure(#"{"v":1,"days":[]}"#), .missingField("source"))
        XCTAssertEqual(Self.failure(#"{"v":1,"source":"serena","days":[]}"#), .wrongSource("serena"))
        XCTAssertEqual(Self.failure(#"{"v":2,"source":"george"}"#), .newerVersion(2))
        XCTAssertEqual(Self.failure(#"{"v":0,"source":"george","days":[]}"#), .unsupportedVersion(0))
        XCTAssertEqual(Self.failure(#"{"v":1,"source":"george"}"#), .missingField("days"))
        for wrong in ["null", "7", #""x""#, "true", "{}"] {
            XCTAssertEqual(Self.failure(#"{"v":1,"source":"george","days":\#(wrong)}"#), .wrongType("days"), wrong)
        }
        // Source in any case, v missing is v1.
        XCTAssertNil(Self.failure(#"{"source":" George ","days":[]}"#))
        XCTAssertEqual(HeraFitnessReadError.missingField("days").reason, "Das Feld \u{201E}days\u{201C} fehlt.")
        XCTAssertEqual(HeraFitnessReadError.wrongSource("serena").reason, "Die Datei stammt nicht von George (\u{201E}serena\u{201C}).")
        XCTAssertEqual(HeraFitnessReadError.newerVersion(2).reason,
                       "Die Datei hat eine neuere Formatversion (2). George ist neuer \u{2013} bitte Hera aktualisieren.")
    }

    func testBrokenDaysAreSkippedWithTheirReason() throws {
        let read = try Self.read([
            Self.entry(day: #""2026-12-01""#, score: "140"),
            Self.entry(day: #""2026-12-02""#, score: "-1"),
            Self.entry(day: #""2026-12-03""#, score: #""x""#),
            Self.entry(day: #""2026-12-04""#, score: "null"),
            Self.entry(day: #""2026-12-05""#, score: nil),
            Self.entry(day: #""2026-12-06""#, coverage: nil),
            Self.entry(day: #""2026-12-07""#, coverage: "101"),
            Self.entry(day: #""2026-12-08""#, parts: #"{"cardio":140}"#),
            Self.entry(day: #""2026-12-09""#, parts: #"{"recovery":"x"}"#),
            Self.entry(day: #""2026-12-10""#, parts: "7"),
            Self.entry(day: nil),
            Self.entry(day: #""2026-13-40""#),
            "7",
            // Tolerated: decimals rounded, numbers as text, unknown or missing band from the score, null parts.
            Self.entry(day: #""2026-12-20""#, score: "71.6", coverage: #""84,6""#, band: #""great""#,
                     parts: #"{"cardio":null,"strength":"70","flexibility":300}"#),
            Self.entry(day: #""2026-12-21""#, score: "39", band: #""excellent""#, parts: "null"),
            Self.entry(day: #""2026-12-19""#, score: "100", coverage: "0"),
        ])
        XCTAssertEqual(read.file.days.map(\.day), ["2026-12-19", "2026-12-20", "2026-12-21"], "sorted by day")
        let tolerated = try XCTUnwrap(read.file.day("2026-12-20"))
        XCTAssertEqual(tolerated.score, 72)
        XCTAssertEqual(tolerated.coverage, 85)
        XCTAssertEqual(tolerated.band, "strong")
        XCTAssertEqual(tolerated.parts, HeraFitnessFile.Parts(strength: 70))
        XCTAssertEqual(read.file.day("2026-12-21")?.band, "excellent", "a known band is kept as written")
        XCTAssertEqual(read.file.day("2026-12-21")?.parts, HeraFitnessFile.Parts())
        XCTAssertEqual(read.skipped, [
            "Tag 2026-12-01: Fitnesswert 140 liegt nicht zwischen 0 und 100.",
            "Tag 2026-12-02: Fitnesswert -1 liegt nicht zwischen 0 und 100.",
            "Tag 2026-12-03: Fitnesswert ist keine Zahl.",
            "Tag 2026-12-04: Fitnesswert ist keine Zahl.",
            "Tag 2026-12-05: Das Feld \u{201E}score\u{201C} fehlt.",
            "Tag 2026-12-06: Das Feld \u{201E}coverage\u{201C} fehlt.",
            "Tag 2026-12-07: Abdeckung 101 liegt nicht zwischen 0 und 100.",
            "Tag 2026-12-08: Teilwert \u{201E}cardio\u{201C} 140 liegt nicht zwischen 0 und 100.",
            "Tag 2026-12-09: Teilwert \u{201E}recovery\u{201C} ist keine Zahl.",
            "Tag 2026-12-10: Das Feld \u{201E}parts\u{201C} hat einen falschen Typ.",
            "Tag 11: Das Feld \u{201E}day\u{201C} fehlt.",
            "Tag 12: \u{201E}2026-13-40\u{201C} ist kein Tag (erwartet JJJJ-MM-TT).",
            "Tag 13: Kein JSON-Objekt.",
        ])
    }

    func testCurrentMayBeMissingAndAnUnreadableOneIsLeftOut() throws {
        let none = try Self.read([Self.entry()])
        XCTAssertNil(none.file.current)
        XCTAssertEqual(none.skipped, [])
        XCTAssertNil(try Self.read([], current: "null").file.current)
        XCTAssertEqual(try Self.read([], current: "null").skipped, [])
        let good = try Self.read([], current: #"{"day":"2026-12-22","score":72,"coverage":85,"baseline":68.4,"change":"4","parts":{"body":70}}"#)
        XCTAssertEqual(good.file.current, HeraFitnessFile.Current(day: "2026-12-22", score: 72, coverage: 85, baseline: 68, change: 4,
                                                                  parts: HeraFitnessFile.Parts(body: 70)))
        let odd = try Self.read([], current: #"{"day":"2026-12-22","score":72,"coverage":85,"change":250}"#)
        XCTAssertNil(odd.file.current?.change, "a change outside ±100 is dropped")
        let bad = try Self.read([Self.entry()], current: #"{"day":"2026-12-22","score":140,"coverage":85}"#)
        XCTAssertNil(bad.file.current)
        XCTAssertEqual(bad.file.days.count, 1)
        XCTAssertEqual(bad.skipped, ["Aktuell: Fitnesswert 140 liegt nicht zwischen 0 und 100."])
        XCTAssertEqual(try Self.read([], current: #"{"day":"2026-12-22","score":72,"coverage":85,"baseline":120}"#).skipped,
                       ["Aktuell: Ausgangswert 120 liegt nicht zwischen 0 und 100."])
        XCTAssertEqual(try Self.read([], current: "7").skipped, ["Aktuell: Das Feld \u{201E}current\u{201C} hat einen falschen Typ."])
    }

    func testDaysAndBands() {
        XCTAssertTrue(HeraFitness.isDay("2028-02-29"))
        XCTAssertFalse(HeraFitness.isDay("2026-02-29"))
        XCTAssertFalse(HeraFitness.isDay("2026-1-01"))
        XCTAssertFalse(HeraFitness.isDay("２０２６-01-01"))
        XCTAssertEqual(HeraFitnessBand.allCases.map(\.title), ["Ausgezeichnet", "Stark", "Solide", "Im Aufbau", "Am Anfang"])
        XCTAssertEqual(HeraFitnessFile.Day(day: "2026-12-22", score: 55, band: "nonsense", coverage: 60).bandValue, .solid)
    }

    // MARK: The builder

    func testTheBuilderKeepsTodayAndThe62DaysBeforeOfTheFullScore() throws {
        let today = "2026-12-22"
        var days: [FS.DayResult] = []
        for back in 0..<90 {
            let day = try XCTUnwrap(BinisoftExchange.day(today, adding: -back))
            // Every fifth day has too little data.
            let score: Double? = back % 5 == 4 ? nil : 60 + Double(back % 7)
            days.append(FS.DayResult(day: day, result: Self.result(score, coverage: score == nil ? 0.4 : 0.7, parts: [.strength: 60, .consistency: 70])))
            days.append(FS.DayResult(day: day, result: Self.result(99, coverage: 1, parts: [.strength: 99], variant: .georgeOnly)))
        }
        days.append(FS.DayResult(day: "2026-12-23", result: Self.result(10, coverage: 1, parts: [.strength: 10])))
        let file = FS.heraFile(days: days, today: today, appVersion: "2.0.0", generatedAt: date(2026, 12, 22, 21), timeZone: vienna)
        XCTAssertEqual(file.days.first?.day, BinisoftExchange.day(today, adding: -62))
        XCTAssertEqual(file.days.last?.day, today, "nothing after today")
        XCTAssertEqual(file.days.count, 63 - (0...62).filter { $0 % 5 == 4 }.count, "days without a score are gaps")
        XCTAssertTrue(file.days.allSatisfy { $0.parts == HeraFitnessFile.Parts(strength: 60, consistency: 70) })
        XCTAssertTrue(file.days.allSatisfy { $0.score < 99 }, "George-only results never go in")
        XCTAssertTrue(file.days.allSatisfy { $0.coverage == 70 })
        // The shown (smoothed) scores, with the history before the window.
        let full = days.filter { $0.result.variant == .full && $0.day <= today }
        let shown = FS.track(full).filter { $0.shown != nil && $0.day >= file.days[0].day }
        XCTAssertEqual(file.days.map(\.score), shown.compactMap(\.shownScore))
        // The baseline from the first 28 days with a score of everything given.
        let baseline = try XCTUnwrap(FS.baseline(full))
        XCTAssertEqual(file.current?.baseline, baseline.rounded)
        XCTAssertEqual(file.current?.change, (file.current?.score ?? 0) - baseline.rounded)
        XCTAssertEqual(file.current?.day, today)
        XCTAssertEqual(file.scoreVersion, "gfs-1")
        XCTAssertEqual(file.goal, "fitness")
        XCTAssertEqual(file.timeZone, "Europe/Vienna")
        XCTAssertEqual(file.generatedAt, "2026-12-22T21:00:00+01:00")
        // Nothing to show: no current, no days – Hera says "not enough data yet".
        let empty = FS.heraFile(days: [FS.DayResult(day: today, result: Self.result(nil, coverage: 0.2, parts: [:]))], today: today,
                                appVersion: "2.0.0", generatedAt: date(2026, 12, 22, 21), timeZone: vienna, goal: .muscle)
        XCTAssertNil(empty.current)
        XCTAssertEqual(empty.days, [])
        XCTAssertEqual(empty.goal, "muscle")
        XCTAssertEqual(try HeraFitnessReader.read(try empty.encoded()).get().file, empty)
    }

    func testTheBuilderFromComputedResults() throws {
        let today = "2026-12-22"
        let days = (0..<10).compactMap { back -> FS.DayResult? in
            guard let day = BinisoftExchange.day(today, adding: -back) else { return nil }
            return FS.DayResult(day: day, result: FS.compute(FitnessScoreTests.person()))
        }
        let file = FS.heraFile(days: days, today: today, appVersion: "2.0.0", generatedAt: date(2026, 12, 22, 21), timeZone: vienna)
        let result = FS.compute(FitnessScoreTests.person())
        XCTAssertEqual(file.days.count, 10)
        XCTAssertEqual(file.current?.score, result.score)
        XCTAssertEqual(file.current?.parts.cardio, result.part(.cardio)?.rounded)
        XCTAssertEqual(file.current?.parts.body, result.part(.body)?.rounded)
        XCTAssertEqual(file.current?.coverage, result.coveragePercent)
        XCTAssertEqual(file.current?.baseline, result.score)
        XCTAssertEqual(file.current?.change, 0)
    }

    // MARK: The writer

    func testTheWriterWritesOnlyWhileHeraIsSetUpAndAsAHeartbeat() throws {
        let group = FileManager.default.temporaryDirectory.appendingPathComponent("hera-fitness-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: group) }
        let appFolder = HeraFitness.appFolder(groupFolder: group)
        let url = HeraFitnessWriter.fileURL(appFolder: appFolder)
        XCTAssertEqual(url.path, group.appendingPathComponent("George/hera/fitness.json").path)
        let file = try HeraFitnessReader.read(try fixture()).get().file

        // No Hera on the device: nothing written.
        XCTAssertFalse(HeraFitness.isHeraSetUp(groupFolder: group))
        XCTAssertEqual(try HeraFitnessWriter.sync(file, groupFolder: group, enabled: true), .unchanged)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        // A file named Hera is no Hera folder.
        try Data().write(to: HeraFitness.heraFolder(groupFolder: group))
        XCTAssertFalse(HeraFitness.isHeraSetUp(groupFolder: group))
        try FileManager.default.removeItem(at: HeraFitness.heraFolder(groupFolder: group))

        try FileManager.default.createDirectory(at: HeraFitness.heraFolder(groupFolder: group), withIntermediateDirectories: true)
        XCTAssertTrue(HeraFitness.isHeraSetUp(groupFolder: group))
        XCTAssertEqual(try HeraFitnessWriter.sync(file, groupFolder: group, enabled: true), .written)
        XCTAssertEqual(try Data(contentsOf: url), try fixture())
        // The same content later the same day: left alone.
        var later = file
        later.generatedAt = "2026-12-22T23:30:00+01:00"
        XCTAssertEqual(try HeraFitnessWriter.sync(later, groupFolder: group, enabled: true), .unchanged)
        XCTAssertEqual(try Data(contentsOf: url), try fixture())
        // New content the same day: written.
        var changed = later
        changed.current?.score = 73
        XCTAssertEqual(try HeraFitnessWriter.sync(changed, groupFolder: group, enabled: true), .written)
        // The next day, same content: written once as a heartbeat.
        var tomorrow = changed
        tomorrow.generatedAt = "2026-12-23T08:00:00+01:00"
        XCTAssertEqual(try HeraFitnessWriter.sync(tomorrow, groupFolder: group, enabled: true), .written)
        XCTAssertEqual(try HeraFitnessReader.read(try Data(contentsOf: url)).get().file, tomorrow)
        // Switched off: the file and its empty folder go.
        XCTAssertEqual(try HeraFitnessWriter.sync(tomorrow, groupFolder: group, enabled: false), .removed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: HeraFitness.folder(appFolder: appFolder).path))
        XCTAssertEqual(try HeraFitnessWriter.sync(tomorrow, groupFolder: group, enabled: false), .unchanged)
        // Hera gone again: a written file is removed.
        XCTAssertEqual(try HeraFitnessWriter.sync(file, groupFolder: group, enabled: true), .written)
        try FileManager.default.removeItem(at: HeraFitness.heraFolder(groupFolder: group))
        XCTAssertEqual(try HeraFitnessWriter.sync(file, groupFolder: group, enabled: true), .removed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testConstants() {
        XCTAssertEqual(HeraFitness.version, 1)
        XCTAssertEqual(HeraFitness.appGroup, "group.at.binisoft.shared")
        XCTAssertEqual(HeraFitness.appFolderName, "George")
        XCTAssertEqual(HeraFitness.folderName, "hera")
        XCTAssertEqual(HeraFitness.fileName, "fitness.json")
        XCTAssertEqual(HeraFitness.source, "george")
        XCTAssertEqual(HeraFitness.changedNotification, "at.binisoft.george.hera.changed")
        XCTAssertEqual(HeraFitness.keepDays, 62)
        XCTAssertEqual(HeraFitness.heraFolderName, "Hera")
        XCTAssertEqual(HeraFitness.appGroup, BinisoftExchange.appGroup)
        XCTAssertEqual(HeraFitness.keepDays, BinisoftExchange.keepDays)
    }
}
