import Foundation

/// "What's next in George" as one spoken sentence (Siri's answer), in the coach's words:
/// "Bench Press, set 2 of 4: 8 × 60 kg. Rest 0:45 left." – or, with no workout running,
/// "Next up: UPPER, about 55 min."
public enum WorkoutStatusLine {
    /// - `live`: the running workout as the watch gets it; nil when none runs.
    /// - `next`: what a Start would begin when none runs (its title and estimated minutes).
    public static func compose(live: WatchLiveState?, unit: WeightUnit, next: (title: String, minutes: Int?)?, now: Date) -> String {
        guard let live else {
            guard let next else { return "Nothing planned right now." }
            guard let minutes = next.minutes, minutes > 0 else { return "Next up: \(next.title)." }
            return "Next up: \(next.title), about \(minutes) min."
        }
        guard let due = live.due else { return "All sets done. Finish when you're ready." }
        var line = due.exercise.name
        let place = position(of: due.set, number: due.number, of: due.of)
        if !place.isEmpty { line += ", \(place)" }
        let what = target(of: due.set, usesBand: due.exercise.usesBand == true, unit: unit)
        if !what.isEmpty { line += ": \(what)" }
        line += "."
        if live.isPaused { return line + " Paused." }
        if let rest = live.restRemaining(at: now) {
            return line + " Rest \(Format.clock(Int(rest.rounded(.up)))) left."
        }
        if let hold = live.holdRemaining(at: now), hold > 0 {
            return line + " \(Format.clock(Int(hold.rounded(.up)))) left."
        }
        return line
    }

    /// "set 2 of 4", "warm-up set", "drop set"; empty for an exercise of one set.
    private static func position(of set: WatchSet, number: Int, of count: Int) -> String {
        if set.index == SetKind.warmup.badge { return "warm-up set" }
        if set.index == SetKind.drop.badge { return "drop set" }
        return count > 1 ? "set \(number) of \(count)" : ""
    }

    /// "8 × 60 kg", "8 × 132.28 lb", "8 reps" (bodyweight), "45 seconds"; the phone's label for
    /// anything else (distance, a band's level).
    private static func target(of set: WatchSet, usesBand: Bool, unit: WeightUnit) -> String {
        if set.isTimed == true, let seconds = set.seconds, seconds > 0 {
            return CoachScript.duration(seconds)
        }
        guard !usesBand, let reps = set.reps ?? set.targetReps else { return set.label == "—" ? "" : set.label }
        guard let kg = set.weightKg, kg > 0 else { return reps == 1 ? "1 rep" : "\(reps) reps" }
        return "\(reps) × \(Format.weight(kg, unit: unit))"
    }
}
