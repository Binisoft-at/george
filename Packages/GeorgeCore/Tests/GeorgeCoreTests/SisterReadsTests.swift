import XCTest
import BinisoftKitCore
@testable import GeorgeCore

/// George 2.0: what George reads from Nina's exchange day files and Hera's scores file. The day files have the shape
/// Nina's writer gives them (`ThaliaFeed`: `<metric>-<day>`, German refTitles, origin "app"); all numbers are made up.
final class SisterReadsTests: XCTestCase {
    var group: URL!

    override func setUpWithError() throws {
        group = FileManager.default.temporaryDirectory.appendingPathComponent("sisters-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: group)
    }

    static let titles = ["kcal": ("Kalorien", "kcal"), "protein_g": ("Protein", "g"), "carbs_g": ("Kohlenhydrate", "g"),
                         "fat_g": ("Fett", "g"), "water_ml": ("Wasser", "ml"), "body_weight_kg": ("Gewicht", "kg"), "fiber_g": ("Ballaststoffe", "g")]
    static let checkTitles = ["logged": "Tag erfasst", "kcal_in_band": "Kalorien im Zielbereich", "protein_target": "Protein-Ziel erreicht",
                              "on_plan": "Nach Plan", "water_target": "Wasser-Ziel erreicht"]

    /// A value fact as Nina writes it.
    func value(_ metric: String, _ number: Double, _ day: String, at time: String = "20:05:00", origin: ExchangeOrigin = .app) -> ExchangeFact {
        let (title, unit) = Self.titles[metric] ?? (metric, "")
        return ExchangeFact(id: "\(metric)-\(day)", kind: "value", ref: metric, refTitle: title, value: number, unit: unit, metric: metric,
                            at: "\(day)T\(time)+01:00", origin: origin)
    }

    /// A check Nina met.
    func check(_ ref: String, _ day: String, origin: ExchangeOrigin = .app) -> ExchangeFact {
        ExchangeFact(id: "\(ref)-\(day)", kind: "habit.done", ref: ref, refTitle: Self.checkTitles[ref] ?? ref, at: "\(day)T20:05:00+01:00",
                     origin: origin)
    }

    func file(_ day: String, _ facts: [ExchangeFact], source: String = "nina", generatedAt: String? = nil) -> ExchangeDayFile {
        ExchangeDayFile(source: source, day: day, generatedAt: generatedAt ?? "\(day)T20:05:03+01:00", facts: facts)
    }

    /// A day of Nina's: eaten amounts, water, weight and checks.
    func day(_ day: String, kcal: Double? = nil, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil, water: Double? = nil,
             weight: Double? = nil, checks: [String] = []) -> NinaNutritionDay {
        NinaNutritionDay(day: day, kcal: kcal, proteinG: protein, carbsG: carbs, fatG: fat, waterMl: water, bodyWeightKg: weight, checks: checks)
    }

    // MARK: Nina – one day

    func testADayFromNinasFile() throws {
        let d = "2026-11-22"
        let facts = [
            value("body_weight_kg", 78.4, d, at: "07:12:40"),
            value("body_weight_kg", 79.9, d, at: "06:00:00", origin: .health), // Apple Health: never
            value("carbs_g", 301.5, d), value("kcal", 2540, d), value("kcal", 2540, d), // the same fact twice counts once
            value("protein_g", 151.2, d), value("fat_g", 80.3, d), value("water_ml", 2750, d),
            value("fiber_g", 31, d), // not one of Nina's six
            check("logged", d), check("water_target", d), check("protein_target", d),
            check("on_plan", d, origin: .health),
            ExchangeFact(id: "task-1", kind: "task.done", ref: "grp", refTitle: "Arbeit", origin: .app),
        ]
        let result = try XCTUnwrap(NinaNutrition.day(from: file(d, facts)))
        XCTAssertEqual(result, day(d, kcal: 2540, protein: 151.2, carbs: 301.5, fat: 80.3, water: 2750, weight: 78.4,
                                   checks: ["logged", "protein_target", "water_target"]))
        XCTAssertTrue(result.isLogged)
        XCTAssertTrue(result.met(.proteinTarget))
        XCTAssertFalse(result.met(.onPlan), "a check from Apple Health doesn't count")
        XCTAssertNil(NinaNutrition.day(from: file(d, facts, source: "theo")), "only Nina's files")

        // Amounts add up, the latest weight counts, impossible values are left out, an entered 0 stays 0.
        let odd = try XCTUnwrap(NinaNutrition.day(from: file(d, [
            ExchangeFact(id: "kcal-a", kind: "value", ref: "kcal", value: 400, metric: "kcal", origin: .app),
            ExchangeFact(id: "kcal-b", kind: "value", ref: "kcal", value: 600, metric: "KCAL", origin: .app),
            value("water_ml", 0, d),
            value("protein_g", -5, d),
            value("body_weight_kg", 78.0, d, at: "07:00:00"),
            ExchangeFact(id: "w2", kind: "value", ref: "body_weight_kg", value: 77.8, metric: "body_weight_kg", at: "\(d)T09:00:00+01:00"),
            ExchangeFact(id: "w3", kind: "value", ref: "body_weight_kg", value: 400, metric: "body_weight_kg", at: "\(d)T10:00:00+01:00"),
        ])))
        XCTAssertEqual(odd.kcal, 1000)
        XCTAssertEqual(odd.waterMl, 0)
        XCTAssertNil(odd.proteinG)
        XCTAssertEqual(odd.bodyWeightKg, 77.8)
        XCTAssertEqual(odd.checks, [])
        XCTAssertTrue(NinaNutritionDay(day: d).isEmpty)
    }

    func testDaysFromSeveralFiles() {
        let days = NinaNutrition.days(from: [
            file("2026-11-22", [value("kcal", 1800, "2026-11-22")], generatedAt: "2026-11-22T12:00:00+01:00"),
            file("2026-11-22", [value("kcal", 2500, "2026-11-22")], generatedAt: "2026-11-22T21:00:00+01:00"), // newer
            file("2026-11-22", [value("kcal", 1200, "2026-11-22")], generatedAt: "2026-11-22T08:00:00+01:00"),
            file("2026-11-20", [value("kcal", 2100, "2026-11-20")]),
            file("2026-11-21", []), // a day whose values were removed
            file("2026-11-19", [value("kcal", 9999, "2026-11-19")], source: "finn"),
        ])
        XCTAssertEqual(days.map(\.day), ["2026-11-20", "2026-11-22"])
        XCTAssertEqual(days.map(\.kcal), [2100, 2500])
    }

    // MARK: Nina – the folder

    func testReadingNinasFolder() throws {
        XCTAssertEqual(NinaNutrition.read(groupFolder: group, today: "2026-11-22"), NinaNutritionRead(), "Nina isn't set up")
        let nina = group.appendingPathComponent("Nina", isDirectory: true)
        let days = BinisoftExchange.daysFolder(appFolder: nina)
        try FileManager.default.createDirectory(at: days, withIntermediateDirectories: true)
        func put(_ name: String, _ data: Data) throws { try data.write(to: days.appendingPathComponent(name)) }
        for d in ["2026-11-22", "2026-11-21", "2026-11-15", "2026-11-09", "2026-11-08", "2026-11-23"] {
            try put("\(d).json", file(d, [value("kcal", 2000, d), check("logged", d)]).encoded())
        }
        try put("2026-11-20.json", Data("{not json".utf8))
        try put("2026-11-19.json", file("2026-11-19", [value("kcal", 1, "2026-11-19")], source: "theo").encoded())
        try put("2026-11-18.json", Data(#"{"v":1,"source":"nina","day":"2026-11-18","generatedAt":"2026-11-18T20:00:00+01:00","facts":[{"kind":"value","origin":"app"},{"id":"kcal-2026-11-18","kind":"value","ref":"kcal","refTitle":"Kalorien","metric":"kcal","value":1900,"origin":"app"}]}"#.utf8))
        try put("2026-11-16.json", file("2026-11-17", [value("kcal", 1, "2026-11-17")]).encoded())
        try put("2026-11-14.json", Data(repeating: 0x20, count: NinaNutrition.maxFileSize + 1))
        try put("notes.txt", Data("x".utf8))
        try put(".2026-11-17.json.tmp", Data("x".utf8))
        let source = ExchangeSourceInfo(source: "nina", app: "Nina", appVersion: "1.8.0", generatedAt: "2026-11-22T20:05:03+01:00",
                                        refs: [ExchangeRef(id: "kcal", title: "Kalorien", kind: "metric")])
        try source.encoded().write(to: BinisoftExchange.sourceFileURL(appFolder: nina))

        let read = NinaNutrition.read(groupFolder: group, today: "2026-11-22")
        XCTAssertTrue(read.hasFolder)
        XCTAssertEqual(read.source?.app, "Nina")
        XCTAssertEqual(read.source?.appVersion, "1.8.0")
        XCTAssertEqual(read.days.map(\.day), ["2026-11-09", "2026-11-15", "2026-11-18", "2026-11-21", "2026-11-22"],
                       "today and the 13 days before; nothing ahead")
        XCTAssertEqual(read.days.last?.checks, ["logged"])
        XCTAssertEqual(read.problems, [
            "2026-11-14.json: The file is too large.",
            "2026-11-16.json: The day 2026-11-17 doesn't match the file name 2026-11-16.json.",
            "2026-11-18.json: 1 entry couldn't be read.",
            "2026-11-19.json: The source \u{201C}theo\u{201D} doesn't match the folder \u{201C}Nina\u{201D}.",
            "2026-11-20.json: The file isn't readable JSON.",
        ])
        XCTAssertEqual(NinaNutrition.read(groupFolder: group, today: "2026-11-22", days: 1).days.map(\.day), ["2026-11-22"])
    }

    // MARK: Nina – the summary

    var week: [NinaNutritionDay] {
        [
            day("2026-11-14", kcal: 3000, checks: ["logged"]), // before the window
            day("2026-11-16", kcal: 2400, protein: 150, carbs: 280, fat: 80, water: 2500, weight: 78.6,
                checks: ["kcal_in_band", "logged", "on_plan", "protein_target", "water_target"]),
            day("2026-11-17", kcal: 2200, protein: 140, carbs: 250, fat: 70, water: 2000, checks: ["kcal_in_band", "logged"]),
            day("2026-11-18", kcal: 1200, water: 3000, checks: ["water_target"]), // marked incomplete in Nina
            day("2026-11-19", kcal: 2600, protein: 160, carbs: 300, fat: 90), // coaching paused: no checks
            day("2026-11-20", water: 1500), // only water
            day("2026-11-21", kcal: 2500, protein: 155, carbs: 290, fat: 85, water: 2700, weight: 78.2, checks: ["logged", "protein_target"]),
            day("2026-11-22", kcal: 900, checks: ["logged"]), // today, still running
        ]
    }

    func testSevenDaySummary() {
        let summary = NinaNutrition.summary(of: week, today: "2026-11-22")
        XCTAssertEqual(summary.windowDays, 7)
        XCTAssertEqual(summary.from, "2026-11-16")
        XCTAssertEqual(summary.days.count, 7)
        XCTAssertEqual(summary.averagedDays, 4, "not today, not the incomplete day, not the day with only water")
        XCTAssertEqual(summary.kcal, 2425)
        XCTAssertEqual(summary.proteinG, 151.25)
        XCTAssertEqual(summary.carbsG, 280)
        XCTAssertEqual(summary.fatG, 81.25)
        XCTAssertEqual(summary.waterMl, 2340, "every past day with water")
        XCTAssertEqual(summary.loggedDays, 4)
        XCTAssertEqual(summary.checkDays, [.logged: 4, .kcalInBand: 2, .proteinTarget: 2, .onPlan: 1, .waterTarget: 2])
        XCTAssertEqual(summary.latestWeightKg, 78.2)
        XCTAssertEqual(summary.latestWeightDay, "2026-11-21")
        XCTAssertEqual(summary.weightChangeKg ?? 0, -0.4, accuracy: 1e-9)
        XCTAssertEqual(summary.todaySoFar?.kcal, 900)
        XCTAssertFalse(summary.isEmpty)

        let fortnight = NinaNutrition.summary(of: week, today: "2026-11-22", days: 14)
        XCTAssertEqual(fortnight.from, "2026-11-09")
        XCTAssertEqual(fortnight.averagedDays, 5)
        XCTAssertEqual(fortnight.kcal, 12700.0 / 5)

        let empty = NinaNutrition.summary(of: [], today: "2026-11-22")
        XCTAssertTrue(empty.isEmpty)
        XCTAssertNil(empty.kcal)
        XCTAssertNil(empty.latestWeightKg)
        XCTAssertNil(empty.weightChangeKg)
        XCTAssertEqual(empty.checkDays[.logged], 0)
        XCTAssertNil(NinaNutrition.summary(of: [day("2026-11-21", weight: 78)], today: "2026-11-22").weightChangeKg, "one weigh-in")
    }

    func testNinaForTheAI() {
        let json = NinaNutrition.summary(of: week, today: "2026-11-22").aiSummary()
        XCTAssertEqual(json["source"], "nina")
        XCTAssertEqual(json["window"], ["from": "2026-11-16", "to": "2026-11-22", "days": 7])
        XCTAssertEqual(json["average_per_day"], ["kcal": 2425, "protein_g": 151.3, "carbs_g": 280, "fat_g": 81.3, "water_ml": 2340])
        XCTAssertEqual(json["checks_met_days"], ["logged": 4, "kcal_in_band": 2, "protein_target": 2, "on_plan": 1, "water_target": 2])
        XCTAssertEqual(json["weight"], ["latest_kg": 78.2, "day": "2026-11-21", "change_kg": -0.4])
        XCTAssertEqual(json["today_so_far"], ["day": "2026-11-22", "kcal": 900, "checks": ["logged"]])
        XCTAssertEqual(json["days"]?.arrayValue?.count, 7)
        XCTAssertEqual(json["days"]?[0], ["day": "2026-11-16", "kcal": 2400, "protein_g": 150, "carbs_g": 280, "fat_g": 80, "water_ml": 2500,
                                          "body_weight_kg": 78.6,
                                          "checks": ["kcal_in_band", "logged", "on_plan", "protein_target", "water_target"]])
        XCTAssertEqual(json["days"]?[4], ["day": "2026-11-20", "water_ml": 1500], "only what there is")
        let text = json.jsonString
        XCTAssertEqual(text, NinaNutrition.summary(of: week.reversed(), today: "2026-11-22").aiSummary().jsonString, "byte-stable")
        for german in ["Kalorien", "Tag erfasst", "Gewicht"] { XCTAssertFalse(text.contains(german), german) }
        XCTAssertTrue(text.contains("not Apple Health"))
        let empty = NinaNutrition.summary(of: [], today: "2026-11-22").aiSummary()
        XCTAssertNil(empty["weight"])
        XCTAssertNil(empty["today_so_far"])
        XCTAssertEqual(empty["average_per_day"], AIJSON.emptyObject)
    }

    func testEnglishReasonsForEveryError() {
        let errors: [ExchangeReadError] = [.empty, .notJSON, .notAnObject, .missingField("day"), .wrongType("facts"), .elementNotAnObject,
                                           .unsupportedVersion(0), .sourceMismatch(folder: "Nina", source: "theo"),
                                           .dayMismatch(fileName: "a.json", day: "2026-11-22"), .badDay("x")]
        XCTAssertEqual(Set(errors.map(\.englishReason)).count, errors.count)
        for error in errors {
            XCTAssertNotEqual(error.englishReason, error.reason, "English, not the German original")
            XCTAssertTrue(error.englishReason.hasSuffix("."))
        }
        XCTAssertEqual(NinaNutrition.Check.allCases.map(\.label), ["Day logged", "Calories on target", "Protein target reached", "On plan",
                                                                   "Water target reached"])
    }

    // MARK: Hera

    func heraFile() throws -> HeraScoresFile {
        let data = try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/hera/scores.json"))
        guard case .success(let read) = HeraScoresReader.read(data) else { throw CocoaError(.fileReadCorruptFile) }
        return read.file
    }

    let written = ISO8601DateFormatter().date(from: "2026-12-23T20:05:00Z")!

    func testHeraSummaryLatestDayAndAverages() throws {
        XCTAssertTrue(HeraScoresSummary.isHealthDerived)
        let summary = HeraScoresSummary(file: try heraFile(), today: "2026-12-23", now: written.addingTimeInterval(3600))
        XCTAssertFalse(summary.isStale)
        XCTAssertEqual(summary.days.count, 13)
        XCTAssertEqual(summary.latest?.day, "2026-12-23")
        let week = summary.last7
        XCTAssertEqual(week.windowDays, 7)
        XCTAssertEqual(try XCTUnwrap(week.recovery), Double(74 + 55 + 60 + 67 + 71 + 64 + 68) / 7, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(week.sleep), Double(83 + 61 + 69 + 76 + 80 + 73 + 74) / 7, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(week.mood), 3.5, accuracy: 1e-9)
        XCTAssertEqual(week.nutrition, 71, "only the days with a number")
        XCTAssertEqual(week.counts["nutrition"], 5)
        XCTAssertEqual(week.counts["recovery"], 7)
        XCTAssertEqual(try XCTUnwrap(week.hrvMs), Double(53 + 39 + 43 + 48 + 51 + 46 + 48) / 7, accuracy: 1e-9)
        XCTAssertEqual(week.value(.stress), week.stress)
        XCTAssertEqual(summary.averages(days: 1).recovery, 68)

        // An earlier "today": nothing after it, and the window starts 13 days before.
        let earlier = HeraScoresSummary(file: try heraFile(), today: "2026-12-20", now: written)
        XCTAssertEqual(earlier.days.first?.day, "2026-12-10")
        XCTAssertEqual(earlier.latest?.day, "2026-12-20")
        XCTAssertEqual(earlier.days.count, 10)
        let later = HeraScoresSummary(file: try heraFile(), today: "2026-12-30", now: written)
        XCTAssertEqual(later.days.first?.day, "2026-12-17", "older days drop out of the window")
        XCTAssertEqual(later.latest?.day, "2026-12-23")
        XCTAssertNil(later.last7.recovery, "no day in the last 7")
        XCTAssertEqual(later.last7.counts, [:])
    }

    func testHeraEmptyDaysAndLongWindows() throws {
        var file = try heraFile()
        file.days.append(HeraScoresFile.Day(day: "2026-12-24")) // read from a file with only the day
        let summary = HeraScoresSummary(file: file, today: "2026-12-24", now: written)
        XCTAssertEqual(summary.latest?.day, "2026-12-23", "the newest day with a number")
        XCTAssertEqual(summary.days.map(\.day).first, "2026-12-11", "13 days before the 24th")
        XCTAssertEqual(summary.days.count, 12, "the empty 24th left out")
        let month = summary.averages(days: 30)
        XCTAssertEqual(month.windowDays, 14, "the file holds 14 days")
        XCTAssertEqual(month, summary.averages(days: 14))
        XCTAssertEqual(summary.averages(days: 0).windowDays, 1)
        XCTAssertTrue(HeraRecoveryInputs.isHealthDerived)
    }

    func testHeraFitnessInputs() throws {
        let summary = HeraScoresSummary(file: try heraFile(), today: "2026-12-23", now: written)
        let inputs = summary.fitnessInputs()
        XCTAssertEqual(inputs.windowDays, 14)
        XCTAssertEqual(try XCTUnwrap(inputs.recovery), 849.0 / 13, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(inputs.sleep), 959.0 / 13, accuracy: 1e-9)
        XCTAssertEqual(inputs.recoveryDays, 13)
        XCTAssertEqual(inputs.sleepDays, 13)
        XCTAssertEqual(inputs.latestDay, "2026-12-23")
        XCTAssertTrue(inputs.isUsable)
        let stale = HeraScoresSummary(file: try heraFile(), today: "2026-12-26", now: written.addingTimeInterval(3 * 86_400))
        XCTAssertTrue(stale.isStale)
        XCTAssertFalse(stale.fitnessInputs().isUsable, "Hera stopped writing: no recovery from Hera")
        let empty = HeraScoresSummary(file: HeraScoresFile(appVersion: "1.2.0", generatedAt: "2026-12-23T21:05:00+01:00", timeZone: "UTC"),
                                      today: "2026-12-23", now: written)
        XCTAssertTrue(empty.isEmpty)
        XCTAssertFalse(empty.fitnessInputs().isUsable)
        XCTAssertEqual(empty.fitnessInputs().recoveryDays, 0)
    }

    func testHeraForTheAI() throws {
        let summary = HeraScoresSummary(file: try heraFile(), today: "2026-12-23", now: written)
        let json = summary.aiSummary()
        XCTAssertEqual(json["health_derived"], true)
        XCTAssertEqual(json["source"], "hera")
        XCTAssertEqual(json["stale"], false)
        XCTAssertEqual(json["generated_at"], "2026-12-23T21:05:00+01:00")
        XCTAssertEqual(json["latest"], ["day": "2026-12-23", "recovery": 68, "sleep": 74, "stress": 32, "energy": 64, "strain": 41,
                                        "mood": 3.5, "sleep_min": 431, "hrv_ms": 48, "resting_hr": 56,
                                        "strain_low": 55, "strain_high": 73, "mode": "normal"])
        XCTAssertEqual(json["today"], ["day": "2026-12-23", "in_file": true, "rest_or_sick_day": false, "mode": "normal",
                                       "strain_target": ["low": 55, "high": 73]])
        XCTAssertEqual(json["average_7_days"]?["recovery"], 65.6)
        XCTAssertEqual(json["average_7_days"]?["sleep"], 73.7)
        XCTAssertEqual(json["average_7_days"]?["nutrition"], 71)
        XCTAssertEqual(json["average_7_days"]?["days"], 7)
        XCTAssertEqual(json["days"]?.arrayValue?.count, 13)
        XCTAssertNotNil(json["scales"]?.stringValue)
        XCTAssertEqual(json.jsonString, summary.aiSummary().jsonString, "byte-stable")
    }

    /// Hera's day modes and strain target ranges (format v1, added without a bump): the latest day's, today's and
    /// whether today is a rest or sick day – for George AI's get_recovery and the brief, behind the Health switch.
    func testHeraModesAndStrainTargets() throws {
        let file = try heraFile()
        XCTAssertEqual(file.days.first { $0.day == "2026-12-18" }?.mode, .rest)
        let summary = HeraScoresSummary(file: file, today: "2026-12-23", now: written)
        XCTAssertEqual(summary.latestMode, .normal)
        XCTAssertEqual(summary.latestStrainTarget, HeraScoresSummary.StrainTarget(day: "2026-12-23", low: 55, high: 73))
        XCTAssertEqual(summary.todayMode, .normal)
        XCTAssertEqual(summary.todayStrainTarget, summary.latestStrainTarget)
        XCTAssertFalse(summary.isRestOrSickToday)

        // The rest day (its light range from 0) as "today".
        let rest = HeraScoresSummary(file: file, today: "2026-12-18", now: written)
        XCTAssertEqual(rest.todayMode, .rest)
        XCTAssertEqual(rest.todayStrainTarget, HeraScoresSummary.StrainTarget(day: "2026-12-18", low: 0, high: 30))
        XCTAssertTrue(rest.isRestOrSickToday)
        let restJSON = rest.aiSummary()
        XCTAssertEqual(restJSON["today"]?["rest_or_sick_day"], true)
        XCTAssertEqual(restJSON["today"]?["mode"], "rest")
        XCTAssertEqual(restJSON["latest"]?["strain_high"], 30)

        // A day without mode or range says neither; a day Hera hasn't written yet isn't in the file.
        let plain = HeraScoresSummary(file: file, today: "2026-12-22", now: written)
        XCTAssertNil(plain.todayMode)
        XCTAssertNil(plain.todayStrainTarget)
        XCTAssertFalse(plain.isRestOrSickToday)
        XCTAssertNil(plain.aiSummary()["latest"]?["mode"])
        XCTAssertNil(plain.aiSummary()["today"]?["strain_target"])
        let tomorrow = HeraScoresSummary(file: file, today: "2026-12-24", now: written)
        XCTAssertNil(tomorrow.todayInFile)
        XCTAssertEqual(tomorrow.latestMode, .normal, "the latest day is still the 23rd")
        XCTAssertEqual(tomorrow.aiSummary()["today"], ["day": "2026-12-24", "in_file": false, "rest_or_sick_day": false])

        // Sick and travel; a stale file never says rest or sick.
        var sick = file
        sick.days.append(HeraScoresFile.Day(day: "2026-12-24", strainLow: 0, strainHigh: 20, mode: .sick))
        let sickToday = HeraScoresSummary(file: sick, today: "2026-12-24", now: written)
        XCTAssertTrue(sickToday.isRestOrSickToday)
        XCTAssertEqual(sickToday.latest?.day, "2026-12-24", "a day with only a mode and range counts")
        let stale = HeraScoresSummary(file: sick, today: "2026-12-24", now: written.addingTimeInterval(3 * 86_400))
        XCTAssertTrue(stale.isStale)
        XCTAssertFalse(stale.isRestOrSickToday)
        var travel = file
        travel.days.append(HeraScoresFile.Day(day: "2026-12-24", recovery: 70, mode: .travel))
        XCTAssertFalse(HeraScoresSummary(file: travel, today: "2026-12-24", now: written).isRestOrSickToday)

        // A range needs both ends, low not above high.
        XCTAssertNil(HeraScoresSummary.StrainTarget(HeraScoresFile.Day(day: "2026-12-24", strainLow: 40)))
        XCTAssertNil(HeraScoresSummary.StrainTarget(HeraScoresFile.Day(day: "2026-12-24", strainLow: 60, strainHigh: 40)))
        XCTAssertTrue(HeraScoresSummary.isHealthDerived, "modes and ranges are Hera's, so Health-derived too")
    }

    func testReadingHerasFile() throws {
        XCTAssertNil(HeraScoresSummary.read(groupFolder: group, today: "2026-12-23", now: written).summary)
        XCTAssertEqual(HeraScoresSummary.read(groupFolder: group, today: "2026-12-23", now: written).problems, [])
        let url = HeraScores.fileURL(groupFolder: group)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"v":1,"source":"serena","days":[]}"#.utf8).write(to: url)
        let refused = HeraScoresSummary.read(groupFolder: group, today: "2026-12-23", now: written)
        XCTAssertNil(refused.summary)
        XCTAssertEqual(refused.problems, ["The file doesn't come from Hera (\u{201C}serena\u{201D})."])
        try heraFile().encoded().write(to: url)
        let read = HeraScoresSummary.read(groupFolder: group, today: "2026-12-23", now: written)
        XCTAssertEqual(read.summary?.days.count, 13)
        XCTAssertEqual(read.problems, [])
    }
}
