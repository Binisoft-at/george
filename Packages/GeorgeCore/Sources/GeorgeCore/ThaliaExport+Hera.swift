import Foundation

// What George tells Hera through the same day files (George 2.0, hera/docs/SISTER-APPS.md §George). Hera
// reads them for strain, muscular load and muscle freshness; Thalia keeps them as unknown metrics. The
// metric names are plain strings here, not entries in `ExchangeMetric.table` (Hera's order), and every
// `refTitle` and `title` is German like the rest of the exchange.
//
// - Per finished workout (`kind` "value", `at` = its end, `ref` = its usual ref): `session_effort` (the
//   owner's rating 1–10), `energy_before` (the check-in 1–5), `hard_sets`, `volume_kg` (whole kg) and one
//   `muscle_load` per muscle (hard-set equivalents, 2 decimals, `ref` "muscle-<raw value>"). Ids are
//   `<metric>-<workout UUID>` and `muscle_load-<workout UUID>-<muscle>`; Hera joins on the UUID. Each is
//   left out when not rated, not asked or 0.
// - Per day (no `at`): `fitness_score`, `fitness_strength`, `fitness_consistency` – the George-only score
//   (strength and consistency from George's own records), never the full score with Apple Health inputs.
//
// Only workouts recorded in George: the load comes from `MuscleEngine.events` of George's own sets, never
// from `SportLoad` (other sports read from Apple Health). Nothing from Apple Health goes in.

/// One finished workout's hard sets, volume and load per muscle – from George's own sets only.
public struct ThaliaWorkoutLoad: Hashable, Sendable {
    /// Hard sets: the events that count once (`MuscleEvent.countsOnce`) – warm-ups and stretching don't.
    public var hardSets: Int
    /// The working volume (`SessionRecord.workingVolumeKg`: no warm-ups, no band kilograms).
    public var volumeKg: Double
    /// Hard-set equivalents per muscle: the sum of the workout's `MuscleEvent.load`.
    public var muscleLoad: [MuscleGroup: Double]

    public init(hardSets: Int = 0, volumeKg: Double = 0, muscleLoad: [MuscleGroup: Double] = [:]) {
        self.hardSets = hardSets
        self.volumeKg = volumeKg
        self.muscleLoad = muscleLoad
    }

    /// From one workout's events (pass only that workout's) and its working volume.
    public init(events: [MuscleEvent], volumeKg: Double) {
        var load: [MuscleGroup: Double] = [:]
        for event in events { load[event.group, default: 0] += event.load }
        self.init(hardSets: events.filter(\.countsOnce).count, volumeKg: volumeKg, muscleLoad: load)
    }

    /// Each record's numbers by its id, exactly from `MuscleEngine.events(from:effort:contributions:)` – the
    /// same events Progress and freshness use, without other sports from Apple Health. A record id that
    /// appears twice (a sync duplicate) counts once, its first copy.
    public static func byWorkout(_ records: [SessionRecord], effort: (UUID) -> Int = { _ in 0 },
                                 contributions: (WorkoutItem) -> [MuscleContribution]) -> [UUID: ThaliaWorkoutLoad] {
        var seen = Set<UUID>()
        let unique = records.filter { seen.insert($0.id).inserted }
        let events = Dictionary(grouping: MuscleEngine.events(from: unique, effort: effort, contributions: contributions),
                                by: \.sessionID)
        var result: [UUID: ThaliaWorkoutLoad] = [:]
        for record in unique {
            result[record.id] = ThaliaWorkoutLoad(events: events[record.id] ?? [], volumeKg: record.workingVolumeKg)
        }
        return result
    }
}

/// One day of the George-only fitness score for the exchange: each 0–100, nil when there is none. The
/// app fills it from the score's George-only result (strength and consistency from George's records);
/// the full score with Apple Health inputs never goes here.
public struct FitnessDayFacts: Hashable, Sendable {
    /// "2026-11-22"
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
}

extension ThaliaExport {
    // Metric ids of the details – also the start of their fact ids.
    public static let sessionEffort = "session_effort"
    public static let energyBefore = "energy_before"
    public static let hardSets = "hard_sets"
    public static let volumeKg = "volume_kg"
    public static let muscleLoad = "muscle_load"
    public static let fitnessScore = "fitness_score"
    public static let fitnessStrength = "fitness_strength"
    public static let fitnessConsistency = "fitness_consistency"
    /// The `ref` of the three fitness facts.
    public static let fitnessRef = "george-fitness"
    public static let fitnessRefTitle = "Fitnesswert"
    /// At most this many `muscle_load` facts per workout – Hera's limit, fixed even if George learns a muscle more.
    public static let maxMuscleFacts = 19

    /// "muscle-upperBack"
    public static func muscleRef(_ group: MuscleGroup) -> String { "muscle-" + group.rawValue }

