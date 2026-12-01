import XCTest
@testable import GeorgeCore

/// v8 Lane E: band strength instead of weight (records, comparisons, progress and the next band on the
/// named scale only), cardio phases kept out of exercise features, and the shapes that present long
/// workouts (outline, round board, phase timeline, the slots a plan version owns). Neutral data only.
final class V8BandTests: XCTestCase {
    // MARK: - Fixtures

    private let day: TimeInterval = 86_400

    private func done(_ reps: Int, band: String? = nil, kg: Double? = nil, kind: SetKind = .working) -> WorkoutSet {
        var set = WorkoutSet(kind: kind, targetReps: String(reps), targetWeight: kg, targetLoad: band)
        set.reps = reps
        set.isDone = true
        return set
    }

    private func bandRow(_ sets: [WorkoutSet]) -> WorkoutItem {
        WorkoutItem(name: "Band Row", kind: .band, sets: sets)
    }

    private func session(_ dayIndex: Int, kind: WorkoutKind = .band, title: String = "BANDS", _ items: [WorkoutItem]) -> SessionRecord {
        SessionRecord(id: UUID(), date: Date(timeIntervalSince1970: 1_700_000_000 + Double(dayIndex) * day), title: title,
                      kind: kind, durationSeconds: 1_800, isCompleted: true,
                      content: WorkoutContent(blocks: items.map { WorkoutBlock(items: [$0]) }))
    }

    private func phaseItem(_ kind: PhaseKind, minutes: Int, sets count: Int = 1) -> WorkoutItem {
        WorkoutItem(name: "Bike", kind: .cardio, mode: .time,
                    sets: (0..<count).map { _ in WorkoutSet(targetSeconds: minutes * 60) },
                    restSeconds: 0, phase: CardioPhase(kind: kind))
    }

    /// 8 min warm-up, 4 × 4 min hard with 3 min active recovery only between, 5 min cool-down.
    private func fourByFour() -> [WorkoutBlock] {
        [
            WorkoutBlock(section: "CARDIO", items: [phaseItem(.warmUp, minutes: 8)], part: .cardio),
            WorkoutBlock(section: "CARDIO", style: .interval, rounds: 4, restAfterRoundSeconds: 0,
                         items: [phaseItem(.hard, minutes: 4, sets: 4), phaseItem(.activeRecovery, minutes: 3, sets: 3)],
                         part: .cardio, roundRest: .betweenRounds),
            WorkoutBlock(section: "CARDIO", items: [phaseItem(.coolDown, minutes: 5)], part: .cardio),
        ]
    }

    private func sampleFully() throws -> ImportedWorkout {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("samples/elastic-bands-tennis.csv")
        let result = try ProgramCSV.parse(try String(contentsOf: url, encoding: .utf8))
        return try XCTUnwrap(result.programs.first?.workouts.first { $0.name == "FULLY" })
    }

    // MARK: - Correction 1: band strength

    func testBandExerciseHistoryAndProgressUseBandsNeverKilograms() {
        let sessions = [
            session(0, [bandRow([done(15, band: "medium band", kg: 20), done(15, band: "medium band", kg: 20)])]),
            session(7, [bandRow([done(12, band: "Medium band"), done(10, band: "Medium band")])]),
            session(14, [bandRow([done(8, band: "heavy band"), done(8, band: "heavy band")])]),
        ]
        let history = StatsEngine.history(of: "name:band row", in: sessions)
        XCTAssertEqual(history.count, 3)
        XCTAssertTrue(history.allSatisfy(\.usesBand))
        // Kilograms typed on a band exercise make no top weight, e1RM or volume.
        XCTAssertNil(history[0].bestWeight)
        XCTAssertNil(history[0].estimatedOneRepMax)
        XCTAssertEqual(history[0].volume, 0)

        XCTAssertEqual(ExerciseProgress.metrics(for: history, mode: .reps), [.band])
        let samples = ExerciseProgress.samples(history, metric: .band)
        XCTAssertEqual(samples.map(\.series), ["Medium band", "Medium band", "Heavy band"])
        XCTAssertEqual(samples.map(\.value), [30, 22, 16])
        // 22 reps on the same band is no record; a heavier band with fewer reps is.
        XCTAssertEqual(samples.map(\.isRecord), [false, false, true])
        // "Best" is the heavier band with fewer reps, not the most reps on the lighter one.
        XCTAssertEqual(ExerciseProgress.best(of: samples, metric: .band)?.series, "Heavy band")
        XCTAssertEqual(ExerciseProgress.best(of: samples, metric: .band)?.value, 16)
        XCTAssertTrue(ExerciseProgress.samples(history, metric: .oneRepMax).isEmpty)
        XCTAssertTrue(ExerciseProgress.samples(history, metric: .volume).isEmpty)
    }

