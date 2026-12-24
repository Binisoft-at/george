import Foundation

// What a member shares with their circle, and the small value types a day record carries. Partners
// only ever see numbers from George's own workouts – nothing from Apple Health, Hera or Nina.

/// The sharing choices (Settings → Profile & Partners → What you share). Synced across the person's
/// own devices in `SettingsExtras` and copied into each circle's `GMember`.
public struct PartnerSharing: Codable, Hashable, Sendable {
    public var workoutDays: Bool
    public var minutes: Bool
    public var sessions: Bool
    public var hardSets: Bool
    public var goalStatus: Bool
    /// Record count and highlights.
    public var records: Bool
    /// Off by default: it says more about body size than effort.
    public var volume: Bool
    /// Off by default; only ever the George-only score.
    public var fitnessScore: Bool

    /// Days, minutes, workouts, hard sets, the weekly goal and records on; volume and the score off.
    public static let defaults = PartnerSharing()

    public init(workoutDays: Bool = true, minutes: Bool = true, sessions: Bool = true, hardSets: Bool = true,
                goalStatus: Bool = true, records: Bool = true, volume: Bool = false, fitnessScore: Bool = false) {
        self.workoutDays = workoutDays
        self.minutes = minutes
        self.sessions = sessions
        self.hardSets = hardSets
        self.goalStatus = goalStatus
        self.records = records
        self.volume = volume
        self.fitnessScore = fitnessScore
    }

    enum CodingKeys: String, CodingKey {
        case workoutDays, minutes, sessions, hardSets, goalStatus, records, volume, fitnessScore
    }

    /// A choice missing from the JSON (an older app's) reads as its default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PartnerSharing.defaults
        workoutDays = try c.decodeIfPresent(Bool.self, forKey: .workoutDays) ?? d.workoutDays
        minutes = try c.decodeIfPresent(Bool.self, forKey: .minutes) ?? d.minutes
        sessions = try c.decodeIfPresent(Bool.self, forKey: .sessions) ?? d.sessions
        hardSets = try c.decodeIfPresent(Bool.self, forKey: .hardSets) ?? d.hardSets
        goalStatus = try c.decodeIfPresent(Bool.self, forKey: .goalStatus) ?? d.goalStatus
        records = try c.decodeIfPresent(Bool.self, forKey: .records) ?? d.records
        volume = try c.decodeIfPresent(Bool.self, forKey: .volume) ?? d.volume
        fitnessScore = try c.decodeIfPresent(Bool.self, forKey: .fitnessScore) ?? d.fitnessScore
    }

    /// One row of the "What you share" list.
    public enum Choice: String, CaseIterable, Hashable, Sendable, Identifiable {
        case workoutDays, minutes, sessions, hardSets, goalStatus, records, volume, fitnessScore

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .workoutDays: return "Workout days"
            case .minutes: return "Minutes"
            case .sessions: return "Workouts"
            case .hardSets: return "Hard sets"
            case .goalStatus: return "Weekly goal"
            case .records: return "Records"
            case .volume: return "Volume"
            case .fitnessScore: return "Fitness score"
            }
        }

        public var detail: String {
            switch self {
            case .workoutDays: return "Which days you trained."
            case .minutes: return "Active minutes of your workouts, cardio included."
            case .sessions: return "How many workouts you finished."
            case .hardSets: return "Done working sets of strength exercises."
            case .goalStatus: return "Your weekly goal and how your week is going."
            case .records: return "New records, with exercise names from George's library only."
            case .volume: return "Weight × reps. It depends a lot on body size, so it's off unless you turn it on."
            case .fitnessScore: return "Your George-only score from strength and consistency – never the one that uses Apple Health."
            }
        }
    }

    public subscript(choice: Choice) -> Bool {
        get {
            switch choice {
            case .workoutDays: return workoutDays
            case .minutes: return minutes
            case .sessions: return sessions
            case .hardSets: return hardSets
            case .goalStatus: return goalStatus
            case .records: return records
            case .volume: return volume
            case .fitnessScore: return fitnessScore
            }
        }
        set {
            switch choice {
            case .workoutDays: workoutDays = newValue
            case .minutes: minutes = newValue
            case .sessions: sessions = newValue
            case .hardSets: hardSets = newValue
            case .goalStatus: goalStatus = newValue
            case .records: records = newValue
            case .volume: volume = newValue
            case .fitnessScore: fitnessScore = newValue
            }
        }
    }

    /// Whether a member with these choices can take part in a challenge on `metric`.
    public func shares(_ metric: PartnerChallenge.Metric) -> Bool {
        switch metric {
        case .workoutDays: return workoutDays
        case .minutes: return minutes
        case .sets: return hardSets
        case .sessions: return sessions
        case .volume: return volume
        case .teamGoal: return workoutDays && goalStatus
        }
    }
}

