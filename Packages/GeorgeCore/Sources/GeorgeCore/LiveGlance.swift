import Foundation

/// The running workout boiled down to what a glance shows: the Live Activity, the watch's
/// complication, Siri. Every surface reads the same derivation, so they never disagree on what is
/// due or which countdown runs. Only clock times, never "seconds left": a surface animates them
/// itself, and the glance changes only when the workout really does.
public struct LiveGlance: Equatable, Sendable {
    /// The one countdown that runs: a rest, a hold (one side of a per-side hold) or a cardio phase.
    public struct Countdown: Equatable, Sendable {
        public enum Kind: String, Equatable, Sendable {
            case rest, hold, phase
        }

        public var start: Date
        public var end: Date
        public var kind: Kind

        public init(start: Date, end: Date, kind: Kind) {
            self.start = start
            self.end = end
            self.kind = kind
        }

        /// Always lower ≤ upper (for `Text(timerInterval:)` and progress views).
        public var range: ClosedRange<Date> { min(start, end)...max(start, end) }
    }

    /// The exercise that's due now; empty once every set is done.
    public var exercise: String
    /// The due set as the app shows it ("8 × 60 kg", "45s"); may be empty.
    public var setLine: String
    /// Set n of m within the exercise (0 when nothing is due).
    public var setNumber: Int
    public var setCount: Int
    /// Sets done / planned in the whole workout.
    public var completedSets: Int
    public var totalSets: Int
    /// Nil while paused, while a set waits or runs untimed, and once all sets are done.
    public var countdown: Countdown?
    /// Per-side holds: the side running now (1 or 2); nil otherwise.
    public var holdSide: Int?
    /// A cardio phase: "Hard 2/4", "Active recovery"; nil otherwise.
    public var caption: String?
    /// A cardio phase: "Next: Active recovery 3:00"; nil after the last one.
    public var nextLine: String?
    /// A running cardio phase: the one that starts by itself when it ends, and what follows that
    /// one – shown once the running one ran out before the next update could come.
    public var nextCaption: String?
    public var nextStartsAt: Date?
    public var nextEndsAt: Date?
    public var lineAfterNext: String?
    public var isPaused: Bool
    /// What the big button does: start the set (true) or log it as done (false). Paused: resume.
    public var primaryIsStart: Bool
    /// The state in one short uppercase line (`GlanceCopy`): "REST", "SIDE 1 OF 2", "HARD 2/4",
    /// "NOW · SET 2 OF 4", "PAUSED".
    public var eyebrow: String

    public init(exercise: String, setLine: String, setNumber: Int, setCount: Int, completedSets: Int, totalSets: Int,
                countdown: Countdown? = nil, holdSide: Int? = nil, caption: String? = nil, nextLine: String? = nil,
                nextCaption: String? = nil, nextStartsAt: Date? = nil, nextEndsAt: Date? = nil, lineAfterNext: String? = nil,
                isPaused: Bool, primaryIsStart: Bool, eyebrow: String) {
        self.exercise = exercise
        self.setLine = setLine
        self.setNumber = setNumber
        self.setCount = setCount
        self.completedSets = completedSets
        self.totalSets = totalSets
        self.countdown = countdown
        self.holdSide = holdSide
        self.caption = caption
        self.nextLine = nextLine
        self.nextCaption = nextCaption
        self.nextStartsAt = nextStartsAt
        self.nextEndsAt = nextEndsAt
        self.lineAfterNext = lineAfterNext
        self.isPaused = isPaused
        self.primaryIsStart = primaryIsStart
        self.eyebrow = eyebrow
    }

    public var allSetsDone: Bool { exercise.isEmpty }

