import XCTest
@testable import GeorgeCore

/// Review fixes: singular words for one rep/set/second, the rescue status after a workout today,
/// warm-ups never making a record, and per-set band/RPE/RIR targets surviving a CSV round trip.
final class ReviewCoreTests: XCTestCase {
    private var calendar: Calendar { Calendar.training(timeZone: TimeZone(identifier: "Europe/Vienna")!) }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    // MARK: One rep, one set, one second

    func testCoachSaysOneRepAndOneSecond() {
        let single = WorkoutSet(kind: .warmup, targetReps: "1", targetWeight: 85)
        XCTAssertEqual(CoachScript.spoken(single, mode: .reps, unit: .kg), "1 rep at 85 kilos")
        XCTAssertEqual(CoachScript.spoken(WorkoutSet(targetReps: "8", targetWeight: 60), mode: .reps, unit: .kg), "8 reps at 60 kilos")
        XCTAssertEqual(CoachScript.duration(1), "1 second")
        XCTAssertEqual(CoachScript.duration(45), "45 seconds")
    }

    func testProgressionReasonForOneRepLeft() {
        let last = [WorkoutSet(targetReps: "8-12", targetWeight: 60, reps: 9, weight: 60, rpe: 9, isDone: true)]
        XCTAssertEqual(ProgressionAdvisor.suggest(lastSets: last, mode: .reps, plan: nil, incrementKg: 2.5)?.reason,
                       "Last time 1 rep was left")
        let two = [WorkoutSet(targetReps: "8-12", targetWeight: 60, reps: 9, weight: 60, rpe: 8, isDone: true)]
        XCTAssertEqual(ProgressionAdvisor.suggest(lastSets: two, mode: .reps, plan: nil, incrementKg: 2.5)?.reason,
                       "Last time 2 reps were left")
    }

    func testPlanKeepReasonForASingle() {
        let last = [WorkoutSet(targetReps: "1", targetWeight: 100, reps: 1, weight: 100, isDone: true, targetRIR: "2", rir: 0)]
        let suggestion = ProgressionAdvisor.planSuggestion(lastSets: last, mode: .reps, plan: WorkoutSet(targetReps: "1"),
                                                           incrementKg: 2.5, context: ProgressionContext())
        XCTAssertEqual(suggestion?.reason, "Same load – aim for 1 rep")
    }

    func testSummaryAndPrescriptionForOneSet() {
        let content = WorkoutContent(blocks: [WorkoutBlock(items: [WorkoutItem(name: "Plank", mode: .reps, sets: [WorkoutSet()])])])
        XCTAssertEqual(Array(content.summary().components(separatedBy: " · ").prefix(2)), ["1 exercise", "1 set"])
        XCTAssertEqual(WorkoutItem(name: "Squat", sets: [WorkoutSet()]).prescription(unit: .kg), "1 set")
        XCTAssertEqual(WorkoutItem(name: "Squat", sets: [WorkoutSet(), WorkoutSet()]).prescription(unit: .kg), "2 sets")
    }

    func testPrescriptionOfAWarmUpOnlyExercise() {
        let warm = WorkoutItem(name: "Rowing", sets: [WorkoutSet(kind: .warmup, targetReps: "10", targetWeight: 20)])
        XCTAssertEqual(warm.prescription(unit: .kg), "1 × 10 × 20 kg · warm-up")
        let mixed = WorkoutItem(name: "Squat", sets: [WorkoutSet(kind: .warmup, targetReps: "10", targetWeight: 20),
                                                      WorkoutSet(targetReps: "5", targetWeight: 60)])
        XCTAssertEqual(mixed.prescription(unit: .kg), "1 × 5 × 60 kg · +1 warm-up")
    }

    func testRecordDetailForOneRep() {
        let record = PersonalRecord(exerciseKey: "name:pull-up", exerciseName: "Pull-up", metric: .reps, value: 1, date: date(2026, 11, 2))
        XCTAssertEqual(record.detail(), "1 rep")
    }

    func testOutlineForOneRound() {
        let block = WorkoutBlock(style: .superset, rounds: 1, items: [
            WorkoutItem(name: "Push-up", sets: [WorkoutSet(targetReps: "10")]),
            WorkoutItem(name: "Row", sets: [WorkoutSet(targetReps: "10")])])
        let rows = WorkoutContent(blocks: [block]).outline()
        XCTAssertTrue(rows.first?.detail.hasPrefix("superset 2 × 1 round") == true, rows.first?.detail ?? "")
        XCTAssertFalse(rows.first?.detail.contains("1 rounds") == true)
    }

