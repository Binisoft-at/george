import XCTest
@testable import GeorgeCore

/// v8 Lane 0: the model foundations – format 3 written only when needed, copies, parts and roles,
/// cardio phases (4 × 4 = 38:00), closed sets, the live merge rule, RIR, band levels and the outline.
/// Neutral data only.
final class V8CoreTests: XCTestCase {
    // MARK: - Fixtures

    private func phaseItem(_ kind: PhaseKind, minutes: Int, sets count: Int = 1, phase: CardioPhase? = nil) -> WorkoutItem {
        WorkoutItem(name: "Bike", kind: .cardio, mode: .time,
                    sets: (0..<count).map { _ in WorkoutSet(targetSeconds: minutes * 60) },
                    restSeconds: 0, phase: phase ?? CardioPhase(kind: kind))
    }

    /// 8 min warm-up, 4 × 4 min hard with 3 min active recovery only between, 5 min cool-down.
    private func fourByFour(part: WorkoutPart? = .cardio) -> [WorkoutBlock] {
        [
            WorkoutBlock(section: "CARDIO C", items: [phaseItem(.warmUp, minutes: 8)], part: part),
            WorkoutBlock(section: "CARDIO C", style: .interval, rounds: 4, restAfterRoundSeconds: 0,
                         items: [phaseItem(.hard, minutes: 4, sets: 4), phaseItem(.activeRecovery, minutes: 3, sets: 3)],
                         part: part, roundRest: .betweenRounds),
            WorkoutBlock(section: "CARDIO C", items: [phaseItem(.coolDown, minutes: 5)], part: part),
        ]
    }

    private func strengthBlocks() -> [WorkoutBlock] {
        [
            WorkoutBlock(section: "WARM-UP",
                         items: [WorkoutItem(name: "Bike", kind: .cardio, mode: .time, sets: [WorkoutSet(targetSeconds: 300)], restSeconds: 0)],
                         part: .strength, role: .warmUp),
            WorkoutBlock(section: "STRENGTH",
                         items: [WorkoutItem(name: "Goblet Squat", sets: [WorkoutSet(targetReps: "8", targetRIR: "2-3"),
                                                                         WorkoutSet(targetReps: "8", targetRIR: "2-3")], restSeconds: 120)],
                         part: .strength),
        ]
    }

    /// A v1-style circuit (3 exercises × 3 rounds, 60 s after each round) followed by a stretch.
    private func circuit(roundRest: RoundRestPlacement? = nil) -> WorkoutContent {
        let items = ["Push-up", "Squat Jump", "Plank Row"].map { name in
            WorkoutItem(name: name, sets: (0..<3).map { _ in WorkoutSet(targetReps: "10") })
        }
        return WorkoutContent(blocks: [
            WorkoutBlock(section: "CONDITIONING", style: .circuit, rounds: 3, restAfterRoundSeconds: 60, items: items, roundRest: roundRest),
            WorkoutBlock(items: [WorkoutItem(name: "Stretch", mode: .time, sets: [WorkoutSet(targetSeconds: 60)])]),
        ])
    }

    private func allIDs(_ content: WorkoutContent) -> Set<UUID> {
        func ids(_ blocks: [WorkoutBlock]) -> [UUID] {
            blocks.flatMap { block in [block.id] + block.items.flatMap { item in [item.id] + item.sets.map(\.id) } }
        }
        return Set(ids(content.blocks) + (content.plan?.variants.flatMap { ids($0.blocks) } ?? []))
    }

    private func keyPaths(_ json: Any, prefix: String = "") -> Set<String> {
        var result = Set<String>()
        if let dict = json as? [String: Any] {
            for (key, value) in dict {
                let path = prefix + "." + key
                result.insert(path)
                result.formUnion(keyPaths(value, prefix: path))
            }
        } else if let array = json as? [Any] {
            for value in array { result.formUnion(keyPaths(value, prefix: prefix + "[]")) }
        }
        return result
    }

    // MARK: - Versioning

    func testPlainContentStaysFormatTwo() throws {
        let content = WorkoutContent(blocks: circuit().blocks)
        XCTAssertEqual(WorkoutContent.currentVersion, 3)
        XCTAssertEqual(content.version, 3)
        XCTAssertEqual(content.requiredVersion, 2)
        let data = try content.encodedData()
        XCTAssertEqual(StoredContent.storedVersion(of: data), 2)
        let json = String(decoding: data, as: UTF8.self)
        for key in ["part", "role", "roundRest", "phase", "targetRIR", "rir", "outcome", "\"load\"", "cardio", "plan", "origin"] {
            XCTAssertFalse(json.contains(key.hasPrefix("\"") ? key : "\"\(key)\""), key)
        }
    }

