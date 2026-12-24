import Foundation

// George's fitness score "gfs-1" (docs/PLAN-2.0.md §1): one slow number 0–100 from five parts – cardio,
// strength, consistency, body, recovery –, each 0–100 with its own confidence, weighted by the training
// goal. Missing data is never a zero: the weights are renormalised over what is there, and below 50 %
// coverage there is no score at all, only hints what to add. Every table is a published reference
// (FRIEND 2022, Life's Essential 8, NICE NG246 …) or a stated heuristic; sources in `explanation`.
//
// Two variants, kept apart in types: `.full` uses Apple Health (and Hera's scores, which come from
// Health) and never leaves the device; `.georgeOnly` uses George's own records only – strength from
// George sets against a body weight typed in George, consistency from George sessions – and is the one
// score that may go to the exchange, iCloud or partners (guideline 5.1.3(ii)).
//
// Hera's recovery and readiness are fast day states; this is a trait that moves over weeks. They are
// never mixed into one number – the recovery part only averages two weeks of habits.

/// The fitness score: inputs, parts, the result and how it is shown over time.
public enum FitnessScore {
    /// The formula's version. When it changes, every day is computed again, so trends stay comparable.
    public static let version = "gfs-1"
    /// No score below this share of the goal's weight with data.
    public static let minimumCoverage = 0.5
    /// `SyncedSettings.bodyMassKg`'s default – a placeholder, never a measurement, so never scored.
    public static let georgeDefaultBodyMassKg = 75.0

    /// The five parts, in display order.
    public enum Part: String, CaseIterable, Codable, Sendable, Identifiable {
        case cardio, strength, consistency, body, recovery
        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .cardio: return "Cardio"
            case .strength: return "Strength"
            case .consistency: return "Consistency"
            case .body: return "Body"
            case .recovery: return "Recovery"
            }
        }
    }

    /// Which data a score may use.
    public enum Variant: String, CaseIterable, Codable, Sendable {
        /// Everything George knows, Apple Health and Hera included. Device-only.
        case full
        /// George's own records only (strength and consistency). The only score that may leave the device.
        case georgeOnly

        /// The parts this variant can have.
        public var parts: [Part] {
            switch self {
            case .full: return Part.allCases
            case .georgeOnly: return [.strength, .consistency]
            }
        }
    }

    /// Display bands – "Getting started", never "poor".
    public enum Band: String, CaseIterable, Codable, Sendable {
        case excellent, strong, solid, building, gettingStarted

        public init(score: Int) {
            switch score {
            case 85...: self = .excellent
            case 70..<85: self = .strong
            case 55..<70: self = .solid
            case 40..<55: self = .building
            default: self = .gettingStarted
            }
        }

        public var title: String {
            switch self {
            case .excellent: return "Excellent"
            case .strong: return "Strong"
            case .solid: return "Solid"
            case .building: return "Building"
            case .gettingStarted: return "Getting started"
            }
        }

        /// The lowest score of the band.
        public var lowerBound: Int {
            switch self {
            case .excellent: return 85
            case .strong: return 70
            case .solid: return 55
            case .building: return 40
            case .gettingStarted: return 0
            }
        }
    }

    /// The goal's weight of each part, summing to 1 (score.md §3). George's `.endurance` is muscular
    /// endurance, so it leans on strength (with push-ups counting more), not on cardio.
    public static func weights(for goal: TrainingGoal) -> [Part: Double] {
        switch goal {
        case .strength: return [.cardio: 0.15, .strength: 0.40, .consistency: 0.20, .body: 0.10, .recovery: 0.15]
        case .muscle: return [.cardio: 0.15, .strength: 0.30, .consistency: 0.25, .body: 0.15, .recovery: 0.15]
        case .fitness: return [.cardio: 0.30, .strength: 0.20, .consistency: 0.20, .body: 0.15, .recovery: 0.15]
        case .endurance: return [.cardio: 0.20, .strength: 0.30, .consistency: 0.25, .body: 0.10, .recovery: 0.15]
        }
    }

    /// The parts a score of `variant` is made of: the variant's parts, without Body when it is switched off.
    public static func parts(_ variant: Variant, includesBody: Bool = true) -> [Part] {
        variant.parts.filter { includesBody || $0 != .body }
    }

    /// The weights of `parts`, renormalised to sum to 1 (the George-only score has two parts only).
    public static func weights(for goal: TrainingGoal, parts: [Part]) -> [Part: Double] {
        let all = weights(for: goal)
        let total = parts.reduce(0) { $0 + (all[$1] ?? 0) }
        guard total > 0 else { return [:] }
        return Dictionary(uniqueKeysWithValues: parts.map { ($0, (all[$0] ?? 0) / total) })
    }
}

// MARK: - Result

extension FitnessScore {
    /// One scored piece inside a part ("VO₂ max", "Sleep duration").
    public struct Component: Codable, Equatable, Sendable {
        public var measure: Measure
        /// 0–100.
        public var points: Double
        /// 0–1: how far the piece can be trusted (recency, the tables fitting the person).
        public var confidence: Double
        /// Its weight inside the part.
        public var weight: Double

