import Foundation
import BinisoftKitCore

// What George reads from its sister apps (George 2.0, docs/PLAN-2.0.md §2) – on this device only, never on the watch:
//
// - Nina: its exchange day files `<group>/Nina/exchange/days/<day>.json`, read with Thalia's `ExchangeReader` (no
//   change in Nina): the day's eaten kcal, protein, carbs and fat, its water, Nina's morning weight and the daily
//   checks the day met (`habit.done`). These are Nina's own entries – facts with origin "health" are dropped – so
//   they aren't Apple Health data; the AI still gets them only behind their own switch (Nina's in Settings → George AI).
//   Nina shares no targets: a missing `kcal_in_band` can mean over or under, so George never says which.
// - Hera: its scores file (HeraScoresFormat.swift) – Health-derived, see SisterReads+Hera.swift.
//
// George's screens are English: they label by metric id and check ref, never with Nina's German `refTitle`.

/// One day of Nina's file as George uses it; nil = Nina has no value that day (an entered 0 stays 0).
public struct NinaNutritionDay: Equatable, Sendable {
    /// "2026-11-22"
    public var day: String
    public var kcal: Double?
    public var proteinG: Double?
    public var carbsG: Double?
    public var fatG: Double?
    public var waterMl: Double?
    /// Nina's morning weigh-in, typed or imported in Nina (never Apple Health).
    public var bodyWeightKg: Double?
    /// The refs of the checks the day met, sorted ("logged", "protein_target" …). Nina writes a check only when met.
    public var checks: [String]

    public init(day: String, kcal: Double? = nil, proteinG: Double? = nil, carbsG: Double? = nil, fatG: Double? = nil,
                waterMl: Double? = nil, bodyWeightKg: Double? = nil, checks: [String] = []) {
        self.day = day
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.waterMl = waterMl
        self.bodyWeightKg = bodyWeightKg
        self.checks = checks
    }

    public func met(_ check: NinaNutrition.Check) -> Bool { checks.contains(check.rawValue) }

    /// Something eaten was logged and the day isn't marked incomplete in Nina.
    public var isLogged: Bool { met(.logged) }

    /// Counts for an average of what was eaten: it has kcal, and Nina says it was logged in full – or Nina judged no
    /// check at all that day (coaching paused). A day marked incomplete without any check can't be told apart.
    public var countsForAverages: Bool { kcal != nil && (isLogged || checks.isEmpty) }

    public var isEmpty: Bool {
        kcal == nil && proteinG == nil && carbsG == nil && fatG == nil && waterMl == nil && bodyWeightKg == nil && checks.isEmpty
    }
}

/// Nina's day files, read and summed up.
public enum NinaNutrition {
    /// Nina's folder in the App Group.
    public static let folderName = "Nina"
    /// "nina"
    public static let source = BinisoftExchange.sourceID(folderName)
    /// The metrics George takes – the six Nina delivers (Nina's `ThaliaFeed.metricIDs`).
    public static let metrics = ["kcal", "protein_g", "carbs_g", "fat_g", "water_ml", "body_weight_kg"]
    /// Nina writes 25–300 kg only; anything else is no weigh-in.
    public static let weightRange = 25.0...300.0
    /// Larger day files are skipped unread, as Thalia and Hera do.
    public static let maxFileSize = 256 * 1024

    /// Nina's daily checks (`habit.done` refs).
    public enum Check: String, CaseIterable, Sendable {
        /// Something eaten was logged and the day isn't marked incomplete.
        case logged
        /// Logged, kcal within ±10 % (at least ±150 kcal) of the day's target.
        case kcalInBand = "kcal_in_band"
        /// Logged, at least 90 % of the day's protein target.
        case proteinTarget = "protein_target"
        /// Logged, kcal in band and protein reached.
        case onPlan = "on_plan"
        /// The day's water reached its target.
        case waterTarget = "water_target"

        /// For George's screens (Nina's own titles are German).
        public var label: String {
            switch self {
            case .logged: return "Day logged"
            case .kcalInBand: return "Calories on target"
            case .proteinTarget: return "Protein target reached"
            case .onPlan: return "On plan"
            case .waterTarget: return "Water target reached"
            }
        }
    }

