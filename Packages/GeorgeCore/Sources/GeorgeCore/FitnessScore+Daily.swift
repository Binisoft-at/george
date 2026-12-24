import Foundation

// The score's inputs for one day, from what the app gathered (George 2.0, score-app lane). The app reads George's
// own records and settings, Thalia's Planbasis, Hera's scores and – live, in memory only – Apple Health; this file
// turns them into the two variants:
//
// - full (shown on this device only): everything, Apple Health and Hera included, and the typed height, waist and
//   body fat;
// - George-only (may leave the device: Thalia's exchange, partners): strength and consistency from George's own
//   records, the typed weight and sex – never a Health or Hera value, never the typed body values.
//
// `history` computes both for every day of a window (62 days: the exchange's), each day's builders set to that day.

extension FitnessScore {
    /// A Health value with when it was measured.
    public struct DatedValue: Equatable, Hashable, Sendable {
        public var date: Date
        public var value: Double

        public init(date: Date, value: Double) {
            self.date = date
            self.value = value
        }
    }

    /// One "asleep" sample from Health (the app reads the stages and passes the asleep ones).
    public struct SleepSample: Equatable, Hashable, Sendable {
        public var start: Date
        public var end: Date
        /// The recording source (several devices may record the same night).
        public var source: String

        public init(start: Date, end: Date, source: String) {
            self.start = start
            self.end = end
            self.source = source
        }
    }

    /// One night: falling asleep, the final wake-up and the time asleep.
    public struct SleepSpan: Equatable, Hashable, Sendable {
        public var start: Date
        public var end: Date
        public var asleepMinutes: Double

        public init(start: Date, end: Date, asleepMinutes: Double) {
            self.start = start
            self.end = end
            self.asleepMinutes = asleepMinutes
        }
    }

    /// What Apple Health gave, in memory only (never stored or synced). Empty when Health isn't allowed.
    public struct HealthData: Equatable, Sendable {
        public var vo2max: [DatedValue]
        public var heightCm: [DatedValue]
        public var waistCm: [DatedValue]
        public var bodyFatPercent: [DatedValue]
        public var bodyMassKg: [DatedValue]
        public var sex: Sex?
        public var birthYear: Int?
        /// Daily resting heart rate, HRV and sleep hours (sleep hours are the fallback without `sleep`).
        public var signals: [DailyHealthSignal]
        public var sleep: [SleepSpan]
        /// Workouts from other apps and devices (George's own left out).
        public var workouts: [ExternalWorkout]
        /// Health's workouts were read: none of them is then a real "no outside training" (0 minutes).
        public var readsWorkouts: Bool

        public init(vo2max: [DatedValue] = [], heightCm: [DatedValue] = [], waistCm: [DatedValue] = [],
                    bodyFatPercent: [DatedValue] = [], bodyMassKg: [DatedValue] = [], sex: Sex? = nil, birthYear: Int? = nil,
                    signals: [DailyHealthSignal] = [], sleep: [SleepSpan] = [], workouts: [ExternalWorkout] = [],
                    readsWorkouts: Bool = false) {
            self.vo2max = vo2max
            self.heightCm = heightCm
            self.waistCm = waistCm
            self.bodyFatPercent = bodyFatPercent
            self.bodyMassKg = bodyMassKg
            self.sex = sex
            self.birthYear = birthYear
            self.signals = signals
            self.sleep = sleep
            self.workouts = workouts
            self.readsWorkouts = readsWorkouts || !workouts.isEmpty
        }

        public static let none = HealthData()

        public var isEmpty: Bool { self == .none }
    }

    /// A past week of the weekly goal (the streak's history): the fallback for the plan when the Planbasis has no
    /// numbers.
    public struct GoalWeek: Equatable, Hashable, Sendable {
        public var weekStart: Date
        public var goal: Int
        public var days: Int
        public var isBreak: Bool

        public init(weekStart: Date, goal: Int, days: Int, isBreak: Bool = false) {
            self.weekStart = weekStart
            self.goal = goal
            self.days = days
            self.isBreak = isBreak
        }
    }

