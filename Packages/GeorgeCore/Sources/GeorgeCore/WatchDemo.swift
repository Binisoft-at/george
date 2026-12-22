import Foundation

/// The page of the watch's live pager a demo opens on.
public enum WatchDemoPane: Equatable, Sendable {
    case controls, workout, nowPlaying
}

/// What a demo shows on Home instead of the live pages.
public enum WatchDemoHome: Equatable, Sendable {
    /// The 3-2-1 before the next workout starts (held at 3).
    case countdown
    /// The watch's own summary of the workout it just finished, before the phone's comes.
    case finishSummary
}

/// Made-up workouts for the watch's demo screens (the manual "Watch screens" workflow, `-Demo -DemoScreen <name>`):
/// a cardio phase, a rest, a hold, a set waiting, paused or just logged, the start countdown and a
/// finish summary – neutral examples, never anyone's data, with the heart rate and kcal the watch
/// shows beside them. Each comes as the phone sends it: a snapshot with the live workout in it, or
/// Home's snapshot without one for the `home` demos.
public struct WatchDemo: Sendable {
    /// The running workout. For a `home` demo the workout the screen is about – the one the countdown
    /// starts, or the one just finished – which the snapshot doesn't carry.
    public var live: WatchLiveState
    /// Beats per minute (a finished workout's average).
    public var heartRate: Double
    /// Kilocalories.
    public var activeEnergy: Double
    /// "live-launch": shown before the first frame, as a watch relaunched mid-workout restores its
    /// cache; every other demo arrives just after launch, as from the phone.
    public var isRestoredAtLaunch = false
    /// Set for a demo of Home (no live workout): what the watch shows there.
    public var home: WatchDemoHome? = nil

    /// Every demo screen.
    public static let screens = ["live-cardio", "live-launch", "live-rest", "live-hold", "live-set", "live-controls", "live-nowplaying",
                                 "live-logged", "live-paused", "home-countdown", "finish-local"]

    /// The demo for a screen name, its times counted from `now`; nil for any other name.
    public static func screen(_ name: String, now: Date) -> WatchDemo? {
        switch name {
        case "live-cardio": cardio(now: now)
        case "live-launch": restoredAtLaunch(cardio(now: now))
        case "live-rest": rest(now: now)
        case "live-hold": hold(now: now)
        case "live-set", "live-controls", "live-nowplaying": set(now: now)
        case "live-logged": logged(now: now)
        case "live-paused": paused(set(now: now), at: now)
        case "home-countdown": countdown(now: now)
        case "finish-local": finished(now: now)
        default: nil
        }
    }

    /// The live page a demo screen opens on: the controls or Now Playing beside the workout.
    public static func pane(for name: String) -> WatchDemoPane {
        switch name {
        case "live-controls": .controls
        case "live-nowplaying": .nowPlaying
        default: .workout
        }
    }

    /// "live-logged": the set the watch has just logged (the banner with Undo), as in its demo.
    public static func loggedSet(for name: String) -> (setID: UUID, exercise: String, label: String)? {
        guard name == "live-logged" else { return nil }
        return (loggedSetID, "Bench Press", "8 × 60 kg")
    }

    /// The phone's snapshot carrying the demo workout (no templates, no plan), made at `now`. A `home`
    /// demo's has no live workout but a program to start from and a streak.
    public func snapshot(at now: Date) -> WatchSnapshot {
        guard home != nil else {
            return WatchSnapshot(generatedAt: now, templates: [], upcoming: [], streak: nil, live: live, unit: .kg)
        }
        let templates = [
            WatchTemplate(id: Self.templateID, name: "Full Body A", subtitle: "", kind: .gym, programName: "Strength Basics",
                          exerciseCount: 6, estimatedMinutes: 55, isSuggested: true),
            WatchTemplate(id: UUID(), name: "Full Body B", subtitle: "", kind: .gym, programName: "Strength Basics",
                          exerciseCount: 6, estimatedMinutes: 50),
            WatchTemplate(id: UUID(), name: "Core", subtitle: "", kind: .core, programName: "Strength Basics",
                          exerciseCount: 4, estimatedMinutes: 20),
        ]
        let streak = WatchStreak(weeks: 3, doneDays: 1, goal: 3, credits: 1, headline: "",
                                 dots: [true, false, false, false, false, false, false])
        return WatchSnapshot(generatedAt: now, templates: templates, upcoming: [], streak: streak, live: nil, unit: .kg)
    }

    /// "finish-local": the summary the watch makes itself when the workout ends there.
    public func localFinish(at now: Date) -> WatchFinishSummary? {
        guard home == .finishSummary else { return nil }
        return WatchFinishSummary.local(from: live, at: now, energyKcal: activeEnergy, averageHeartRate: heartRate)
    }

