import XCTest
@testable import GeorgeCore

/// The Smart Trainer: coach rules from the AI (George coach CSV v1), today's recommendation per
/// exercise, applying it, and the brief for the AI.
final class SmartTrainerTests: XCTestCase {

    // MARK: Coach CSV

    private let sample = """
    Here are your rules:
    ```csv
    # George coach CSV v1
    exercise,exercise_id,workout_key,use_case,rep_min,rep_max,rir,progression,increment,unit,min_sets,max_sets,intensifier,stall_sessions,stall_action,deload_percent,low_energy,high_load,notes
    Barbell Bench Press,,,main_lift,6,10,1-3,double,2.5,kg,3,5,drop_set,3,deload,10,hold,reduce_sets,Pause the first rep
    Cable Lateral Raise,,,isolation,12,20,0-1,double,1,,3,6,myo_reps,3,add_set,,reduce_sets,reduce_sets,
    Face Pull,,B,prehab,15,20,,,,,,,,,,,,,
    Leg Press,,,compound,10,15,2,linear,10,lb,,,,4,variation,,train,hold,
    ```
    Train well!
    """

    func testParsesAFencedCoachCSVWithDefaults() throws {
        let result = try CoachRulesCSV.parse(sample)
        XCTAssertTrue(result.warnings.isEmpty, "\(result.warnings)")
        let rules = result.rules.rules
        XCTAssertEqual(rules.map(\.exercise), ["Barbell Bench Press", "Cable Lateral Raise", "Face Pull", "Leg Press"])

        let bench = rules[0]
        XCTAssertEqual(bench.useCase, .mainLift)
        XCTAssertEqual(bench.repRange, 6...10)
        XCTAssertEqual(bench.rir, RIRRange(low: 1, high: 3))
        XCTAssertEqual(bench.incrementKg, 2.5)
        XCTAssertEqual(bench.minSets, 3)
        XCTAssertEqual(bench.maxSets, 5)
        XCTAssertEqual(bench.intensifier, .dropSet)
        XCTAssertEqual(bench.stallAction, .deload)
        XCTAssertEqual(bench.lowEnergy, .hold)
        XCTAssertEqual(bench.highLoad, .reduceSets)
        XCTAssertEqual(bench.note, "Pause the first rep")

        let raise = rules[1]
        XCTAssertEqual(raise.deloadPercent, 10, "blank keeps the default")
        XCTAssertEqual(raise.stallAction, .addSet)

        let facePull = rules[2]
        XCTAssertEqual(facePull.workoutKey, "B")
        XCTAssertEqual(facePull.progression, .hold, "prehab holds unless the coach says otherwise")
        XCTAssertEqual(facePull.intensifier, .none)
        XCTAssertEqual(facePull.stallSessions, 3)

        let legPress = rules[3]
        XCTAssertEqual(legPress.progression, .linear)
        XCTAssertEqual(try XCTUnwrap(legPress.incrementKg), 4.536, accuracy: 0.01, "10 lb")
        XCTAssertEqual(legPress.rir, RIRRange(low: 2, high: 2))
        XCTAssertEqual(legPress.stallSessions, 4)
        XCTAssertEqual(legPress.lowEnergy, .train)
    }

    func testUnreadableCellsWarnAndKeepDefaults() throws {
        let text = """
        exercise,use_case,rep_min,rep_max,rir,intensifier,max_sets,min_sets,deload_percent,low_energy
        Squat,powerlifting,10,6,12,superset,2,4,80,nap
        ,,,,,,,,,
        Squat,compound,,,,,,,,
        Row,,,12,,,,,,
        ,isolation,8,12,,,,,,
        """
        let result = try CoachRulesCSV.parse(text)
        XCTAssertEqual(result.rules.rules.map(\.exercise), ["Squat", "Row"])
        let squat = result.rules.rules[0]
        XCTAssertNil(squat.useCase)
        XCTAssertNil(squat.repRange)
        XCTAssertNil(squat.rir)
        XCTAssertEqual(squat.intensifier, .none)
        XCTAssertNil(squat.maxSets, "below min_sets")
        XCTAssertEqual(squat.deloadPercent, 10)
        XCTAssertEqual(squat.lowEnergy, .hold)
        XCTAssertEqual(result.rules.rules[1].repRange, 12...12, "rep_max alone")
        let messages = result.warnings.map(\.message)
        XCTAssertEqual(messages.count, 9, "\(messages)")
        XCTAssertTrue(messages.contains("use_case “powerlifting” isn't known – default used"))
        XCTAssertTrue(messages.contains("A second rule for Squat – the first one is kept"))
        XCTAssertTrue(messages.contains("No exercise – row skipped"))
        XCTAssertEqual(result.warnings.first?.line, 2)
    }