    /// One day from its file; nil when the file isn't Nina's. Only facts Nina recorded itself (origin "app"), each id
    /// once; amounts add up, the weight is the day's latest.
    public static func day(from file: ExchangeDayFile) -> NinaNutritionDay? {
        guard BinisoftExchange.matches(folder: folderName, source: file.source), BinisoftExchange.isDay(file.day) else { return nil }
        var seen = Set<String>()
        let own = file.facts.filter { $0.isFromApp && seen.insert($0.id).inserted }
        var result = NinaNutritionDay(day: file.day)
        var sums: [String: Double] = [:]
        var weight: (at: Date, value: Double)?
        for fact in own {
            switch fact.knownKind {
            case .habitDone:
                if !fact.ref.isEmpty, !result.checks.contains(fact.ref) { result.checks.append(fact.ref) }
            case .value:
                guard let metric = fact.metric?.lowercased(), metrics.contains(metric),
                      let value = fact.value, value.isFinite, value >= 0 else { continue }
                if metric == "body_weight_kg" {
                    guard weightRange.contains(value) else { continue }
                    let at = fact.date ?? .distantPast
                    if weight.map({ at >= $0.at }) ?? true { weight = (at, value) }
                } else {
                    sums[metric, default: 0] += value
                }
            default:
                continue
            }
        }
        result.kcal = sums["kcal"]
        result.proteinG = sums["protein_g"]
        result.carbsG = sums["carbs_g"]
        result.fatG = sums["fat_g"]
        result.waterMl = sums["water_ml"]
        result.bodyWeightKg = weight?.value
        result.checks.sort()
        return result
    }

    /// The days of Nina's files, ascending, one per day (for a day read twice the newer `generatedAt` wins); days
    /// whose file has nothing left out.
    public static func days(from files: [ExchangeDayFile]) -> [NinaNutritionDay] {
        var newest: [String: ExchangeDayFile] = [:]
        for file in files where BinisoftExchange.matches(folder: folderName, source: file.source) {
            if let old = newest[file.day], (old.generatedDate ?? .distantPast) >= (file.generatedDate ?? .distantPast) { continue }
            newest[file.day] = file
        }
        return newest.keys.sorted().compactMap { newest[$0].flatMap(day(from:)) }.filter { !$0.isEmpty }
    }

    /// Reads `<group>/Nina/exchange` on this device: the day files of `today` and the `days` − 1 days before (each at
    /// most 256 KB) and `source.json`. Problems are kept, in plain English, for Settings.
    public static func read(groupFolder: URL, today: String, days window: Int = 14) -> NinaNutritionRead {
        let manager = FileManager.default
        let appFolder = groupFolder.appendingPathComponent(folderName, isDirectory: true)
        var result = NinaNutritionRead()
        var isFolder: ObjCBool = false
        guard manager.fileExists(atPath: appFolder.path, isDirectory: &isFolder), isFolder.boolValue else { return result }
        result.hasFolder = true
        if let data = try? Data(contentsOf: BinisoftExchange.sourceFileURL(appFolder: appFolder)) {
            switch ExchangeReader.source(data, folder: folderName) {
            case .success(let info): result.source = info
            case .failure(let error): result.problems.append("\(BinisoftExchange.sourceFileName): \(error.englishReason)")
            }
        }
        guard let oldest = BinisoftExchange.day(today, adding: -(max(1, window) - 1)) else { return result }
        let folder = BinisoftExchange.daysFolder(appFolder: appFolder)
        let names = ((try? manager.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
        var files: [ExchangeDayFile] = []
        for name in names {
            guard let day = BinisoftExchange.day(fromFileName: name), day >= oldest, day <= today else { continue }
            let url = folder.appendingPathComponent(name)
            guard (fileSize(url) ?? 0) <= maxFileSize else {
                result.problems.append("\(name): The file is too large.")
                continue
            }
            guard let data = try? Data(contentsOf: url) else { continue }
            switch ExchangeReader.dayFile(data, folder: folderName, fileName: name) {
            case .success(let read):
                files.append(read.file)
                if !read.skipped.isEmpty {
                    result.problems.append("\(name): \(read.skipped.count == 1 ? "1 entry" : "\(read.skipped.count) entries") couldn't be read.")
                }
            case .failure(let error):
                result.problems.append("\(name): \(error.englishReason)")
            }
        }
        result.days = days(from: files)
        return result
    }

    static func fileSize(_ url: URL) -> Int? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        switch attributes[.size] {
        case let size as Int: return size
        case let size as UInt64: return Int(clamping: size)
        case let size as NSNumber: return size.intValue
        default: return nil
        }
    }

    /// The last `days` days up to `today` (`today` included as it stands, but kept out of the averages: it is still running).
    public static func summary(of days: [NinaNutritionDay], today: String, days window: Int = 7) -> NinaNutritionSummary {
        NinaNutritionSummary(days: days, today: today, window: window)
    }
}

/// What a read of Nina's folder found.
public struct NinaNutritionRead: Equatable, Sendable {
    /// Ascending, one per day.
    public var days: [NinaNutritionDay] = []
    /// Nina's `source.json` (app, version, `generatedAt` – Nina writes it at least once a day while it delivers).
    public var source: ExchangeSourceInfo?
    /// "2026-11-22.json: The file isn't readable JSON."
    public var problems: [String] = []
    /// `<group>/Nina` exists: Nina was set up on this device.
    public var hasFolder = false

