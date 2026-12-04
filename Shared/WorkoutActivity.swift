#if os(iOS) && canImport(ActivityKit)
import Foundation
import ActivityKit

/// The running workout on the Lock Screen and in the Dynamic Island (Live Activity).
///
/// Compiled into the iPhone app, which starts, updates and ends it (LiveActivityBridge), and into
/// the widget extension, which draws it. The state stays small: countdowns are dates the system
/// animates itself (`Text(timerInterval:)`), so the app only updates when something really changes.
struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// The exercise that's due now; empty once every set is done.
        var exercise: String
        /// The due set as the app shows it ("8 × 60 kg", "45 s"); may be empty.
        var setLine: String
        /// Set n of m within the exercise (0 when nothing is due).
        var setNumber: Int
        var setCount: Int
        /// Sets done / planned in the whole workout.
        var completedSets: Int
        var totalSets: Int
        /// A running rest (nil while working or paused).
        var restStartedAt: Date?
        var restEndsAt: Date?
        /// A running hold (timed set). For a per-side hold: the side that's running.
        var holdStartedAt: Date?
        var holdEndsAt: Date?
        var isPaused: Bool
        /// What the big button does: start the set (true) or log it as done (false). Paused: resume.
        var primaryIsStart: Bool
        /// Per-side holds: the side running now (1 or 2); nil otherwise (and from older app versions).
        var holdSide: Int? = nil
        /// A cardio phase: "Hard 2/4", "Active recovery" – shown instead of "Hold". Nil otherwise (and
        /// from older app versions).
        var caption: String? = nil
        /// A cardio phase: "Next: Active recovery 3:00"; nil after the last one.
        var nextLine: String? = nil
        /// A cardio phase: the one that starts by itself when it ends, and what follows that one. The
        /// Lock Screen shows it once the running one ran out before the app could update (it slept:
        /// the watch records), instead of standing still. Nil otherwise (and from older app versions).
        var nextCaption: String? = nil
        var nextStartsAt: Date? = nil
        var nextEndsAt: Date? = nil
        var lineAfterNext: String? = nil
    }

    var sessionID: UUID
    /// The workout's name ("UPPER").
    var title: String
    /// SF Symbol of the workout kind.
    var symbol: String
}

extension WorkoutActivityAttributes.ContentState {
    /// What to draw: this state, or – once its phase ran out (`isStale`) and the next phase of the
    /// segment runs at `now` – that phase with its countdown (it started by itself; the app catches
    /// up when it wakes, a Done then logs that phase).
    func shown(isStale: Bool, now: Date = Date()) -> (state: Self, isStale: Bool) {
        guard isStale, !isPaused, restEndsAt == nil, holdEndsAt != nil, let nextCaption,
              let nextStartsAt, let nextEndsAt, nextStartsAt <= now, now < nextEndsAt else { return (self, isStale) }
        var next = self
        next.caption = nextCaption
        next.holdStartedAt = nextStartsAt
        next.holdEndsAt = nextEndsAt
        next.holdSide = nil
        next.nextLine = lineAfterNext
        next.nextCaption = nil
        next.nextStartsAt = nil
        next.nextEndsAt = nil
        next.lineAfterNext = nil
        return (next, false)
    }

    var allSetsDone: Bool { exercise.isEmpty }

    var isResting: Bool { restEndsAt != nil }

    /// Rest countdown range (always lower ≤ upper; nil without a running rest).
    var restInterval: ClosedRange<Date>? { Self.interval(restStartedAt, restEndsAt) }

    /// Hold countdown range (nil without a running hold).
    var holdInterval: ClosedRange<Date>? { Self.interval(holdStartedAt, holdEndsAt) }

    /// The countdown to show right now: the rest, else a running hold.
    var countdown: (interval: ClosedRange<Date>, isRest: Bool)? {
        if let restInterval { return (restInterval, true) }
        if let holdInterval { return (holdInterval, false) }
        return nil
    }

    /// The content is outdated once the countdown ran out (the view then says "Go").
    var staleDate: Date? { restEndsAt ?? holdEndsAt }

    var primaryLabel: String {
        if isPaused { return "Resume" }
        return primaryIsStart ? "Start" : "Done"
    }

    var primarySymbol: String {
        if isPaused { return "play.fill" }
        return primaryIsStart ? "play.fill" : "checkmark"
    }

    /// "Hold", "Side 1 of 2" for a per-side hold, or the cardio phase ("Hard 2/4").
    var holdCaption: String {
        if let caption { return caption }
        guard let holdSide else { return "Hold" }
        return "Side \(holdSide) of 2"
    }

    /// "Set 2 of 4".
    var setPosition: String {
        guard setCount > 0 else { return "" }
        return "Set \(setNumber) of \(setCount)"
    }

    /// Share of the workout's sets that are done, 0…1.
    var workoutProgress: Double {
        guard totalSets > 0 else { return 0 }
        return min(1, max(0, Double(completedSets) / Double(totalSets)))
    }

    private static func interval(_ start: Date?, _ end: Date?) -> ClosedRange<Date>? {
        guard let end else { return nil }
        let lower = min(start ?? end, end)
        return lower...end
    }
}
#endif