    func testRejectsFilesWithoutRules() {
        XCTAssertThrowsError(try CoachRulesCSV.parse("hello,world\n1,2")) { XCTAssertEqual($0 as? CoachRulesCSV.ParseError, .noHeader) }
        XCTAssertThrowsError(try CoachRulesCSV.parse("exercise,rep_min\n")) { XCTAssertEqual($0 as? CoachRulesCSV.ParseError, .empty) }
    }

    func testWriteReadsBackTheSameRules() throws {
        let rules = try CoachRulesCSV.parse(sample).rules
        let written = CoachRulesCSV.write(rules)
        XCTAssertTrue(written.hasPrefix("# George coach CSV v1\nexercise,exercise_id,workout_key,use_case,rep_min,rep_max,rir,"))
        XCTAssertEqual(try CoachRulesCSV.parse(written).rules, rules)
        XCTAssertEqual(CoachRulesCSV.write(try CoachRulesCSV.parse(written).rules), written, "stable bytes")
    }

    func testRulesMatchByIdThenNameAndPreferTheirWorkout() throws {
        let rules = CoachRules([
            CoachRule(exercise: "Face Pull", repRange: 12...15),
            CoachRule(exercise: "face  pull ", workoutKey: "b", repRange: 15...20),
            CoachRule(exercise: "Anything", exerciseID: "fedb:Face_Pull", repRange: 20...25),
        ])
        let byName = WorkoutItem(name: "Face Pull")
        XCTAssertEqual(rules.rule(for: byName, workoutKey: "A")?.repRange, 12...15)
        XCTAssertEqual(rules.rule(for: byName, workoutKey: "B")?.repRange, 15...20, "the workout's own rule first")
        XCTAssertEqual(rules.rule(for: byName, workoutKey: nil)?.repRange, 12...15)
        let byID = WorkoutItem(exerciseID: "fedb:Face_Pull", name: "Cable Face Pull")
        XCTAssertEqual(rules.rule(for: byID, workoutKey: nil)?.repRange, 20...25)
        XCTAssertNil(rules.rule(for: WorkoutItem(name: "Squat"), workoutKey: nil))
    }

    // MARK: Recommendations

    private func planned(_ name: String = "Bench Press", sets: Int = 3, reps: String = "8-12", kg: Double? = 60, rir: String? = nil) -> WorkoutItem {
        WorkoutItem(name: name, sets: (0..<sets).map { _ in WorkoutSet(targetReps: reps, targetWeight: kg, targetRIR: rir) })
    }

    private func done(_ reps: [Int], kg: Double? = 60, rir: Int? = nil) -> [WorkoutSet] {
        reps.enumerated().map { index, r in
            WorkoutSet(targetReps: "8-12", targetWeight: kg, reps: r, weight: kg, isDone: true, rir: index == reps.count - 1 ? rir : nil)
        }
    }

    private let rule = CoachRule(exercise: "Bench Press", useCase: .compound, repRange: 8...12, rir: RIRRange(low: 1, high: 2),
                                 increment: 2.5, minSets: 2, maxSets: 5, intensifier: .dropSet)

    private func recommend(_ rule: CoachRule? = nil, item: WorkoutItem? = nil, history: [[WorkoutSet]], day: TrainingDay = TrainingDay(),
                           band: Bool = false) -> SmartRecommendation? {
        SmartTrainer.recommend(rule: rule ?? self.rule, item: item ?? planned(), history: history, day: day, defaultIncrementKg: 2.5, usesBand: band)
    }