    /// George's own data: records, settings and Thalia's Planbasis (none of it Health data).
    public struct GeorgeData: Sendable {
        public var records: [SessionRecord]
        /// Rated effort per workout (1–10); a workout without one is left out.
        public var efforts: [UUID: Int]
        public var goal: TrainingGoal
        public var includesBody: Bool
        /// Settings → Your Profile; 0 = not set (a year read from Health is `HealthData.birthYear`).
        public var birthYear: Int
        public var sex: Sex?
        public var bodyMassKg: Double
        public var bodyMassTyped: Bool?
        public var typedHeight: TypedBodyValue?
        public var typedWaist: TypedBodyValue?
        public var typedBodyFat: TypedBodyValue?
        public var planBasis: ThaliaPlanBasisFile?
        public var goalWeeks: [GoalWeek]
        public var breakWeeks: Set<Date>
        public var firstRecord: Date?

        public init(records: [SessionRecord], efforts: [UUID: Int] = [:], goal: TrainingGoal = .fitness, includesBody: Bool = true,
                    birthYear: Int = 0, sex: Sex? = nil, bodyMassKg: Double = FitnessScore.georgeDefaultBodyMassKg,
                    bodyMassTyped: Bool? = nil, typedHeight: TypedBodyValue? = nil, typedWaist: TypedBodyValue? = nil,
                    typedBodyFat: TypedBodyValue? = nil, planBasis: ThaliaPlanBasisFile? = nil, goalWeeks: [GoalWeek] = [],
                    breakWeeks: Set<Date> = [], firstRecord: Date? = nil) {
            self.records = records
            self.efforts = efforts
            self.goal = goal
            self.includesBody = includesBody
            self.birthYear = birthYear
            self.sex = sex
            self.bodyMassKg = bodyMassKg
            self.bodyMassTyped = bodyMassTyped
            self.typedHeight = typedHeight
            self.typedWaist = typedWaist
            self.typedBodyFat = typedBodyFat
            self.planBasis = planBasis
            self.goalWeeks = goalWeeks
            self.breakWeeks = breakWeeks
            self.firstRecord = firstRecord
        }
    }

    /// A day's inputs for both variants.
    public struct DayInputs: Equatable, Sendable {
        public var full: Inputs
        public var georgeOnly: Inputs
    }

    /// A Health body weight counts while it is at most this old; then the typed one does.
    public static let healthBodyMassDays = 180

