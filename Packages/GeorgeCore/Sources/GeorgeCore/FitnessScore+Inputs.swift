import Foundation

// The score's inputs. Every value says where it came from (`Origin`), so the George-only score can drop
// whatever came from Apple Health or Hera – and a Health value can never slip into it by accident. All
// inputs are optional: what isn't there is missing, never zero. Ages of readings are whole days before
// the scored day (`daysAgo`, nil = current).

extension FitnessScore {
    /// Where a value came from.
    public enum Origin: String, CaseIterable, Codable, Sendable {
        /// Recorded or typed in George (synced George data).
        case george
        /// Read from Apple Health.
        case health
        /// Hera's day scores – made from Apple Health, so Health-derived as well.
        case hera

        /// Apple Health or made from it: never in the George-only score, iCloud, the exchange or partners.
        public var isHealthDerived: Bool { self != .george }
    }

    /// A value with its origin.
    public struct Sourced<Value: Equatable & Sendable>: Equatable, Sendable {
        public var value: Value
        public var origin: Origin

        public init(_ value: Value, origin: Origin) {
            self.value = value
            self.origin = origin
        }

        public static func george(_ value: Value) -> Sourced { Sourced(value, origin: .george) }
        public static func health(_ value: Value) -> Sourced { Sourced(value, origin: .health) }
        public static func hera(_ value: Value) -> Sourced { Sourced(value, origin: .hera) }

        public var isHealthDerived: Bool { origin.isHealthDerived }
    }

    public enum Sex: String, CaseIterable, Codable, Sendable {
        case female, male
    }

    /// A measurement and how old it is.
    public struct Reading: Equatable, Sendable {
        public var value: Double
        /// Days before the scored day; nil = current.
        public var daysAgo: Int?

        public init(_ value: Double, daysAgo: Int? = nil) {
            self.value = value
            self.daysAgo = daysAgo
        }
    }

    /// Body weight and where it came from. George's settings hold 75 kg until someone types a weight;
    /// that default is never scored (`isMeasured`).
    public struct BodyMass: Equatable, Sendable {
        public enum Source: String, Codable, Sendable {
            /// Typed in George (Settings → Your Training).
            case typedInGeorge
            /// Apple Health's latest weight.
            case appleHealth
            /// George's settings default – a placeholder.
            case georgeDefault
        }

        public var kg: Double
        public var source: Source
        /// For a Health weight: days since it was measured.
        public var daysAgo: Int?

        public init(kg: Double, source: Source, daysAgo: Int? = nil) {
            self.kg = kg
            self.source = source
            self.daysAgo = daysAgo
        }

        /// George's settings value. `typed`: whether the person typed it (nil when George never recorded
        /// that – weights from before 2.0: then only a value other than the 75 kg default counts as typed).
        public static func fromSettings(kg: Double, typed: Bool?) -> BodyMass {
            let isTyped = typed ?? (abs(kg - FitnessScore.georgeDefaultBodyMassKg) > 0.001)
            return BodyMass(kg: kg, source: isTyped ? .typedInGeorge : .georgeDefault)
        }

        public var origin: Origin { source == .appleHealth ? .health : .george }
        public var isHealthDerived: Bool { origin.isHealthDerived }
        /// A real weight: typed or from Health, 30–300 kg. Never the default.
        public var isMeasured: Bool { source != .georgeDefault && kg.isFinite && (30...300).contains(kg) }
    }

    /// Resting heart rate: the last 7 days against the person's usual.
    public struct RestingHeartRate: Equatable, Sendable {
        /// Mean of the last 7 days, bpm.
        public var recentBpm: Double
        /// Median of the last 60 days, bpm; nil when there is too little history.
        public var baselineBpm: Double?
        /// Days with a value in the last 60.
        public var days: Int

        public init(recentBpm: Double, baselineBpm: Double? = nil, days: Int) {
            self.recentBpm = recentBpm
            self.baselineBpm = baselineBpm
            self.days = days
        }
    }

    /// Heart rate variability (SDNN, as Apple Health stores it) against the person's own usual – SDNN from
    /// spot readings is only ever compared with itself, never across people.
    public struct HRVTrend: Equatable, Sendable {
        /// Mean of the last 7 days, ms.
        public var recentMs: Double
        /// Mean of the last 60 days, ms.
        public var baselineMs: Double
        /// Standard deviation of ln(daily SDNN) over the last 60 days; nil uses 0.1 (about 10 %).
        public var baselineLogSD: Double?
        /// Days with a value in the last 60.
        public var days: Int

        public init(recentMs: Double, baselineMs: Double, baselineLogSD: Double? = nil, days: Int) {
            self.recentMs = recentMs
            self.baselineMs = baselineMs
            self.baselineLogSD = baselineLogSD
            self.days = days
        }
    }

    /// One night of the last 14 days.
    public struct SleepNight: Equatable, Sendable {
        public var asleepMinutes: Double
        /// Mid-sleep as a local clock time, minutes after midnight (0 ..< 1440); nil when unknown.
        public var midSleepMinute: Double?

