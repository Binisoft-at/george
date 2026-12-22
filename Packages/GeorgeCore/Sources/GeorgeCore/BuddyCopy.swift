import Foundation

/// George's own words as the buddy ("Your Gym Buddy"): direct, short and supportive. He praises
/// clean logging and sensible decisions, rests and adjustments included. He never pushes through
/// pain, illness or exhaustion, never calls a rest day weak, never shames a pause and never
/// celebrates a record that isn't confirmed. The same facts always give the same words.
public enum BuddyCopy {
    /// "Your Gym Buddy": George's role, under his name (welcome, About).
    public static let role = "Your Gym Buddy"

    /// What George is for, in one sentence (welcome, About).
    public static let promise = "Helps you start training focused, log it cleanly and look back on it."

    // MARK: - Today

    /// Today's line fits on one line, like the coach line.
    public static let maxLineLength = TodayCoachLine.maxLength

    /// Days since the last workout from which Today offers an easy way back in instead of the next
    /// workout.
    public static let comebackDays = 10

    /// Nothing set up or nothing to start: the way in.
    public static let gettingStarted = "Pick a program or start a free workout."
    /// After a longer break: an easy way back in, no guilt.
    public static let comeback = "We can ease back in with a suitable workout."
    /// A rest day: part of training, not a gap in it. The screen's title or eyebrow already says
    /// "Rest day", so the line doesn't repeat it.
    public static let restDay = "Recovery is part of training."
    /// Trained today: saved, and nothing more is asked for.
    public static let doneToday = "Done for today – your workout is saved."

    /// What Today knows when George says his line.
    public struct TodayFacts: Equatable, Sendable {
        /// A workout is running (here or on another device): its card speaks, George doesn't.
        public var isWorkoutRunning: Bool
        /// The workout Today offers next (planned today or the program's suggestion); nil without one.
        /// The card shows the title, so the line never repeats it.
        public var nextWorkoutTitle: String?
        /// Its planned length in minutes; nil or 0 when unknown.
        public var nextWorkoutMinutes: Int?
        /// Today is a rest day (goal met, muscles still recovering).
        public var isRestDay: Bool
        /// A workout was finished today.
        public var trainedToday: Bool
        /// Whole days since the last finished workout; nil when there is none.
        public var daysSinceLastWorkout: Int?
        /// Any workout, template or program exists.
        public var hasAnyWorkout: Bool

        public init(isWorkoutRunning: Bool = false, nextWorkoutTitle: String? = nil, nextWorkoutMinutes: Int? = nil,
                    isRestDay: Bool = false, trainedToday: Bool = false, daysSinceLastWorkout: Int? = nil,
                    hasAnyWorkout: Bool = true) {
            self.isWorkoutRunning = isWorkoutRunning
            self.nextWorkoutTitle = nextWorkoutTitle
            self.nextWorkoutMinutes = nextWorkoutMinutes
            self.isRestDay = isRestDay
            self.trainedToday = trainedToday
            self.daysSinceLastWorkout = daysSinceLastWorkout
            self.hasAnyWorkout = hasAnyWorkout
        }
    }

    /// Which of George's lines Today shows: a figure pose or card variant can follow it.
    public enum TodayMoment: String, Equatable, Sendable, CaseIterable {
        /// Nothing set up or nothing to start (`gettingStarted`).
        case gettingStarted
        /// A workout was finished today (`doneToday`).
        case doneToday
        /// A rest day (`restDay`).
        case restDay
        /// Back after `comebackDays` or more (`comeback`).
        case comeback
        /// The next workout, ready to start (`invitation(minutes:firstWorkout:)`).
        case invitation
    }

    public struct TodayLine: Equatable, Sendable {
        public var text: String
        public var moment: TodayMoment

        public init(text: String, moment: TodayMoment) {
            self.text = text
            self.moment = moment
        }
    }

    /// Today's line, the first rule that applies: a running workout has none (its card comes
    /// first); trained today; nothing set up; a rest day; back after `comebackDays` or more; the
    /// next workout; else the way in. Never longer than `maxLineLength`.
    public static func today(_ facts: TodayFacts) -> TodayLine? {
        if facts.isWorkoutRunning { return nil }
        if facts.trainedToday { return TodayLine(text: doneToday, moment: .doneToday) }
        guard facts.hasAnyWorkout else { return TodayLine(text: gettingStarted, moment: .gettingStarted) }
        if facts.isRestDay { return TodayLine(text: restDay, moment: .restDay) }
        if let days = facts.daysSinceLastWorkout, days >= comebackDays {
            return TodayLine(text: comeback, moment: .comeback)
        }
        let title = facts.nextWorkoutTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !title.isEmpty {
            let text = invitation(minutes: facts.nextWorkoutMinutes, firstWorkout: facts.daysSinceLastWorkout == nil)
            return TodayLine(text: text, moment: .invitation)
        }
        return TodayLine(text: gettingStarted, moment: .gettingStarted)
    }