    /// The inputs for `day` (the builders look back from it; nothing after it counts).
    public static func inputs(george: GeorgeData, health: HealthData, hera: [HeraDay], on day: Date, calendar: Calendar) -> DayInputs {
        let zone = calendar.timeZone
        let end = calendar.startOfDay(for: day)
        let dayEnd = calendar.addingDays(1, to: end).addingTimeInterval(-1)
        // The builders look back 12 weeks at most; the first record still counts for how long George was used.
        let oldest = calendar.addingDays(-120, to: end)
        let records = george.records.filter { $0.date <= dayEnd && $0.date >= oldest }
        let first = george.firstRecord ?? george.records.map(\.date).min()
        var full = Inputs(goal: george.goal, includesBody: george.includesBody)

        // Who: age and sex – George's own first, then Health's.
        let year = calendar.component(.year, from: day)
        if george.birthYear > 1900, year - george.birthYear > 0 {
            full.age = .george(year - george.birthYear)
        } else if let born = health.birthYear, born > 1900, year - born > 0 {
            full.age = .health(year - born)
        }
        if let sex = george.sex { full.sex = .george(sex) } else if let sex = health.sex { full.sex = .health(sex) }

        // Body: Health's weight while recent, else the one typed in George; the newer of typed and Health for the rest.
        let typedMass = BodyMass.fromSettings(kg: george.bodyMassKg, typed: george.bodyMassTyped)
        if let mass = latest(health.bodyMassKg, asOf: day, calendar: calendar), mass.daysAgo <= healthBodyMassDays {
            full.bodyMass = BodyMass(kg: mass.value, source: .appleHealth, daysAgo: mass.daysAgo)
        } else {
            full.bodyMass = typedMass
        }
        full.heightCm = newer(typed: george.typedHeight, health: health.heightCm, asOf: day, calendar: calendar)
        full.waistCm = newer(typed: george.typedWaist, health: health.waistCm, asOf: day, calendar: calendar)
        full.bodyFatPercent = newer(typed: george.typedBodyFat, health: health.bodyFatPercent, asOf: day, calendar: calendar)

        // Cardio and recovery: Health and Hera.
        full.vo2max = vo2maxReading(health.vo2max, asOf: day, calendar: calendar).map { .health($0) }
        full.restingHeartRate = restingHeartRate(from: health.signals, asOf: day, calendar: calendar)
        full.hrv = hrv(from: health.signals, asOf: day, calendar: calendar)
        full.sleep = sleepNights(spans: health.sleep, asOf: day, calendar: calendar)
            ?? sleepNights(from: health.signals, asOf: day, calendar: calendar)
        full.heraDays = recentHeraDays(hera, today: ExchangeDate.day(day, timeZone: zone))

        // Strength and consistency: George's own records.
        full.lifts = bestLifts(in: records, asOf: day, calendar: calendar)
        full.pushUps = bestPushUps(in: records, asOf: day, calendar: calendar)
        let efforts = george.efforts
        let own = consistency(of: records, asOf: day, calendar: calendar, firstRecord: first, timeZone: zone) { record in
            (efforts[record.id] ?? 0) >= 7 || record.kind == .hiit
        }
        own?.apply(to: &full)
        if health.readsWorkouts {
            let outside = outsideConsistency(health.workouts.filter { $0.start <= dayEnd }, asOf: day, calendar: calendar,
                                             georgeStrengthDays: own?.strengthDays ?? [], timeZone: zone)
            full.aerobicMinutesPerWeek.append(outside.aerobicMinutesPerWeek)
            full.strengthDaysPerWeek.append(outside.strengthDaysPerWeek)
        }
        full.planAdherence = PlanFit.scoreInput(records, file: george.planBasis, asOf: day, calendar: calendar,
                                                breakWeeks: george.breakWeeks, firstRecord: first)
            ?? goalAdherence(george.goalWeeks, asOf: day, calendar: calendar)

        var georgeOnly = full.forGeorgeOnly()
        georgeOnly.bodyMass = typedMass
        return DayInputs(full: full, georgeOnly: georgeOnly)
    }

    /// Both variants for each of the `days` days up to `today`, oldest first.
    public static func history(george: GeorgeData, health: HealthData, hera: [HeraDay], today: Date, calendar: Calendar,
                               days: Int = BinisoftExchange.keepDays) -> (full: [DayResult], georgeOnly: [DayResult]) {
        var full: [DayResult] = []
        var own: [DayResult] = []
        let end = calendar.startOfDay(for: today)
        for back in stride(from: max(1, days) - 1, through: 0, by: -1) {
            let start = calendar.addingDays(-back, to: end)
            // Midday of a past day, so its workouts count; today as it stands.
            let day = back == 0 ? today : start.addingTimeInterval(12 * 3600)
            let inputs = self.inputs(george: george, health: health, hera: hera, on: day, calendar: calendar)
            let key = ExchangeDate.day(start, timeZone: calendar.timeZone)
            full.append(DayResult(day: key, result: compute(inputs.full, variant: .full)))
            own.append(DayResult(day: key, result: compute(inputs.georgeOnly, variant: .georgeOnly)))
        }
        return (full, own)
    }

    /// The weekly goal's adherence over the 4 full weeks before `day`'s week (origin `.george`).
    public static func goalAdherence(_ weeks: [GoalWeek], asOf day: Date, calendar: Calendar) -> Sourced<Double>? {
        let thisWeek = calendar.weekStart(for: day)
        let past = weeks.filter { $0.weekStart < thisWeek }.sorted { $0.weekStart < $1.weekStart }.suffix(4)
        return planAdherence(past.map { PlanWeek(goal: $0.goal, days: $0.days, isBreak: $0.isBreak) }).map { .george($0) }
    }

