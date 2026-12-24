import Foundation

// How the score is shown over time. The daily score S is raw; the shown score D follows it slowly:
// D += (S − D) × (1 − e^(−1/7)), about 13 % a day, so a single odd day barely moves it and a real change
// shows over a few weeks. A gap of n days moves D as n quiet days would; after four weeks without a score,
// or when new data makes coverage jump (a first VO₂ max, a first barbell lift), D starts again at S –
// shown as "Updated with new data", never as "improved". The personal baseline is the mean of the first
// 28 days with a score; progress is shown against it.

extension FitnessScore {
    /// The daily smoothing factor, 1 − e^(−1/7) ≈ 0.133.
    public static let smoothing = 1 - exp(-1.0 / 7)
    /// A coverage rise above this starts the shown score again at the day's score.
    public static let coverageJump = 0.15
    /// Days without a score after which the shown score starts again.
    public static let maximumGapDays = 28
    /// Days with a score that make the baseline.
    public static let baselineDays = 28
    /// Days with a score before a (provisional) baseline is shown.
    public static let provisionalBaselineDays = 7
    /// A week's change shows an arrow from this many points.
    public static let weekArrowPoints = 2.0

    /// One day's result (Codable like `Result`, for a cache on the device).
    public struct DayResult: Codable, Equatable, Sendable {
        /// "2026-12-22"
        public var day: String
        public var result: Result

        public init(day: String, result: Result) {
            self.day = day
            self.result = result
        }
    }

    /// Why the shown score started again at the day's score.
    public enum Restart: String, Codable, Sendable {
        /// The first day with a score.
        case first
        /// Coverage jumped: "Updated with new data".
        case newData
        /// Four weeks or more without a score.
        case longGap
    }

    /// A day as shown.
    public struct ShownDay: Codable, Equatable, Sendable, Identifiable {
        public var day: String
        /// The day's own score; nil when it had none.
        public var raw: Int?
        /// The smoothed score; nil on a day without a score.
        public var shown: Double?
        public var coverage: Double
        /// Set when the shown score started again at the day's score.
        public var restart: Restart?
        /// Shown score minus the shown score 7 days before; nil without both or when the shown score started
        /// again in between (new data is never shown as progress).
        public var weekChange: Double?

        public init(day: String, raw: Int?, shown: Double?, coverage: Double, restart: Restart? = nil, weekChange: Double? = nil) {
            self.day = day
            self.raw = raw
            self.shown = shown
            self.coverage = coverage
            self.restart = restart
            self.weekChange = weekChange
        }

        public var id: String { day }
        public var shownScore: Int? { shown.map { Int($0.rounded()) } }
        public var band: Band? { shownScore.map(Band.init(score:)) }
        /// "Updated with new data" instead of "improved".
        public var isUpdatedWithNewData: Bool { restart == .newData }
        /// An arrow only for a change of 2 points or more in a week.
        public var showsWeekArrow: Bool { abs(weekChange ?? 0) >= weekArrowPoints }
    }

    /// The person's own starting point.
    public struct Baseline: Codable, Equatable, Sendable {
        /// Mean of the raw scores.
        public var score: Double
        public var firstDay: String
        public var lastDay: String
        /// Days with a score it is made of (up to 28).
        public var days: Int
        public var version: String

        public init(score: Double, firstDay: String, lastDay: String, days: Int, version: String = FitnessScore.version) {
            self.score = score
            self.firstDay = firstDay
            self.lastDay = lastDay
            self.days = days
            self.version = version
        }

        /// All 28 days are in: it doesn't move any more.
        public var isSettled: Bool { days >= baselineDays }
        public var rounded: Int { Int(score.rounded()) }

        /// The shown score against the baseline, in points.
        public func change(_ shown: Double?) -> Double? { shown.map { $0 - score } }
    }