    /// The bench press set "live-logged" has just logged.
    private static let loggedSetID = UUID(uuidString: "6E0C5D1A-6F3B-4C2E-9A57-3B1F0D2C8E41")!
    /// The suggested template of the `home` demos.
    private static let templateID = UUID(uuidString: "2B7D4C90-1E5A-4F63-8C2D-7A9E0B4F1D36")!

    private static func restoredAtLaunch(_ demo: WatchDemo) -> WatchDemo {
        var copy = demo
        copy.isRestoredAtLaunch = true
        return copy
    }

    /// Intervals: round 2 of 4 of the hard phase, 1:08 in, heart rate inside its guide.
    private static func cardio(now: Date) -> WatchDemo {
        let hardGuide = IntensityRange(low: 140, high: 155)
        let easyGuide = IntensityRange(low: 110, high: 125)
        var exercises: [WatchExercise] = []
        var phases: [WatchPhase] = []
        var phaseStart = now.addingTimeInterval(-68)
        var currentSetID: UUID?
        for round in 1...4 {
            let hard = UUID()
            let easy = UUID()
            let isDone = round < 2
            exercises.append(phaseExercise("Hard", setID: hard, seconds: 240, isDone: isDone))
            exercises.append(phaseExercise("Active recovery", setID: easy, seconds: 180, isDone: isDone))
            guard round >= 2 else { continue }
            if currentSetID == nil { currentSetID = hard }
            let hardEnd = phaseStart.addingTimeInterval(240)
            phases.append(WatchPhase(setID: hard, title: "Hard", detail: "Z4 · RPE 7–8 · HR guide 140–155", round: round, roundCount: 4,
                                     startsAt: phaseStart, endsAt: hardEnd, heartRate: hardGuide))
            phaseStart = hardEnd.addingTimeInterval(180)
            phases.append(WatchPhase(setID: easy, title: "Active recovery", detail: "Z2 · RPE 3–4 · HR guide 110–125", round: round,
                                     roundCount: 4, startsAt: hardEnd, endsAt: phaseStart, heartRate: easyGuide))
        }
        let total = exercises.reduce(0) { $0 + $1.sets.count }
        let live = WatchLiveState(sessionID: UUID(), title: "Intervals", kind: .cardio, startedAt: now.addingTimeInterval(-1_100),
                                  accumulatedSeconds: 0, resumedAt: now.addingTimeInterval(-1_100), isPaused: false, restEndsAt: nil,
                                  restTotalSeconds: nil, currentSetID: currentSetID, exercises: exercises, completedSets: 2, totalSets: total,
                                  setStartedAt: now.addingTimeInterval(-68), timedSetSeconds: 240,
                                  phaseSchedule: WatchPhaseSchedule(phases: phases), colorHex: WorkoutKind.cardio.colorHex)
        return WatchDemo(live: live, heartRate: 148, activeEnergy: 212)
    }

    /// Strength: 64 seconds left of a 90-second rest before the second bench press set.
    private static func rest(now: Date) -> WatchDemo {
        let bench = strengthExercise("Bench Press", reps: 8, weightKg: 60, sets: 4, done: 1)
        let live = WatchLiveState(sessionID: UUID(), title: "Full Body A", kind: .gym, startedAt: now.addingTimeInterval(-540),
                                  accumulatedSeconds: 0, resumedAt: now.addingTimeInterval(-540), isPaused: false,
                                  restEndsAt: now.addingTimeInterval(64), restTotalSeconds: 90, currentSetID: bench.sets[1].id,
                                  exercises: [bench, strengthExercise("Barbell Row", reps: 10, weightKg: 50, sets: 3, done: 0)],
                                  completedSets: 1, totalSets: 7, lastSetEndedAt: now.addingTimeInterval(-26), plannedRestSeconds: 90,
                                  dueLastTime: "Last 8 × 57.5 kg", restAfterCurrent: 90, colorHex: WorkoutKind.gym.colorHex)
        return WatchDemo(live: live, heartRate: 118, activeEnergy: 64)
    }

    /// Strength: the first bench press set logged on the watch two seconds ago, its rest running.
    private static func logged(now: Date) -> WatchDemo {
        var demo = rest(now: now)
        demo.live.exercises[0].sets[0].id = loggedSetID
        demo.live.restEndsAt = now.addingTimeInterval(88)
        demo.live.lastSetEndedAt = now.addingTimeInterval(-2)
        return demo
    }

