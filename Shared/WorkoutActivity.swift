#if os(iOS) && canImport(ActivityKit)
import Foundation
import ActivityKit
import GeorgeCore

/// The running workout on the Lock Screen and in the Dynamic Island (Live Activity).
///
/// Compiled into the iPhone app, which starts, updates and ends it (LiveActivityBridge), and into
/// the widget extension, which draws it. The state stays small: countdowns and the workout clock are
/// dates the system animates itself (`Text(timerInterval:)`, `.timer`), so the app only updates when
/// something really changes. What it says comes from GeorgeCore's `LiveGlance`, like the watch.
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
        /// A running hold (timed set) or cardio phase. For a per-side hold: the side that's running.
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
        /// The workout clock while it runs: when the workout would have started without its pauses.
        /// Nil while paused and from older app versions.
        var clockStart: Date? = nil
        /// The workout clock while paused, in seconds; nil while it runs.
        var clockSeconds: Int? = nil
        /// The saved workout ("52 min · 18 sets · 2 records"): the card says "Workout saved" and has no
        /// buttons. Nil while the workout runs.
        var summary: String? = nil
        /// The state in one short line (`GlanceCopy`): "REST", "SIDE 1 OF 2", "HARD 2/4",
        /// "NOW · SET 2 OF 4", "PAUSED". Nil from older app versions.
        var eyebrow: String? = nil
        /// What the countdown counts (`LiveGlance.Countdown.Kind`: "rest", "hold", "phase"); nil without
        /// one and from older app versions.
        var countdownKind: String? = nil
    }

    var sessionID: UUID
    /// The workout's name ("UPPER").
    var title: String
    /// SF Symbol of the workout kind.
    var symbol: String
    /// The workout's own colour ("#RRGGBB", its kind's when it has none); nil from older app versions.
    var tintHex: String? = nil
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
        // The same words LiveGlance uses for a running phase.
        next.eyebrow = nextCaption.uppercased()
        next.countdownKind = LiveGlance.Countdown.Kind.phase.rawValue
        return (next, false)
    }

    var allSetsDone: Bool { exercise.isEmpty }

    /// The workout was saved: the card only says so.
    var isSaved: Bool { summary != nil }

    var isResting: Bool { restEndsAt != nil }

    /// Rest countdown range (always lower ≤ upper; nil without a running rest).
    var restInterval: ClosedRange<Date>? { Self.interval(restStartedAt, restEndsAt) }

    /// Hold countdown range (nil without a running hold).
    var holdInterval: ClosedRange<Date>? { Self.interval(holdStartedAt, holdEndsAt) }

    /// The countdown to show right now: the rest, else a running hold or phase.
    var countdown: (interval: ClosedRange<Date>, isRest: Bool)? {
        if let restInterval { return (restInterval, true) }
        if let holdInterval { return (holdInterval, false) }
        return nil
    }

    /// What the running countdown counts (nil without one). Older app versions didn't say: a rest, a
    /// phase when it has a caption, else a hold.
    var countdownType: LiveGlance.Countdown.Kind? {
        guard let countdown else { return nil }
        if let countdownKind, let kind = LiveGlance.Countdown.Kind(rawValue: countdownKind) { return kind }
        if countdown.isRest { return .rest }
        return caption != nil ? .phase : .hold
    }

    /// The word over the countdown: "REST", "HOLD", "SIDE 1 OF 2", "HARD 2/4".
    var countdownCaption: String {
        if countdown != nil, !isPaused, let eyebrow, !eyebrow.isEmpty { return eyebrow }
        if countdown?.isRest == true { return GlanceCopy.rest }
        return holdCaption.uppercased()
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

// MARK: - Samples

// For the widget previews and the app's widget gallery: one workout in each state the card knows.
extension WorkoutActivityAttributes {
    static var preview: WorkoutActivityAttributes {
        WorkoutActivityAttributes(sessionID: UUID(), title: "Upper", symbol: WorkoutKind.gym.symbol, tintHex: WorkoutKind.gym.colorHex)
    }
}

extension WorkoutActivityAttributes.ContentState {
    /// Set 2 of 4 waits for its Start.
    static var working: Self {
        sample(exercise: "Bench Press", setLine: "8 × 60 kg", setNumber: 2, setCount: 4, completedSets: 5,
               eyebrow: GlanceCopy.now(set: 2, of: 4), primaryIsStart: true)
    }

    /// 90 s of rest, 30 s gone.
    static var resting: Self {
        let now = Date()
        var state = sample(exercise: "Bench Press", setLine: "8 × 60 kg", setNumber: 3, setCount: 4, completedSets: 6,
                           eyebrow: GlanceCopy.rest, primaryIsStart: true)
        state.restStartedAt = now.addingTimeInterval(-30)
        state.restEndsAt = now.addingTimeInterval(60)
        state.countdownKind = LiveGlance.Countdown.Kind.rest.rawValue
        return state
    }

    /// A 45 s plank, 15 s gone.
    static var holding: Self {
        let now = Date()
        var state = sample(exercise: "Plank", setLine: "45 s", setNumber: 1, setCount: 3, completedSets: 12,
                           eyebrow: GlanceCopy.hold, primaryIsStart: false)
        state.holdStartedAt = now.addingTimeInterval(-15)
        state.holdEndsAt = now.addingTimeInterval(30)
        state.countdownKind = LiveGlance.Countdown.Kind.hold.rawValue
        return state
    }

    static var paused: Self {
        var state = sample(exercise: "Bench Press", setLine: "8 × 60 kg", setNumber: 2, setCount: 4, completedSets: 5,
                           eyebrow: GlanceCopy.paused, primaryIsStart: true)
        state.isPaused = true
        state.clockStart = nil
        state.clockSeconds = 24 * 60 + 13
        return state
    }

    static var allDone: Self {
        sample(exercise: "", setLine: "", setNumber: 0, setCount: 0, completedSets: 17,
               eyebrow: GlanceCopy.allSetsDone, primaryIsStart: false)
    }

    static var saved: Self {
        var state = allDone
        state.clockStart = nil
        state.eyebrow = nil
        state.summary = "52 min · 17 sets · 2 records"
        return state
    }

    private static func sample(exercise: String, setLine: String, setNumber: Int, setCount: Int, completedSets: Int,
                               eyebrow: String, primaryIsStart: Bool) -> Self {
        Self(exercise: exercise, setLine: setLine, setNumber: setNumber, setCount: setCount,
             completedSets: completedSets, totalSets: 17,
             restStartedAt: nil, restEndsAt: nil, holdStartedAt: nil, holdEndsAt: nil,
             isPaused: false, primaryIsStart: primaryIsStart,
             clockStart: Date().addingTimeInterval(-31 * 60), eyebrow: eyebrow)
    }
}
#endif