    func testFirstTimeFindsTheWeight() throws {
        let rec = try XCTUnwrap(recommend(history: []))
        XCTAssertEqual(rec.verdict, .start)
        XCTAssertNil(rec.weightKg)
        XCTAssertEqual(rec.reps, "8-12")
        XCTAssertEqual(rec.workingSets, 3)
        XCTAssertEqual(rec.intensifier, .none)
        XCTAssertEqual(rec.headline(unit: .kg), "Find your weight: 8–12 reps")
        XCTAssertEqual(rec.reasons, ["First time with your coach's rule – pick a weight you can lift for 8–12 reps with 1–2 in reserve"])
    }

    func testTopOfTheRangeAtTheRightEffortGoesUp() throws {
        let rec = try XCTUnwrap(recommend(history: [done([12, 12, 12], rir: 1)]))
        XCTAssertEqual(rec.verdict, .progress)
        XCTAssertEqual(rec.weightKg, 62.5)
        XCTAssertEqual(rec.reps, "8-12")
        XCTAssertEqual(rec.intensifier, .dropSet)
        XCTAssertEqual(rec.extraSetWeightKg, 47.5, "about 25 % lighter, to the load step")
        XCTAssertEqual(rec.extraSetReps, 12)
        XCTAssertEqual(rec.headline(unit: .kg), "Go up: 62.5 kg × 8–12 reps")
        XCTAssertEqual(rec.changes(unit: .kg), ["Then a drop set: 47.5 kg × 12", "Leave 1–2 reps in reserve"])
        XCTAssertEqual(rec.reasons.first, "Every set reached 12 reps with 1 in reserve – the next load step")
    }

    func testInTheRangeAddsARepAndMissedRepsGoLighter() throws {
        let middle = try XCTUnwrap(recommend(history: [done([10, 9, 9], rir: 1)]))
        XCTAssertEqual(middle.verdict, .addReps)
        XCTAssertEqual(middle.weightKg, 60)
        XCTAssertEqual(middle.reps, "10")
        XCTAssertEqual(middle.reasons.first, "Same load – beat last time by a rep (9 → 10)")

        let missed = try XCTUnwrap(recommend(history: [done([8, 7, 6], rir: 0)]))
        XCTAssertEqual(missed.verdict, .lighten)
        XCTAssertEqual(missed.weightKg, 57.5)
        XCTAssertEqual(missed.intensifier, .none, "no drop set on a lighter day")

        let easy = try XCTUnwrap(recommend(history: [done([10, 10, 10], rir: 4)]))
        XCTAssertEqual(easy.verdict, .progress, "far more in reserve than the aim")
        XCTAssertEqual(easy.weightKg, 62.5)
    }

    func testAStallGetsTheCoachsAnswer() throws {
        let flat = [done([10, 9, 9], rir: 1), done([10, 9, 9], rir: 1), done([10, 10, 9], rir: 1), done([10, 10, 9], rir: 1)]
        let deload = try XCTUnwrap(recommend(history: flat))
        XCTAssertEqual(deload.verdict, .deload)
        XCTAssertEqual(deload.weightKg, 55, "60 − 10 % = 54, to the 2.5 kg step")
        XCTAssertEqual(deload.reasons.first, "No progress in 3 sessions – reset 10 % lighter and build back up")
        XCTAssertEqual(deload.intensifier, .none)

        var addSet = rule
        addSet.stallAction = .addSet
        let more = try XCTUnwrap(recommend(addSet, history: flat))
        XCTAssertEqual(more.verdict, .addReps)
        XCTAssertEqual(more.workingSets, 4)
        XCTAssertEqual(more.reasons.first, "No progress in 3 sessions – one more set to grow the stimulus")

        // Progress in between: no stall.
        let rising = [done([11, 10, 10], rir: 1), done([10, 10, 9], rir: 1), done([10, 9, 9], rir: 1), done([10, 9, 9], rir: 1)]
        XCTAssertEqual(try XCTUnwrap(recommend(history: rising)).verdict, .addReps)
    }

