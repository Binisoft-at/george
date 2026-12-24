import Foundation

// Inputs from what George already has: best lifts and push-ups from George's sets, consistency from
// George's sessions (plus outside workouts from Health, tagged as such), and resting heart rate and HRV
// from the daily Health signals. Each builder works for any day (`asOf`), so past days can be scored with
// the data as it was then.

extension FitnessScore {
    /// The lift pattern an exercise counts for and the factor to the pattern's main lift (a front squat is
    /// about 85 % of a back squat, an overhead press about 75 % of a bench press). Barbell lifts only –
    /// machines, dumbbells and bands are left out of version 1. Library ids first, then plain names (also
    /// a few German ones for custom exercises).
    public static func liftPattern(exerciseID: String?, name: String) -> (pattern: LiftPattern, factor: Double)? {
        if let id = exerciseID, let match = liftIDs[id] { return match }
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        return liftNames[words]
    }

    static let liftIDs: [String: (pattern: LiftPattern, factor: Double)] = [
        "fedb:Barbell_Squat": (.squat, 1), "fedb:Barbell_Full_Squat": (.squat, 1), "fedb:Wide_Stance_Barbell_Squat": (.squat, 1),
        "fedb:Front_Barbell_Squat": (.squat, 1.15), "fedb:Front_Squat_Clean_Grip": (.squat, 1.15),
        "fedb:Barbell_Deadlift": (.hinge, 1), "fedb:Sumo_Deadlift": (.hinge, 1), "fedb:Trap_Bar_Deadlift": (.hinge, 1),
        "fedb:Barbell_Bench_Press_-_Medium_Grip": (.push, 1), "fedb:Wide-Grip_Barbell_Bench_Press": (.push, 1),
        "fedb:Standing_Military_Press": (.push, 1.33), "fedb:Barbell_Shoulder_Press": (.push, 1.33),
        "fedb:Seated_Barbell_Military_Press": (.push, 1.33),
        "fedb:Bent_Over_Barbell_Row": (.pull, 1), "fedb:Reverse_Grip_Bent-Over_Rows": (.pull, 1),
    ]

    static let liftNames: [String: (pattern: LiftPattern, factor: Double)] = {
        var names: [String: (pattern: LiftPattern, factor: Double)] = [:]
        for name in ["squat", "back squat", "barbell squat", "barbell back squat", "high bar squat", "low bar squat",
                     "kniebeuge", "kniebeugen"] { names[name] = (.squat, 1) }
        for name in ["front squat", "barbell front squat", "frontkniebeuge"] { names[name] = (.squat, 1.15) }
        for name in ["deadlift", "barbell deadlift", "conventional deadlift", "sumo deadlift", "trap bar deadlift",
                     "hex bar deadlift", "kreuzheben"] { names[name] = (.hinge, 1) }
        for name in ["bench press", "barbell bench press", "flat bench press", "bankdrücken", "bankdruecken"] { names[name] = (.push, 1) }
        for name in ["overhead press", "barbell overhead press", "standing overhead press", "military press", "ohp",
                     "schulterdrücken stehend"] { names[name] = (.push, 1.33) }
        for name in ["barbell row", "bent over row", "bent over barbell row", "pendlay row", "langhantelrudern"] { names[name] = (.pull, 1) }
        return names
    }()

    /// Plain push-ups (no variations that are much easier or harder).
    public static func isPushUp(exerciseID: String?, name: String) -> Bool {
        if exerciseID == "fedb:Pushups" { return true }
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        return ["push up", "push ups", "pushup", "pushups", "liegestütz", "liegestütze"].contains(words)
    }

