import Foundation

/// The line on the finish screen, shown once the workout is saved – in George's voice (`BuddyCopy`):
/// praise for clean logging and sensible decisions, rests and adjustments included, never for
/// training through exhaustion. Picked to fit the workout: a confirmed record, a low-energy day, a
/// long streak, stopping early, or just a good session.
public enum FinishQuote {
    public struct Context: Sendable {
        public var hasRecord: Bool
        public var energyBefore: Int
        public var streakWeeks: Int
        public var completion: Double
        public var minutes: Int

        public init(hasRecord: Bool = false, energyBefore: Int = 0, streakWeeks: Int = 0, completion: Double = 1, minutes: Int = 45) {
            self.hasRecord = hasRecord
            self.energyBefore = energyBefore
            self.streakWeeks = streakWeeks
            self.completion = completion
            self.minutes = minutes
        }
    }

    /// Only for a confirmed record: the caller passes `hasRecord` from `StatsEngine.newRecords` on
    /// the saved workout (done sets that beat an earlier stored best).
    static let records = [
        "New best – built set by set, and now it's on the record.",
        "A new best. All the sets you logged before made this one possible.",
        "New best. Enjoy it, and recover well before the next one.",
    ]
    /// A low-energy start: a sensible, lighter choice is the praise, never toughness.
    static let lowEnergy = [
        "Low-energy days call for a lighter touch. Recover well today.",
        "Adjusting to a low day is good training, not a step back.",
        "Logged and saved. On a low day, easing off is a smart call.",
    ]
    static let streak = [
        "Week %d of your streak. Steady weeks like this add up.",
        "%d weeks in a row – rest days included. That's what keeps it going.",
    ]
    /// Stopped early: an adjustment, and every set done still counts.
    static let partial = [
        "Ending early can be the right call. Every set you did is saved.",
        "You adjusted the plan to the day. Every set you logged counts.",
    ]
    static let long = [
        "That was a long one. Eat well and sleep well – recovery does the rest.",
    ]
    static let general = [
        "Workout logged. Clean numbers make next time easy to plan.",
        "Another workout saved. Steady weeks are what build strength.",
        "Good session. Recovery is part of training too – enjoy the rest.",
        "Every set is logged. Next time starts from these numbers.",
        "Done and saved. Small steps every week add up.",
        "That's in the books. Rest well and come back fresh.",
        "Nice work. Clean logging today, better planning tomorrow.",
    ]

    /// A line for this workout; `seed` varies it between workouts (e.g. the session id's hash).
    public static func pick(_ context: Context, seed: Int) -> String {
        // abs(Int.min) would trap; every other seed picks as before.
        let index = seed == .min ? Int.max : abs(seed)
        if context.hasRecord { return records[index % records.count] }
        if (1...2).contains(context.energyBefore) { return lowEnergy[index % lowEnergy.count] }
        if context.completion < 0.75 { return partial[index % partial.count] }
        if context.streakWeeks >= 3 && index % 2 == 0 {
            return String(format: streak[index % streak.count], context.streakWeeks)
        }
        if context.minutes >= 75 { return long[index % long.count] }
        return general[index % general.count]
    }
}