    /// The shown score for every day of `days` (any order, one result per day; a later duplicate wins).
    /// Results of another formula version are treated as days without a score.
    public static func track(_ days: [DayResult]) -> [ShownDay] {
        let ordered = uniqueDays(days)
        var shownDays: [ShownDay] = []
        var current: Double?
        var lastOrdinal: Int?
        var lastCoverage = 0.0
        var restartOrdinal = Int.min
        var byOrdinal: [Int: Double] = [:]
        for entry in ordered {
            guard let ordinal = BinisoftExchange.civilDays(entry.day) else { continue }
            let result = entry.result
            guard result.version == version, let score = result.exactScore else {
                shownDays.append(ShownDay(day: entry.day, raw: nil, shown: nil, coverage: result.coverage))
                continue
            }
            var restart: Restart?
            if let previous = current, let last = lastOrdinal {
                let gap = ordinal - last
                if gap > maximumGapDays {
                    current = score
                    restart = .longGap
                } else if result.coverage - lastCoverage > coverageJump {
                    current = score
                    restart = .newData
                } else {
                    // n days apart move the shown score as n days of the same score would.
                    let factor = 1 - pow(1 - smoothing, Double(max(1, gap)))
                    current = previous + (score - previous) * factor
                }
            } else {
                current = score
                restart = .first
            }
            lastOrdinal = ordinal
            lastCoverage = result.coverage
            if restart != nil { restartOrdinal = ordinal }
            byOrdinal[ordinal] = current
            // A week that spans a restart has no change: a jump from new data is "updated", never "improved".
            let weekChange = ordinal - 7 >= restartOrdinal
                ? byOrdinal[ordinal - 7].flatMap { before in current.map { $0 - before } } : nil
            shownDays.append(ShownDay(day: entry.day, raw: result.score, shown: current, coverage: result.coverage,
                                      restart: restart, weekChange: weekChange))
        }
        return shownDays
    }

    /// The baseline: the mean raw score of the first 28 days with a score (provisional from 7 days;
    /// nil before). Results of another formula version don't count.
    public static func baseline(_ days: [DayResult]) -> Baseline? {
        let scored = uniqueDays(days).filter { $0.result.version == version && $0.result.exactScore != nil }
        let first = Array(scored.prefix(baselineDays))
        guard first.count >= provisionalBaselineDays, let start = first.first, let end = first.last else { return nil }
        let mean = first.reduce(0) { $0 + ($1.result.exactScore ?? 0) } / Double(first.count)
        return Baseline(score: mean, firstDay: start.day, lastDay: end.day, days: first.count)
    }

    /// The baseline to keep, from the one the app stored before: a settled baseline of this formula never
    /// moves; a provisional one grows from its own first day (so a shorter history can't shift its start).
    /// Without a stored one, or one of another formula version, it is made anew from `days`.
    public static func baseline(_ days: [DayResult], keeping stored: Baseline?) -> Baseline? {
        guard let stored, stored.version == version else { return baseline(days) }
        if stored.isSettled { return stored }
        guard let fresh = baseline(days.filter { $0.day >= stored.firstDay }),
              fresh.firstDay == stored.firstDay, fresh.days >= stored.days else { return stored }
        return fresh
    }

    /// The top two parts behind a change between two results (by weight × confidence × points), with
    /// their change in score points; parts that didn't move are left out.
    public static func whyChanged(from old: Result, to new: Result, limit: Int = 2) -> [PartChange] {
        func contribution(_ result: Result, _ part: Part) -> Double {
            guard let p = result.part(part), let points = p.points else { return 0 }
            return p.share * points
        }
        let moves = Part.allCases.map { part in PartChange(part: part, points: contribution(new, part) - contribution(old, part)) }
        return Array(moves.filter { abs($0.points) >= 0.05 }.sorted { abs($0.points) > abs($1.points) }.prefix(limit))
    }

    /// A part's move in score points ("why it changed").
    public struct PartChange: Codable, Equatable, Sendable {
        public var part: Part
        /// Signed: up is positive.
        public var points: Double

        public init(part: Part, points: Double) {
            self.part = part
            self.points = points
        }
    }

    /// Valid days in ascending order, one result per day (the last given wins).
    static func uniqueDays(_ days: [DayResult]) -> [DayResult] {
        var byDay: [String: DayResult] = [:]
        for entry in days where BinisoftExchange.civilDays(entry.day) != nil { byDay[entry.day] = entry }
        return byDay.values.sorted { $0.day < $1.day }
    }
}
