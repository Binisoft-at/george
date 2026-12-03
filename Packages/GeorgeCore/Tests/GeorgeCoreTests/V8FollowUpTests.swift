import XCTest
@testable import GeorgeCore

/// v8 follow-ups: the cardio recap on the finish screen, the watch's phase and band flags, the
/// template page's Start hint, working volume without band kilograms and the library's earlier
/// match for notes. Neutral data only.
final class V8FollowUpTests: XCTestCase {
    // MARK: - Fixtures

    private func phaseItem(_ kind: PhaseKind, minutes: Int, sets count: Int = 1) -> WorkoutItem {
        WorkoutItem(name: "Bike", kind: .cardio, mode: .time,
                    sets: (0..<count).map { _ in WorkoutSet(targetSeconds: minutes * 60) },
                    restSeconds: 0, phase: CardioPhase(kind: kind))
    }

    /// 8 min warm-up, 4 × 4 min hard with 3 min active recovery between, 5 min cool-down.
    private func cardioBlocks(part: WorkoutPart? = .cardio) -> [WorkoutBlock] {
        [
            WorkoutBlock(section: "CARDIO", items: [phaseItem(.warmUp, minutes: 8)], part: part),
            WorkoutBlock(section: "CARDIO", style: .interval, rounds: 4, restAfterRoundSeconds: 0,
                         items: [phaseItem(.hard, minutes: 4, sets: 4), phaseItem(.activeRecovery, minutes: 3, sets: 3)],
                         part: part, roundRest: .betweenRounds),
            WorkoutBlock(section: "CARDIO", items: [phaseItem(.coolDown, minutes: 5)], part: part),
        ]
    }

    private func strengthBlock(part: WorkoutPart? = .strength) -> WorkoutBlock {
        WorkoutBlock(section: "STRENGTH",
                     items: [WorkoutItem(name: "Goblet Squat", sets: [WorkoutSet(targetReps: "8"), WorkoutSet(targetReps: "8")], restSeconds: 90)],
                     part: part)
    }

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - Cardio recap on the finish screen

    func testFinishRecapShowsTheCardioPartOnceAPhaseRan() {
        var content = WorkoutContent(blocks: [strengthBlock()] + cardioBlocks())
        let cardioIDs = content.phaseSteps(in: .cardio).map(\.setID)
        XCTAssertEqual(cardioIDs.count, 9)
        // Not started, or skipped: nothing to recap or add details to.
        XCTAssertTrue(content.finishRecapSteps().isEmpty)
        var skipped = content
        skipped.skipOpenSets(in: .cardio, at: start)
        XCTAssertTrue(skipped.finishRecapSteps().isEmpty)
        // Stopped at once (0 s) counts as not run.
        var stoppedAtZero = content
        stoppedAtZero.stopSet(id: cardioIDs[0], elapsedSeconds: 0, at: start)
        XCTAssertTrue(stoppedAtZero.finishRecapSteps().isEmpty)
        // One phase stopped after it ran: every phase of the cardio part, in the order they run.
        var stopped = content
        stopped.stopSet(id: cardioIDs[0], elapsedSeconds: 120, at: start)
        XCTAssertEqual(stopped.finishRecapSteps().map(\.setID), cardioIDs)
        // Done phases: the same steps; the strength part's sets are never in it.
        content.toggleSet(id: cardioIDs[1], at: start)
        XCTAssertEqual(content.finishRecapSteps().map(\.setID), cardioIDs)
        XCTAssertEqual(content.finishRecapSteps().first?.offset, 0)
    }

    func testFinishRecapLeavesAPhaseWarmUpOfTheStrengthPartOut() {
        var content = WorkoutContent(blocks: [WorkoutBlock(items: [phaseItem(.warmUp, minutes: 5)], part: .strength, role: .warmUp),
                                              strengthBlock()] + cardioBlocks())
        let warmUp = content.blocks[0].items[0].sets[0].id
        content.toggleSet(id: warmUp, at: start)
        XCTAssertTrue(content.finishRecapSteps().isEmpty, "only the strength part's warm-up ran")
        // A workout of phases without parts: all of its phases.
        var plain = WorkoutContent(blocks: cardioBlocks(part: nil))
        XCTAssertFalse(plain.hasParts)
        let ids = plain.phaseSteps().map(\.setID)
        plain.toggleSet(id: ids[0], at: start)
        XCTAssertEqual(plain.finishRecapSteps().map(\.setID), ids)
        // A plain strength workout has no recap.
        var strength = WorkoutContent(blocks: [strengthBlock(part: nil)])
        strength.toggleSet(id: strength.blocks[0].items[0].sets[0].id, at: start)
        XCTAssertTrue(strength.finishRecapSteps().isEmpty)
    }