    /// The best e1RM per pattern of the `weeks` weeks up to `now` from George's performed sessions: done
    /// working sets with a weight and 1–10 reps (reps + reps in reserve when logged and still ≤ 10), Epley
    /// (`StatsEngine.oneRepMax`) × the pattern factor. Band exercises never count.
    public static func bestLifts(in sessions: [SessionRecord], asOf now: Date, calendar: Calendar,
                                 weeks: Int = 12) -> [LiftPattern: Sourced<Lift>] {
        let end = calendar.startOfDay(for: now)
        let start = calendar.addingDays(-(weeks * 7 - 1), to: end)
        var best: [LiftPattern: Lift] = [:]
        for session in sessions {
            let day = calendar.startOfDay(for: session.date)
            guard day >= start, day <= end else { continue }
            for item in session.content.exerciseItems where !item.usesBand(workoutKind: session.kind) {
                guard let match = liftPattern(exerciseID: item.exerciseID, name: item.name) else { continue }
                for set in item.sets where set.isDone && set.kind != .warmup {
                    guard let weight = set.effectiveWeight, weight > 0, let reps = set.effectiveReps, (1...10).contains(reps) else { continue }
                    let counted = set.rir.map { reps + max(0, $0) }.flatMap { $0 <= 10 ? $0 : nil } ?? reps
                    let e1RM = StatsEngine.oneRepMax(weight: weight, reps: counted) * match.factor
                    if e1RM > (best[match.pattern]?.e1RMKg ?? 0) {
                        best[match.pattern] = Lift(e1RMKg: e1RM, daysAgo: calendar.daysBetween(day, end), exercise: item.name)
                    }
                }
            }
        }
        return best.mapValues { Sourced.george($0) }
    }

    /// The most push-ups in one done set of the `weeks` weeks up to `now` (without added weight).
    public static func bestPushUps(in sessions: [SessionRecord], asOf now: Date, calendar: Calendar,
                                   weeks: Int = 12) -> Sourced<Reading>? {
        let end = calendar.startOfDay(for: now)
        let start = calendar.addingDays(-(weeks * 7 - 1), to: end)
        var best: Reading?
        for session in sessions {
            let day = calendar.startOfDay(for: session.date)
            guard day >= start, day <= end else { continue }
            for item in session.content.exerciseItems where isPushUp(exerciseID: item.exerciseID, name: item.name) {
                for set in item.sets where set.isDone && set.kind != .warmup && (set.effectiveWeight ?? 0) <= 0 {
                    guard let reps = set.effectiveReps, reps > 0, Double(reps) > (best?.value ?? 0) else { continue }
                    best = Reading(Double(reps), daysAgo: calendar.daysBetween(day, end))
                }
            }
        }
        return best.map { Sourced.george($0) }
    }

    /// Consistency from George's own performed sessions.
    public struct GeorgeConsistency: Equatable, Sendable {
        /// Cardio minutes a week over the last 4 weeks (vigorous ones twice).
        public var aerobicMinutesPerWeek: Double
        /// Days with strength work a week over the last 4 weeks.
        public var strengthDaysPerWeek: Double
        /// Weeks with a workout among the last 8, 0–1.
        public var activeWeeksShare: Double
        /// Days since the first record, counting the day itself.
        public var trackedDays: Int
        /// The days with strength work in the last 4 weeks ("2026-12-22"), so outside workouts only add others.
        public var strengthDays: Set<String>

        /// Into `inputs`, as George's own values (the plan, when there is one, is set apart).
        public func apply(to inputs: inout Inputs) {
            inputs.aerobicMinutesPerWeek.removeAll { $0.origin == .george }
            inputs.aerobicMinutesPerWeek.append(.george(aerobicMinutesPerWeek))
            inputs.strengthDaysPerWeek.removeAll { $0.origin == .george }
            inputs.strengthDaysPerWeek.append(.george(strengthDaysPerWeek))
            inputs.activeWeeksShare = .george(activeWeeksShare)
            inputs.trackedDays = .george(trackedDays)
        }
    }