    /// Core: the second plank, 45 of 60 seconds left.
    private static func hold(now: Date) -> WatchDemo {
        let sets = (1...3).map { number in
            WatchSet(id: UUID(), index: "\(number)", label: "60 s", isDone: number == 1, seconds: 60, isTimed: true)
        }
        let plank = WatchExercise(id: UUID(), name: "Plank", detail: "3 × 60 s", groupLabel: nil, section: nil, notes: nil, sets: sets)
        let live = WatchLiveState(sessionID: UUID(), title: "Core", kind: .core, startedAt: now.addingTimeInterval(-300),
                                  accumulatedSeconds: 0, resumedAt: now.addingTimeInterval(-300), isPaused: false, restEndsAt: nil,
                                  restTotalSeconds: nil, currentSetID: sets[1].id, exercises: [plank], completedSets: 1, totalSets: 3,
                                  setStartedAt: now.addingTimeInterval(-15), timedSetSeconds: 60, colorHex: WorkoutKind.core.colorHex)
        return WatchDemo(live: live, heartRate: 104, activeEnergy: 31)
    }

    /// Strength: the second squat set waiting for Start.
    private static func set(now: Date) -> WatchDemo {
        let squat = strengthExercise("Back Squat", reps: 6, weightKg: 80, sets: 4, done: 1)
        let live = WatchLiveState(sessionID: UUID(), title: "Full Body A", kind: .gym, startedAt: now.addingTimeInterval(-780),
                                  accumulatedSeconds: 0, resumedAt: now.addingTimeInterval(-780), isPaused: false, restEndsAt: nil,
                                  restTotalSeconds: nil, currentSetID: squat.sets[1].id, exercises: [squat], completedSets: 1, totalSets: 4,
                                  lastSetEndedAt: now.addingTimeInterval(-95), plannedRestSeconds: 120,
                                  dueLastTime: "Last 6 × 77.5 kg", restAfterCurrent: 120, colorHex: WorkoutKind.gym.colorHex)
        return WatchDemo(live: live, heartRate: 112, activeEnergy: 88)
    }

    /// A demo with its workout paused at `now` (the clock stops at the time so far).
    private static func paused(_ demo: WatchDemo, at now: Date) -> WatchDemo {
        var copy = demo
        copy.live.markPaused(at: now)
        return copy
    }

    /// Home: the countdown before "Full Body A" starts; its workout as it would begin.
    private static func countdown(now: Date) -> WatchDemo {
        let squat = strengthExercise("Back Squat", reps: 6, weightKg: 80, sets: 4, done: 0)
        let bench = strengthExercise("Bench Press", reps: 8, weightKg: 60, sets: 4, done: 0)
        let live = WatchLiveState(sessionID: UUID(), title: "Full Body A", kind: .gym, startedAt: now, accumulatedSeconds: 0, resumedAt: now,
                                  isPaused: false, restEndsAt: nil, restTotalSeconds: nil, currentSetID: squat.sets[0].id,
                                  exercises: [squat, bench], completedSets: 0, totalSets: 8, colorHex: WorkoutKind.gym.colorHex)
        return WatchDemo(live: live, heartRate: 72, activeEnergy: 0, home: .countdown)
    }

    /// Home: "Full Body A" just finished on the watch – 52 minutes, a 2-minute pause left out.
    private static func finished(now: Date) -> WatchDemo {
        let squat = strengthExercise("Back Squat", reps: 6, weightKg: 80, sets: 4, done: 4)
        let bench = strengthExercise("Bench Press", reps: 8, weightKg: 60, sets: 4, done: 4)
        let live = WatchLiveState(sessionID: UUID(), title: "Full Body A", kind: .gym, startedAt: now.addingTimeInterval(-54 * 60),
                                  accumulatedSeconds: 2 * 60, resumedAt: now.addingTimeInterval(-50 * 60), isPaused: false,
                                  restEndsAt: nil, restTotalSeconds: nil, currentSetID: nil, exercises: [squat, bench],
                                  completedSets: 8, totalSets: 8, lastSetEndedAt: now.addingTimeInterval(-30),
                                  colorHex: WorkoutKind.gym.colorHex)
        return WatchDemo(live: live, heartRate: 128, activeEnergy: 312, home: .finishSummary)
    }

    private static func phaseExercise(_ title: String, setID: UUID, seconds: Int, isDone: Bool) -> WatchExercise {
        let set = WatchSet(id: setID, index: "1", label: Format.clock(seconds), isDone: isDone, seconds: seconds, isTimed: true)
        return WatchExercise(id: UUID(), name: title, detail: "", groupLabel: nil, section: nil, notes: nil, sets: [set], isPhase: true)
    }

    private static func strengthExercise(_ name: String, reps: Int, weightKg: Double, sets count: Int, done: Int) -> WatchExercise {
        let label = "\(reps) × \(Format.number(weightKg)) kg"
        let sets = (1...count).map { number in
            WatchSet(id: UUID(), index: "\(number)", label: label, isDone: number <= done, reps: reps, targetReps: reps, weightKg: weightKg)
        }
        return WatchExercise(id: UUID(), name: name, detail: "\(count) × \(reps)", groupLabel: nil, section: nil, notes: nil, sets: sets)
    }
}