/// How a member's week stands against their weekly goal, by the streak's rules without Apple Health.
public enum PartnerGoalState: String, CaseIterable, Hashable, Sendable {
    case met
    case onTrack
    /// Every day left is needed (or a rescue workout would still make it).
    case tight
    /// Can't be reached any more this week.
    case outOfReach
    /// The week is over and the goal wasn't reached.
    case notReached
    /// A break week (sick, travel): no goal, nothing at stake.
    case onBreak

    public var text: String {
        switch self {
        case .met: return "Weekly goal met"
        case .onTrack: return "On track"
        case .tight: return "No day to spare"
        case .outOfReach: return "Goal out of reach this week"
        case .notReached: return "Goal not reached"
        case .onBreak: return "Break week"
        }
    }
}

/// The weekly goal in a day record.
public struct PartnerGoal: Codable, Hashable, Sendable {
    /// Days a week.
    public var goal: Int
    /// Days so far that count for it (a rescue workout counts double, as in the streak).
    public var days: Int
    /// The member's week ("2026-12-21").
    public var weekStart: String
    /// `PartnerGoalState` raw value.
    public var stateRaw: String

    enum CodingKeys: String, CodingKey {
        case goal, days, weekStart
        case stateRaw = "state"
    }

    public init(goal: Int, days: Int, weekStart: String, state: PartnerGoalState) {
        self.goal = goal
        self.days = days
        self.weekStart = weekStart
        stateRaw = state.rawValue
    }

    /// Nil for a state a newer app added.
    public var state: PartnerGoalState? { PartnerGoalState(rawValue: stateRaw) }

    /// "3 of 4 this week"; "Break week"; "2 days this week" without a goal.
    public var progressText: String {
        if state == .onBreak { return PartnerGoalState.onBreak.text }
        if goal <= 0 { return days == 1 ? "1 day this week" : "\(days) days this week" }
        return "\(days) of \(goal) this week"
    }
}

/// A new record in a day record: the exercise's library name and what kind of record – never a
/// name the person typed.
public struct PartnerHighlight: Codable, Hashable, Sendable {
    /// What custom exercises show as.
    public static let customName = "Custom exercise"

    public var exercise: String
    /// `PersonalRecord.Metric` raw value ("weight", "oneRepMax" …).
    public var metricRaw: String

    enum CodingKeys: String, CodingKey {
        case exercise
        case metricRaw = "metric"
    }

    public init(exercise: String, metric: PersonalRecord.Metric) {
        self.exercise = exercise
        metricRaw = metric.rawValue
    }

    public var metric: PersonalRecord.Metric? { PersonalRecord.Metric(rawValue: metricRaw) }

    /// "Bench Press – heaviest weight"
    public var text: String {
        let what: String
        switch metric {
        case .weight?: what = "heaviest weight"
        case .oneRepMax?: what = "best estimated max"
        case .reps?: what = "most reps"
        case .duration?: what = "longest hold"
        case .band?: what = "best band"
        case .volume?: what = "most volume"
        case nil: return exercise + " – new record"
        }
        return exercise + " – " + what
    }
}