    /// The glance of `state` at `now` (`now` only picks the running phase and hold side).
    public static func make(_ state: WatchLiveState, now: Date) -> LiveGlance {
        let current = state.current
        let isTimed = current?.set.isTimed == true

        var countdown: Countdown?
        if !state.isPaused, let end = state.restEndsAt {
            countdown = Countdown(start: end.addingTimeInterval(-Double(max(1, state.restTotalSeconds ?? 0))), end: end, kind: .rest)
        }

        // A cardio phase: its title and round instead of "Hold", and what follows it.
        let schedule = state.phaseSchedule
        let phase = schedule?.current(at: now)

        var holdSide: Int?
        if !state.isPaused, countdown == nil, isTimed, let started = state.setStartedAt,
           let seconds = state.timedSetSeconds, seconds > 0 {
            let kind: Countdown.Kind = phase != nil ? .phase : .hold
            if let side = state.holdSide(at: now) {
                // "30 s each side": the side that's running counts down (the app updates at the switch).
                countdown = Countdown(start: side.start, end: side.end, kind: kind)
                holdSide = side.number
            } else {
                countdown = Countdown(start: started, end: started.addingTimeInterval(Double(seconds)), kind: kind)
            }
        }
        let holdRuns = countdown.map { $0.kind != .rest } ?? false

        // Same rule as LiveWorkoutController.primaryIsStart: Start while the set waits (Start button
        // on, or a hold), otherwise Done.
        let waiting = state.restEndsAt != nil || state.setStartedAt == nil
        let primaryIsStart = current != nil && waiting && ((state.usesStartButton ?? true) || isTimed)

        func nextText(_ phase: WatchPhase?) -> String? { phase.map { "Next: \($0.title) \(Format.clock(Int($0.seconds.rounded())))" } }
        let next = holdRuns ? phase.flatMap { schedule?.next(after: $0) } : nil
        let nextLine = nextText(phase.flatMap { schedule?.next(after: $0) })
        let afterNext = next.flatMap { schedule?.next(after: $0) }

        let line = current?.set.label ?? ""
        return LiveGlance(
            exercise: current?.exercise.name ?? "",
            setLine: line == "—" ? "" : line,
            setNumber: current?.number ?? 0,
            setCount: current?.of ?? 0,
            completedSets: state.completedSets,
            totalSets: state.totalSets,
            countdown: countdown,
            holdSide: holdSide,
            caption: phase?.caption,
            nextLine: nextLine,
            nextCaption: next?.caption,
            nextStartsAt: next?.startsAt,
            nextEndsAt: next?.endsAt,
            lineAfterNext: nextText(afterNext),
            isPaused: state.isPaused,
            primaryIsStart: primaryIsStart,
            eyebrow: eyebrow(state, countdown: countdown, holdSide: holdSide, phase: phase)
        )
    }

    private static func eyebrow(_ state: WatchLiveState, countdown: Countdown?, holdSide: Int?, phase: WatchPhase?) -> String {
        if state.isPaused { return GlanceCopy.paused }
        guard let current = state.current else { return GlanceCopy.allSetsDone }
        switch countdown?.kind {
        case .rest:
            return GlanceCopy.rest
        case .hold:
            return holdSide.map { GlanceCopy.side($0, of: state.holdSideCount) } ?? GlanceCopy.hold
        case .phase:
            return phase.map { $0.caption.uppercased() } ?? GlanceCopy.hold
        case nil:
            if state.setStartedAt != nil { return GlanceCopy.setInProgress }
            // A cardio phase waiting for its Start.
            if current.exercise.isPhase == true { return GlanceCopy.getReady }
            // The phone sends a warm-up's or drop set's badge as its index ("W", "D").
            if current.set.index == SetKind.warmup.badge { return GlanceCopy.nowWarmUp }
            if current.set.index == SetKind.drop.badge { return GlanceCopy.nowDropSet }
            return GlanceCopy.now(set: current.number, of: current.of)
        }
    }
}

/// The words every glance uses for the state of a workout, in one place so the iPhone's coach bar,
/// the watch, the Live Activity, the complications and Siri say the same thing.
public enum GlanceCopy {
    // Today and home.
    public static let plannedToday = "PLANNED TODAY"
    public static let upNext = "UP NEXT"
    public static let inProgress = "IN PROGRESS"
    public static let doneToday = "DONE TODAY"
    public static let restDay = "REST DAY"

    // Live.
    public static let getReady = "GET READY"
    public static let rest = "REST"
    public static let restUpNext = "REST · UP NEXT"
    public static let hold = "HOLD"
    public static let nextInRound = "NEXT IN ROUND · NO REST"
    public static let nextPart = "NEXT PART"
    public static let next = "NEXT"
    public static let paused = "PAUSED"
    public static let allSetsDone = "ALL SETS DONE"
    public static let setInProgress = "SET IN PROGRESS"
    public static let nowWarmUp = "NOW · WARM-UP"
    public static let nowDropSet = "NOW · DROP SET"

    /// "NOW · SET 2 OF 4"; just "NOW" for an exercise of one set.
    public static func now(set number: Int, of count: Int) -> String {
        count > 1 ? "NOW · SET \(number) OF \(count)" : "NOW"
    }

    /// "REST OVER +0:23": waiting longer than the planned rest.
    public static func restOver(seconds: Int) -> String {
        "REST OVER +\(Format.clock(seconds))"
    }

    /// "SIDE 1 OF 2" in a per-side hold.
    public static func side(_ number: Int, of count: Int) -> String {
        "SIDE \(number) OF \(count)"
    }
}