    // MARK: Rescue after a workout today

    func testRescueStillSavesTheWeekAfterAWorkoutToday() {
        let engine = StreakEngine(calendar: calendar)
        let monday = calendar.weekStart(for: date(2026, 11, 23))
        var entries: [ActivityEntry] = []
        for w in 1...2 {
            let start = calendar.addingWeeks(-w, to: monday)
            for d in 0...3 { entries.append(ActivityEntry(date: calendar.addingDays(d, to: start).addingTimeInterval(36000), minutes: 40)) }
        }
        entries.append(ActivityEntry(date: monday.addingTimeInterval(36000), minutes: 40))
        let saturday = calendar.addingDays(5, to: monday)
        entries.append(ActivityEntry(date: saturday.addingTimeInterval(36000), minutes: 40))
        let config = StreakConfig(defaultGoal: 4, autoUseCredits: false)

        // Goal 4, two days done, Saturday's workout done: a rescue on Sunday still makes it.
        let now = engine.evaluate(entries: entries, config: config, now: saturday.addingTimeInterval(40000))
        XCTAssertEqual(now.thisWeek.neededDays, 2)
        XCTAssertEqual(now.thisWeek.status, .rescueAvailable)

        let sunday = calendar.addingDays(6, to: monday)
        let rescued = engine.evaluate(entries: entries + [ActivityEntry(date: sunday.addingTimeInterval(36000), minutes: 10, isRescue: true)],
                                      config: config, now: sunday.addingTimeInterval(40000))
        XCTAssertEqual(rescued.thisWeek.status, .goalMet)
    }

    // MARK: Warm-ups make no records

    private func session(_ sets: [WorkoutSet], day: Int) -> SessionRecord {
        SessionRecord(id: UUID(), date: date(2026, 11, day), title: "A", kind: .gym, durationSeconds: 3600, isCompleted: true,
                      content: WorkoutContent(blocks: [WorkoutBlock(items: [WorkoutItem(name: "Squat", sets: sets)])]))
    }

    func testWarmUpSetIsNoRecord() {
        let first = session([WorkoutSet(kind: .working, reps: 5, weight: 80, isDone: true)], day: 2)
        let second = session([WorkoutSet(kind: .warmup, reps: 25, weight: 60, isDone: true),
                              WorkoutSet(kind: .working, reps: 5, weight: 80, isDone: true)], day: 9)
        XCTAssertEqual(StatsEngine.newRecords(in: second, comparedTo: [first, second]), [])
        let orm = StatsEngine.personalRecords(in: [second]).first { $0.metric == .oneRepMax }
        XCTAssertEqual(orm?.value ?? 0, 80 * (1 + 5.0 / 30), accuracy: 0.001)

        let points = StatsEngine.history(of: "name:squat", in: [first, second])
        XCTAssertEqual(points.last?.estimatedOneRepMax ?? 0, 80 * (1 + 5.0 / 30), accuracy: 0.001)
        XCTAssertEqual(points.last?.sets.count, 2, "the warm-up is still listed")
        let samples = ExerciseProgress.samples(points, metric: .oneRepMax)
        XCTAssertEqual(samples.map { ($0.value * 100).rounded() / 100 }, [93.33, 93.33])
        XCTAssertFalse(samples.last?.isRecord ?? true)
    }

    func testBodyweightWarmUpIsNoRepsRecord() {
        let first = session([WorkoutSet(kind: .working, reps: 8, weight: 10, isDone: true)], day: 2)
        let second = session([WorkoutSet(kind: .warmup, reps: 15, isDone: true),
                              WorkoutSet(kind: .working, reps: 8, weight: 10, isDone: true)], day: 9)
        let third = session([WorkoutSet(kind: .warmup, reps: 16, isDone: true),
                             WorkoutSet(kind: .working, reps: 8, weight: 10, isDone: true)], day: 16)
        XCTAssertEqual(StatsEngine.newRecords(in: third, comparedTo: [first, second, third]), [])
        XCTAssertFalse(StatsEngine.personalRecords(in: [first, second, third]).contains { $0.metric == .reps })
    }

    // MARK: CSV round trip of per-set targets

    private func roundTrip(_ items: [WorkoutItem], style: BlockStyle = .single, rounds: Int? = nil,
                           kind: WorkoutKind = .gym) throws -> WorkoutContent {
        let content = WorkoutContent(blocks: [WorkoutBlock(style: style, rounds: rounds, items: items)])
        let csv = ProgramCSV.export(ProgramCSV.ExportProgram(name: "P", workouts: [
            .init(name: "A", subtitle: "", kind: kind, order: 1, scheduleDays: [], notes: "", content: content)]))
        return try XCTUnwrap(ProgramCSV.parse(csv).programs.first?.workouts.first?.content)
    }