    func testEveryNewFieldMakesFormatThree() throws {
        let base = WorkoutContent(blocks: [WorkoutBlock(items: [WorkoutItem(name: "Row", sets: [WorkoutSet(targetReps: "10")])])])
        XCTAssertEqual(base.requiredVersion, 2)
        let changes: [(String, (inout WorkoutContent) -> Void)] = [
            ("part", { $0.blocks[0].part = .strength }),
            ("role", { $0.blocks[0].role = .main }),
            ("roundRest", { $0.blocks[0].roundRest = .betweenRounds }),
            ("phase", { $0.blocks[0].items[0].phase = CardioPhase(kind: .easy) }),
            ("targetRIR", { $0.blocks[0].items[0].sets[0].targetRIR = "2-3" }),
            ("rir", { $0.blocks[0].items[0].sets[0].rir = 2 }),
            ("outcome", { $0.blocks[0].items[0].sets[0].outcome = .skipped }),
            ("load", { $0.blocks[0].items[0].sets[0].load = "Heavy band" }),
            ("cardio", { $0.blocks[0].items[0].sets[0].cardio = CardioActuals(cadence: 85) }),
            ("plan", { $0.plan = TemplatePlan() }),
            ("origin", { $0.origin = SessionOrigin() }),
        ]
        var all = base
        for (key, change) in changes {
            var copy = base
            change(&copy)
            change(&all)
            XCTAssertEqual(copy.requiredVersion, 3, key)
            let data = try copy.encodedData()
            XCTAssertEqual(StoredContent.storedVersion(of: data), 3, key)
            XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"\(key)\""), key)
            // This build reads and edits it; an older build (format 2) sees a newer format.
            XCTAssertEqual(StoredContent.readState(of: data), .readable, key)
            XCTAssertEqual(try WorkoutContent.decodeStrict(data), copy, key)
        }
        let data = try all.encodedData()
        XCTAssertEqual(StoredContent.storedVersion(of: data), 3)
        XCTAssertEqual(try WorkoutContent.decodeStrict(data), all)
        // Taking the fields away again writes format 2.
        var cleared = all
        cleared.plan = nil
        cleared.origin = nil
        cleared.blocks = base.blocks
        XCTAssertEqual(StoredContent.storedVersion(of: try cleared.encodedData()), 2)
    }

    func testVersionTwoFixtureReencodesWithTheSameKeys() throws {
        let fixture = #"{"blocks":[{"id":"0B1C3A6E-0000-4000-8000-000000000001","items":[{"equipment":"Dumbbell","exerciseID":"custom:row","fatigue":0.5,"id":"0B1C3A6E-0000-4000-8000-000000000002","imageURL":"https://example.com/row.png","kind":"gym","links":["https://example.com"],"mode":"reps","muscles":["lats"],"name":"Row","notes":"Slow","perSide":true,"restSeconds":90,"roundOffset":1,"sets":[{"addedLive":true,"doneAt":1700000000,"id":"0B1C3A6E-0000-4000-8000-000000000003","isDone":true,"kind":"working","meters":400,"note":"ok","reps":10,"rpe":8,"seconds":30,"startedAt":1699999950,"targetLoad":"red band","targetMeters":400,"targetRPE":8,"targetReps":"8-12","targetSeconds":30,"targetWeight":20,"weight":22.5}],"tempo":"3-1-1"},{"id":"0B1C3A6E-0000-4000-8000-000000000004","links":[],"mode":"time","muscles":[],"name":"Plank","perSide":false,"sets":[{"id":"0B1C3A6E-0000-4000-8000-000000000005","isDone":false,"kind":"warmup","targetSeconds":45}]}],"notes":"Pair","restAfterRoundSeconds":60,"rounds":3,"section":"MAIN","style":"superset","timeCapSeconds":600}],"version":2}"#
        let original = Data(fixture.utf8)
        let content = try WorkoutContent.decodeStrict(original)
        XCTAssertEqual(content.requiredVersion, 2)
        let written = try content.encodedData()
        let before = keyPaths(try JSONSerialization.jsonObject(with: original))
        let after = keyPaths(try JSONSerialization.jsonObject(with: written))
        XCTAssertEqual(before, after)
        XCTAssertEqual(StoredContent.storedVersion(of: written), 2)
        XCTAssertEqual(try WorkoutContent.decodeStrict(written), content)
        // Copies and resets of plain content stay plain.
        XCTAssertEqual(content.freshCopy().requiredVersion, 2)
        XCTAssertEqual(content.sessionCopy().requiredVersion, 2)
    }

    func testUnknownValuesReadLeniently() throws {
        let json = #"{"version":3,"blocks":[{"style":"interval","part":"mobility","role":"sideways","roundRest":"sometimes","items":[{"name":"Bike","mode":"time","phase":{"kind":"sprint","rpe":{"low":7}},"sets":[{"targetSeconds":60,"outcome":"partial","targetRIR":"2"}]}]}],"origin":{"selection":{"stage":2,"skipParts":["cardio","yoga"]},"weekKind":"peak"}}"#
        let content = try WorkoutContent.decodeStrict(Data(json.utf8))
        let block = content.blocks[0]
        XCTAssertNil(block.part)
        XCTAssertEqual(block.role, .main)
        XCTAssertNil(block.roundRest)
        XCTAssertEqual(block.items[0].phase?.kind, .easy)
        XCTAssertEqual(block.items[0].phase?.rpe, IntensityRange(low: 7, high: 7))
        XCTAssertNil(block.items[0].sets[0].outcome)
        XCTAssertFalse(block.items[0].sets[0].isClosed)
        XCTAssertEqual(content.origin?.selection.skipParts, [.cardio])
        XCTAssertEqual(content.origin?.weekKind, .normal)
        XCTAssertEqual(StoredContent.readState(of: Data(json.utf8)), .readable)
    }

    // MARK: - Copies

    func testFreshCopyKeepsThePlanWithNewIDsAndSessionCopyDropsIt() {
        let variant = PlanVariant(id: "w2", title: "Interval benchmark", weeks: [2], slots: [BlockSlot(part: .cardio)], blocks: fourByFour())
        var template = WorkoutContent(blocks: strengthBlocks() + fourByFour(), plan: TemplatePlan(variants: [variant]))
        template.origin = SessionOrigin(programWeek: 2, selection: PlanSelection(stage: 2))
        template.blocks[1].items[0].sets[0].isDone = true
        template.blocks[1].items[0].sets[0].reps = 8
        template.blocks[1].items[0].sets[0].rir = 2
        template.plan?.variants[0].blocks[1].items[0].sets[0].outcome = .stopped

        let copy = template.freshCopy()
        XCTAssertNil(copy.origin)
        XCTAssertEqual(copy.plan?.variants.map(\.id), ["w2"])
        XCTAssertEqual(copy.plan?.variants[0].weeks, [2])
        XCTAssertEqual(copy.plan?.variants[0].title, "Interval benchmark")
        XCTAssertEqual(copy.structureSignature, template.structureSignature)
        XCTAssertEqual(WorkoutContent(blocks: copy.plan?.variants[0].blocks ?? []).structureSignature,
                       WorkoutContent(blocks: variant.blocks).structureSignature)
        XCTAssertTrue(allIDs(copy).isDisjoint(with: allIDs(template)), "new ids everywhere, variants included")
        XCTAssertEqual(allIDs(copy).count, allIDs(template).count)
        let copiedSet = copy.blocks[1].items[0].sets[0]
        XCTAssertFalse(copiedSet.isDone)
        XCTAssertNil(copiedSet.reps)
        XCTAssertNil(copiedSet.rir)
        XCTAssertEqual(copiedSet.targetRIR, "2-3", "targets stay")
        XCTAssertNil(copy.plan?.variants[0].blocks[1].items[0].sets[0].outcome)
        XCTAssertEqual(copy.blocks[3].items[0].phase, template.blocks[3].items[0].phase)

        let session = template.sessionCopy()
        XCTAssertNil(session.plan)
        XCTAssertNil(session.origin)
        XCTAssertEqual(session.structureSignature, template.structureSignature)
        XCTAssertTrue(allIDs(session).isDisjoint(with: allIDs(template)))
        XCTAssertEqual(session.requiredVersion, 3, "parts and phases stay")
    }

    // MARK: - Cardio phases and the 4 × 4

    func testFourByFourIsThirtyEightMinutes() {
        let content = WorkoutContent(blocks: fourByFour())
        XCTAssertEqual(content.estimatedSeconds(), 2280)
        XCTAssertEqual(content.plannedSeconds(part: .cardio), 2280)
        XCTAssertEqual(content.plannedSeconds(part: .strength), 0)
        XCTAssertEqual(WorkoutPace.plannedSeconds(of: content, defaultRest: 90), 2280)

        let steps = content.phaseSteps()
        XCTAssertEqual(steps.map(\.kind), [.warmUp, .hard, .activeRecovery, .hard, .activeRecovery, .hard, .activeRecovery, .hard, .coolDown])
        XCTAssertEqual(steps.map(\.seconds), [480, 240, 180, 240, 180, 240, 180, 240, 300])
        XCTAssertEqual(steps.map(\.offset), [0, 480, 720, 900, 1140, 1320, 1560, 1740, 1980])
        XCTAssertEqual(steps.map(\.round), [nil, 1, 1, 2, 2, 3, 3, 4, nil])
        XCTAssertEqual(steps.map(\.roundCount), [nil, 4, 4, 4, 4, 4, 4, 4, nil])
        XCTAssertEqual(steps.map(\.title), ["Warm-up", "Hard", "Active recovery", "Hard", "Active recovery", "Hard",
                                            "Active recovery", "Hard", "Cool-down"])
        XCTAssertEqual(steps.map(\.ref), content.executionOrder())

        // With a strength part in front: the cardio part is still 38:00, the whole workout more.
        let both = WorkoutContent(blocks: strengthBlocks() + fourByFour())
        XCTAssertEqual(both.plannedSeconds(part: .cardio), 2280)
        XCTAssertEqual(both.plannedSeconds(part: .strength), 300 + 2 * (24 + 120))
        XCTAssertEqual(both.estimatedSeconds(), both.plannedSeconds(part: .strength) + 2280)
        XCTAssertEqual(both.phaseSteps(in: .cardio).count, 9)
        XCTAssertEqual(both.phaseSteps(in: .strength).count, 0)
        XCTAssertEqual(both.phaseSteps(in: .cardio).first?.offset, 0)
    }

    func testPhasesNeverRest() {
        var content = WorkoutContent(blocks: fourByFour())
        for ref in content.executionOrder() {
            XCTAssertNil(content.restAfter(ref, defaultRest: 90))
            content.toggleSet(id: content.set(at: ref)!.id)
            XCTAssertNil(content.restAfterDone(ref, defaultRest: 90))
        }
        XCTAssertTrue(content.isComplete)
    }

    func testIntervalWithRecoveryBetweenIsNotUneven() {
        var interval = fourByFour()[1]
        XCTAssertTrue(interval.isPhaseBlock)
        XCTAssertFalse(interval.setCountsDiffer)
        XCTAssertEqual(interval.expectedRoundSets(itemIndex: 0), 4)
        XCTAssertEqual(interval.expectedRoundSets(itemIndex: 1), 3)
        interval.matchRounds()
        XCTAssertEqual(interval.items.map(\.sets.count), [4, 3], "Match sets keeps the 3 recoveries")
        interval.matchRounds(to: 5)
        XCTAssertEqual(interval.items.map(\.sets.count), [5, 4])
        XCTAssertEqual(interval.rounds, 5)

        var content = WorkoutContent(blocks: fourByFour())
        XCTAssertEqual(content.mismatchedGroupCount, 0)
        content.matchSetCounts(blockID: content.blocks[1].id)
        XCTAssertEqual(content.blocks[1].items.map(\.sets.count), [4, 3])

        // Resting after each round, the recovery belongs after every hard interval.
        var afterEach = fourByFour()[1]
        afterEach.roundRest = nil
        XCTAssertTrue(afterEach.setCountsDiffer)
        XCTAssertEqual(afterEach.expectedRoundSets(itemIndex: 1), 4)
        afterEach.matchRounds()
        XCTAssertEqual(afterEach.items.map(\.sets.count), [4, 4])
    }

    func testLegacyRoundRestUnchangedAndBetweenRoundsDropsOnlyTheLast() {
        var legacy = circuit()
        var between = circuit(roundRest: .betweenRounds)
        let order = legacy.executionOrder()
        XCTAssertEqual(order, between.executionOrder())
        let endOfRound1 = order[2], endOfRound3 = order[8]

        // Before ticking: the planned rests.
        XCTAssertEqual(legacy.restAfter(endOfRound1, defaultRest: 90), 60)
        XCTAssertEqual(legacy.restAfter(endOfRound3, defaultRest: 90), 60, "v1: rest after the last round too")
        XCTAssertEqual(between.restAfter(endOfRound1, defaultRest: 90), 60)
        XCTAssertNil(between.restAfter(endOfRound3, defaultRest: 90))

        // Live, once the round is done.
        for ref in order {
            legacy.toggleSet(id: legacy.set(at: ref)!.id)
            between.toggleSet(id: between.set(at: ref)!.id)
        }
        XCTAssertEqual(legacy.restAfterDone(endOfRound1, defaultRest: 90), 60)
        XCTAssertEqual(legacy.restAfterDone(endOfRound3, defaultRest: 90), 60)
        XCTAssertEqual(between.restAfterDone(endOfRound1, defaultRest: 90), 60)
        XCTAssertNil(between.restAfterDone(endOfRound3, defaultRest: 90))

        // Durations: 9 sets × (30 s + 10 s) + 3 × 60 s rest, plus the stretch (60 s + 60 s rest).
        XCTAssertEqual(circuit().estimatedSeconds(), 360 + 180 + 120)
        XCTAssertEqual(circuit(roundRest: .betweenRounds).estimatedSeconds(), 360 + 120 + 120)
        let pace = WorkoutPace.plannedSeconds(of: circuit(), defaultRest: 90)
        XCTAssertEqual(pace - WorkoutPace.plannedSeconds(of: circuit(roundRest: .betweenRounds), defaultRest: 90), 60)
    }

    func testCardioSummaries() {
        let steady = WorkoutContent(blocks: [
            WorkoutBlock(section: "CARDIO B", items: [phaseItem(.warmUp, minutes: 5)], part: .cardio),
            WorkoutBlock(section: "CARDIO B", items: [phaseItem(.zone2, minutes: 20)], part: .cardio),
            WorkoutBlock(section: "CARDIO B", items: [phaseItem(.tempo, minutes: 10)], part: .cardio),
            WorkoutBlock(section: "CARDIO B", items: [phaseItem(.coolDown, minutes: 5)], part: .cardio),
        ])
        XCTAssertEqual(steady.cardioSummary(), "5 warm-up · 20 Z2 · 10 tempo · 5 cool-down · 40 min")
        let intervals = WorkoutContent(blocks: strengthBlocks() + fourByFour())
        XCTAssertEqual(intervals.cardioSummary(), "8 warm-up · 4 × 4 hard, 3 recovery between · 5 cool-down · 38 min")
        XCTAssertNil(intervals.cardioSummary(part: .strength))
        XCTAssertNil(WorkoutContent(blocks: strengthBlocks()).cardioSummary())
        // Without parts, the phases themselves.
        XCTAssertEqual(WorkoutContent(blocks: fourByFour(part: nil)).cardioSummary(),
                       "8 warm-up · 4 × 4 hard, 3 recovery between · 5 cool-down · 38 min")
        var afterEach = WorkoutContent(blocks: fourByFour())
        afterEach.blocks[1].roundRest = .afterEachRound
        XCTAssertEqual(afterEach.cardioSummary(), "8 warm-up · 4 × 4 hard, 3 recovery after each · 5 cool-down · 38 min")
    }

    func testPhaseKindsRangesAndGuides() throws {
        XCTAssertEqual(PhaseKind(csv: "warm_up"), .warmUp)
        XCTAssertEqual(PhaseKind(csv: "Warm-up"), .warmUp)
        XCTAssertEqual(PhaseKind(csv: "warmup"), .warmUp)
        XCTAssertEqual(PhaseKind(csv: "zone 2"), .zone2)
        XCTAssertEqual(PhaseKind(csv: "Z2"), .zone2)
        XCTAssertEqual(PhaseKind(csv: "zone2"), .zone2)
        XCTAssertEqual(PhaseKind(csv: "tempo"), .tempo)
        XCTAssertEqual(PhaseKind(csv: "HARD"), .hard)
        XCTAssertEqual(PhaseKind(csv: "active_recovery"), .activeRecovery)
        XCTAssertEqual(PhaseKind(csv: "recovery"), .activeRecovery)
        XCTAssertEqual(PhaseKind(csv: "cool-down"), .coolDown)
        XCTAssertEqual(PhaseKind(csv: "cooldown"), .coolDown)
        XCTAssertNil(PhaseKind(csv: "intervall"))
        XCTAssertEqual(PhaseKind.allCases.map { PhaseKind(csv: $0.csvValue) }, PhaseKind.allCases)
        XCTAssertEqual(PhaseKind.allCases.filter(\.countsAsMain), [.easy, .zone2, .tempo, .hard, .activeRecovery])
        XCTAssertEqual(PhaseKind.allCases.filter(\.isHard), [.hard])

        XCTAssertEqual(IntensityRange(parsing: "7"), IntensityRange(low: 7, high: 7))
        XCTAssertEqual(IntensityRange(parsing: "7-8"), IntensityRange(low: 7, high: 8))
        XCTAssertEqual(IntensityRange(parsing: "7–8"), IntensityRange(low: 7, high: 8))
        XCTAssertEqual(IntensityRange(parsing: "7 to 8"), IntensityRange(low: 7, high: 8))
        XCTAssertEqual(IntensityRange(parsing: "6,5 - 7")?.low, 6.5)
        XCTAssertEqual(IntensityRange(parsing: "100-110")?.text, "100–110")
        XCTAssertEqual(IntensityRange(parsing: "3")?.text, "3")
        for bad in ["", "8-7", "x", "-1", "5-8-9", "nan", "7-"] { XCTAssertNil(IntensityRange(parsing: bad), bad) }
        let range = try JSONDecoder().decode(IntensityRange.self, from: Data(#"{"low":7,"high":8}"#.utf8))
        XCTAssertEqual(range, IntensityRange(low: 7, high: 8))
        XCTAssertEqual(try JSONDecoder().decode(IntensityRange.self, from: try JSONEncoder().encode(range)), range)
        XCTAssertEqual(try JSONDecoder().decode(IntensityRange.self, from: Data(#"{"high":5}"#.utf8)), IntensityRange(low: 5, high: 5))
        XCTAssertThrowsError(try JSONDecoder().decode(IntensityRange.self, from: Data("{}".utf8)))

        let guide = ZoneGuide(kind: .zone2, zone: "Z2", rpe: IntensityRange(low: 3, high: 4), heartRate: IntensityRange(low: 100, high: 110))
        let plain = CardioPhase(kind: .zone2)
        let resolved = plain.resolved(with: guide)
        XCTAssertEqual(resolved.intensityText(showHeartRate: true), "Z2 · RPE 3–4 · HR guide 100–110")
        XCTAssertEqual(resolved.intensityText(showHeartRate: false), "Z2 · RPE 3–4")
        let override = CardioPhase(kind: .zone2, rpe: IntensityRange(low: 4, high: 4)).resolved(with: guide)
        XCTAssertEqual(override.rpe, IntensityRange(low: 4, high: 4), "item overrides stay")
        XCTAssertEqual(override.zone, "Z2")
        XCTAssertEqual(CardioPhase(kind: .hard).resolved(with: guide), CardioPhase(kind: .hard), "a guide of another kind changes nothing")
        XCTAssertEqual(plain.intensityText(showHeartRate: true), "")

        let hardGuide = ZoneGuide(kind: .hard, rpe: IntensityRange(low: 7, high: 8))
        let content = WorkoutContent(blocks: fourByFour()).applyingZoneGuides([guide, hardGuide])
        XCTAssertEqual(content.blocks[1].items[0].phase?.rpe, IntensityRange(low: 7, high: 8))
        XCTAssertNil(content.blocks[1].items[1].phase?.rpe, "no guide for active recovery")
        XCTAssertEqual(content.blocks[1].items[0].prescription(unit: .kg), "Hard · 4 × 4:00 · RPE 7–8")
        XCTAssertEqual(content.blocks[0].items[0].prescription(unit: .kg), "Warm-up · 8:00")
        XCTAssertEqual(content.blocks[1].items[0].displayName, "Hard")
        XCTAssertEqual(content.blocks[1].items[0].name, "Bike")
    }

    // MARK: - Closed sets

    func testSkippedAndStoppedSetsAreClosedButNotDone() {
        var content = WorkoutContent(blocks: fourByFour())
        let order = content.executionOrder()
        let id = { (index: Int) in content.set(at: order[index])!.id }
        let warmUp = id(0), hard1 = id(1), recovery1 = id(2)
        content.updateSet(id: warmUp) { $0.outcome = .skipped }
        content.updateSet(id: hard1) {
            $0.outcome = .stopped
            $0.seconds = 130
        }
        XCTAssertTrue(content.set(id: warmUp)!.isClosed)
        XCTAssertFalse(content.set(id: warmUp)!.isDone)
        XCTAssertEqual(content.nextPendingSet(), order[2])
        XCTAssertEqual(content.nextPendingSet(after: order[8]), order[2], "wraps to an open set, never to a skipped one")
        XCTAssertEqual(content.resolveCurrent(currentID: warmUp, anchorID: nil), order[2])
        XCTAssertEqual(content.completedSets, 0, "progress counts done sets only")
        XCTAssertFalse(content.isComplete)
        XCTAssertTrue(content.hasAnyActuals)

        XCTAssertFalse(content.isRoundComplete(blockIndex: 1, round: 0))
        XCTAssertEqual(content.nextOpenSet(inRoundOf: order[1]), order[2])
        content.toggleSet(id: recovery1)
        XCTAssertTrue(content.isRoundComplete(blockIndex: 1, round: 0), "a stopped set completes its round")
        XCTAssertEqual(content.blocks[1].firstOpenRound, 1)
        XCTAssertEqual(WorkoutPace.remainingSeconds(in: content, defaultRest: 90), Double(2280 - 480 - 240 - 180))
        XCTAssertEqual(WorkoutPace.plannedSeconds(of: content, defaultRest: 90), 2280)
        XCTAssertEqual(content.currentAfterTick(order[2], previous: order[1], offPlan: false), order[3])
    }

    func testTickingAClosedSetCompletesItAndClearsTheOutcome() {
        var content = WorkoutContent(blocks: fourByFour())
        let ref = content.executionOrder()[1]
        let setID = content.set(at: ref)!.id
        content.updateSet(id: setID) {
            $0.outcome = .stopped
            $0.seconds = 130
        }
        XCTAssertTrue(content.toggleSet(id: setID))
        XCTAssertTrue(content.set(id: setID)!.isDone)
        XCTAssertNil(content.set(id: setID)!.outcome)
        XCTAssertEqual(content.set(id: setID)!.seconds, 130, "the time logged stays")
        XCTAssertFalse(content.toggleSet(id: setID))
        XCTAssertFalse(content.set(id: setID)!.isClosed)

        // "All done" clears outcomes too.
        let itemID = content.blocks[1].items[0].id
        content.updateSet(id: setID) { $0.outcome = .skipped }
        content.setAllSets(of: itemID, done: true)
        XCTAssertTrue(content.blocks[1].items[0].sets.allSatisfy { $0.isDone && $0.outcome == nil })

        // A skip is a structural change for live saving.
        let before = WorkoutContent(blocks: fourByFour())
        var skipped = before
        skipped.blocks[0].items[0].sets[0].outcome = .skipped
        XCTAssertFalse(before.hasSameSetsAndTicks(as: skipped))
        var typed = before
        typed.blocks[0].items[0].sets[0].cardio = CardioActuals(watts: 180)
        XCTAssertTrue(before.hasSameSetsAndTicks(as: typed))
    }

    func testMergeKeepsAClosedSet() {
        let t1 = Date(timeIntervalSince1970: 1_000), t2 = Date(timeIntervalSince1970: 2_000)
        let open = WorkoutSet(targetSeconds: 240)
        var skipped = open
        skipped.outcome = .skipped
        skipped.doneAt = t1
        var stopped = open
        stopped.outcome = .stopped
        stopped.seconds = 100
        stopped.doneAt = t2
        var done = open
        done.isDone = true
        done.seconds = 240
        done.doneAt = t1

        XCTAssertEqual(WorkoutContent.mergedLiveSet(mine: open, theirs: skipped).outcome, .skipped)
        XCTAssertEqual(WorkoutContent.mergedLiveSet(mine: skipped, theirs: open).outcome, .skipped)
        for (mine, theirs) in [(skipped, done), (done, skipped), (stopped, done)] {
            let merged = WorkoutContent.mergedLiveSet(mine: mine, theirs: theirs)
            XCTAssertTrue(merged.isDone)
            XCTAssertNil(merged.outcome, "done wins and never carries an outcome")
            XCTAssertEqual(merged.seconds, 240)
        }
        XCTAssertEqual(WorkoutContent.mergedLiveSet(mine: skipped, theirs: stopped).outcome, .stopped, "the later one")
        XCTAssertEqual(WorkoutContent.mergedLiveSet(mine: stopped, theirs: skipped).outcome, .stopped)
        XCTAssertEqual(WorkoutContent.mergedLiveSet(mine: open, theirs: open), open)
    }

    // MARK: - Loads and bands

    func testSetLoadWritesTheTargetInPlainContentAndTheActualInFormatThree() {
        func bandContent() -> WorkoutContent {
            WorkoutContent(blocks: [WorkoutBlock(items: [WorkoutItem(name: "Band Pull-Apart", sets: [
                WorkoutSet(targetReps: "15", targetLoad: "Red band"), WorkoutSet(targetReps: "15", targetLoad: "Red band"),
            ])])])
        }
        var plain = bandContent()
        let itemID = plain.blocks[0].items[0].id
        let first = plain.blocks[0].items[0].sets[0].id
        plain.setLoad("Green band", forOpenSetsOf: itemID)
        XCTAssertEqual(plain.blocks[0].items[0].sets.map(\.targetLoad), ["Green band", "Green band"])
        XCTAssertTrue(plain.blocks[0].items[0].sets.allSatisfy { $0.load == nil })
        plain.setLoad("Heavy band", setID: first)
        XCTAssertEqual(plain.blocks[0].items[0].sets[0].targetLoad, "Heavy band")
        XCTAssertEqual(plain.requiredVersion, 2, "a v7-style workout stays format 2")

        var planned = bandContent()
        planned.blocks[0].part = .strength
        planned.toggleSet(id: planned.blocks[0].items[0].sets[0].id)
        planned.setLoad("Green band", forOpenSetsOf: planned.blocks[0].items[0].id)
        XCTAssertNil(planned.blocks[0].items[0].sets[0].load, "done sets keep theirs")
        XCTAssertEqual(planned.blocks[0].items[0].sets[1].load, "Green band")
        XCTAssertEqual(planned.blocks[0].items[0].sets[1].targetLoad, "Red band", "the plan stays")
        XCTAssertEqual(planned.blocks[0].items[0].sets[1].effectiveLoad, "Green band")
        XCTAssertEqual(planned.blocks[0].items[0].sets[1].label(mode: .reps, unit: .kg), "15 · Green band")
        XCTAssertEqual(planned.blocks[0].items[0].sets[1].label(mode: .reps, unit: .kg, preferActual: false), "15 · Red band")
        planned.setLoad("Red band", setID: planned.blocks[0].items[0].sets[1].id)
        XCTAssertNil(planned.blocks[0].items[0].sets[1].load, "the same as planned is no extra value")
        planned.setLoad("Light band", setID: planned.blocks[0].items[0].sets[0].id)
        XCTAssertEqual(planned.blocks[0].items[0].sets[0].load, "Light band", "a done set's band can be corrected")
        planned.setLoad(" ", setID: planned.blocks[0].items[0].sets[0].id)
        XCTAssertNil(planned.blocks[0].items[0].sets[0].load)

        // The band really used becomes the target when promoted; a reset clears it.
        var used = planned.blocks[0].items[0].sets[1]
        used.load = "Green band"
        used.reps = 15
        XCTAssertEqual(used.promotedToTarget().targetLoad, "Green band")
        let cleared = used.clearedCopy()
        XCTAssertNil(cleared.load)
        XCTAssertEqual(cleared.targetLoad, "Red band")
    }

    func testBandLevels() {
        XCTAssertEqual(BandLevel.parse("heavy band"), BandLevel.named[3])
        XCTAssertEqual(BandLevel.parse("Heavy")?.text, "Heavy band")
        XCTAssertEqual(BandLevel.parse("Extra-light band")?.rank, 0)
        XCTAssertEqual(BandLevel.parse("x heavy")?.rank, 4)
        let red = BandLevel.parse("red band")
        XCTAssertEqual(red?.scale, .colour)
        XCTAssertEqual(red?.label, "Red")
        XCTAssertEqual(BandLevel.parse("RED")?.text, "Red band")
        XCTAssertNil(red?.rank, "colours have no order")
        XCTAssertNil(red?.lighter)
        XCTAssertNil(red?.heavier)
        let mini = BandLevel.parse("Mini band")
        XCTAssertEqual(mini?.scale, .custom)
        XCTAssertEqual(mini?.text, "Mini band")
        XCTAssertNil(mini?.rank)
        for text in ["Level 6", "20 kg", "", "  ", "medium kettlebell"] { XCTAssertNil(BandLevel.parse(text), text) }
        XCTAssertNil(BandLevel.parse(nil))

        XCTAssertEqual(BandLevel.named.map(\.label), ["Extra light", "Light", "Medium", "Heavy", "Extra heavy"])
        XCTAssertEqual(BandLevel.named.map(\.rank), [0, 1, 2, 3, 4])
        XCTAssertEqual(BandLevel.named[2].lighter, BandLevel.named[1])
        XCTAssertEqual(BandLevel.named[2].heavier, BandLevel.named[3])
        XCTAssertNil(BandLevel.named[0].lighter)
        XCTAssertNil(BandLevel.named[4].heavier)
        XCTAssertTrue(BandLevel.colours.allSatisfy { $0.rank == nil && $0.lighter == nil })
        XCTAssertEqual(BandLevel.presets, BandLevel.named + BandLevel.colours)

        let pullApart = WorkoutItem(name: "Pull-Apart", sets: [WorkoutSet(targetReps: "15")])
        XCTAssertTrue(pullApart.usesBand(workoutKind: .band), "the workout's kind counts when the item has none")
        XCTAssertFalse(pullApart.usesBand(workoutKind: .gym))
        var withEquipment = pullApart
        withEquipment.equipment = "Bands"
        XCTAssertTrue(withEquipment.usesBand(workoutKind: nil))
        var withLoad = pullApart
        withLoad.sets[0].targetLoad = "Green"
        XCTAssertTrue(withLoad.usesBand(workoutKind: nil))
        XCTAssertFalse(phaseItem(.hard, minutes: 4).usesBand(workoutKind: .band), "phases never")
    }

    // MARK: - RIR

    func testRIRIsItsOwnField() {
        XCTAssertEqual(RIRRange("2-3")?.text, "RIR 2–3")
        XCTAssertEqual(RIRRange("2 – 3")?.normalized, "2-3")
        XCTAssertEqual(RIRRange("3")?.text, "RIR 3")
        XCTAssertEqual(RIRRange("2 to 3"), RIRRange(low: 2, high: 3))
        for bad in ["", "11", "3-2", "x", "-1"] { XCTAssertNil(RIRRange(bad), bad) }

        XCTAssertEqual(WorkoutSet(rpe: 8).loggedRIR, 2)
        XCTAssertEqual(WorkoutSet(rpe: 8, rir: 3).loggedRIR, 3, "the answer itself wins")
        XCTAssertNil(WorkoutSet().loggedRIR)

        let squat = strengthBlocks()[1].items[0]
        XCTAssertEqual(squat.prescription(unit: .kg), "2 × 8 · RIR 2–3 · rest 2 min")
        var mixed = squat
        mixed.sets[1].targetRIR = "1"
        XCTAssertEqual(mixed.prescription(unit: .kg), "2 × 8 · rest 2 min")
        XCTAssertNil(squat.sets[0].targetRPE, "never an RPE")

        // A logged RIR is read like one from an RPE (legacy rules).
        let lastSets = [WorkoutSet(targetReps: "8-12", reps: 9, weight: 50, isDone: true, rir: 3)]
        let suggestion = ProgressionAdvisor.suggest(lastSets: lastSets, mode: .reps, plan: nil, incrementKg: 2.5)
        XCTAssertEqual(suggestion?.kind, .addWeight)
        XCTAssertEqual(suggestion?.weightKg, 52.5)
        let unanswered = [WorkoutSet(targetReps: "8-12", reps: 9, weight: 50, isDone: true)]
        XCTAssertEqual(ProgressionAdvisor.suggest(lastSets: unanswered, mode: .reps, plan: nil, incrementKg: 2.5)?.kind, .addReps)
    }

    // MARK: - Parts, items and settings

    func testPartsAndExerciseItems() {
        let content = WorkoutContent(blocks: strengthBlocks() + fourByFour())
        XCTAssertTrue(content.hasParts)
        XCTAssertFalse(circuit().hasParts)
        XCTAssertEqual(content.blocks[0].slot, BlockSlot(part: .strength, role: .warmUp))
        XCTAssertEqual(content.blocks[1].slot, BlockSlot(part: .strength, role: .main))
        XCTAssertEqual(content.exerciseItems.map(\.name), ["Bike", "Goblet Squat"], "the warm-up bike is an exercise, phases aren't")
        XCTAssertEqual(content.allItems.count, 6)
        XCTAssertFalse(content.blocks[0].isPhaseBlock)
        XCTAssertTrue(content.blocks[2].isPhaseBlock)

        var leftover = content
        leftover.blocks[1].part = nil
        XCTAssertEqual(leftover.part(ofBlock: 1), .strength, "a block left without a part counts as strength")
        XCTAssertNil(circuit().part(ofBlock: 0))
        XCTAssertNil(content.part(ofBlock: 99))
    }

    func testSettingsBackupAndOrigin() throws {
        var extras = SettingsExtras()
        XCTAssertTrue(extras.showsHRGuides)
        extras.showsHRGuides = false
        XCTAssertEqual(SettingsExtras(data: extras.encoded()).bool(SettingsExtras.Key.cardioHRGuides), false)
        XCTAssertEqual(SettingsExtras.Key.cardioHRGuides, "cardio.hrGuides")

        // A backup written before plans existed still reads; a plan round-trips as it is.
        var program = BackupArchive.Program()
        program.name = "Sample Block"
        let old = try JSONEncoder().encode(program)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("\"plan\""))
        XCTAssertNil(try JSONDecoder().decode(BackupArchive.Program.self, from: old).plan)
        program.plan = BackupArchive.Blob(Data(#"{"version":1,"weekCount":4}"#.utf8))
        let back = try JSONDecoder().decode(BackupArchive.Program.self, from: try JSONEncoder().encode(program))
        XCTAssertEqual(back, program)

        let repeated = SessionOrigin(programWeek: 8, weekCount: 12, selection: PlanSelection(stage: 6))
        XCTAssertTrue(repeated.isRepeat)
        XCTAssertTrue(repeated.isAdjusted)
        let asPlanned = SessionOrigin(programWeek: 8, selection: PlanSelection(stage: 8))
        XCTAssertFalse(asPlanned.isRepeat)
        XCTAssertFalse(asPlanned.isAdjusted)
        var adapted = SessionOrigin(programWeek: 8, selection: PlanSelection(stage: 8, alternatives: ["easy"], reason: "Two match days"))
        XCTAssertFalse(adapted.isRepeat)
        XCTAssertTrue(adapted.isAdjusted)
        adapted.selection.alternatives = []
        adapted.userEdited = true
        adapted.updateFlags()
        XCTAssertTrue(adapted.isAdjusted)
        XCTAssertFalse(SessionOrigin(selection: PlanSelection(stage: 3)).isRepeat, "no calendar week, no repeat")

        var session = WorkoutContent(blocks: fourByFour())
        session.origin = SessionOrigin(programWeek: 9, weekCount: 12, weekKind: .normal, versionNote: "Interval benchmark",
                                       selection: PlanSelection(stage: 9, easyTempo: true, skipParts: [.strength]),
                                       alternativeTitles: ["Easy aerobic"], planned: fourByFour(),
                                       originalDate: Date(timeIntervalSince1970: 1_800_000_000), editedParts: [.cardio])
        let decoded = try WorkoutContent.decodeStrict(try session.encodedData())
        XCTAssertEqual(decoded.origin, session.origin)
        XCTAssertEqual(decoded, session)
    }

    func testCardioExtrasNeverBlockASave() throws {
        var content = WorkoutContent(blocks: fourByFour())
        content.blocks[0].items[0].sets[0].cardio = CardioActuals(watts: .nan, cadence: 85)
        content.blocks[0].items[0].phase?.rpe = IntensityRange(low: .infinity, high: .infinity)
        let data = try content.encodedData()
        let back = try WorkoutContent.decodeStrict(data)
        XCTAssertNil(back.blocks[0].items[0].sets[0].cardio?.watts)
        XCTAssertEqual(back.blocks[0].items[0].sets[0].cardio?.cadence, 85)
        XCTAssertNil(back.blocks[0].items[0].phase?.rpe)
        XCTAssertEqual(back.blocks[0].items[0].phase?.kind, .warmUp)
        XCTAssertTrue(CardioActuals().isEmpty)
        XCTAssertFalse(CardioActuals(resistance: "6").isEmpty)
    }

    // MARK: - Outline

    func testOutlineRows() {
        let conditioning = WorkoutBlock(section: "CONDITIONING", style: .circuit, rounds: 4, restAfterRoundSeconds: 60,
                                        items: ["Push-up", "Squat Jump", "Plank Row"].map { name in
                                            WorkoutItem(name: name, sets: (0..<4).map { _ in WorkoutSet(targetReps: "10") })
                                        }, part: .strength)
        let content = WorkoutContent(blocks: strengthBlocks() + [conditioning] + fourByFour())
        XCTAssertTrue(content.wantsOutline)
        let rows = content.outline()
        XCTAssertEqual(rows.map(\.title), ["WARM-UP", "STRENGTH", "CONDITIONING", "CARDIO C"])
        XCTAssertEqual(rows.map(\.detail), ["1 exercise · 1 set · ~5 min", "1 exercise · 2 sets · ~5 min",
                                            "circuit 3 × 4 rounds · ~12 min", "4 × 4 · 38 min"])
        XCTAssertEqual(rows.map(\.blockIndices), [[0], [1], [2], [3, 4, 5]])
        XCTAssertEqual(rows.map(\.part), [.strength, .strength, .strength, .cardio])
        XCTAssertEqual(rows.map(\.roundCount), [nil, nil, 4, nil])
        XCTAssertEqual(rows.map(\.id), [0, 1, 2, 3].map { content.blocks[$0].id.uuidString })

        let steady = WorkoutContent(blocks: [
            WorkoutBlock(items: [phaseItem(.warmUp, minutes: 5)], part: .cardio),
            WorkoutBlock(items: [phaseItem(.zone2, minutes: 20)], part: .cardio),
        ])
        XCTAssertEqual(steady.outline().map(\.title), ["CARDIO"])
        XCTAssertEqual(steady.outline().map(\.detail), ["2 phases · 25 min"])

        let short = WorkoutContent(blocks: [WorkoutBlock(items: [WorkoutItem(name: "Row", sets: [WorkoutSet(targetReps: "10")])])])
        XCTAssertFalse(short.wantsOutline)
        XCTAssertEqual(short.outline().map(\.title), ["EXERCISES"])
        let long = WorkoutContent(blocks: (1...8).map { WorkoutBlock(items: [WorkoutItem(name: "Move \($0)", sets: [WorkoutSet(targetReps: "10")])]) })
        XCTAssertTrue(long.wantsOutline)
        XCTAssertTrue(circuit().wantsOutline)
    }
}