    // MARK: Health values as of a day

    /// The newest value measured on or before `day` and how many days before it.
    public static func latest(_ values: [DatedValue], asOf day: Date, calendar: Calendar) -> (value: Double, daysAgo: Int)? {
        let end = calendar.addingDays(1, to: calendar.startOfDay(for: day))
        guard let newest = values.filter({ $0.date < end && $0.value.isFinite }).max(by: { $0.date < $1.date }) else { return nil }
        return (newest.value, max(0, calendar.daysBetween(newest.date, day)))
    }

    /// The typed or the Health value, whichever was measured later (typed on the same day wins).
    static func newer(typed: TypedBodyValue?, health: [DatedValue], asOf day: Date, calendar: Calendar) -> Sourced<Reading>? {
        let own = typed?.reading(asOf: day, calendar: calendar)
        guard let measured = latest(health, asOf: day, calendar: calendar) else { return own }
        let fromHealth = Sourced<Reading>.health(Reading(measured.value, daysAgo: measured.daysAgo))
        guard let own else { return fromHealth }
        let ownAge = own.value.daysAgo ?? Int.max
        return ownAge <= measured.daysAgo ? own : fromHealth
    }

    /// VO2 max as of `day`: the median of the 30 days up to the newest estimate (Apple's estimates jump from workout to
    /// workout), with that estimate's age.
    public static func vo2maxReading(_ values: [DatedValue], asOf day: Date, calendar: Calendar) -> Reading? {
        let end = calendar.addingDays(1, to: calendar.startOfDay(for: day))
        let known = values.filter { $0.date < end && $0.value.isFinite && $0.value > 0 }
        guard let newest = known.max(by: { $0.date < $1.date }) else { return nil }
        let from = newest.date.addingTimeInterval(-30 * 86_400)
        let window = known.filter { $0.date > from }.map(\.value).sorted()
        let middle = window.count / 2
        let median = window.count % 2 == 1 ? window[middle] : (window[middle - 1] + window[middle]) / 2
        return Reading(median, daysAgo: max(0, calendar.daysBetween(newest.date, day)))
    }

    // MARK: Sleep

    /// Nights from the asleep samples: grouped from noon to noon, per source the one with the most sleep (several
    /// devices recording the same night don't count twice), from its first sample's start to its last one's end.
    public static func sleepSpans(_ samples: [SleepSample], calendar: Calendar) -> [SleepSpan] {
        var nights: [Date: [String: (start: Date, end: Date, minutes: Double)]] = [:]
        for sample in samples where sample.end > sample.start {
            let night = calendar.startOfDay(for: sample.end.addingTimeInterval(-12 * 3600))
            let minutes = sample.end.timeIntervalSince(sample.start) / 60
            if let old = nights[night]?[sample.source] {
                nights[night]?[sample.source] = (min(old.start, sample.start), max(old.end, sample.end), old.minutes + minutes)
            } else {
                nights[night, default: [:]][sample.source] = (sample.start, sample.end, minutes)
            }
        }
        return nights.keys.sorted().compactMap { night in
            guard let best = nights[night]?.values.max(by: { $0.minutes < $1.minutes }) else { return nil }
            return SleepSpan(start: best.start, end: best.end, asleepMinutes: best.minutes)
        }
    }

    /// The nights that ended in the 14 days up to `day`, with their timing (for sleep regularity).
    public static func sleepNights(spans: [SleepSpan], asOf day: Date, calendar: Calendar) -> Sourced<[SleepNight]>? {
        let end = calendar.startOfDay(for: day)
        let nights = spans.filter { span in
            let back = calendar.daysBetween(span.end, end)
            return back >= 0 && back < 14 && span.asleepMinutes > 0 && span.end <= calendar.addingDays(1, to: end)
        }
        .sorted { $0.end < $1.end }
        .map { SleepNight(asleepMinutes: $0.asleepMinutes, start: $0.start, end: $0.end, timeZone: calendar.timeZone) }
        return nights.isEmpty ? nil : .health(nights)
    }
}