    func testCSVKeepsABandPerSet() throws {
        let item = WorkoutItem(name: "Band Row", kind: .band, sets: [WorkoutSet(targetReps: "12", targetLoad: "Light band"),
                                                                     WorkoutSet(targetReps: "12", targetLoad: "Medium band")])
        let back = try roundTrip([item], kind: .band)
        XCTAssertEqual(back.allItems.count, 1)
        XCTAssertEqual(back.allItems.first?.sets.map { $0.targetLoad ?? "-" }, ["Light band", "Medium band"])
    }

    func testCSVKeepsRIRAndRPEPerSet() throws {
        let squat = WorkoutItem(name: "Squat", sets: [
            WorkoutSet(kind: .warmup, targetReps: "10"),
            WorkoutSet(targetReps: "8", targetRIR: "3"), WorkoutSet(targetReps: "8", targetRIR: "3"),
            WorkoutSet(targetReps: "8", targetRIR: "1")])
        let bench = WorkoutItem(name: "Bench Press", sets: [WorkoutSet(targetReps: "5", targetRPE: 7), WorkoutSet(targetReps: "5", targetRPE: 8.5)])
        let back = try roundTrip([squat]).allItems + roundTrip([bench]).allItems
        XCTAssertEqual(back.count, 2)
        XCTAssertEqual(back[0].sets.map { "\($0.kind.rawValue):\($0.targetRIR ?? "-")" }, ["warmup:-", "working:3", "working:3", "working:1"])
        XCTAssertEqual(back[1].sets.map(\.targetRPE), [7, 8.5])
    }

    func testCSVKeepsAMissingWeightOnItsOwnSet() throws {
        let item = WorkoutItem(name: "Lunge", sets: [WorkoutSet(targetReps: "10", targetWeight: 20), WorkoutSet(targetReps: "10"),
                                                     WorkoutSet(targetReps: "10", targetWeight: 25)])
        let back = try roundTrip([item])
        XCTAssertEqual(back.allItems.count, 1)
        XCTAssertEqual(back.allItems.first?.sets.map(\.targetWeight), [20, nil, 25])
        XCTAssertEqual(back.allItems.first?.sets.map { $0.targetReps ?? "-" }, ["10", "10", "10"])
    }

    func testCSVSetWithoutItsTargetTakesItsNeighboursNotTheDefault() throws {
        let plank = WorkoutItem(name: "Plank", mode: .time, sets: [WorkoutSet(targetSeconds: 45), WorkoutSet(), WorkoutSet(targetSeconds: 45)])
        let back = try roundTrip([plank])
        XCTAssertEqual(back.allItems.count, 1)
        XCTAssertEqual(back.allItems.first?.sets.map(\.targetSeconds), [45, 45, 45], "not 30 s for the set in between")
        let lunge = WorkoutItem(name: "Lunge", sets: [WorkoutSet(targetReps: "12"), WorkoutSet(), WorkoutSet(targetReps: "12")])
        XCTAssertEqual(try roundTrip([lunge]).allItems.first?.sets.map { $0.targetReps ?? "-" }, ["12", "12", "12"])
    }

    func testCSVKeepsPerSetRIRInsideASuperset() throws {
        let a = WorkoutItem(name: "Push-up", sets: [WorkoutSet(targetReps: "10", targetRIR: "2"), WorkoutSet(targetReps: "10", targetRIR: "1")])
        let b = WorkoutItem(name: "Row", sets: [WorkoutSet(targetReps: "10"), WorkoutSet(targetReps: "10")])
        let back = try roundTrip([a, b], style: .superset, rounds: 2)
        XCTAssertEqual(back.blocks.count, 1)
        XCTAssertEqual(back.blocks.first?.items.map(\.name), ["Push-up", "Row"])
        XCTAssertEqual(back.blocks.first?.items.first?.sets.map { $0.targetRIR ?? "-" }, ["2", "1"])
        XCTAssertEqual(back.blocks.first?.rounds, 2)
    }

    func testNumbersNeverReadMinusZeroOrNaN() {
        XCTAssertEqual(Format.number(-0.001), "0")
        XCTAssertEqual(Format.number(-0.0), "0")
        XCTAssertEqual(Format.number(.nan), "0")
        XCTAssertEqual(Format.number(-2.5), "-2.5")
        XCTAssertEqual(Format.number(12.25), "12.25")
    }
}
