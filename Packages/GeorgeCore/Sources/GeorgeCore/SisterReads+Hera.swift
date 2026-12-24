import Foundation
import BinisoftKitCore

// Hera's day scores as George uses them (`<group>/Hera/sisters/scores.json`, HeraScoresFormat.swift).
//
// Health-derived: Hera computes them from Apple Health, so George treats every value as Apple Health data. They stay
// on this device – never in George's synced store, its exchange files, a partner share, a backup or on the watch – and
// go to the AI only behind the device-only Health switch in Settings → George AI (off by default). In the fitness score
// they feed only the full, on-device score's recovery part, never the George-only score.

/// Hera's days of the last two weeks, with the latest day and averages.
public struct HeraScoresSummary: Equatable, Sendable {
    /// Always true – the reminder in the type for whoever passes these values on.
    public static let isHealthDerived = true

    /// Averages over a window; nil where no day has a number.
    public struct Averages: Equatable, Sendable {
        public var windowDays: Int
        public var recovery: Double?
        public var sleep: Double?
        public var stress: Double?
        public var energy: Double?
        public var strain: Double?
        public var nutrition: Double?
        public var mood: Double?
        public var sleepMin: Double?
        public var hrvMs: Double?
        public var restingHR: Double?
        /// Days with a number, by key ("recovery": 6); keys without one are left out.
        public var counts: [String: Int]

        public func value(_ kind: HeraScoresKind) -> Double? {
            switch kind {
            case .recovery: return recovery
            case .sleep: return sleep
            case .stress: return stress
            case .energy: return energy
            case .strain: return strain
            case .nutrition: return nutrition
            }
        }
    }

    public var today: String
    /// When Hera wrote the file (ISO 8601).
    public var generatedAt: String
    /// Hera hasn't written for two days: show it as old, don't coach from it.
    public var isStale: Bool
    /// The file's days with a number, from 13 days before `today` up to `today`, ascending.
    public var days: [HeraScoresFile.Day]

    public init(file: HeraScoresFile, today: String, now: Date) {
        self.today = today
        generatedAt = file.generatedAt
        isStale = file.isStale(at: now)
        let oldest = HeraScores.oldestDay(today: today) ?? today
        days = file.days.filter { $0.day >= oldest && $0.day <= today && !$0.isEmpty }.sorted { $0.day < $1.day }
    }

    /// Reads the file in `groupFolder` (the App Group's container): nil without a file or with one that can't be
    /// used, with the reasons for Settings.
    public static func read(groupFolder: URL, today: String, now: Date) -> (summary: HeraScoresSummary?, problems: [String]) {
        switch HeraScoresReader.read(fileAt: HeraScores.fileURL(groupFolder: groupFolder)) {
        case .none: return (nil, [])
        case .failure(let error)?: return (nil, [error.reason])
        case .success(let read)?: return (HeraScoresSummary(file: read.file, today: today, now: now), read.skipped)
        }
    }

    /// The newest day with anything.
    public var latest: HeraScoresFile.Day? { days.last }

    /// A day's target range for Hera's strain score (whole numbers 0–100; on rest and sick days a light range from 0).
    /// Health-derived, like the rest of Hera.
    public struct StrainTarget: Equatable, Sendable {
        /// "2026-12-23"
        public var day: String
        public var low: Int
        public var high: Int

        public init(day: String, low: Int, high: Int) {
            self.day = day
            self.low = low
            self.high = high
        }

        /// The day's range, when Hera gives both ends (a low end above the high end is no range).
        public init?(_ day: HeraScoresFile.Day) {
            guard let low = day.strainLow, let high = day.strainHigh, low <= high else { return nil }
            self.init(day: day.day, low: low, high: high)
        }
    }

    /// The latest day's mode: rest, sick, travel or normal – nil when Hera doesn't say.
    public var latestMode: HeraScoresMode? { latest?.mode }

    /// The latest day's strain target range.
    public var latestStrainTarget: StrainTarget? { latest.flatMap(StrainTarget.init) }

    /// Today in Hera's file; nil when Hera has nothing for today yet.
    public var todayInFile: HeraScoresFile.Day? { days.last { $0.day == today } }

    /// Today's mode as the person set it in Hera; nil when Hera has no today or doesn't say.
    public var todayMode: HeraScoresMode? { todayInFile?.mode }

    /// Today's strain target range.
    public var todayStrainTarget: StrainTarget? { todayInFile.flatMap(StrainTarget.init) }

    /// Hera counts today as a rest or sick day (never from a stale file): coach light, never push.
    public var isRestOrSickToday: Bool {
        guard !isStale, let mode = todayMode else { return false }
        return mode == .rest || mode == .sick
    }

    /// No day in the window.
    public var isEmpty: Bool { days.isEmpty }

    /// Today and the `windowDays` − 1 days before, at most the file's 14 (today's strain and energy may still change).
    public func averages(days windowDays: Int) -> Averages {
        let window = min(HeraScores.keepDays, max(1, windowDays))
        let start = BinisoftExchange.day(today, adding: -(window - 1)) ?? today
        let inWindow = days.filter { $0.day >= start }
        var counts: [String: Int] = [:]
        func average(_ key: String, _ values: [Double?]) -> Double? {
            let present = values.compactMap { $0 }
            guard !present.isEmpty else { return nil }
            counts[key] = present.count
            return present.reduce(0, +) / Double(present.count)
        }
        func ints(_ path: KeyPath<HeraScoresFile.Day, Int?>) -> [Double?] { inWindow.map { $0[keyPath: path].map(Double.init) } }
        var result = Averages(windowDays: window, counts: [:])
        result.recovery = average("recovery", ints(\.recovery))
        result.sleep = average("sleep", ints(\.sleep))
        result.stress = average("stress", ints(\.stress))
        result.energy = average("energy", ints(\.energy))
        result.strain = average("strain", ints(\.strain))
        result.nutrition = average("nutrition", ints(\.nutrition))
        result.mood = average("mood", inWindow.map(\.mood))
        result.sleepMin = average("sleepMin", ints(\.sleepMin))
        result.hrvMs = average("hrvMs", ints(\.hrvMs))
        result.restingHR = average("restingHR", ints(\.restingHR))
        result.counts = counts
        return result
    }

