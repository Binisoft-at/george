import Foundation

// What the app shows of the fitness score, built in one place from the day results (`FitnessScore.history`): the shown
// track of both variants, the kept baselines, why it moved this week, and the George-only days for Thalia (frozen per
// past day). Plain values, built off the main thread; the app keeps them device-only.

extension FitnessScore {
    /// The score as the app shows it.
    public struct Overview: Equatable, Sendable {
        /// "2026-12-24" – the day it was built for.
        public var today: String
        /// The full score's days (device-only), oldest first.
        public var full: [DayResult]
        /// The George-only score's days, oldest first.
        public var georgeOnly: [DayResult]
        /// The full score's shown track (smoothed).
        public var fullTrack: [ShownDay]
        public var georgeOnlyTrack: [ShownDay]
        /// Kept across launches: a settled baseline never moves (`baseline(_:keeping:)`).
        public var baseline: Baseline?
        public var georgeOnlyBaseline: Baseline?
        /// The parts behind the week's change (today against seven days before), largest first.
        public var why: [PartChange]
        /// The George-only days for Thalia: past days as first delivered, today fresh.
        public var exchange: [ExchangeDay]

        public init(today: String, full: [DayResult], georgeOnly: [DayResult], storedBaseline: Baseline? = nil,
                    storedGeorgeOnlyBaseline: Baseline? = nil, storedExchange: [ExchangeDay] = []) {
            self.today = today
            self.full = FitnessScore.uniqueDays(full)
            self.georgeOnly = FitnessScore.uniqueDays(georgeOnly)
            fullTrack = FitnessScore.track(self.full)
            georgeOnlyTrack = FitnessScore.track(self.georgeOnly)
            baseline = FitnessScore.baseline(self.full, keeping: storedBaseline)
            georgeOnlyBaseline = FitnessScore.baseline(self.georgeOnly, keeping: storedGeorgeOnlyBaseline)
            why = FitnessScore.weekWhy(self.full, today: today)
            exchange = FitnessScore.freeze(stored: storedExchange, fresh: FitnessScore.exchangeDays(self.georgeOnly), today: today)
        }

        /// Today's full result (nil before it was computed).
        public var fullToday: Result? { full.last { $0.day == today }?.result }
        public var georgeOnlyToday: Result? { georgeOnly.last { $0.day == today }?.result }
        /// Today's shown full score.
        public var shownToday: ShownDay? { fullTrack.last { $0.day == today } }
        public var georgeOnlyShownToday: ShownDay? { georgeOnlyTrack.last { $0.day == today } }

        /// The shown score's change since the baseline, whole points; nil without both. Worked out from the two
        /// numbers as shown (each rounded), so score, start and change always add up on screen.
        public var changeSinceStart: Int? {
            guard let baseline, let score = shownToday?.shownScore else { return nil }
            return score - baseline.rounded
        }

        /// One plain line on why the score moved this week ("Strength up 2 · Cardio down 1"); nil when nothing moved.
        public var whyLine: String? { FitnessScore.whyLine(why) }
    }

    /// Today's result against the one seven days before (both with a score).
    static func weekWhy(_ days: [DayResult], today: String) -> [PartChange] {
        guard let new = days.last(where: { $0.day == today })?.result, new.hasScore,
              let weekAgo = BinisoftExchange.day(today, adding: -7),
              let old = days.last(where: { $0.day == weekAgo })?.result, old.hasScore,
              old.version == new.version else { return [] }
        return whyChanged(from: old, to: new, limit: 2)
    }

    /// "Strength up 2 · Cardio down 1" – whole points; moves under half a point are left out.
    public static func whyLine(_ changes: [PartChange]) -> String? {
        let parts = changes.compactMap { change -> String? in
            let points = Int(change.points.rounded())
            guard points != 0 else { return nil }
            return "\(change.part.title) \(points > 0 ? "up" : "down") \(abs(points))"
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Demo

extension FitnessScore {
    /// Made-up day results for demo screens and previews: `days` days up to `today`, slowly improving, both
    /// variants. No real data, no Apple Health – the numbers are invented and neutral.
    public static func demoHistory(today: Date, calendar: Calendar, goal: TrainingGoal = .muscle,
                                   days: Int = BinisoftExchange.keepDays) -> (full: [DayResult], georgeOnly: [DayResult]) {
        var full: [DayResult] = []
        var own: [DayResult] = []
        let end = calendar.startOfDay(for: today)
        let count = max(1, days)
        for index in 0..<count {
            let back = count - 1 - index
            let t = count > 1 ? Double(index) / Double(count - 1) : 1
            // A small, repeatable wiggle so the trend looks like real days.
            let wiggle = sin(Double(index) * 1.7) * 0.6
            let inputs = demoInputs(progress: t, wiggle: wiggle, trackedDays: 120 + index, goal: goal)
            let key = ExchangeDate.day(calendar.addingDays(-back, to: end), timeZone: calendar.timeZone)
            full.append(DayResult(day: key, result: compute(inputs, variant: .full)))
            own.append(DayResult(day: key, result: compute(inputs.forGeorgeOnly(), variant: .georgeOnly)))
        }
        return (full, own)
    }

    static func demoInputs(progress t: Double, wiggle: Double, trackedDays: Int, goal: TrainingGoal) -> Inputs {
        let nights = (0..<7).map { night in SleepNight(asleepMinutes: 385 + Double(night % 3) * 15 + wiggle * 10) }
        return Inputs(
            goal: goal,
            includesBody: true,
            age: .george(38),
            bodyMass: BodyMass(kg: 78, source: .typedInGeorge),
            heightCm: .george(Reading(178, daysAgo: 30)),
            waistCm: .health(Reading(95 - 3 * t, daysAgo: 4)),
            bodyFatPercent: .health(Reading(25 - 2 * t, daysAgo: 4)),
            vo2max: .health(Reading(35 + 4 * t + wiggle * 0.3, daysAgo: 2)),
            restingHeartRate: .health(RestingHeartRate(recentBpm: 66 - 3 * t + wiggle, baselineBpm: 64, days: 14)),
            hrv: .health(HRVTrend(recentMs: 38 + 7 * t + wiggle * 2, baselineMs: 42, days: 14)),
            sleep: .health(nights),
            lifts: [
                .squat: .george(Lift(e1RMKg: 78 + 14 * t, daysAgo: 3, exercise: "Back Squat")),
                .hinge: .george(Lift(e1RMKg: 95 + 15 * t, daysAgo: 5, exercise: "Deadlift")),
                .push: .george(Lift(e1RMKg: 62 + 8 * t, daysAgo: 2, exercise: "Bench Press")),
                .pull: .george(Lift(e1RMKg: 58 + 8 * t, daysAgo: 2, exercise: "Barbell Row")),
            ],
            pushUps: .george(Reading(16 + 8 * t, daysAgo: 6)),
            aerobicMinutesPerWeek: [.george(60 + 50 * t + wiggle * 8)],
            strengthDaysPerWeek: [.george(1.8 + 0.9 * t)],
            planAdherence: .george(0.55 + 0.25 * t),
            activeWeeksShare: .george(0.7 + 0.15 * t),
            trackedDays: .george(trackedDays)
        )
    }
}
