import Foundation

// The George-only score as Thalia's day facts (`fitness_score`, `fitness_strength`, `fitness_consistency`; see
// ThaliaExport+Hera.swift). The exchange rewrites its 62 day files on every run, so a past day's values are frozen on
// the device once written: a later formula tweak or a late-synced workout never rewrites history in Thalia. Today's
// values follow the day until it ends.

extension FitnessScore {
    /// One day's values for Thalia (whole points, 0–100). Codable: the app keeps the frozen days device-only.
    public struct ExchangeDay: Codable, Equatable, Hashable, Sendable {
        public var day: String
        public var score: Int?
        public var strength: Int?
        public var consistency: Int?

        public init(day: String, score: Int?, strength: Int? = nil, consistency: Int? = nil) {
            self.day = day
            self.score = score
            self.strength = strength
            self.consistency = consistency
        }

        public var facts: FitnessDayFacts {
            FitnessDayFacts(day: day, score: score, strength: strength, consistency: consistency)
        }

        public var isEmpty: Bool { score == nil && strength == nil && consistency == nil }
    }

    /// The George-only days as Thalia's values: the shown (smoothed) score, as partners see it, and the parts' points.
    /// Full-score results are ignored – they never leave the device.
    public static func exchangeDays(_ georgeOnly: [DayResult]) -> [ExchangeDay] {
        let own = georgeOnly.filter { $0.result.variant == .georgeOnly && $0.result.mayLeaveDevice }
        let results = Dictionary(uniqueDays(own).map { ($0.day, $0.result) }, uniquingKeysWith: { _, last in last })
        func points(_ result: Result?, _ part: Part) -> Int? {
            guard let p = result?.part(part), p.hasData, let rounded = p.rounded else { return nil }
            return min(100, max(0, rounded))
        }
        return track(own).compactMap { shown in
            let result = results[shown.day]
            let day = ExchangeDay(day: shown.day, score: shown.shownScore.map { min(100, max(0, $0)) },
                                  strength: points(result, .strength), consistency: points(result, .consistency))
            return day.isEmpty ? nil : day
        }
    }

    /// What to deliver and keep: a past day keeps its stored values; today, and a past day not stored yet, take the
    /// fresh ones. Days after `today` and more than `keepDays` before it are dropped. Ascending.
    public static func freeze(stored: [ExchangeDay], fresh: [ExchangeDay], today: String,
                              keepDays: Int = BinisoftExchange.keepDays) -> [ExchangeDay] {
        let oldest = BinisoftExchange.day(today, adding: -keepDays) ?? today
        var byDay: [String: ExchangeDay] = [:]
        for day in fresh where day.day >= oldest && day.day <= today { byDay[day.day] = day }
        for day in stored where day.day >= oldest && day.day < today { byDay[day.day] = day }
        return byDay.keys.sorted().compactMap { byDay[$0] }
    }
}
