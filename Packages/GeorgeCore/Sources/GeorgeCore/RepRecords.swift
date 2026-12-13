import Foundation

// Rep records: the heaviest weight an exercise was ever done with for a number of reps, so a set
// can show "Best for 8 reps: 82.5 kg" next to its plan. Unlike "last time" (`PreviousPerformance`),
// every performed week counts – a test week is where records are set.

/// The heaviest weight done for at least some number of reps.
public struct RepRecord: Hashable, Sendable {
    public var weightKg: Double
    /// The reps done with that weight (can be more than were asked for).
    public var reps: Int
    /// When it was done (the first time, if it was matched later).
    public var date: Date

    public init(weightKg: Double, reps: Int, date: Date) {
        self.weightKg = weightKg
        self.reps = reps
        self.date = date
    }

    /// "Best for 8 reps: 82.5 kg", "Best for 8 reps: 82.5 kg × 10" when it was done for more reps.
    public func label(forReps wanted: Int, unit: WeightUnit) -> String {
        let weight = Format.weight(weightKg, unit: unit)
        let what = reps > wanted ? "\(weight) × \(reps)" : weight
        return "Best for \(wanted) \(wanted == 1 ? "rep" : "reps"): \(what)"
    }
}

/// Rep records per exercise (`WorkoutItem.exerciseKey`), built from performed workouts.
public struct RepRecordIndex: Sendable {
    /// Per exercise, the sets no other set beats on both weight and reps, heaviest first.
    private var frontier: [String: [RepRecord]] = [:]

    public init() {}

    /// Adds the done sets of a performed workout: exercises done for reps (not timed, not for
    /// distance, not with a band), sets with weight and reps, warm-ups left out.
    public mutating func add(_ content: WorkoutContent, date: Date) {
        for item in content.allItems where item.isExerciseItem && item.mode == .reps && !item.usesBand(workoutKind: nil) {
            for set in item.sets where set.isDone && set.kind != .warmup {
                guard let reps = set.effectiveReps, reps > 0, let kg = set.effectiveWeight, kg > 0 else { continue }
                add(RepRecord(weightKg: kg, reps: reps, date: date), for: item.exerciseKey)
            }
        }
    }

    /// Adds one set. A set that is beaten on weight and reps by one already known adds nothing; an
    /// equal one keeps the earlier date.
    public mutating func add(_ record: RepRecord, for key: String) {
        var list = frontier[key] ?? []
        if list.contains(where: { $0.weightKg >= record.weightKg && $0.reps >= record.reps }) { return }
        list.removeAll { $0.weightKg <= record.weightKg && $0.reps <= record.reps }
        list.append(record)
        list.sort { $0.weightKg != $1.weightKg ? $0.weightKg > $1.weightKg : $0.reps > $1.reps }
        frontier[key] = list
    }

    /// The heaviest weight done for at least `reps` reps; nil when it was never done that often
    /// with weight.
    public func best(for key: String, reps: Int) -> RepRecord? {
        guard reps > 0 else { return nil }
        // Heaviest first, so the first with enough reps is the one.
        return frontier[key]?.first { $0.reps >= reps }
    }

    public var isEmpty: Bool { frontier.isEmpty }
}