    func testVolumeGrowsWhileRecoveringAndProgressing() throws {
        let history = [done([10, 10, 9], rir: 2), done([9, 9, 9], rir: 2)]
        let rec = try XCTUnwrap(recommend(history: history, day: TrainingDay(intensity: .normal, loadStatus: .productive)))
        XCTAssertEqual(rec.verdict, .addReps)
        XCTAssertEqual(rec.workingSets, 4)
        XCTAssertTrue(rec.reasons.contains("Recovered and still progressing – one more set for growth (4 of up to 5)"))
        XCTAssertEqual(rec.changes(unit: .kg).first, "4 sets instead of 3")

        // The volume reached last time is kept (within the coach's maximum).
        let reached = try XCTUnwrap(recommend(history: [done([10, 9, 9, 9], rir: 1), done([10, 9, 9, 9], rir: 1)]))
        XCTAssertEqual(reached.workingSets, 4)

        // Not without a maximum from the coach, and not on a tired day.
        var noMax = rule
        noMax.maxSets = nil
        XCTAssertEqual(try XCTUnwrap(recommend(noMax, history: history)).workingSets, 3)
        XCTAssertEqual(try XCTUnwrap(recommend(history: history, day: TrainingDay(intensity: .calm))).workingSets, 3)
    }

    func testTheDayHoldsBackAsTheCoachSays() throws {
        let ready = [done([12, 12, 12], rir: 1)]
        let calm = try XCTUnwrap(recommend(history: ready, day: TrainingDay(intensity: .calm)))
        XCTAssertEqual(calm.verdict, .hold)
        XCTAssertEqual(calm.weightKg, 60)
        XCTAssertEqual(calm.intensifier, .none)
        XCTAssertTrue(calm.reasons.contains("Low-energy day – hold last time's load"))
        XCTAssertTrue(calm.reasons.contains("No drop set today – save it for a fresher day"))

        let fatigued = try XCTUnwrap(recommend(history: ready, day: TrainingDay(loadStatus: .fatigued)))
        XCTAssertEqual(fatigued.verdict, .progress, "high load cuts a set, the step up stays")
        XCTAssertEqual(fatigued.workingSets, 2)
        XCTAssertTrue(fatigued.reasons.contains("Load is high this week – one set fewer, every rep good"))

        var lighter = rule
        lighter.lowEnergy = .reduceLoad
        let reduced = try XCTUnwrap(recommend(lighter, history: ready, day: TrainingDay(intensity: .calm)))
        XCTAssertEqual(reduced.verdict, .lighten)
        XCTAssertEqual(reduced.weightKg, 57.5)

        let over = try XCTUnwrap(recommend(history: ready, day: TrainingDay(intensity: .hype, loadStatus: .overtraining)))
        XCTAssertEqual(over.verdict, .easeOff)
        XCTAssertEqual(over.weightKg, 57.5)
        XCTAssertEqual(over.workingSets, 2)
        XCTAssertEqual(over.headline(unit: .kg), "Ease off: 57.5 kg × 8–12 reps")
    }

    func testPlanWeeksAndOtherWorkGetNoRecommendation() {
        XCTAssertNil(recommend(history: [done([12, 12, 12])], day: TrainingDay(weekKind: .deload)))
        XCTAssertNil(recommend(history: [done([12, 12, 12])], day: TrainingDay(weekKind: .test)))
        XCTAssertNotNil(recommend(history: [done([12, 12, 12])], day: TrainingDay(weekKind: .normal)))
        let timed = WorkoutItem(name: "Bench Press", mode: .time, sets: [WorkoutSet(targetSeconds: 30)])
        XCTAssertNil(recommend(item: timed, history: []))
        var finished = planned()
        for i in finished.sets.indices { finished.sets[i].isDone = true }
        XCTAssertNil(recommend(item: finished, history: []))
    }

