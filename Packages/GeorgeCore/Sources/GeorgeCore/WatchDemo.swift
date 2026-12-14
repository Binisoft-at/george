import Foundation

/// Made-up running workouts for the watch's demo screens (the manual "Watch screens" workflow, `-Demo -DemoScreen <name>`):
/// a cardio phase, a rest, a hold and a set waiting – neutral examples, never anyone's data, with
/// the heart rate and kcal the watch shows beside them. Each comes as the phone sends it: a snapshot
/// with the live workout in it.
public struct WatchDemo: Sendable {
    public var live: WatchLiveState
    /// Beats per minute.
    public var heartRate: Double
    /// Kilocalories.
    public var activeEnergy: Double
    /// "live-launch": shown before the first frame, as a watch relaunched mid-workout restores its
    /// cache; every other demo arrives just after launch, as from the phone.
    public var isRestoredAtLaunch = false

    /// The demo screens of a running workout.
    public static let screens = ["live-cardio", "live-launch", "live-rest", "live-hold", "live-set"]

    /// The demo for a screen name, its times counted from `now`; nil for any other name.
    public static func screen(_ name: String, now: Date) -> WatchDemo? {
        switch name {
        case "live-cardio": cardio(now: now)
        case "live-launch": restoredAtLaunch(cardio(now: now))
        case "live-rest": rest(now: now)
        case "live-hold": hold(now: now)
        case "live-set": set(now: now)
        default: nil
        }
    }

    /// The phone's snapshot carrying the demo workout (no templates, no plan), made at `now`.
    public func snapshot(at now: Date) -> WatchSnapshot {
        WatchSnapshot(generatedAt: now, templates: [], upcoming: [], streak: nil, live: live, unit: .kg)
    }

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
                                  phaseSchedule: WatchPhaseSchedule(phases: phases))
        return WatchDemo(live: live, heartRate: 148, activeEnergy: 212)
    }

    /// Strength: 64 seconds left of a 90-second rest before the second bench press set.
    private static func rest(now: Date) -> WatchDemo {
        let bench = strengthExercise("Bench Press", reps: 8, weightKg: 60, sets: 4, done: 1)
        let live = WatchLiveState(sessionID: UUID(), title: "Full Body A", kind: .gym, startedAt: now.addingTimeInterval(-540),
                                  accumulatedSeconds: 0, resumedAt: now.addingTimeInterval(-540), isPaused: false,
                                  restEndsAt: now.addingTimeInterval(64), restTotalSeconds: 90, currentSetID: bench.sets[1].id,
                                  exercises: [bench, strengthExercise("Barbell Row", reps: 10, weightKg: 50, sets: 3, done: 0)],
                                  completedSets: 1, totalSets: 7, lastSetEndedAt: now.addingTimeInterval(-26), plannedRestSeconds: 90)
        return WatchDemo(live: live, heartRate: 118, activeEnergy: 64)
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
                                  setStartedAt: now.addingTimeInterval(-15), timedSetSeconds: 60)
        return WatchDemo(live: live, heartRate: 104, activeEnergy: 31)
    }

    /// Strength: the second squat set waiting for Start.
    private static func set(now: Date) -> WatchDemo {
        let squat = strengthExercise("Back Squat", reps: 6, weightKg: 80, sets: 4, done: 1)
        let live = WatchLiveState(sessionID: UUID(), title: "Full Body A", kind: .gym, startedAt: now.addingTimeInterval(-780),
                                  accumulatedSeconds: 0, resumedAt: now.addingTimeInterval(-780), isPaused: false, restEndsAt: nil,
                                  restTotalSeconds: nil, currentSetID: squat.sets[1].id, exercises: [squat], completedSets: 1, totalSets: 4,
                                  lastSetEndedAt: now.addingTimeInterval(-95), plannedRestSeconds: 120)
        return WatchDemo(live: live, heartRate: 112, activeEnergy: 88)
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