        public init(asleepMinutes: Double, midSleepMinute: Double? = nil) {
            self.asleepMinutes = asleepMinutes
            self.midSleepMinute = midSleepMinute
        }

        /// From falling asleep and the final wake-up, the midpoint read as a clock time in `timeZone`.
        public init(asleepMinutes: Double, start: Date, end: Date, timeZone: TimeZone) {
            let middle = Date(timeIntervalSince1970: (start.timeIntervalSince1970 + end.timeIntervalSince1970) / 2)
            let local = middle.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: middle))
            let minute = (local / 60).truncatingRemainder(dividingBy: 1440)
            self.init(asleepMinutes: asleepMinutes, midSleepMinute: minute < 0 ? minute + 1440 : minute)
        }
    }

    /// One of Hera's days (from `<group>/Hera/sisters/scores.json`): its recovery and sleep scores, 0–100.
    public struct HeraDay: Equatable, Sendable {
        /// "2026-12-22"
        public var day: String
        public var recovery: Int?
        public var sleep: Int?

        public init(day: String, recovery: Int? = nil, sleep: Int? = nil) {
            self.day = day
            self.recovery = recovery
            self.sleep = sleep
        }
    }

    /// The four lift patterns of the strength part.
    public enum LiftPattern: String, CaseIterable, Codable, Sendable {
        case squat, hinge, push, pull

        public var title: String {
            switch self {
            case .squat: return "Squat"
            case .hinge: return "Deadlift"
            case .push: return "Bench press"
            case .pull: return "Barbell row"
            }
        }
    }

    /// The best estimated one-rep max of a pattern (Epley, sets of 1–10 reps), already converted to the
    /// pattern's main lift (a front squat × 1.15 counts as a back squat).
    public struct Lift: Equatable, Sendable {
        public var e1RMKg: Double
        /// Days before the scored day the best set was done; nil = current.
        public var daysAgo: Int?
        /// The exercise it came from ("Front Squat"), for the explanation.
        public var exercise: String?

        public init(e1RMKg: Double, daysAgo: Int? = nil, exercise: String? = nil) {
            self.e1RMKg = e1RMKg
            self.daysAgo = daysAgo
            self.exercise = exercise
        }
    }

    /// Everything the score may use for one day. The app fills what it has; nothing is required.
    public struct Inputs: Equatable, Sendable {
        /// George's training goal – it sets the weights.
        public var goal: TrainingGoal
        /// Off: the body part isn't part of the score (Settings switch "Include body measurements").
        public var includesBody: Bool

        public var age: Sourced<Int>?
        public var sex: Sourced<Sex>?
        public var bodyMass: BodyMass?
        public var heightCm: Sourced<Reading>?
        public var waistCm: Sourced<Reading>?
        public var bodyFatPercent: Sourced<Reading>?

        /// Apple Watch's cardio fitness estimate, ml/kg/min (median of the last 30 days).
        public var vo2max: Sourced<Reading>?
        public var restingHeartRate: Sourced<RestingHeartRate>?
        public var hrv: Sourced<HRVTrend>?
        /// The nights of the last 14 days.
        public var sleep: Sourced<[SleepNight]>?
        /// Hera's scores of the last 14 days (origin `.hera`).
        public var heraDays: Sourced<[HeraDay]>?
        /// Takes a medicine that lowers the heart rate (Health's cardio fitness medications): resting heart
        /// rate is then left out.
        public var heartRateMedication: Sourced<Bool>?

        /// Best lifts of the last 12 weeks, by pattern.
        public var lifts: [LiftPattern: Sourced<Lift>]
        /// Most push-ups in one set (last 12 weeks).
        public var pushUps: Sourced<Reading>?

        /// Aerobic minutes a week over the last 4 weeks (moderate + 2 × vigorous), one entry per source:
        /// George's own cardio, plus outside workouts from Health that George doesn't already have.
        public var aerobicMinutesPerWeek: [Sourced<Double>]
        /// Days a week with strength work over the last 4 weeks, one entry per source (Health: only days
        /// George has none).
        public var strengthDaysPerWeek: [Sourced<Double>]
        /// Share of the plan done over the last 4 weeks, 0–1.
        public var planAdherence: Sourced<Double>?
        /// Without a plan: weeks with a workout among the last 8, as a share 0–1.
        public var activeWeeksShare: Sourced<Double>?
        /// Days since George's first record (consistency trusts 4 weeks fully); nil = long enough.
        public var trackedDays: Sourced<Int>?

        public init(goal: TrainingGoal = .fitness, includesBody: Bool = true, age: Sourced<Int>? = nil, sex: Sourced<Sex>? = nil,
                    bodyMass: BodyMass? = nil, heightCm: Sourced<Reading>? = nil, waistCm: Sourced<Reading>? = nil,
                    bodyFatPercent: Sourced<Reading>? = nil, vo2max: Sourced<Reading>? = nil,
                    restingHeartRate: Sourced<RestingHeartRate>? = nil, hrv: Sourced<HRVTrend>? = nil,
                    sleep: Sourced<[SleepNight]>? = nil, heraDays: Sourced<[HeraDay]>? = nil,
                    heartRateMedication: Sourced<Bool>? = nil, lifts: [LiftPattern: Sourced<Lift>] = [:],
                    pushUps: Sourced<Reading>? = nil, aerobicMinutesPerWeek: [Sourced<Double>] = [],
                    strengthDaysPerWeek: [Sourced<Double>] = [], planAdherence: Sourced<Double>? = nil,
                    activeWeeksShare: Sourced<Double>? = nil, trackedDays: Sourced<Int>? = nil) {
            self.goal = goal
            self.includesBody = includesBody
            self.age = age
            self.sex = sex
            self.bodyMass = bodyMass
            self.heightCm = heightCm
            self.waistCm = waistCm
            self.bodyFatPercent = bodyFatPercent
            self.vo2max = vo2max
            self.restingHeartRate = restingHeartRate
            self.hrv = hrv
            self.sleep = sleep
            self.heraDays = heraDays
            self.heartRateMedication = heartRateMedication
            self.lifts = lifts
            self.pushUps = pushUps
            self.aerobicMinutesPerWeek = aerobicMinutesPerWeek
            self.strengthDaysPerWeek = strengthDaysPerWeek
            self.planAdherence = planAdherence
            self.activeWeeksShare = activeWeeksShare
            self.trackedDays = trackedDays
        }

        /// The same inputs without anything from Apple Health or Hera – what the George-only score sees.
        public func withoutHealthData() -> Inputs {
            func own<T>(_ value: Sourced<T>?) -> Sourced<T>? { value?.isHealthDerived == true ? nil : value }
            var copy = self
            copy.age = own(age)
            copy.sex = own(sex)
            copy.bodyMass = bodyMass?.isHealthDerived == true ? nil : bodyMass
            copy.heightCm = own(heightCm)
            copy.waistCm = own(waistCm)
            copy.bodyFatPercent = own(bodyFatPercent)
            copy.vo2max = own(vo2max)
            copy.restingHeartRate = own(restingHeartRate)
            copy.hrv = own(hrv)
            copy.sleep = own(sleep)
            copy.heraDays = own(heraDays)
            copy.heartRateMedication = own(heartRateMedication)
            copy.lifts = lifts.filter { !$0.value.isHealthDerived }
            copy.pushUps = own(pushUps)
            copy.aerobicMinutesPerWeek = aerobicMinutesPerWeek.filter { !$0.isHealthDerived }
            copy.strengthDaysPerWeek = strengthDaysPerWeek.filter { !$0.isHealthDerived }
            copy.planAdherence = own(planAdherence)
            copy.activeWeeksShare = own(activeWeeksShare)
            copy.trackedDays = own(trackedDays)
            return copy
        }

        /// Whether any value came from Apple Health or Hera.
        public var hasHealthData: Bool { self != withoutHealthData() }
    }

    /// The inputs a part can use – named in results, the explanation and the AI summary.
    public enum InputID: String, CaseIterable, Codable, Sendable {
        case age, sex, bodyMass = "body_mass", height, waist, bodyFat = "body_fat", vo2max, restingHeartRate = "resting_hr"
        case hrv, sleep, sleepTiming = "sleep_timing", heraScores = "hera_scores", heartRateMedication = "hr_medication"
        case squat, hinge, push, pull, pushUps = "push_ups", aerobicMinutes = "aerobic_minutes"
        case strengthDays = "strength_days", planAdherence = "plan_adherence", activeWeeks = "active_weeks"
        case trackedDays = "tracked_days"

        public var title: String {
            switch self {
            case .age: return "Age"
            case .sex: return "Sex"
            case .bodyMass: return "Body weight"
            case .height: return "Height"
            case .waist: return "Waist"
            case .bodyFat: return "Body fat"
            case .vo2max: return "VO₂ max"
            case .restingHeartRate: return "Resting heart rate"
            case .hrv: return "Heart rate variability"
            case .sleep: return "Sleep"
            case .sleepTiming: return "Sleep timing"
            case .heraScores: return "Hera's scores"
            case .heartRateMedication: return "Heart rate medication"
            case .squat: return "Squat"
            case .hinge: return "Deadlift"
            case .push: return "Bench press"
            case .pull: return "Barbell row"
            case .pushUps: return "Push-ups"
            case .aerobicMinutes: return "Active minutes"
            case .strengthDays: return "Strength days"
            case .planAdherence: return "Plan done"
            case .activeWeeks: return "Active weeks"
            case .trackedDays: return "Time with George"
            }
        }

        static func ordered(_ ids: [InputID]) -> [InputID] {
            let set = Set(ids)
            return allCases.filter { set.contains($0) }
        }

        init(_ pattern: LiftPattern) {
            switch pattern {
            case .squat: self = .squat
            case .hinge: self = .hinge
            case .push: self = .push
            case .pull: self = .pull
            }
        }
    }
}