    /// The muscle's German name – the same as Hera's (`HeraBase.MuscleGroup.title`).
    public static func muscleTitle(_ group: MuscleGroup) -> String {
        switch group {
        case .chest: return "Brust"
        case .shoulders: return "Schultern"
        case .biceps: return "Bizeps"
        case .triceps: return "Trizeps"
        case .forearms: return "Unterarme"
        case .abs: return "Bauch"
        case .obliques: return "Seitliche Bauchmuskeln"
        case .traps: return "Nacken-Schulter"
        case .upperBack: return "Oberer Rücken"
        case .lats: return "Latissimus"
        case .lowerBack: return "Unterer Rücken"
        case .glutes: return "Gesäß"
        case .hipFlexors: return "Hüftbeuger"
        case .quads: return "Oberschenkel vorne"
        case .hamstrings: return "Oberschenkel hinten"
        case .adductors: return "Adduktoren"
        case .abductors: return "Abduktoren"
        case .calves: return "Waden"
        case .neck: return "Hals"
        }
    }

    /// A muscle's load as written: 2 decimals.
    static func roundedLoad(_ value: Double) -> Double {
        guard value.isFinite, value > 0 else { return 0 }
        return (value * 100).rounded() / 100
    }

    /// A detail fact (`value`) among a workout's facts – not its `workout.done` or `cardio.done`.
    static func isDetail(_ fact: ExchangeFact) -> Bool { fact.kind == ExchangeKind.value.rawValue }

    /// A workout's details for Hera (called by `facts(for:)`, which already checked it is a finished
    /// George workout with a `workout.done` or `cardio.done`): effort and energy only when given in
    /// range, the rest only above 0.
    static func detailFacts(for workout: ThaliaWorkout, ref: String, refTitle: String, at: String) -> [ExchangeFact] {
        let uuid = workout.id.uuidString
        func value(_ metric: String, _ number: Double, title: String, unit: String? = nil) -> ExchangeFact {
            ExchangeFact(id: metric + "-" + uuid, kind: ExchangeKind.value.rawValue, ref: ref, refTitle: refTitle, title: title,
                         value: number, unit: unit, metric: metric, at: at, origin: .app)
        }
        var facts: [ExchangeFact] = []
        if (1...10).contains(workout.effort) {
            facts.append(value(sessionEffort, Double(workout.effort), title: "Anstrengung"))
        }
        if (1...5).contains(workout.energyBefore) {
            facts.append(value(energyBefore, Double(workout.energyBefore), title: "Energie vorher"))
        }
        guard let load = workout.load else { return facts }
        if load.hardSets > 0 {
            facts.append(value(hardSets, Double(load.hardSets), title: "Harte Sätze"))
        }
        let kilograms = load.volumeKg.isFinite ? load.volumeKg.rounded() : 0
        if kilograms > 0 {
            facts.append(value(volumeKg, kilograms, title: "Bewegtes Gewicht", unit: "kg"))
        }
        let muscles = MuscleGroup.allCases.compactMap { group -> (MuscleGroup, Double)? in
            let rounded = roundedLoad(load.muscleLoad[group] ?? 0)
            return rounded > 0 ? (group, rounded) : nil
        }
        for (group, rounded) in muscles.prefix(maxMuscleFacts) {
            let name = muscleTitle(group)
            facts.append(ExchangeFact(id: muscleLoad + "-" + uuid + "-" + group.rawValue, kind: ExchangeKind.value.rawValue,
                                      ref: muscleRef(group), refTitle: name, title: "Muskellast · " + name, value: rounded,
                                      metric: muscleLoad, at: at, origin: .app))
        }
        return facts
    }

    /// The day's fitness facts: `{"id":"fitness_score-2026-11-22","kind":"value","metric":"fitness_score",
    /// "ref":"george-fitness","refTitle":"Fitnesswert","title":"Fitnesswert","value":72,"origin":"app"}`, the
    /// same for `fitness_strength` ("Kraft") and `fitness_consistency` ("Beständigkeit"). A value outside
    /// 0–100, or a day that isn't one, gives none.
    public static func fitnessFacts(_ entry: FitnessDayFacts) -> [ExchangeFact] {
        guard BinisoftExchange.isDay(entry.day) else { return [] }
        let parts: [(metric: String, title: String, value: Int?)] = [
            (fitnessScore, fitnessRefTitle, entry.score),
            (fitnessStrength, "Kraft", entry.strength),
            (fitnessConsistency, "Beständigkeit", entry.consistency),
        ]
        return parts.compactMap { part in
            guard let value = part.value, (0...100).contains(value) else { return nil }
            return ExchangeFact(id: part.metric + "-" + entry.day, kind: ExchangeKind.value.rawValue, ref: fitnessRef,
                                refTitle: fitnessRefTitle, title: part.title, value: Double(value), metric: part.metric,
                                origin: .app)
        }
    }
}