    func testBandRecordsCompareBandRankThenRepsOnTheNamedScale() {
        let earlier = [
            session(0, [bandRow([done(15, band: "Medium band", kg: 20), done(14, band: "Medium band")])]),
        ]
        let records = StatsEngine.personalRecords(in: earlier)
        XCTAssertEqual(records.map(\.metric), [.band])
        XCTAssertEqual(records.first?.detail(), "15 reps · Medium band")
        XCTAssertFalse(records.contains { $0.metric == .weight || $0.metric == .oneRepMax })

        // Fewer reps on a heavier band beat more reps on a lighter one.
        let heavier = session(7, [bandRow([done(8, band: "heavy band"), done(7, band: "heavy band")])])
        let found = StatsEngine.newRecords(in: heavier, comparedTo: earlier)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.metric, .band)
        XCTAssertEqual(found.first?.detail(), "8 reps · Heavy band")
        // Back on the medium band with fewer reps than the best: no record.
        let lighter = session(14, [bandRow([done(14, band: "Medium band")])])
        XCTAssertTrue(StatsEngine.newRecords(in: lighter, comparedTo: earlier + [heavier]).isEmpty)
        XCTAssertEqual(StatsEngine.recordsSet(in: earlier + [heavier, lighter], since: .distantPast).map(\.reps), [8])
    }

    func testColourAndCustomBandsHaveARecordEachAndNoOrder() {
        let earlier = [session(0, [bandRow([done(12, band: "red band")])])]
        let other = session(7, [bandRow([done(9, band: "Blue band")])])
        // A first time on another colour is no record (nothing to compare with), and colours never rank.
        XCTAssertTrue(StatsEngine.newRecords(in: other, comparedTo: earlier).isEmpty)
        let all = StatsEngine.personalRecords(in: earlier + [other])
        XCTAssertEqual(Set(all.compactMap(\.band)), ["Red band", "Blue band"])
        XCTAssertEqual(Set(all.map(\.id)).count, 2)
        let more = session(14, [bandRow([done(13, band: "Red")])])
        XCTAssertEqual(StatsEngine.newRecords(in: more, comparedTo: earlier + [other]).first?.detail(), "13 reps · Red band")
        // The chart's "Best" counts only the band in use now: colours have no order.
        let colours = ExerciseProgress.samples(StatsEngine.history(of: "name:band row", in: earlier + [other, more]), metric: .band)
        XCTAssertEqual(colours.map(\.series), ["Red band", "Blue band", "Red band"])
        XCTAssertEqual(ExerciseProgress.best(of: colours, metric: .band)?.value, 13)
        XCTAssertEqual(ExerciseProgress.best(of: Array(colours.prefix(2)), metric: .band)?.series, "Blue band")
        // A band item without band text keeps plain reps records.
        let plain = StatsEngine.personalRecords(in: [session(0, [bandRow([done(20)])])])
        XCTAssertEqual(plain.map(\.metric), [.reps])
    }

    func testComparisonAndTrendOfABandExercise() {
        let before = session(0, [bandRow([done(15, band: "Medium band"), done(15, band: "Medium band")])])
        let heavier = session(7, [bandRow([done(12, band: "Heavy band"), done(12, band: "Heavy band")])])
        let comparison = StatsEngine.compare(heavier, templateID: nil, previous: [before])
        let line = comparison?.exercises.first
        XCTAssertEqual(line?.measure, .reps)
        XCTAssertEqual(line?.direction, .up)
        XCTAssertEqual(line?.change(), "30 reps Medium band → 24 reps Heavy band")

        let sameBand = session(14, [bandRow([done(13, band: "heavy band"), done(13, band: "heavy band")])])
        XCTAssertEqual(StatsEngine.compare(sameBand, templateID: nil, previous: [before, heavier])?.exercises.first?.change(),
                       "24 → 26 reps · Heavy band")

        // Different colours can't be compared; the same colour compares by reps.
        let red = session(0, [bandRow([done(12, band: "Red band")])])
        let blue = session(7, [bandRow([done(12, band: "Blue band")])])
        XCTAssertNil(StatsEngine.compare(blue, templateID: nil, previous: [red]))
        let redAgain = session(14, [bandRow([done(10, band: "red band")])])
        XCTAssertEqual(StatsEngine.compare(redAgain, templateID: nil, previous: [red])?.exercises.first?.direction, .down)

        // The trend follows the latest band.
        let trend = StatsEngine.trend(of: "name:band row", in: [before, heavier, sameBand], since: .distantPast)
        XCTAssertEqual(trend?.band, "Heavy band")
        XCTAssertEqual(trend?.points.map(\.value), [24, 26])
    }

    func testLighterAndNextBandOnlyOnTheNamedScale() throws {
        XCTAssertEqual(BandLevel.parse("Medium band")?.lighter?.text, "Light band")
        XCTAssertNil(BandLevel.parse("red band")?.lighter)
        XCTAssertNil(BandLevel.parse("mini band")?.lighter)

        let up = ProgressionSuggestion(kind: .addReps, weightKg: nil, reps: 16, reason: "Beat last time by one rep")
        let atTop = [done(15, band: "Medium band"), done(15, band: "Medium band")].map { set -> WorkoutSet in
            var copy = set
            copy.targetReps = "12-15"
            return copy
        }
        let next = try XCTUnwrap(ProgressionAdvisor.nextBand(after: up, lastSets: atTop, plan: nil))
        XCTAssertEqual(next.band, "Heavy band")
        XCTAssertEqual(next.reps, 12)
        XCTAssertNil(next.weightKg)

        // Colours, the heaviest band, reps short of the top, or no step up: no next band.
        let red = atTop.map { set -> WorkoutSet in
            var copy = set
            copy.targetLoad = "Red band"
            return copy
        }
        XCTAssertNil(ProgressionAdvisor.nextBand(after: up, lastSets: red, plan: nil))
        let heaviest = atTop.map { set -> WorkoutSet in
            var copy = set
            copy.targetLoad = "Extra heavy band"
            return copy
        }
        XCTAssertNil(ProgressionAdvisor.nextBand(after: up, lastSets: heaviest, plan: nil))
        var short = atTop
        short[1].reps = 13
        XCTAssertNil(ProgressionAdvisor.nextBand(after: up, lastSets: short, plan: nil))
        let keep = ProgressionSuggestion(kind: .keep, weightKg: nil, reps: 15, reason: "Low-energy day – hold last time's numbers")
        XCTAssertNil(ProgressionAdvisor.nextBand(after: keep, lastSets: atTop, plan: nil))
        // The plan's normal rep range decides the top in plan mode.
        XCTAssertNil(ProgressionAdvisor.nextBand(after: up, lastSets: atTop, plan: nil, repRange: 15...20))
    }

    // MARK: - Phase items stay out of exercise features

    func testPhaseItemsStayOutOfRecordsHistoryComparisonAndPrefill() {
        func content(hardReps: Int) -> WorkoutContent {
            var blocks = fourByFour()
            for b in blocks.indices {
                for i in blocks[b].items.indices {
                    for s in blocks[b].items[i].sets.indices {
                        blocks[b].items[i].sets[s].isDone = true
                        blocks[b].items[i].sets[s].seconds = blocks[b].items[i].sets[s].targetSeconds
                    }
                }
            }
            // A bike used as an exercise too (the strength warm-up), same exercise key as the phases.
            let warmUp = WorkoutItem(name: "Bike", kind: .cardio, mode: .time,
                                     sets: [{ var s = WorkoutSet(targetSeconds: 300); s.seconds = 300; s.isDone = true; return s }()])
            let squat = WorkoutItem(name: "Goblet Squat", sets: [done(hardReps, kg: 20)])
            return WorkoutContent(blocks: [WorkoutBlock(items: [warmUp], part: .strength, role: .warmUp),
                                           WorkoutBlock(items: [squat], part: .strength)] + blocks)
        }
        func record(_ dayIndex: Int, _ content: WorkoutContent) -> SessionRecord {
            SessionRecord(id: UUID(), date: Date(timeIntervalSince1970: 1_700_000_000 + Double(dayIndex) * day), title: "FULL BODY C",
                          kind: .gym, durationSeconds: 3_600, isCompleted: true, content: content)
        }
        let first = record(0, content(hardReps: 8))
        let second = record(7, content(hardReps: 9))

        let history = StatsEngine.history(of: "name:bike", in: [first, second])
        XCTAssertEqual(history.map { $0.sets.count }, [1, 1], "only the warm-up exercise, never the 9 phases")
        XCTAssertEqual(StatsEngine.lastPerformance(of: "name:bike", in: [first])?.count, 1)
        XCTAssertEqual(StatsEngine.exercises(in: [first]).map(\.name).sorted(), ["Bike", "Goblet Squat"])
        XCTAssertFalse(StatsEngine.personalRecords(in: [first, second]).contains { $0.exerciseKey == "name:bike" && $0.value > 300 })
        let comparison = StatsEngine.compare(second, templateID: nil, previous: [first])
        XCTAssertEqual(comparison?.exercises.map(\.exerciseName).sorted(), ["Bike", "Goblet Squat"])
        XCTAssertEqual(comparison?.exercises.first { $0.exerciseName == "Bike" }?.now, 300)
        XCTAssertEqual(PreviousPerformance.entries(in: first.content).map(\.sets.count), [1, 1])

        // The exercise history shows the cardio part as one summary row instead.
        let parts = StatsEngine.phaseHistory(of: "name:bike", in: [first, second])
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts.first?.summary, "8 warm-up · 4 × 4 hard, 3 recovery between · 5 cool-down · 38 min")
        XCTAssertEqual(parts.first?.doneSeconds, 2_280)
    }

    // MARK: - Correction 2: long workouts and circuits

    func testFullySampleOutlineAndRoundBoard() throws {
        let fully = try sampleFully()
        let content = fully.content
        XCTAssertTrue(content.wantsOutline)
        let outline = content.outline()
        XCTAssertEqual(outline.map(\.title), ["MAIN", "CONDITIONING"])
        XCTAssertTrue(outline[0].detail.hasPrefix("2 exercises · 6 sets"), outline[0].detail)
        XCTAssertTrue(outline[1].detail.hasPrefix("circuit 3 × 4 rounds"), outline[1].detail)
        XCTAssertEqual(outline[1].roundCount, 4)

        let circuitIndex = try XCTUnwrap(outline[1].blockIndices.first)
        let circuit = content.blocks[circuitIndex]
        let board = try XCTUnwrap(circuit.roundBoard())
        XCTAssertEqual(board.rows.map(\.title), ["Round 1", "Round 2", "Round 3", "Round 4"])
        XCTAssertTrue(board.rows.allSatisfy { $0.cells.count == 3 && $0.cells.allSatisfy { $0.count == 1 } })
        XCTAssertEqual(board.rows[2].cells.map { $0.first }, [2, 2, 2])
        XCTAssertNil(content.blocks[0].roundBoard(), "straight sets have no board")

        // Band items by kind; the bodyweight drills of the circuit are not.
        XCTAssertEqual(circuit.items.map { $0.usesBand(workoutKind: fully.kind) }, [false, false, true])
        XCTAssertTrue(content.blocks[0].items[0].usesBand(workoutKind: fully.kind))
        XCTAssertEqual(circuit.items[2].sets.first?.bandLevel?.text, "Medium band")
    }

    func testRoundBoardPutsWarmUpsFirstAndDropSetsInTheirRound() throws {
        let block = WorkoutBlock(style: .superset, rounds: 2, items: [
            WorkoutItem(name: "Row", sets: [WorkoutSet(kind: .warmup, targetReps: "10"), WorkoutSet(targetReps: "8"),
                                            WorkoutSet(kind: .drop, targetReps: "6"), WorkoutSet(targetReps: "8")]),
            WorkoutItem(name: "Press", sets: [WorkoutSet(targetReps: "10"), WorkoutSet(targetReps: "10")]),
        ])
        let board = try XCTUnwrap(block.roundBoard())
        XCTAssertEqual(board.rows.map(\.title), ["Warm-up", "Round 1", "Round 2"])
        XCTAssertEqual(board.rows[0].cells, [[0], []])
        XCTAssertEqual(board.rows[1].cells, [[1, 2], [0]])
        XCTAssertEqual(board.rows[2].cells, [[3], [1]])
    }

    func testRoundBoardEdgeCases() throws {
        // Uneven: the shorter exercise has an empty cell in the last round.
        let uneven = WorkoutBlock(style: .circuit, rounds: 3, items: [
            WorkoutItem(name: "Squat", sets: [WorkoutSet(targetReps: "8"), WorkoutSet(targetReps: "8"), WorkoutSet(targetReps: "8")]),
            WorkoutItem(name: "Press", sets: [WorkoutSet(targetReps: "10"), WorkoutSet(targetReps: "10")]),
        ])
        let board = try XCTUnwrap(uneven.roundBoard())
        XCTAssertEqual(board.rows.map(\.title), ["Round 1", "Round 2", "Round 3"])
        XCTAssertEqual(board.rows[2].cells, [[2], []])
        // One exercise in a group, or straight sets: no board.
        XCTAssertNil(WorkoutBlock(style: .circuit, rounds: 3, items: [WorkoutItem(name: "Squat", sets: [WorkoutSet()])]).roundBoard())
        // No sets yet: a board without rounds.
        let empty = WorkoutBlock(style: .superset, items: [WorkoutItem(name: "Row"), WorkoutItem(name: "Press")])
        XCTAssertEqual(empty.roundBoard()?.rows.count, 0)
    }

    func testPhaseTimelineRunsOnOneClock() {
        let content = WorkoutContent(blocks: [WorkoutBlock(items: [WorkoutItem(name: "Squat", sets: [WorkoutSet(targetReps: "8")])],
                                                           part: .strength)] + fourByFour())
        let timeline = content.phaseTimeline(blockIndices: [1, 2, 3])
        XCTAssertEqual(timeline.count, 9)
        XCTAssertEqual(timeline.map(\.clock).prefix(3), ["0:00–8:00", "8:00–12:00", "12:00–15:00"])
        XCTAssertEqual(timeline.map(\.label), ["Warm-up", "Hard 1/4", "Active recovery 1/4", "Hard 2/4", "Active recovery 2/4",
                                               "Hard 3/4", "Active recovery 3/4", "Hard 4/4", "Cool-down"])
        XCTAssertEqual(timeline.last?.end, 2_280)
        XCTAssertEqual(content.phaseTimeline(blockIndices: [3]).map(\.clock), ["0:00–5:00"])
        XCTAssertTrue(content.phaseTimeline(blockIndices: [0]).isEmpty, "exercises are no phases")
    }

    func testBlockMenuOffersOnlyTheSlotsTheEditedVersionOwns() {
        let strengthMain = BlockSlot(part: .strength, role: .main)
        let cardioMain = BlockSlot(part: .cardio, role: .main)
        let squat = WorkoutBlock(items: [WorkoutItem(name: "Squat", sets: [WorkoutSet(targetReps: "8")])], part: .strength)
        var template = WorkoutContent(blocks: [squat] + fourByFour())
        XCTAssertNil(template.slotsOwned(by: .week(2)), "no plan: every slot")
        template.plan = TemplatePlan(variants: [
            PlanVariant(id: "w2", weeks: [2], slots: [strengthMain],
                        blocks: [WorkoutBlock(items: [WorkoutItem(name: "Squat", sets: [WorkoutSet(targetReps: "6")])], part: .strength)]),
            PlanVariant(id: "w3", weeks: [3], slots: [strengthMain, cardioMain], blocks: [squat] + fourByFour()),
        ])
        XCTAssertNil(template.slotsOwned(by: .base))
        XCTAssertEqual(template.slotsOwned(by: .week(2)), [strengthMain])
        XCTAssertEqual(template.slotsOwned(by: .week(3)), [strengthMain, cardioMain])
        XCTAssertEqual(template.slotsOwned(by: .week(4)), [])
    }
}