    // MARK: - Watch: phases and bands

    func testWatchExercisesSayWhichArePhasesAndWhichUseABand() throws {
        let bandRow = WorkoutItem(name: "Row", sets: [WorkoutSet(targetReps: "12", targetWeight: 20)])
        let content = WorkoutContent(blocks: [
            strengthBlock(),
            WorkoutBlock(items: [WorkoutItem(name: "Face Pull", sets: [WorkoutSet(targetReps: "15", targetLoad: "Medium band")])], part: .strength),
            WorkoutBlock(items: [bandRow], part: .strength),
        ] + cardioBlocks())
        let exercises = WatchLiveState.exercises(from: content, unit: .kg, workoutKind: .gym)
        XCTAssertEqual(exercises.map(\.name), ["Goblet Squat", "Face Pull", "Row", "Warm-up", "Hard", "Active recovery", "Cool-down"])
        XCTAssertEqual(exercises.map(\.isPhase), [nil, nil, nil, true, true, true, true])
        // The phone's rule: the load reads as a band; in a band workout every exercise without a kind.
        XCTAssertEqual(exercises.map(\.usesBand), [nil, true, nil, nil, nil, nil, nil])
        XCTAssertEqual(WatchLiveState.exercises(from: content, unit: .kg, workoutKind: .band).map(\.usesBand),
                       [true, true, true, nil, nil, nil, nil], "phases never use a band")
        // Plain exercises encode exactly as before (no new keys); older phones' exercises decode without.
        let plain = try XCTUnwrap(JSONSerialization.jsonObject(with: WatchWire.encoder.encode(exercises[0])) as? [String: Any])
        XCTAssertNil(plain["isPhase"])
        XCTAssertNil(plain["usesBand"])
        var band = try XCTUnwrap(JSONSerialization.jsonObject(with: WatchWire.encoder.encode(exercises[1])) as? [String: Any])
        XCTAssertEqual(band["usesBand"] as? Bool, true)
        XCTAssertEqual(try WatchWire.decoder.decode(WatchExercise.self, from: WatchWire.encoder.encode(exercises[4])), exercises[4])
        band.removeValue(forKey: "usesBand")
        let old = try WatchWire.decoder.decode(WatchExercise.self, from: JSONSerialization.data(withJSONObject: band))
        XCTAssertNil(old.usesBand)
        XCTAssertNil(old.isPhase)
    }

    // MARK: - Template page: what Start runs

    func testStartHintNamesThePlannedWeekWhenStartPicksUpAPlannedSession() {
        let behind = StageChoice(selection: PlanSelection(stage: 6), calendarWeek: 8, lastStage: 5, isBehind: true, needsChoice: true,
                                 label: "W6 · calendar W8")
        let onTime = StageChoice(selection: PlanSelection(stage: 9), calendarWeek: 9, lastStage: 8, label: "W9")
        // No planned session: the default week, only when behind (as before).
        XCTAssertEqual(PlanText.startHint(behind), "Start runs W6 · calendar W8 – behind: last done week 5")
        XCTAssertNil(PlanText.startHint(onTime))
        // Start picks up a planned session: its week.
        XCTAssertEqual(PlanText.startHint(behind, plannedLabel: "W8"), "Start runs your planned W8 – behind: last done week 5")
        XCTAssertEqual(PlanText.startHint(onTime, plannedLabel: "W8 · calendar W9"), "Start runs your planned W8 · calendar W9")
        XCTAssertNil(PlanText.startHint(onTime, plannedLabel: "W9"), "the planned week is the default one: nothing to say")
        XCTAssertNil(PlanText.startHint(onTime, plannedLabel: " "))
    }

    // MARK: - O3: working volume without band kilograms