    /// Today and the 6 days before.
    public var last7: Averages { averages(days: 7) }

    /// What the full fitness score's recovery part takes from Hera: the recovery and sleep averages of the file's
    /// window. Health-derived – never for the George-only score.
    public func fitnessInputs(days windowDays: Int = HeraScores.keepDays) -> HeraRecoveryInputs {
        let averages = averages(days: windowDays)
        return HeraRecoveryInputs(windowDays: averages.windowDays, recovery: averages.recovery,
                                  recoveryDays: averages.counts["recovery"] ?? 0, sleep: averages.sleep,
                                  sleepDays: averages.counts["sleep"] ?? 0, latestDay: latest?.day, isStale: isStale)
    }

    /// For George AI's `get_recovery` and the brief, only behind the device-only Health switch: the latest day, today
    /// (its mode, strain target and whether it is a rest or sick day), the 7-day averages and the days, marked
    /// Health-derived, rounded (scores whole, averages and mood to 0.1).
    public func aiSummary() -> AIJSON {
        var result: [String: AIJSON] = [
            "source": "hera",
            "health_derived": true,
            "generated_at": .string(generatedAt),
            "stale": .bool(isStale),
            "days": .array(days.map(Self.json)),
            "scales": .string("Scores 0-100, higher is better; stress: lower is calmer; strain is the day's load. "
                              + "Mood 1 (very low) to 5 (very good). sleep_min: minutes asleep in the night that ended that day. "
                              + "strain_low to strain_high: Hera's target range for that day's strain. "
                              + "mode: normal, rest, sick or travel, as the person set the day in Hera."),
        ]
        var todayJSON: [String: AIJSON] = ["day": .string(today), "in_file": .bool(todayInFile != nil),
                                           "rest_or_sick_day": .bool(isRestOrSickToday)]
        if let todayMode { todayJSON["mode"] = .string(todayMode.rawValue) }
        if let target = todayStrainTarget {
            todayJSON["strain_target"] = ["low": .number(Double(target.low)), "high": .number(Double(target.high))]
        }
        result["today"] = .object(todayJSON)
        if let latest { result["latest"] = Self.json(latest) }
        let week = last7
        var averages: [String: AIJSON] = ["days": .number(Double(week.windowDays))]
        for (key, value) in [("recovery", week.recovery), ("sleep", week.sleep), ("stress", week.stress), ("energy", week.energy),
                             ("strain", week.strain), ("nutrition", week.nutrition), ("mood", week.mood),
                             ("sleep_min", week.sleepMin), ("hrv_ms", week.hrvMs), ("resting_hr", week.restingHR)] {
            if let value { averages[key] = .number((value * 10).rounded() / 10) }
        }
        result["average_7_days"] = .object(averages)
        return .object(result)
    }

    static func json(_ day: HeraScoresFile.Day) -> AIJSON {
        var row: [String: AIJSON] = ["day": .string(day.day)]
        for kind in HeraScoresKind.allCases {
            if let value = day.score(kind) { row[kind.rawValue] = .number(Double(value)) }
        }
        if let mood = day.mood { row["mood"] = .number(mood) }
        if let value = day.sleepMin { row["sleep_min"] = .number(Double(value)) }
        if let value = day.hrvMs { row["hrv_ms"] = .number(Double(value)) }
        if let value = day.restingHR { row["resting_hr"] = .number(Double(value)) }
        if let target = StrainTarget(day) {
            row["strain_low"] = .number(Double(target.low))
            row["strain_high"] = .number(Double(target.high))
        }
        if let mode = day.mode { row["mode"] = .string(mode.rawValue) }
        return .object(row)
    }
}

/// Hera's recovery and sleep for the fitness score's recovery part (0–100 averages). Health-derived: only the full,
/// on-device score may use it.
public struct HeraRecoveryInputs: Equatable, Sendable {
    /// Always true – the reminder in the type for whoever passes these values on.
    public static let isHealthDerived = true

    public var windowDays: Int
    public var recovery: Double?
    /// Days with a recovery score in the window.
    public var recoveryDays: Int
    public var sleep: Double?
    public var sleepDays: Int
    /// The newest day Hera has.
    public var latestDay: String?
    /// Hera hasn't written for two days.
    public var isStale: Bool

    public init(windowDays: Int, recovery: Double?, recoveryDays: Int, sleep: Double?, sleepDays: Int, latestDay: String? = nil,
                isStale: Bool = false) {
        self.windowDays = windowDays
        self.recovery = recovery
        self.recoveryDays = recoveryDays
        self.sleep = sleep
        self.sleepDays = sleepDays
        self.latestDay = latestDay
        self.isStale = isStale
    }

    /// Something to use: not stale and a recovery or sleep average.
    public var isUsable: Bool { !isStale && (recovery != nil || sleep != nil) }
}