    /// `sessions`: George's performed sessions. Cardio minutes are a workout's cardio part, or all of a
    /// workout without parts that counts as cardio (cardio, HIIT) – like the Thalia minutes; `vigorous`
    /// counts a session's minutes twice (Life's Essential 8). A strength day has a performed gym unit.
    /// Rates are per week over the last 4 weeks, or over the weeks since the first record when that is
    /// newer. `firstRecord`: the first George record when older than the sessions passed. Nil without any
    /// record.
    public static func consistency(of sessions: [SessionRecord], asOf now: Date, calendar: Calendar, firstRecord: Date? = nil,
                                   timeZone: TimeZone? = nil,
                                   vigorous: (SessionRecord) -> Bool = { _ in false }) -> GeorgeConsistency? {
        let end = calendar.startOfDay(for: now)
        let past = sessions.filter { calendar.startOfDay(for: $0.date) <= end }
        let earliest = ([firstRecord].compactMap { $0 } + past.map(\.date)).min()
        guard let earliest else { return nil }
        let zone = timeZone ?? calendar.timeZone
        let fourWeeks = calendar.addingDays(-27, to: end)
        var minutes = 0.0
        var strengthDays = Set<String>()
        var activeWeeks = Set<Int>()
        for session in past {
            let day = calendar.startOfDay(for: session.date)
            let back = calendar.daysBetween(day, end)
            if back < 56 { activeWeeks.insert(back / 7) }
            guard day >= fourWeeks else { continue }
            let cardio: Double
            if let parts = ThaliaParts(content: session.content) {
                cardio = Double(max(0, parts.cardioSeconds)) / 60
            } else {
                cardio = session.kind.unitCategory == .cardio ? max(0, session.durationSeconds) / 60 : 0
            }
            minutes += cardio * (vigorous(session) ? 2 : 1)
            if session.units.gym > 0 { strengthDays.insert(ExchangeDate.day(session.date, timeZone: zone)) }
        }
        let tracked = max(1, calendar.daysBetween(earliest, end) + 1)
        // A newer user's rates are over the weeks they have used George, not over four empty ones (their
        // shorter history already counts less, by `trackedDays`).
        let weeks = min(4, max(1, Double(tracked) / 7))
        let weeksOfEight = min(8, max(1, (tracked + 6) / 7))
        return GeorgeConsistency(aerobicMinutesPerWeek: minutes / weeks, strengthDaysPerWeek: Double(strengthDays.count) / weeks,
                                 activeWeeksShare: min(1, Double(activeWeeks.count) / Double(weeksOfEight)), trackedDays: tracked,
                                 strengthDays: strengthDays)
    }

    /// Outside workouts from Apple Health (not George's own, as `SportLoad` gets them) over the last 4 weeks:
    /// aerobic minutes a week (effort 7 or more twice) and strength days a week on days George has none.
    /// Both Health-derived.
    public static func outsideConsistency(_ workouts: [ExternalWorkout], asOf now: Date, calendar: Calendar,
                                          georgeStrengthDays: Set<String> = [], timeZone: TimeZone? = nil)
        -> (aerobicMinutesPerWeek: Sourced<Double>, strengthDaysPerWeek: Sourced<Double>) {
        let end = calendar.startOfDay(for: now)
        let start = calendar.addingDays(-27, to: end)
        let zone = timeZone ?? calendar.timeZone
        let strength: Set<String> = ["strength", "functional-strength"]
        let notAerobic: Set<String> = ["strength", "functional-strength", "core", "yoga", "pilates", "mind-and-body",
                                       "stretching", "mobility", "golf", "other"]
        var minutes = 0.0
        var days = Set<String>()
        for workout in workouts {
            let day = calendar.startOfDay(for: workout.start)
            guard day >= start, day <= end, workout.durationSeconds.isFinite, workout.durationSeconds > 0 else { continue }
            let activity = workout.activity.lowercased()
            if strength.contains(activity) {
                let key = ExchangeDate.day(workout.start, timeZone: zone)
                if !georgeStrengthDays.contains(key) { days.insert(key) }
            } else if !notAerobic.contains(activity) {
                minutes += workout.durationSeconds / 60 * ((workout.effort ?? 0) >= 7 ? 2 : 1)
            }
        }
        return (.health(minutes / 4), .health(Double(days.count) / 4))
    }

    /// A week of the plan: the weekly goal (days) and the days done (`WeekStat.effectiveDays`).
    public struct PlanWeek: Equatable, Sendable {
        public var goal: Int
        public var days: Int
        public var isBreak: Bool

        public init(goal: Int, days: Int, isBreak: Bool = false) {
            self.goal = goal
            self.days = days
            self.isBreak = isBreak
        }
    }