    /// Today's line as text (`today(_:)`); nil while a workout runs.
    public static func todayLine(_ facts: TodayFacts) -> String? {
        today(facts)?.text
    }

    /// "Ready when you are – about 55 min.", "Ready for your first workout – about 55 min.";
    /// without a length just "Ready when you are." The length is left out when it wouldn't fit.
    public static func invitation(minutes: Int?, firstWorkout: Bool = false) -> String {
        let lead = firstWorkout ? "Ready for your first workout" : "Ready when you are"
        if let minutes, minutes > 0 {
            let text = "\(lead) – about \(minutes) min."
            if text.count <= maxLineLength { return text }
        }
        return lead + "."
    }

    // MARK: - Empty pages

    /// A page with nothing on it yet: a plain title, one sentence and at most one action.
    public struct EmptyState: Equatable, Sendable {
        public var title: String
        public var message: String
        /// The action's button title (verb and object); nil when there is nothing to start.
        public var actionTitle: String?

        public init(title: String, message: String, actionTitle: String? = nil) {
            self.title = title
            self.message = message
            self.actionTitle = actionTitle
        }
    }

    public enum EmptyKind: String, Sendable, CaseIterable {
        /// No workout yet at all (Today, first run).
        case noWorkouts
        /// No program yet.
        case noPrograms
        /// No templates (all of them, or in one program).
        case noTemplates
        /// The workout list (history) is empty.
        case emptyHistory
        /// A search found nothing.
        case noSearchResults
        /// The exercise library's search or filter found nothing.
        case noExercisesFound
    }

    public static func emptyState(_ kind: EmptyKind) -> EmptyState {
        switch kind {
        case .noWorkouts:
            return EmptyState(title: "No Workouts Yet", message: gettingStarted, actionTitle: "Start Workout")
        case .noPrograms:
            return EmptyState(title: "No Programs Yet",
                              message: "A program keeps your workouts in order – create one or import the plan you have.",
                              actionTitle: "New Program")
        case .noTemplates:
            return EmptyState(title: "No Templates Yet",
                              message: "Templates are workouts you can start again – create one or import your plan.",
                              actionTitle: "New Template")
        case .emptyHistory:
            return EmptyState(title: "Nothing Logged Yet",
                              message: "Finished workouts show up here with every set – start one or log one you already did.",
                              actionTitle: "New Workout")
        case .noSearchResults:
            return EmptyState(title: "No Matches", message: "Try a shorter word or check the spelling.")
        case .noExercisesFound:
            return EmptyState(title: "No Exercises Found", message: "Try another name or a different filter.")
        }
    }

    // MARK: - Finish

    /// Said once the workout is saved, never before.
    public static let workoutSaved = "Your workout is saved."

    /// The button that goes back to the sets that miss a value.
    public static let addMissingValues = "Add Values"

    /// "1 set is missing a value. You can add it or leave it open."; nil for none.
    public static func missingValues(count: Int) -> String? {
        guard count > 0 else { return nil }
        if count == 1 { return "1 set is missing a value. You can add it or leave it open." }
        return "\(count) sets are missing a value. You can add them or leave them open."
    }

    /// Done sets without their main value – reps (none logged and no number in the target, e.g.
    /// "AMRAP"), a time or a distance, by the exercise's mode. Cardio phases are left out: the clock
    /// gives their time. A weight is never "missing" (bodyweight sets have none).
    public static func setsMissingAValue(in content: WorkoutContent) -> Int {
        content.exerciseItems.reduce(0) { total, item in
            total + item.sets.filter { set in
                guard set.isDone else { return false }
                switch item.mode {
                case .reps: return set.effectiveReps == nil
                case .time: return set.effectiveSeconds == nil
                case .distance: return set.effectiveMeters == nil
                }
            }.count
        }
    }

    // MARK: - Presence

    /// How much of George the app shows (Settings → Appearance → George). The data stays the same.
    public enum Presence: String, Codable, Sendable, CaseIterable, Identifiable {
        case full, compact, quiet

        public static let standard: Presence = .compact

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .full: return "Full"
            case .compact: return "Compact"
            case .quiet: return "Quiet"
            }
        }

        /// One sentence under the choice.
        public var detail: String {
            switch self {
            case .full: return "George's figure and a short line on Today, the finish and empty pages."
            case .compact: return "A small George and one short line where it helps."
            case .quiet: return "No figure and no lines – just your numbers."
            }
        }

        /// Whether George's figure shows.
        public var showsFigure: Bool { self != .quiet }
        /// Whether George's lines show (the plain facts always do).
        public var showsLines: Bool { self != .quiet }
    }

    /// Under the presence choices.
    public static let presenceFooter = "George stays out of the way while you log sets and rest. You can turn him down any time."
}
