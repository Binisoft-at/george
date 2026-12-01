import Foundation

// "Last time" for an exercise – one rule for prefill and the progression chip: what a performed
// session contributes. Exercises only (a cardio phase is never "last time" for anything), and
// nothing from a deload or test week, so the week after a deload is prefilled and judged from the
// last normal week.

/// What performed sessions contribute to "last time".
public enum PreviousPerformance {
    /// One exercise of one performed session.
    public struct Entry: Hashable, Sendable {
        public var exerciseKey: String
        /// The exercise's sets as performed.
        public var sets: [WorkoutSet]
        /// The plan week the session ran and its kind (nil for sessions without a plan).
        public var stage: Int?
        public var weekKind: WeekKind?
        /// The exercise's part was adapted (an alternative, tempo as zone 2, a hand edit).
        public var isAdapted: Bool

        public init(exerciseKey: String, sets: [WorkoutSet], stage: Int? = nil, weekKind: WeekKind? = nil, isAdapted: Bool = false) {
            self.exerciseKey = exerciseKey
            self.sets = sets
            self.stage = stage
            self.weekKind = weekKind
            self.isAdapted = isAdapted
        }
    }

    /// The entries of a performed session: per exercise the first item with a done set (as the
    /// history has always picked it), exercise items only; none for a deload or test week.
    public static func entries(in content: WorkoutContent) -> [Entry] {
        let origin = content.origin
        if let kind = origin?.weekKind, kind != .normal { return [] }
        var seen = Set<String>()
        var result: [Entry] = []
        var adaptedParts: [WorkoutPart?: Bool] = [:]
        func isAdapted(_ part: WorkoutPart?) -> Bool {
            guard origin != nil else { return false }
            if let known = adaptedParts[part] { return known }
            let adapted = content.isAdapted(part: part)
            adaptedParts[part] = adapted
            return adapted
        }
        for b in content.blocks.indices {
            for item in content.blocks[b].items where item.isExerciseItem && item.completedSets > 0 {
                guard seen.insert(item.exerciseKey).inserted else { continue }
                result.append(Entry(exerciseKey: item.exerciseKey, sets: item.sets, stage: origin?.selection.stage,
                                    weekKind: origin?.weekKind, isAdapted: isAdapted(content.part(ofBlock: b))))
            }
        }
        return result
    }
}