    /// How much of the plan was done: days done (up to each week's goal) over the goals, break weeks
    /// left out. Nil when no week has a goal.
    public static func planAdherence(_ weeks: [PlanWeek]) -> Double? {
        let counted = weeks.filter { !$0.isBreak && $0.goal > 0 }
        let goals = counted.reduce(0) { $0 + $1.goal }
        guard goals > 0 else { return nil }
        return Double(counted.reduce(0) { $0 + min($1.goal, max(0, $1.days)) }) / Double(goals)
    }

    /// Resting heart rate from the daily Health signals: the mean of the last 7 days and the median of the
    /// last 60 (with at least 14 days). Nil without a value in the last 7 days.
    public static func restingHeartRate(from signals: [DailyHealthSignal], asOf now: Date, calendar: Calendar) -> Sourced<RestingHeartRate>? {
        let values = window(signals, days: 60, asOf: now, calendar: calendar) { $0.restingHeartRate }
        let recent = values.filter { $0.back < 7 }.map(\.value)
        guard !recent.isEmpty else { return nil }
        let all = values.map(\.value)
        return .health(RestingHeartRate(recentBpm: mean(recent), baselineBpm: all.count >= 14 ? median(all) : nil, days: all.count))
    }

    /// HRV (SDNN) from the daily Health signals: the mean of the last 7 days against the mean and the
    /// spread of ln(SDNN) over the last 60 days. Nil without 7 days of values or none in the last week.
    public static func hrv(from signals: [DailyHealthSignal], asOf now: Date, calendar: Calendar) -> Sourced<HRVTrend>? {
        let values = window(signals, days: 60, asOf: now, calendar: calendar) { $0.hrvMs }.filter { $0.value > 0 }
        let recent = values.filter { $0.back < 7 }.map(\.value)
        guard values.count >= 7, !recent.isEmpty else { return nil }
        let logs = values.map { log($0.value) }
        return .health(HRVTrend(recentMs: mean(recent), baselineMs: exp(mean(logs)), baselineLogSD: standardDeviation(logs),
                                days: values.count))
    }

    /// The last 14 nights from the daily Health signals (duration only; their timing needs the samples).
    public static func sleepNights(from signals: [DailyHealthSignal], asOf now: Date, calendar: Calendar) -> Sourced<[SleepNight]>? {
        let nights = window(signals, days: 14, asOf: now, calendar: calendar) { $0.sleepHours }
            .filter { $0.value > 0 }.map { SleepNight(asleepMinutes: $0.value * 60) }
        return nights.isEmpty ? nil : .health(nights)
    }

    /// Hera's days of the 14 days up to `today` ("2026-12-22"), one per day (the last given wins), ascending –
    /// so a Hera file that went stale stops counting. Nil when none is recent. Always Health-derived.
    public static func recentHeraDays(_ days: [HeraDay], today: String, window: Int = 14) -> Sourced<[HeraDay]>? {
        guard let now = BinisoftExchange.civilDays(today) else { return nil }
        var byDay: [String: HeraDay] = [:]
        for entry in days {
            guard let ordinal = BinisoftExchange.civilDays(entry.day), now - ordinal >= 0, now - ordinal < window else { continue }
            byDay[entry.day] = entry
        }
        let recent = byDay.values.sorted { $0.day < $1.day }
        return recent.isEmpty ? nil : .hera(recent)
    }

    /// Values of the `days` days up to `now` with how many days back they are (one per day, the last wins).
    static func window(_ signals: [DailyHealthSignal], days: Int, asOf now: Date, calendar: Calendar,
                       _ value: (DailyHealthSignal) -> Double?) -> [(back: Int, value: Double)] {
        let end = calendar.startOfDay(for: now)
        var byBack: [Int: Double] = [:]
        for signal in signals {
            guard let v = value(signal), v.isFinite else { continue }
            let back = calendar.daysBetween(signal.day, end)
            guard back >= 0, back < days else { continue }
            byBack[back] = v
        }
        return byBack.keys.sorted().map { ($0, byBack[$0] ?? 0) }
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let middle = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
