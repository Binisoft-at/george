import XCTest
import BinisoftKitCore
@testable import GeorgeCore

/// Live coaching (the state line, the 140-character clamp, the automatic cues) and the read
/// tools' answers (George's numbers, the sharing switches, the size cap).
final class GeorgeAILiveResultsTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private let now = Date(timeIntervalSince1970: 1_798_200_000) // 2026-12-25 12:00 UTC
    private let health = GeorgeAI.Sharing(healthValues: true)

    // MARK: Live

    private var benchSet: GeorgeAI.LiveSetState {
        GeorgeAI.LiveSetState(exercise: "Bench Press", setNumber: 3, setCount: 4, weightKg: 80, reps: 7, plannedReps: "8-10",
                              plannedRIR: "1-3", felt: "hard",
                              heartRate: GeorgeAI.HealthDerived(GeorgeAI.HeartRateRecovery(atSetEnd: 148, afterRest: 112, seconds: 60)),
                              restSeconds: 120)
    }

    func testLiveLine() {
        XCTAssertEqual(GeorgeAI.liveLine(benchSet, sharing: health),
                       "Bench Press set 3/4: 80 kg × 7 (plan 8–10, RIR 1–3), felt hard, HR 148→112 in 60 s, rest 120 s.")
        XCTAssertEqual(GeorgeAI.liveLine(benchSet, sharing: .none),
                       "Bench Press set 3/4: 80 kg × 7 (plan 8–10, RIR 1–3), felt hard, rest 120 s.", "heart rate is Health")
        let plank = GeorgeAI.LiveSetState(exercise: "Plank", setNumber: 2, setCount: 2, seconds: 45, isLastSetOfExercise: true)
        XCTAssertEqual(GeorgeAI.liveLine(plank, sharing: .none), "Plank set 2/2: 45 s, last set.")
        let skipped = GeorgeAI.LiveSetState(exercise: "Dips", setNumber: 1, setCount: 3, loggedRIR: 0, skipped: true)
        XCTAssertEqual(GeorgeAI.liveLine(skipped, sharing: .none), "Dips set 1/3: skipped, RIR 0 logged.")
        let band = GeorgeAI.LiveSetState(exercise: "Band Row", setNumber: 1, setCount: 3, weightKg: 20, reps: 15, band: "red band")
        XCTAssertEqual(GeorgeAI.liveLine(band, sharing: .none), "Band Row set 1/3: red band × 15.")
    }

    func testLiveClamp() {
        XCTAssertEqual(GeorgeAI.clampLiveReply("**Strong set.**\n- Keep 80 kg.\n\n- Rest 2 min."), "Strong set. Keep 80 kg. Rest 2 min.")
        let long = String(repeating: "Keep the bar path steady and ", count: 10)
        let clamped = GeorgeAI.clampLiveReply(long)
        XCTAssertLessThanOrEqual(clamped.count, 140)
        XCTAssertTrue(clamped.hasSuffix("…"))
        XCTAssertFalse(clamped.dropLast().hasSuffix(" "))
        XCTAssertEqual(GeorgeAI.clampLiveReply(String(repeating: "x", count: 200)).count, 140)
        let exact = String(repeating: "y", count: 140)
        XCTAssertEqual(GeorgeAI.clampLiveReply(exact), exact)
    }

    func testPlannedRange() {
        XCTAssertEqual(benchSet.plannedRange, 8...10)
        var list = benchSet
        list.plannedReps = "12/10/8"
        XCTAssertEqual(list.plannedRange, 8...8)
        list.setNumber = 9
        XCTAssertEqual(list.plannedRange, 8...8)
        list.plannedReps = "AMRAP"
        XCTAssertNil(list.plannedRange)
    }

    func testAutomaticCues() {
        var set = benchSet
        let all = Set(GeorgeAI.CueTrigger.allCases)
        XCTAssertNil(GeorgeAI.automaticCue(for: set, enabled: [], cuesSoFar: 0, sharing: health), "off by default")
        // 7 reps against 8–10 is in reach: not off the plan.
        XCTAssertFalse(GeorgeAI.isOffPlan(set))
        set.reps = 6
        XCTAssertTrue(GeorgeAI.isOffPlan(set))
        XCTAssertEqual(GeorgeAI.automaticCue(for: set, enabled: all, cuesSoFar: 0, sharing: health), .offPlan)
        XCTAssertNil(GeorgeAI.automaticCue(for: set, enabled: all, cuesSoFar: GeorgeAI.maxAutomaticCues, sharing: health), "budget of 6")
        set.reps = 8
        set.loggedRIR = 5
        XCTAssertTrue(GeorgeAI.isOffPlan(set), "far easier than planned")
        set.loggedRIR = 2
        // Heart rate 148 → 140 in 60 s falls slowly – only with Health shared.
        set.heartRate = GeorgeAI.HealthDerived(GeorgeAI.HeartRateRecovery(atSetEnd: 148, afterRest: 140, seconds: 60))
        XCTAssertEqual(GeorgeAI.automaticCue(for: set, enabled: all, cuesSoFar: 0, sharing: health), .slowHeartRateRecovery)
        XCTAssertNil(GeorgeAI.automaticCue(for: set, enabled: all, cuesSoFar: 0, sharing: .none))
        set.isLastSetOfExercise = true
        XCTAssertEqual(GeorgeAI.automaticCue(for: set, enabled: [.lastSet], cuesSoFar: 5, sharing: .none), .lastSet)
        XCTAssertNil(GeorgeAI.automaticCue(for: set, enabled: [.offPlan], cuesSoFar: 0, sharing: .none))
        XCTAssertFalse(GeorgeAI.isSlowRecovery(GeorgeAI.HeartRateRecovery(atSetEnd: 150, afterRest: 120, seconds: 60)))
        XCTAssertFalse(GeorgeAI.isSlowRecovery(GeorgeAI.HeartRateRecovery(atSetEnd: 150, afterRest: 149, seconds: 10)), "too short to tell")
    }

    // MARK: Results – sessions

    private func day(_ offset: Int) -> Date { now.addingTimeInterval(Double(offset) * 86_400) }

    private func session(_ title: String, _ date: Date, sets: [WorkoutSet], exerciseID: String = "fedb:Goblet_Squat",
                         name: String = "Goblet Squat", energy: Double = 0) -> SessionRecord {
        SessionRecord(id: UUID(), date: date, title: title, kind: .gym, durationSeconds: 2_700, energyKcal: energy, isCompleted: true,
                      content: WorkoutContent(blocks: [WorkoutBlock(items: [
                          WorkoutItem(exerciseID: exerciseID, name: name, sets: sets, notes: "Heels down"),
                      ])]))
    }

    private var sessions: [SessionRecord] {
        [
            session("Legs", day(-14), sets: [WorkoutSet(reps: 10, weight: 20, isDone: true, rir: 2),
                                             WorkoutSet(reps: 10, weight: 20, isDone: true, rir: 1)]),
            session("Legs", day(-7), sets: [WorkoutSet(kind: .warmup, reps: 10, weight: 10, isDone: true),
                                            WorkoutSet(reps: 8, weight: 24, isDone: true, rir: 1),
                                            WorkoutSet(reps: 6, weight: 24, isDone: true, rir: 0),
                                            WorkoutSet(outcome: .skipped)], energy: 310),
            session("Upper", day(-1), sets: [WorkoutSet(reps: 8, weight: 60, isDone: true, rir: 2)],
                    exerciseID: "fedb:Barbell_Bench_Press_-_Medium_Grip", name: "Barbell Bench Press - Medium Grip"),
        ]
    }

    func testWorkoutsResult() throws {
        let query = try GeorgeAI.WorkoutsQuery.parse(from: ["from": "2026-12-11", "to": "today", "include_sets": true], today: "2026-12-25").get()
        let json = GeorgeAI.workoutsResult(sessions, query: query, sharing: .none, timeZone: utc)
        let rows = try XCTUnwrap(json["sessions"]?.arrayValue)
        XCTAssertEqual(rows.map { $0["day"]?.stringValue }, ["2026-12-24", "2026-12-18", "2026-12-11"], "newest first")
        let legs = rows[1]
        XCTAssertEqual(legs["working_sets"], .number(2))
        XCTAssertEqual(legs["volume_kg"], .number(336))
        XCTAssertEqual(legs["avg_rir"], .number(0.5))
        XCTAssertNil(legs["energy_kcal"], "workout energy comes from Apple Health")
        let exercise = try XCTUnwrap(legs["exercises"]?.arrayValue?.first)
        XCTAssertEqual(exercise["exercise_id"], .string("fedb:Goblet_Squat"))
        XCTAssertEqual(exercise["notes"], .string("Heels down"))
        XCTAssertEqual(exercise["sets"], ["warm-up 10 kg × 10", "24 kg × 8, RIR 1", "24 kg × 6, RIR 0", "skipped"])

        let shared = GeorgeAI.workoutsResult(sessions, query: query, sharing: health, timeZone: utc)
        XCTAssertEqual(shared["sessions"]?.arrayValue?[1]["energy_kcal"], .number(310))

        let short = try GeorgeAI.WorkoutsQuery.parse(from: ["from": "yesterday"], today: "2026-12-25").get()
        let one = GeorgeAI.workoutsResult(sessions, query: short, sharing: .none, timeZone: utc)
        XCTAssertEqual(one["sessions"]?.arrayValue?.count, 1)
        XCTAssertNil(one["sessions"]?.arrayValue?.first?["exercises"], "no sets unless asked")

        let keyed = try GeorgeAI.WorkoutsQuery.parse(from: ["from": "2026-12-01", "to": "2026-12-25", "workout_key": "legs"],
                                                     today: "2026-12-25").get()
        XCTAssertEqual(GeorgeAI.workoutsResult(sessions, query: keyed, sharing: .none, timeZone: utc)["sessions"]?.arrayValue?.count, 2)

        let empty = try GeorgeAI.WorkoutsQuery.parse(from: ["from": "2026-11-01", "to": "2026-11-02"], today: "2026-12-25").get()
        XCTAssertEqual(GeorgeAI.workoutsResult(sessions, query: empty, sharing: .none, timeZone: utc)["note"],
                       .string("No performed workouts on these days."))
    }

    func testWorkoutsQueryProblems() {
        XCTAssertThrowsError(try GeorgeAI.WorkoutsQuery.parse(from: ["from": "soon"], today: "2026-12-25").get())
        XCTAssertThrowsError(try GeorgeAI.WorkoutsQuery.parse(from: ["from": "2026-01-01", "to": "2026-12-25"], today: "2026-12-25").get(),
                             "more than 62 days")
        XCTAssertEqual(GeorgeAI.day("24.12.2026", today: "2026-12-25"), "2026-12-24")
        XCTAssertEqual(GeorgeAI.day("gestern", today: "2026-12-01"), "2026-11-30")
    }

    func testExerciseStats() throws {
        let query = try GeorgeAI.ExerciseStatsQuery.parse(from: ["exercise": "goblet squat"]).get()
        let json = GeorgeAI.exerciseStatsResult(query, sessions: sessions, recommendation: ["Stay at 24 kg", "Reps fell short last time"],
                                                now: now, timeZone: utc)
        XCTAssertEqual(json["exercise_id"], .string("fedb:Goblet_Squat"))
        XCTAssertEqual(json["exercise"], .string("Goblet Squat"))
        let best = try XCTUnwrap(json["best_for_reps"]?.arrayValue)
        XCTAssertEqual(best.map { $0["reps"]?.intValue }, [1, 3, 5, 8, 10])
        XCTAssertEqual(best[3]["weight_kg"], .number(24))
        XCTAssertEqual(best[4]["weight_kg"], .number(20))
        XCTAssertEqual(best[4]["day"], .string("2026-12-11"))
        let history = try XCTUnwrap(json["history"]?.arrayValue)
        XCTAssertEqual(history.count, 2)
        XCTAssertEqual(history.last?["top_set"], .string("24 kg × 8"))
        XCTAssertEqual(json["last_sessions"]?.arrayValue?.first?["day"], .string("2026-12-18"))
        XCTAssertEqual(json["coach_rule"], .null)
        XCTAssertEqual(json["recommendation_today"]?.arrayValue?.count, 2)

        let byID = try GeorgeAI.ExerciseStatsQuery.parse(from: ["exercise": "fedb:Barbell_Bench_Press_-_Medium_Grip", "weeks": 4]).get()
        XCTAssertEqual(GeorgeAI.exerciseStatsResult(byID, sessions: sessions, now: now, timeZone: utc)["history"]?.arrayValue?.count, 1)

        let unknown = try GeorgeAI.ExerciseStatsQuery.parse(from: ["exercise": "Moon Squat"]).get()
        XCTAssertEqual(GeorgeAI.exerciseStatsResult(unknown, sessions: sessions, now: now)["available"], .bool(false))
    }

    func testTrainingSummary() throws {
        let calendar = Calendar.training(timeZone: utc)
        let byWeek = try GeorgeAI.TrainingSummaryQuery.parse(from: ["group_by": "week", "weeks": 3]).get()
        let weeks = GeorgeAI.trainingSummaryResult(byWeek, sessions: sessions, weekGoal: 3, now: now, calendar: calendar, timeZone: utc)
        let rows = try XCTUnwrap(weeks["weeks_list"]?.arrayValue)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0]["week_of"], .string("2026-12-21"), "newest first, weeks from Monday")
        XCTAssertEqual(rows[0]["sessions"], .number(1))
        XCTAssertEqual(rows[0]["goal_days"], .number(3))
        XCTAssertEqual(rows[1]["working_sets"], .number(2))

        let byWorkout = try GeorgeAI.TrainingSummaryQuery.parse(from: ["group_by": "workout"]).get()
        let workouts = GeorgeAI.trainingSummaryResult(byWorkout, sessions: sessions, now: now, calendar: calendar, timeZone: utc)
        XCTAssertEqual(workouts["workouts"]?.arrayValue?.map { $0["workout"]?.stringValue }, ["Upper", "Legs"])
        XCTAssertEqual(workouts["workouts"]?.arrayValue?.last?["sessions"], .number(2))
        XCTAssertEqual(workouts["workouts"]?.arrayValue?.last?["avg_minutes"], .number(45))

        let byMuscle = try GeorgeAI.TrainingSummaryQuery.parse(from: ["group_by": "muscle"]).get()
        XCTAssertEqual(GeorgeAI.trainingSummaryResult(byMuscle, sessions: sessions, now: now)["available"], .bool(false))
        var chest = LoadPoint(day: now, acute: 12, chronic: 10, status: .productive)
        chest.acuteSets = 12
        chest.usualSets = 10
        let load = GeorgeAI.MuscleLoad(whole: nil, muscles: [(group: .chest, point: chest)])
        let muscles = GeorgeAI.trainingSummaryResult(byMuscle, sessions: sessions, load: load, now: now)
        XCTAssertEqual(muscles["muscles"]?.jsonString, #"[{"muscle":"Chest","hard_sets_7d":12,"usual_week":10,"status":"productive"}]"#)
    }

    // MARK: Results – built elsewhere, behind the switches

    func testFitnessScoreNeedsHealthForTheFullScore() {
        let full = GeorgeAI.HealthDerived<AIJSON>(["score": 64, "scope": "full"])
        let georgeOnly: AIJSON = ["score": 58]
        XCTAssertEqual(GeorgeAI.fitnessScoreResult(full: full, georgeOnly: georgeOnly, sharing: health)["scope"], .string("full"))
        let limited = GeorgeAI.fitnessScoreResult(full: full, georgeOnly: georgeOnly, sharing: .none)
        XCTAssertEqual(limited["score"], .number(58))
        XCTAssertEqual(limited["scope"], .string("george_only"))
        XCTAssertEqual(GeorgeAI.fitnessScoreResult(full: nil, georgeOnly: nil, sharing: health)["available"], .bool(false))
    }

    func testRecoveryNutritionAndGoals() {
        let energy = [EnergyEntry(date: day(-1), level: 2), EnergyEntry(date: day(0), level: 3), EnergyEntry(date: day(0).addingTimeInterval(60), level: 4),
                      EnergyEntry(date: day(-30), level: 5)]
        let days = (0..<7).reversed().compactMap { BinisoftExchange.day("2026-12-25", adding: -$0) }
        let hera = GeorgeAI.HealthDerived<AIJSON>(["recovery": 71])
        let closed = GeorgeAI.recoveryResult(energy: energy, days: days, hera: hera, sharing: .none, timeZone: utc)
        XCTAssertEqual(closed["energy_checkins"], [["day": "2026-12-25", "energy": 4], ["day": "2026-12-24", "energy": 2]] as AIJSON)
        XCTAssertEqual(closed["hera"]?["available"], .bool(false))
        XCTAssertEqual(closed["body_signals"]?["available"], .bool(false))
        XCTAssertFalse(closed.jsonString.contains("71"))
        let open = GeorgeAI.recoveryResult(energy: energy, days: days, hera: hera, sharing: health, timeZone: utc)
        XCTAssertEqual(open["hera"]?["recovery"], .number(71))
        XCTAssertEqual(open["body_signals"]?["available"], .bool(false))

        XCTAssertEqual(GeorgeAI.nutritionResult(["kcal": 2100], sharing: health)["available"], .bool(false), "Nina has its own switch")
        XCTAssertEqual(GeorgeAI.nutritionResult(["kcal": 2100], sharing: GeorgeAI.Sharing(nina: true))["kcal"], .number(2100))
        XCTAssertEqual(GeorgeAI.nutritionResult(nil, sharing: GeorgeAI.Sharing(nina: true))["available"], .bool(false))

        let goals = GeorgeAI.goalsResult(profile: TrainingProfile(goal: .strength), weekGoal: (goal: 3, done: 1), thalia: ["goals": 2],
                                         sharing: .none)
        XCTAssertEqual(goals["training_goal"], .string("strength"))
        XCTAssertEqual(goals["week_goal"]?["left"], .number(2))
        XCTAssertEqual(goals["thalia"]?["available"], .bool(false))
        XCTAssertEqual(GeorgeAI.goalsResult(profile: nil, weekGoal: nil, thalia: ["goals": 2], sharing: GeorgeAI.Sharing(thalia: true))["thalia"],
                       ["goals": 2] as AIJSON)
    }

    func testSearchResult() throws {
        let catalog = ExerciseCatalog(file: LibraryFile(exercises: [
            LibraryExercise(id: "x:goblet", name: "Goblet Squat", kind: .gym, category: "strength", equipment: "kettlebells",
                            level: "beginner", primary: ["quadriceps"], secondary: ["glutes"]),
            LibraryExercise(id: "x:plank", name: "Plank", kind: .core, category: "strength", primary: ["abdominals"], mode: .time),
        ]))
        let query = try GeorgeAI.ExerciseSearchQuery.parse(from: ["query": "goblet squat"]).get()
        let json = GeorgeAI.searchResult(query.run(in: catalog), query: query)
        let first = try XCTUnwrap(json["exercises"]?.arrayValue?.first)
        XCTAssertEqual(first.keys, ["exercise_id", "name", "kind", "equipment", "primary", "secondary", "measured", "per_side", "level"])
        XCTAssertEqual(first["exercise_id"], .string("x:goblet"))
        XCTAssertEqual(first["measured"], .string("reps"))
        let none = try GeorgeAI.ExerciseSearchQuery.parse(from: ["query": "moon walk"]).get()
        XCTAssertNotNil(GeorgeAI.searchResult(none.run(in: catalog), query: none)["note"])
    }

    func testAnswersStayUnderTheCap() {
        let rows = (0..<500).map { AIJSON.string("row \($0) " + String(repeating: "x", count: 80)) }
        let json = GeorgeAI.fitting(head: [AIJSON.Member("from", "2026-12-01")], key: "rows", rows: rows)
        XCTAssertLessThanOrEqual(json.jsonString.count, GeorgeAI.maxResultCharacters)
        XCTAssertNotNil(json["truncated"])
        XCTAssertEqual(json["rows"]?.arrayValue?.first, rows[0], "the newest rows stay")
        let small = GeorgeAI.fitting(head: [], key: "rows", rows: Array(rows.prefix(3)))
        XCTAssertNil(small["truncated"])
        let huge: AIJSON = ["text": .string(String(repeating: "y", count: 30_000))]
        XCTAssertEqual(GeorgeAI.capped(huge)["available"], .bool(false))
    }

    func testActivityChips() {
        XCTAssertFalse(GeorgeAI.activity(name: "get_workouts", input: ["from": "2026-12-01", "to": "2026-12-07"], today: "2026-12-25").isEmpty)
        for tool in GeorgeAI.Tool.allCases {
            XCTAssertFalse(GeorgeAI.activity(name: tool.rawValue, input: [:]).isEmpty, tool.rawValue)
            XCTAssertFalse(GeorgeAI.activitySymbol(name: tool.rawValue).isEmpty, tool.rawValue)
        }
    }
}