        public init(measure: Measure, points: Double, confidence: Double, weight: Double) {
            self.measure = measure
            self.points = points
            self.confidence = confidence
            self.weight = weight
        }
    }

    /// What a component measures.
    public enum Measure: String, CaseIterable, Codable, Sendable {
        case vo2max, restingHeartRate = "resting_hr", lifts, pushUps = "push_ups", aerobicMinutes = "aerobic_minutes"
        case strengthDays = "strength_days", planAdherence = "plan_adherence", waistToHeight = "waist_to_height"
        case bodyFat = "body_fat", bmi, sleepDuration = "sleep_duration", sleepRegularity = "sleep_regularity", hrv
        case restingHeartRateChange = "resting_hr_change", heraSleep = "hera_sleep", heraRecovery = "hera_recovery"

        public var title: String {
            switch self {
            case .vo2max: return "VO₂ max"
            case .restingHeartRate: return "Resting heart rate"
            case .lifts: return "Best lifts"
            case .pushUps: return "Push-ups"
            case .aerobicMinutes: return "Active minutes"
            case .strengthDays: return "Strength days"
            case .planAdherence: return "Plan done"
            case .waistToHeight: return "Waist to height"
            case .bodyFat: return "Body fat"
            case .bmi: return "BMI"
            case .sleepDuration: return "Sleep duration"
            case .sleepRegularity: return "Sleep regularity"
            case .hrv: return "Heart rate variability"
            case .restingHeartRateChange: return "Resting heart rate vs usual"
            case .heraSleep: return "Hera sleep score"
            case .heraRecovery: return "Hera recovery score"
            }
        }

        /// The title inside a sentence: "resting heart rate". Names and abbreviations stay as written
        /// ("VO₂ max", "BMI", "Hera sleep score").
        public var inlineTitle: String {
            switch self {
            case .vo2max, .bmi, .heraSleep, .heraRecovery: return title
            default: return title.lowercased()
            }
        }

        /// The titles as one list in a sentence: the first as titled, the others inline –
        /// "VO₂ max, resting heart rate", "Sleep duration, sleep regularity, BMI".
        public static func sentenceList(_ measures: [Measure], separator: String = ", ") -> String {
            measures.enumerated().map { $0.offset == 0 ? $0.element.title : $0.element.inlineTitle }
                .joined(separator: separator)
        }
    }

    /// One part of a result.
    public struct PartResult: Codable, Equatable, Sendable, Identifiable {
        public var part: Part
        /// 0–100; nil without data (never 0-filled).
        public var points: Double?
        /// 0–1; 0 without data.
        public var confidence: Double
        /// The goal's weight of the part within the variant (all parts of a result sum to 1).
        public var weight: Double
        /// The part's share of the score after renormalisation (weight × confidence over the total).
        public var share: Double
        /// The inputs it used.
        public var inputs: [InputID]
        /// Whether any of them came from Apple Health or Hera.
        public var usesHealthData: Bool
        /// The scored pieces.
        public var components: [Component]

        public init(part: Part, points: Double? = nil, confidence: Double = 0, weight: Double = 0, share: Double = 0,
                    inputs: [InputID] = [], usesHealthData: Bool = false, components: [Component] = []) {
            self.part = part
            self.points = points
            self.confidence = confidence
            self.weight = weight
            self.share = share
            self.inputs = inputs
            self.usesHealthData = usesHealthData
            self.components = components
        }

        public var id: Part { part }
        /// Whole points as shown.
        public var rounded: Int? { points.map { Int($0.rounded()) } }
        public var hasData: Bool { points != nil && confidence > 0 }
    }

    /// A day's score. Codable for a cache on the device – a `.full` result is Health-derived, so never into
    /// iCloud, SwiftData, the exchange or partners.
    public struct Result: Codable, Equatable, Sendable {
        public var version: String
        public var variant: Variant
        public var goal: TrainingGoal
        /// 0–100, nil below `minimumCoverage`.
        public var score: Int?
        /// The unrounded score (smoothing works on it); nil like `score`.
        public var exactScore: Double?
        /// 0–1: the goal's weight with data, each part counted by its confidence.
        public var coverage: Double
        /// Every part of the variant (Body left out when switched off), in `Part` order.
        public var parts: [PartResult]
        /// What to add, most useful first.
        public var hints: [Hint]

        public init(version: String = FitnessScore.version, variant: Variant, goal: TrainingGoal, score: Int?, exactScore: Double?,
                    coverage: Double, parts: [PartResult], hints: [Hint] = []) {
            self.version = version
            self.variant = variant
            self.goal = goal
            self.score = score
            self.exactScore = exactScore
            self.coverage = coverage
            self.parts = parts
            self.hints = hints
        }

        enum CodingKeys: String, CodingKey { case version, variant, goal, score, exactScore, coverage, parts, hints }