    public init(days: [NinaNutritionDay] = [], source: ExchangeSourceInfo? = nil, problems: [String] = [], hasFolder: Bool = false) {
        self.days = days
        self.source = source
        self.problems = problems
        self.hasFolder = hasFolder
    }
}

/// A 7- or 14-day look at Nina's days.
public struct NinaNutritionSummary: Equatable, Sendable {
    public var today: String
    public var windowDays: Int
    /// The window's first day.
    public var from: String
    /// The window's days with something, ascending (today included).
    public var days: [NinaNutritionDay]
    /// Days before today that count for the food averages (`NinaNutritionDay.countsForAverages`).
    public var averagedDays: Int
    /// Averages per day over the `averagedDays` – each over those of them that have it (a day of quick entries with
    /// calories only has no protein).
    public var kcal: Double?
    public var proteinG: Double?
    public var carbsG: Double?
    public var fatG: Double?
    /// Average over the days before today with water logged.
    public var waterMl: Double?
    /// Days logged in full (today included).
    public var loggedDays: Int
    /// Days each check was met (today included); every check is listed, 0 too.
    public var checkDays: [NinaNutrition.Check: Int]
    /// The newest weigh-in of the window and its day.
    public var latestWeightKg: Double?
    public var latestWeightDay: String?
    /// Newest minus oldest weigh-in of the window; nil with fewer than two.
    public var weightChangeKg: Double?

    public init(days all: [NinaNutritionDay], today: String, window: Int) {
        let window = max(1, window)
        self.today = today
        windowDays = window
        from = BinisoftExchange.day(today, adding: -(window - 1)) ?? today
        let start = from
        days = all.filter { $0.day >= start && $0.day <= today && !$0.isEmpty }.sorted { $0.day < $1.day }
        let past = days.filter { $0.day < today }
        let eaten = past.filter(\.countsForAverages)
        averagedDays = eaten.count
        func average(_ values: [Double?]) -> Double? {
            let present = values.compactMap { $0 }
            return present.isEmpty ? nil : present.reduce(0, +) / Double(present.count)
        }
        kcal = average(eaten.map(\.kcal))
        proteinG = average(eaten.map(\.proteinG))
        carbsG = average(eaten.map(\.carbsG))
        fatG = average(eaten.map(\.fatG))
        waterMl = average(past.map(\.waterMl))
        loggedDays = days.filter(\.isLogged).count
        let counted = days
        checkDays = Dictionary(uniqueKeysWithValues: NinaNutrition.Check.allCases.map { check in
            (check, counted.filter { $0.met(check) }.count)
        })
        let weighed = days.filter { $0.bodyWeightKg != nil }
        latestWeightKg = weighed.last?.bodyWeightKg
        latestWeightDay = weighed.last?.day
        if weighed.count >= 2, let first = weighed.first?.bodyWeightKg, let last = weighed.last?.bodyWeightKg {
            weightChangeKg = last - first
        }
    }

