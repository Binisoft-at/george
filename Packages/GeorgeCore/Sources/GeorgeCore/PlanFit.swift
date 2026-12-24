import Foundation
import BinisoftKitCore

// How George's own workouts meet the training targets of Thalia's Planbasis (PlanBasisTargets.swift): this week's
// progress, and the share of the last 4 full weeks that met them – the fitness score's plan adherence (origin
// `.george`: George's own records against the owner's own words, never Apple Health). Without a Planbasis that has
// numbers, the score keeps using the weekly goal (`FitnessScore.planAdherence` with `PlanWeek`s).
//
// A session is a training day: a day's workouts add up, so "dreimal pro Woche je 30 Minuten" is met by three days
// with 30 minutes or more each, however they were split.

public enum PlanFit {
    /// One week against the targets.
    public struct Week: Equatable, Hashable, Sendable, Codable {
        /// "2026-12-21"
        public var weekStart: String
        /// Days with a George workout.
        public var trainingDays: Int
        /// Days that count as a session: at least the minutes a session asks for (every training day without such a
        /// target).
        public var countedDays: Int
        /// All of the week's minutes.
        public var minutes: Int
        public var targets: PlanBasisTargets.Weekly
        public var isMet: Bool

        public init(weekStart: String, trainingDays: Int, countedDays: Int, minutes: Int, targets: PlanBasisTargets.Weekly) {
            self.weekStart = weekStart
            self.trainingDays = trainingDays
            self.countedDays = countedDays
            self.minutes = minutes
            self.targets = targets
            isMet = PlanFit.isMet(countedDays: countedDays, minutes: minutes, targets: targets)
        }

        /// The sessions the week asks for: the Planbasis's count, or one when it only names a session's minutes.
        public var sessionsTarget: Int? { PlanFit.sessionsTarget(targets) }

        /// Sessions still to do this week; nil without a sessions target.
        public var sessionsLeft: Int? { sessionsTarget.map { max(0, $0 - countedDays) } }

        /// Minutes still to do this week; nil without a week's minutes.
        public var minutesLeft: Int? { targets.minutesPerWeek.map { max(0, $0 - minutes) } }

        /// "2 of 3 sessions of 30+ min · 70 of 150 min"
        public var line: String {
            var parts: [String] = []
            if let target = sessionsTarget {
                var text = "\(countedDays) of \(target) \(target == 1 ? "session" : "sessions")"
                if let perSession = targets.minutesPerSession { text += " of \(perSession)+ min" }
                parts.append(text)
            }
            if let perWeek = targets.minutesPerWeek { parts.append("\(minutes) of \(perWeek) min") }
            return parts.joined(separator: " · ")
        }

        public func aiSummary() -> AIJSON {
            var row: [String: AIJSON] = [
                "week_start": .string(weekStart),
                "training_days": .number(Double(trainingDays)),
                "counted_sessions": .number(Double(countedDays)),
                "minutes": .number(Double(minutes)),
                "met": .bool(isMet),
            ]
            if let left = sessionsLeft { row["sessions_left"] = .number(Double(left)) }
            if let left = minutesLeft { row["minutes_left"] = .number(Double(left)) }
            return .object(row)
        }
    }

    static func sessionsTarget(_ targets: PlanBasisTargets.Weekly) -> Int? {
        targets.sessionsPerWeek ?? (targets.minutesPerSession != nil ? 1 : nil)
    }

    static func isMet(countedDays: Int, minutes: Int, targets: PlanBasisTargets.Weekly) -> Bool {
        guard targets.hasTargets else { return false }
        if let sessions = sessionsTarget(targets), countedDays < sessions { return false }
        if let perWeek = targets.minutesPerWeek, minutes < perWeek { return false }
        return true
    }

    /// The week that holds `date`, from George's own records, up to `date` (later records are left out: this week's
    /// progress so far). Nil without targets.
    public static func week(_ records: [SessionRecord], targets: PlanBasisTargets.Weekly, containing date: Date,
                            calendar: Calendar) -> Week? {
        guard targets.hasTargets else { return nil }
        let start = calendar.weekStart(for: date)
        let end = min(calendar.addingDays(7, to: start), date)
        var byDay: [Date: Double] = [:]
        for record in records where record.date >= start && record.date <= end {
            let minutes = record.durationSeconds.isFinite ? max(0, record.durationSeconds) / 60 : 0
            byDay[calendar.startOfDay(for: record.date), default: 0] += minutes
        }
        let perSession = targets.minutesPerSession.map(Double.init)
        let counted = byDay.values.filter { minutes in perSession.map { minutes + 0.5 >= $0 } ?? true }.count
        let total = byDay.values.reduce(0, +)
        return Week(weekStart: ExchangeDate.day(start, timeZone: calendar.timeZone), trainingDays: byDay.count,
                    countedDays: counted, minutes: Int(total.rounded()), targets: targets)
    }

    /// The full weeks before the week of `date` (newest first), each with the targets that applied on its last day;
    /// weeks without targets, break weeks and weeks before the first record are left out.
    public static func pastWeeks(_ records: [SessionRecord], file: ThaliaPlanBasisFile?, asOf date: Date, calendar: Calendar,
                                 breakWeeks: Set<Date> = [], firstRecord: Date? = nil, weeks: Int = 4) -> [Week] {
        guard let file, let first = firstRecord ?? records.map(\.date).min() else { return [] }
        let firstWeek = calendar.weekStart(for: first)
        let thisWeek = calendar.weekStart(for: date)
        let breaks = Set(breakWeeks.map { calendar.startOfDay(for: $0) })
        var result: [Week] = []
        for back in 1...max(1, weeks) {
            let start = calendar.addingWeeks(-back, to: thisWeek)
            guard start >= firstWeek else { break }
            guard !breaks.contains(calendar.startOfDay(for: start)) else { continue }
            let lastDay = calendar.addingDays(6, to: start)
            let day = ExchangeDate.day(lastDay, timeZone: calendar.timeZone)
            guard let targets = PlanBasisTargets.weekly(file, on: day, timeZone: calendar.timeZone), targets.hasTargets else { continue }
            let end = calendar.addingDays(7, to: start).addingTimeInterval(-1)
            if let week = week(records, targets: targets, containing: end, calendar: calendar) { result.append(week) }
        }
        return result
    }

    /// The share (0–1) of the last `weeks` full weeks that met the Planbasis; nil when no week counts (no targets,
    /// only breaks, or no workouts yet). The score's `planAdherence` with origin `.george`.
    public static func adherence(_ records: [SessionRecord], file: ThaliaPlanBasisFile?, asOf date: Date, calendar: Calendar,
                                 breakWeeks: Set<Date> = [], firstRecord: Date? = nil, weeks: Int = 4) -> Double? {
        let counted = pastWeeks(records, file: file, asOf: date, calendar: calendar, breakWeeks: breakWeeks,
                                firstRecord: firstRecord, weeks: weeks)
        guard !counted.isEmpty else { return nil }
        return Double(counted.filter(\.isMet).count) / Double(counted.count)
    }

    /// `adherence` as the score's input.
    public static func scoreInput(_ records: [SessionRecord], file: ThaliaPlanBasisFile?, asOf date: Date, calendar: Calendar,
                                  breakWeeks: Set<Date> = [], firstRecord: Date? = nil) -> FitnessScore.Sourced<Double>? {
        adherence(records, file: file, asOf: date, calendar: calendar, breakWeeks: breakWeeks, firstRecord: firstRecord)
            .map { .george($0) }
    }
}