        // By hand: `TrainingGoal` is no Codable type of its own, so the goal goes as its raw value.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let raw = try c.decode(String.self, forKey: .goal)
            guard let goal = TrainingGoal(rawValue: raw) else {
                throw DecodingError.dataCorruptedError(forKey: .goal, in: c, debugDescription: "unknown goal \(raw)")
            }
            self.init(version: try c.decode(String.self, forKey: .version), variant: try c.decode(Variant.self, forKey: .variant),
                      goal: goal, score: try c.decodeIfPresent(Int.self, forKey: .score),
                      exactScore: try c.decodeIfPresent(Double.self, forKey: .exactScore),
                      coverage: try c.decode(Double.self, forKey: .coverage), parts: try c.decode([PartResult].self, forKey: .parts),
                      hints: try c.decodeIfPresent([Hint].self, forKey: .hints) ?? [])
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(version, forKey: .version)
            try c.encode(variant, forKey: .variant)
            try c.encode(goal.rawValue, forKey: .goal)
            try c.encodeIfPresent(score, forKey: .score)
            try c.encodeIfPresent(exactScore, forKey: .exactScore)
            try c.encode(coverage, forKey: .coverage)
            try c.encode(parts, forKey: .parts)
            try c.encode(hints, forKey: .hints)
        }

        public var band: Band? { score.map(Band.init(score:)) }
        public var hasScore: Bool { score != nil }
        public func part(_ part: Part) -> PartResult? { parts.first { $0.part == part } }
        /// Whether any Apple Health or Hera value went into it – never for `.georgeOnly`.
        public var usesHealthData: Bool { parts.contains { $0.usesHealthData } }
        /// The one check before iCloud, the exchange or partners: only a George-only score without any
        /// Health-derived value may leave the device (guideline 5.1.3(ii)).
        public var mayLeaveDevice: Bool { variant == .georgeOnly && !usesHealthData }
        /// Coverage as shown: "85 %". Rounded down, so "50 %" always comes with a score.
        public var coveragePercent: Int { Int((coverage * 100 + 1e-6).rounded(.down)) }
    }

    /// Something to add that would make the score fuller – plain and kind.
    public struct Hint: Codable, Equatable, Sendable, Identifiable {
        /// Stable key ("add_vo2max").
        public var id: String
        public var part: Part
        public var text: String
        /// About how much coverage it could add (for ordering).
        public var gain: Double

        public init(id: String, part: Part, text: String, gain: Double) {
            self.id = id
            self.part = part
            self.text = text
            self.gain = gain
        }
    }
}

// MARK: - Computing

extension FitnessScore {
    /// The score of one day from `inputs`. `.georgeOnly` first drops every Apple Health and Hera value
    /// (`Inputs.withoutHealthData()`), then scores strength and consistency only.
    public static func compute(_ inputs: Inputs, variant: Variant = .full) -> Result {
        let used = variant == .georgeOnly ? inputs.withoutHealthData() : inputs
        let parts = parts(variant, includesBody: used.includesBody)
        let weights = weights(for: used.goal, parts: parts)
        var results: [PartResult] = parts.map { part in
            var result = score(part, used)
            result.weight = weights[part] ?? 0
            if result.points == nil { result.confidence = 0 }
            return result
        }
        let weighted = results.reduce(0) { $0 + $1.weight * $1.confidence }
        let coverage = min(1, max(0, weighted))
        for index in results.indices {
            results[index].share = weighted > 0 ? results[index].weight * results[index].confidence / weighted : 0
        }
        var exact: Double?
        if coverage >= minimumCoverage - 1e-9, weighted > 0 {
            let sum = results.reduce(0) { $0 + $1.weight * $1.confidence * ($1.points ?? 0) }
            exact = min(100, max(0, sum / weighted))
        }
        let hints = FitnessScore.hints(for: used, variant: variant, parts: results)
        return Result(variant: variant, goal: used.goal, score: exact.map { Int($0.rounded()) }, exactScore: exact,
                      coverage: coverage, parts: results, hints: hints)
    }

    /// A part from its components: points renormalised over the components with data, confidence the
    /// weight with data over all the part's weight.
    static func combine(_ part: Part, _ components: [Component], totalWeight: Double, inputs: [InputID],
                        usesHealthData: Bool) -> PartResult {
        let present = components.filter { $0.confidence > 0 }
        let weighted = present.reduce(0) { $0 + $1.weight * $1.confidence }
        guard weighted > 0, totalWeight > 0 else { return PartResult(part: part) }
        let points = present.reduce(0) { $0 + $1.weight * $1.confidence * $1.points } / weighted
        return PartResult(part: part, points: min(100, max(0, points)), confidence: min(1, weighted / totalWeight),
                          inputs: InputID.ordered(inputs), usesHealthData: usesHealthData, components: present)
    }

    static func score(_ part: Part, _ inputs: Inputs) -> PartResult {
        switch part {
        case .cardio: return cardio(inputs)
        case .strength: return strength(inputs)
        case .consistency: return consistency(inputs)
        case .body: return body(inputs)
        case .recovery: return recovery(inputs)
        }
    }
}