    /// Nina has nothing in the window.
    public var isEmpty: Bool { days.isEmpty }

    /// Today as it stands (still running).
    public var todaySoFar: NinaNutritionDay? { days.first { $0.day == today } }

    /// For George AI's `get_nutrition` (behind Nina's switch): the averages, checks, weight and the days, rounded as
    /// Nina shows them (kcal and ml whole, grams and kg to 0.1).
    public func aiSummary() -> AIJSON {
        var result: [String: AIJSON] = [
            "source": "nina",
            "window": ["from": .string(from), "to": .string(today), "days": .number(Double(windowDays))],
            "averaged_days": .number(Double(averagedDays)),
            "logged_days": .number(Double(loggedDays)),
            "checks_met_days": .object(Dictionary(uniqueKeysWithValues: NinaNutrition.Check.allCases.map {
                ($0.rawValue, AIJSON.number(Double(checkDays[$0] ?? 0)))
            })),
            "days": .array(days.map(Self.json)),
            "notes": .string("Eaten amounts as logged in Nina, not Apple Health. Averages leave out today and days not logged in full. "
                             + "Nina shares no targets: a day without kcal_in_band may be over or under."),
        ]
        var averages: [String: AIJSON] = [:]
        averages["kcal"] = Self.number(kcal, decimals: 0)
        averages["protein_g"] = Self.number(proteinG, decimals: 1)
        averages["carbs_g"] = Self.number(carbsG, decimals: 1)
        averages["fat_g"] = Self.number(fatG, decimals: 1)
        averages["water_ml"] = Self.number(waterMl, decimals: 0)
        result["average_per_day"] = .object(averages)
        if let latestWeightKg, let latestWeightDay {
            var weight: [String: AIJSON] = ["latest_kg": .number(Self.rounded(latestWeightKg, 1)), "day": .string(latestWeightDay)]
            weight["change_kg"] = Self.number(weightChangeKg, decimals: 1)
            result["weight"] = .object(weight)
        }
        if let todaySoFar { result["today_so_far"] = Self.json(todaySoFar) }
        return .object(result)
    }

    static func json(_ day: NinaNutritionDay) -> AIJSON {
        var row: [String: AIJSON] = ["day": .string(day.day)]
        row["kcal"] = number(day.kcal, decimals: 0)
        row["protein_g"] = number(day.proteinG, decimals: 1)
        row["carbs_g"] = number(day.carbsG, decimals: 1)
        row["fat_g"] = number(day.fatG, decimals: 1)
        row["water_ml"] = number(day.waterMl, decimals: 0)
        row["body_weight_kg"] = number(day.bodyWeightKg, decimals: 1)
        if !day.checks.isEmpty { row["checks"] = .array(day.checks.map { .string($0) }) }
        return .object(row)
    }

    static func number(_ value: Double?, decimals: Int) -> AIJSON? {
        value.map { .number(rounded($0, decimals)) }
    }

    static func rounded(_ value: Double, _ decimals: Int) -> Double {
        let scale = pow(10, Double(decimals))
        return (value * scale).rounded() / scale
    }
}

extension ExchangeReadError {
    /// `reason` in English, for George's screens (the reference file says it in German).
    public var englishReason: String {
        switch self {
        case .empty: return "The file is empty."
        case .notJSON: return "The file isn't readable JSON."
        case .notAnObject: return "The file doesn't hold a JSON object."
        case .missingField(let name): return "The field \u{201C}\(name)\u{201D} is missing."
        case .wrongType(let name): return "The field \u{201C}\(name)\u{201D} has the wrong type."
        case .elementNotAnObject: return "Not a JSON object."
        case .unsupportedVersion(let v): return "Format version \(v) isn't supported."
        case .sourceMismatch(let folder, let source): return "The source \u{201C}\(source)\u{201D} doesn't match the folder \u{201C}\(folder)\u{201D}."
        case .dayMismatch(let fileName, let day): return "The day \(day) doesn't match the file name \(fileName)."
        case .badDay(let day): return "\u{201C}\(day)\u{201D} isn't a day (expected YYYY-MM-DD)."
        }
    }
}