    func testMainLiftsNeverGoToFailureAndPrehabIsNeverPushed() throws {
        var main = rule
        main.useCase = .mainLift
        let rec = try XCTUnwrap(recommend(main, history: [done([12, 12, 12], rir: 2)]))
        XCTAssertEqual(rec.intensifier, .backOff)
        XCTAssertEqual(rec.extraSetWeightKg, 52.5, "62.5 × 0.85 to the step")
        XCTAssertEqual(rec.changes(unit: .kg).first, "Then a back-off set: 52.5 kg × 12")

        var prehab = rule
        prehab.useCase = .prehab
        prehab.intensifier = .myoReps
        XCTAssertEqual(try XCTUnwrap(recommend(prehab, history: [done([12, 12, 12], rir: 2)])).intensifier, .none)
    }

    func testAutoregulatedLoadComesFromTheEstimatedMax() throws {
        var rir = rule
        rir.progression = .autoregulated
        rir.intensifier = .none
        // 100 kg × 10 with 3 in reserve ≈ 143.3 kg; 10 reps (middle of 8–12) at 1.5 in reserve → 102.5 kg.
        let rec = try XCTUnwrap(recommend(rir, item: planned(kg: 100), history: [done([10, 10, 10], kg: 100, rir: 3)]))
        XCTAssertEqual(rec.verdict, .progress)
        XCTAssertEqual(rec.weightKg, 102.5)
        XCTAssertEqual(rec.reps, "10")
        // 100 kg × 8 with 2 in reserve ≈ 133.3 kg: 10 reps need less – 95 kg.
        let more = try XCTUnwrap(recommend(rir, item: planned(kg: 100), history: [done([8, 8, 8], kg: 100, rir: 2)]))
        XCTAssertEqual(more.weightKg, 95)
        XCTAssertEqual(more.verdict, .lighten)
    }

    func testBodyweightAndBandsWorkByReps() throws {
        let bodyweight = try XCTUnwrap(recommend(item: planned(kg: nil), history: [done([12, 12, 12], kg: nil, rir: 2)]))
        XCTAssertEqual(bodyweight.verdict, .progress)
        XCTAssertNil(bodyweight.weightKg)
        XCTAssertEqual(bodyweight.intensifier, .none, "no drop set without a weight")
        XCTAssertEqual(bodyweight.reasons.first, "Top of the range reached – add load (a vest, a dumbbell) or slow the tempo")

        let band = try XCTUnwrap(recommend(history: [done([10, 9, 9], rir: 1)], band: true))
        XCTAssertNil(band.weightKg)
        XCTAssertEqual(band.reps, "10")
    }

    // MARK: Applying

    func testApplyingSetsNumbersSetsAndTheIntensifierAndCanBeRepeated() throws {
        var item = planned()
        item.sets.insert(WorkoutSet(kind: .warmup, targetReps: "8", targetWeight: 30), at: 0)
        let rec = SmartRecommendation(verdict: .progress, weightKg: 62.5, reps: "8-12", rir: RIRRange(low: 1, high: 2),
                                      workingSets: 4, plannedWorkingSets: 3, intensifier: .dropSet,
                                      extraSetWeightKg: 47.5, extraSetReps: 12, reasons: [], note: nil)
        item.applySmart(rec)
        XCTAssertEqual(item.sets.map(\.kind), [.warmup, .working, .working, .working, .working, .drop])
        XCTAssertEqual(item.sets.map(\.targetWeight), [30, 62.5, 62.5, 62.5, 62.5, 47.5])
        XCTAssertEqual(item.sets.map(\.targetReps), ["8", "8-12", "8-12", "8-12", "8-12", "12"])
        XCTAssertEqual(item.sets.dropFirst().map(\.targetRIR), ["1-2", "1-2", "1-2", "1-2", "0-1"])
        XCTAssertEqual(item.sets[4].note, "Smart Trainer · one more set")
        XCTAssertTrue(item.sets[5].note?.hasPrefix("Smart Trainer · drop set") == true)

        // Again (or a newer recommendation): replaces what the last one added.
        item.applySmart(rec)
        XCTAssertEqual(item.sets.count, 6)
        var fewer = rec
        fewer.workingSets = 2
        fewer.intensifier = .myoReps
        item.applySmart(fewer)
        XCTAssertEqual(item.sets.map(\.kind), [.warmup, .working, .failure])
        XCTAssertTrue(item.sets[2].note?.hasPrefix("Smart Trainer · myo-reps") == true)
        var none = rec
        none.workingSets = 2
        none.intensifier = .none
        item.applySmart(none)
        XCTAssertEqual(item.sets.map(\.kind), [.warmup, .working, .working])
        XCTAssertNil(item.sets[2].note)
    }

