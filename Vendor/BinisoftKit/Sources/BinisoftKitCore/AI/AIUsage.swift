import Foundation

/// Tokens used per month and model, kept on this device (Settings → AI shows this month).
///
/// Only token counts – no prices: they change, and the Claude Console shows the exact cost.
public struct AIUsage: Codable, Sendable, Hashable {
    /// One model's tokens in one month.
    public struct Tally: Codable, Sendable, Hashable {
        public var tokens: AITokenCount
        public var requests: Int

        public init(tokens: AITokenCount = AITokenCount(), requests: Int = 0) {
            self.tokens = tokens
            self.requests = requests
        }

        /// Share of input read from the cache (0…1) – shows that prompt caching works.
        public var cacheReadShare: Double {
            let input = tokens.totalInput
            return input > 0 ? Double(tokens.cacheRead) / Double(input) : 0
        }
    }

    /// A model's line in a month.
    public struct Line: Sendable, Hashable, Identifiable {
        public var model: String
        public var tally: Tally
        public var id: String { model }
    }

    /// "2026-12" → model id → tally.
    public private(set) var months: [String: [String: Tally]]

    /// How many months are kept.
    public static let keptMonths = 24

    public init() {
        months = [:]
    }

    public mutating func record(_ tokens: AITokenCount, model: String, at date: Date = Date(), calendar: Calendar = .current) {
        let key = Self.monthKey(for: date, calendar: calendar)
        var month = months[key] ?? [:]
        var tally = month[model] ?? Tally()
        tally.tokens += tokens
        tally.requests += 1
        month[model] = tally
        months[key] = month
        if months.count > Self.keptMonths {
            for old in months.keys.sorted().prefix(months.count - Self.keptMonths) { months[old] = nil }
        }
    }

    /// The month's lines, most tokens first.
    public func lines(forMonthOf date: Date = Date(), calendar: Calendar = .current) -> [Line] {
        let month = months[Self.monthKey(for: date, calendar: calendar)] ?? [:]
        return month.map { Line(model: $0.key, tally: $0.value) }
            .sorted { $0.tally.tokens.total != $1.tally.tokens.total ? $0.tally.tokens.total > $1.tally.tokens.total : $0.model < $1.model }
    }

    /// All models together in the month.
    public func total(forMonthOf date: Date = Date(), calendar: Calendar = .current) -> Tally {
        lines(forMonthOf: date, calendar: calendar).reduce(Tally()) { sum, line in
            Tally(tokens: sum.tokens + line.tally.tokens, requests: sum.requests + line.tally.requests)
        }
    }

    /// "2026-12"
    public static func monthKey(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04ld-%02ld", parts.year ?? 0, parts.month ?? 0)
    }
}