    func testWorkingVolumeLeavesOutKilogramsTypedOnBandExercises() throws {
        func done(_ reps: Int, _ kg: Double, load: String? = nil) -> WorkoutSet {
            WorkoutSet(targetReps: "\(reps)", targetWeight: kg, targetLoad: load, reps: reps, weight: kg, isDone: true)
        }
        let squat = WorkoutItem(name: "Goblet Squat", sets: [done(10, 20), done(10, 20)])
        let bandRow = WorkoutItem(name: "Row", sets: [done(12, 15, load: "Medium band")])
        let bandByEquipment = WorkoutItem(name: "Face Pull", sets: [done(15, 10)], equipment: "Long band")
        let gym = WorkoutContent(blocks: [WorkoutBlock(items: [squat, bandRow, bandByEquipment])])
        // Only the squat is volume; the item's own number is unchanged (the exercise chart guards bands itself).
        XCTAssertEqual(gym.workingVolumeKg(workoutKind: .gym), 400)
        XCTAssertEqual(bandRow.workingVolumeKg, 180)
        XCTAssertEqual(gym.volumeKg, 400 + 180 + 150, "the v7 total is left as it was")
        // In a band workout an exercise without a kind of its own is a band exercise.
        XCTAssertEqual(gym.workingVolumeKg(workoutKind: .band), 0)
        // Without band exercises the number is exactly the sum of the items' working volume, as before.
        let plain = WorkoutContent(blocks: [WorkoutBlock(items: [squat]), WorkoutBlock(items: [WorkoutItem(name: "Bench Press", sets: [done(8, 60)], perSide: false)])])
        XCTAssertEqual(plain.workingVolumeKg(workoutKind: .gym), plain.allItems.reduce(0) { $0 + $1.workingVolumeKg })
        // Every reader of a record uses the same number: the week, the period totals and "vs. last time".
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let calendar = Calendar.training()
        let record = SessionRecord(id: UUID(), date: day, title: "A", kind: .gym, durationSeconds: 3600, isCompleted: true, content: gym)
        XCTAssertEqual(record.workingVolumeKg, 400)
        XCTAssertEqual(StatsEngine.weekly([record], calendar: calendar, weeks: 1, now: day)[0].volumeKg, 400)
        XCTAssertEqual(StatsEngine.totals(of: [record], in: DateInterval(start: day.addingTimeInterval(-60), duration: 120)).volumeKg, 400)
        let earlier = SessionRecord(id: UUID(), date: day.addingTimeInterval(-86_400 * 7), title: "A", kind: .gym, durationSeconds: 3600,
                                    isCompleted: true, content: plain)
        let comparison = try XCTUnwrap(StatsEngine.compare(record, templateID: nil, previous: [earlier]))
        XCTAssertEqual(comparison.volumeDelta, 400 - 880)
    }

    // MARK: - Notes under the earlier library match

    private func bundledCatalog() throws -> ExerciseCatalog {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("App/Resources/exercises.json")
        return try ExerciseCatalog(data: try Data(contentsOf: url))
    }

    /// Notes are kept under a library id; a name-only item finds the ones saved under the exercise
    /// its name matched before v8 (checked against the v7 matcher, including its reading of
    /// "Pull-up" and "Fly"), while the match itself stays the new one.
    func testPreviousMatchIsWhatTheNameMatchedBeforeV8() throws {
        let catalog = try bundledCatalog()
        let expected: [(String, previous: String?, now: String?)] = [
            ("Lat Pulldown", "george:band-kneeling-lat-pulldown", "fedb:Wide-Grip_Lat_Pulldown"),
            ("Bike", "fedb:Air_Bike", "fedb:Bicycling_Stationary"),
            ("Split Squat", "fedb:Split_Squats", "fedb:Split_Squat_with_Dumbbells"),
            ("Pull-up", "fedb:Scapular_Pull-Up", "fedb:Pullups"),
            ("Push-up", "fedb:Clock_Push-Up", "fedb:Pushups"),
            ("Cable Fly", "fedb:Cable_Rear_Delt_Fly", "fedb:Cable_Crossover"),
            ("Cable Curl", "fedb:Cable_Preacher_Curl", "fedb:Standing_Biceps_Cable_Curl"),
            ("Lat Pull-down", nil, "fedb:Wide-Grip_Lat_Pulldown"),
            ("Machine Chest Press", nil, "fedb:Leverage_Chest_Press"),
            ("Goblet Squat", "fedb:Goblet_Squat", "fedb:Goblet_Squat"),
            ("Seated Cable Row", "fedb:Seated_Cable_Rows", "fedb:Seated_Cable_Rows"),
        ]
        for (name, previous, now) in expected {
            XCTAssertEqual(catalog.previousMatch(for: WorkoutItem(name: name))?.id, previous, name)
            XCTAssertEqual(catalog.match(for: WorkoutItem(name: name))?.id, now, name)
        }
        // The item's kind played no part then; an id still decides.
        XCTAssertEqual(catalog.previousMatch(for: WorkoutItem(name: "Lat Pulldown", kind: .gym))?.id, "george:band-kneeling-lat-pulldown")
        XCTAssertEqual(catalog.previousMatch(for: WorkoutItem(exerciseID: "fedb:Goblet_Squat", name: "Lat Pulldown"))?.id, "fedb:Goblet_Squat")
        // Every library name and alias matches the same exercise both ways (exact names didn't change).
        for exercise in catalog.exercises {
            for name in [exercise.name] + exercise.aliases {
                XCTAssertEqual(catalog.previousMatch(for: WorkoutItem(name: name))?.id, catalog.exercise(named: name)?.id, name)
            }
        }
    }
}