    func testApplyingNeverTouchesDoneSets() {
        var item = planned()
        item.sets[0].reps = 11
        item.sets[0].weight = 60
        item.sets[0].isDone = true
        let rec = SmartRecommendation(verdict: .hold, weightKg: 65, reps: "10", rir: nil, workingSets: 1, plannedWorkingSets: 3,
                                      intensifier: .none, reasons: [], note: nil)
        item.applySmart(rec)
        XCTAssertEqual(item.sets.count, 1, "open sets go, the done one stays")
        XCTAssertEqual(item.sets[0].weight, 60)
        XCTAssertEqual(item.sets[0].reps, 11)
    }

    // MARK: Brief

    func testTheBriefHoldsEverythingTheAINeeds() throws {
        let rules = try CoachRulesCSV.parse(sample).rules
        let text = SmartTrainerBrief.compose(
            prompt: "PROMPT TEXT\n", date: Date(timeIntervalSince1970: 1_797_120_000), unit: .kg, incrementKg: 2.5,
            status: ["Energy today: normal", "Chest: 12 hard sets this week (usual 10) – productive"],
            programCSV: "# George program CSV v2\nprogram\nSample", logCSV: "date,session\n2026-12-01,A", logWeeks: 12,
            rules: rules, timeZone: TimeZone(identifier: "UTC")!
        )
        XCTAssertTrue(text.hasPrefix("PROMPT TEXT\n\n# George training brief v1\nCreated: 2026-12-13 · units: kg · smallest load step: 2.5 kg\n"))
        XCTAssertTrue(text.contains("## Status today\n- Energy today: normal\n- Chest: 12 hard sets this week (usual 10) – productive\n"))
        XCTAssertTrue(text.contains("## Program (George program CSV v2)\n```csv\n# George program CSV v2\nprogram\nSample\n```\n"))
        XCTAssertTrue(text.contains("## Training log (last 12 weeks, one row per set)\n```csv\ndate,session\n2026-12-01,A\n```\n"))
        XCTAssertTrue(text.contains("## Current coach rules (George coach CSV v1)\n```csv\n# George coach CSV v1\nexercise,"))
        let empty = SmartTrainerBrief.compose(prompt: "P", date: Date(), unit: .lb, incrementKg: 2.268, status: [], programCSV: nil,
                                              logCSV: "date", logWeeks: 8, rules: nil)
        XCTAssertTrue(empty.contains("smallest load step: 5 lb"))
        XCTAssertTrue(empty.contains("- No energy or load data yet"))
        XCTAssertTrue(empty.contains("No active program"))
        XCTAssertTrue(empty.hasSuffix("## Current coach rules (George coach CSV v1)\nNone yet.\n"))
    }

    // MARK: Settings

    func testSettingsKeepTheSwitchAndTheRulesAsJSON() throws {
        var extras = SettingsExtras()
        XCTAssertFalse(extras.smartTrainerEnabled)
        XCTAssertTrue(extras.coachRules.isEmpty)
        let rules = try CoachRulesCSV.parse(sample).rules
        extras.smartTrainerEnabled = true
        extras.coachRules = rules
        extras.coachRulesImportedAt = Date(timeIntervalSinceReferenceDate: 1000)
        let reread = SettingsExtras(data: extras.encoded())
        XCTAssertTrue(reread.smartTrainerEnabled)
        XCTAssertEqual(reread.coachRules, rules)
        XCTAssertEqual(reread.coachRulesImportedAt, Date(timeIntervalSinceReferenceDate: 1000))
        var cleared = reread
        cleared.coachRules = CoachRules()
        XCTAssertNil(cleared.string(SettingsExtras.Key.smartTrainerRules))
        XCTAssertNil(cleared.coachRulesImportedAt)
        XCTAssertTrue(cleared.smartTrainerEnabled)
    }
}
