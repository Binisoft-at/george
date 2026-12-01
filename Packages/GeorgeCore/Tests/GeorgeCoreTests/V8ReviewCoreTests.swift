import XCTest
@testable import GeorgeCore

/// v8 Lane 0 review: numbers JSON can't carry inside a plan or an origin, the band really used when a
/// workout is saved as a template, closed sets on the older "tick everything", takeover, swap and
/// fewer-sets paths, "same for the rest" with an actual band, blocks split off a block keeping its
/// part and role, plan-mode progression only for plan sessions, and tempo as zone 2 never read as an
/// alternative. Neutral data only.
final class V8ReviewCoreTests: XCTestCase {
    // MARK: - Fixtures

    private func phase(_ kind: PhaseKind, minutes: Int, sets count: Int = 1) -> WorkoutItem {
        WorkoutItem(name: "Bike", kind: .cardio, mode: .time,
                    sets: (0..<count).map { _ in WorkoutSet(targetSeconds: minutes * 60) },
                    restSeconds: 0, phase: CardioPhase(kind: kind))
    }

    private func exercise(_ name: String, sets: Int = 2, load: String? = nil) -> WorkoutItem {
        WorkoutItem(name: name, sets: (0..<sets).map { _ in WorkoutSet(targetReps: "10", targetLoad: load, targetRIR: "2") })
    }

    /// Strength warm-up, two strength exercises, a cardio part with a rower exercise and two phases.
    private func partsWorkout() -> WorkoutContent {
        WorkoutContent(blocks: [
            WorkoutBlock(section: "WARM-UP", items: [exercise("Band Pull-apart", load: "Light band")], part: .strength, role: .warmUp),
            WorkoutBlock(section: "STRENGTH", items: [exercise("Goblet Squat")], part: .strength),
            WorkoutBlock(section: "STRENGTH", style: .superset, items: [exercise("Split Squat"), exercise("Cable Row")], part: .strength),
            WorkoutBlock(section: "CARDIO", items: [WorkoutItem(name: "Rower", kind: .cardio, mode: .time,
                                                                sets: [WorkoutSet(targetSeconds: 300)])], part: .cardio),
            WorkoutBlock(section: "CARDIO", items: [phase(.zone2, minutes: 20)], part: .cardio),
            WorkoutBlock(section: "CARDIO", style: .circuit, items: [phase(.easy, minutes: 2), phase(.coolDown, minutes: 3)],
                         part: .cardio, role: .coolDown),
        ])
    }

    private func id(of name: String, in content: WorkoutContent) -> UUID {
        content.allItems.first { $0.name == name }!.id
    }

    private func block(containing name: String, in content: WorkoutContent) -> WorkoutBlock {
        content.blocks.first { $0.items.contains { $0.name == name } }!
    }

    // MARK: - Numbers JSON can't carry

    func testNonFiniteNumbersInAPlanOrOriginAreRepairedNotLost() throws {
        var template = WorkoutContent(blocks: [WorkoutBlock(items: [exercise("Goblet Squat")], part: .strength)])
        var week = WorkoutBlock(items: [exercise("Goblet Squat")], part: .strength)
        week.items[0].sets[0].targetWeight = .nan
        template.plan = TemplatePlan(variants: [PlanVariant(id: "w1", weeks: [1], slots: [BlockSlot(part: .strength)], blocks: [week])])
        XCTAssertThrowsError(try template.encodedData())
        guard case .repaired(let data, let removed) = StoredContent.write(template, over: nil) else {
            return XCTFail("a bad number in a week version must not stop the template from being saved")
        }
        XCTAssertEqual(removed, 1)
        let read = try WorkoutContent.decodeStrict(data)
        XCTAssertNil(read.plan?.variants.first?.blocks.first?.items.first?.sets.first?.targetWeight)
        XCTAssertEqual(read.plan?.variants.count, 1, "the version itself is kept")

        // The same for the planned prescription of a session and the extras of a phase.
        var session = WorkoutContent(blocks: [WorkoutBlock(items: [phase(.zone2, minutes: 20)], part: .cardio)])
        var planned = WorkoutBlock(items: [exercise("Goblet Squat")], part: .strength)
        planned.items[0].sets[0].targetRPE = .infinity
        session.origin = SessionOrigin(programWeek: 1, selection: PlanSelection(stage: 1), planned: [planned])
        session.blocks[0].items[0].sets[0].cardio = CardioActuals(watts: .nan, cadence: 80)
        session.blocks[0].items[0].sets[0].weight = .nan
        guard case .repaired(let repaired, let count) = StoredContent.write(session, over: nil) else {
            return XCTFail("a bad number in the planned prescription must not stop the session from being saved")
        }
        XCTAssertEqual(count, 3, "planned target RPE, the set's weight and the phase's watts")
        let back = try WorkoutContent.decodeStrict(repaired)
        XCTAssertNil(back.origin?.planned.first?.items.first?.sets.first?.targetRPE)
        XCTAssertEqual(back.blocks[0].items[0].sets[0].cardio?.cadence, 80)
        XCTAssertNil(back.blocks[0].items[0].sets[0].cardio?.watts)
    }

    // MARK: - Saving the band really used

    func testSavingAsATemplateKeepsTheBandReallyUsed() {
        var session = partsWorkout().sessionCopy()
        let pullApart = id(of: "Band Pull-apart", in: session)
        session.setLoad("Medium band", forOpenSetsOf: pullApart)
        XCTAssertEqual(session.item(id: pullApart)?.sets.first?.load, "Medium band", "format-3 content logs the band used")
        for set in session.item(id: pullApart)!.sets { session.toggleSet(id: set.id) }

        // "Save all changes" and "Save as template": the band used becomes the plan.
        let saved = session.asTemplate(mode: .everything, base: partsWorkout())
        let item = saved.allItems.first { $0.name == "Band Pull-apart" }
        XCTAssertEqual(item?.sets.map(\.targetLoad), ["Medium band", "Medium band"])
        XCTAssertEqual(item?.sets.compactMap(\.load), [], "a template holds no actual load")
        XCTAssertEqual(session.asTemplate().allItems.first { $0.name == "Band Pull-apart" }?.sets.first?.targetLoad, "Medium band")
        // A set never done keeps its plan.
        var open = partsWorkout().sessionCopy()
        open.setLoad("Heavy band", forOpenSetsOf: id(of: "Band Pull-apart", in: open))
        XCTAssertEqual(open.asTemplate().allItems.first { $0.name == "Band Pull-apart" }?.sets.first?.targetLoad, "Light band")
    }

    func testSameForTheRestCarriesTheBandReallyUsed() {
        var session = partsWorkout().sessionCopy()
        let pullApart = id(of: "Band Pull-apart", in: session)
        let first = session.item(id: pullApart)!.sets[0].id
        session.setLoad("Heavy band", setID: first)
        session.applyToFollowingSets(from: first, inSession: true)
        XCTAssertEqual(session.item(id: pullApart)?.sets.map(\.effectiveLoad), ["Heavy band", "Heavy band"])
        XCTAssertEqual(session.item(id: pullApart)?.sets.map(\.targetLoad), ["Light band", "Light band"], "the plan stays")

        // Plain content is unchanged: the target is copied, nothing format 3 appears.
        let row = WorkoutItem(name: "Band Row", sets: [WorkoutSet(targetReps: "10"), WorkoutSet(targetReps: "10")])
        var plain = WorkoutContent(blocks: [WorkoutBlock(items: [row])])
        let set = row.sets[0].id
        plain.setLoad("Red band", setID: set)
        plain.applyToFollowingSets(from: set, inSession: true)
        XCTAssertEqual(plain.item(id: row.id)?.sets.map(\.targetLoad), ["Red band", "Red band"])
        XCTAssertEqual(plain.requiredVersion, 2)
    }

    // MARK: - Closed sets on older paths

    func testMarkAllDoneNeverLeavesAnOutcomeOnADoneSet() {
        var session = partsWorkout().resolved(PlanSelection(skipParts: [.strength]), programWeek: nil, plan: nil)
        XCTAssertTrue(session.allItems[0].sets.allSatisfy { $0.outcome == .skipped })
        session.markAllDone()
        let sets = session.allItems.flatMap(\.sets)
        XCTAssertTrue(sets.allSatisfy(\.isDone))
        XCTAssertTrue(sets.allSatisfy { $0.outcome == nil }, "done and skipped at once is never stored")
        XCTAssertEqual(session.partSummaries().map(\.outcome), [.completed, .completed])
    }

    func testTakingBackSetsReopensWhatWasSkippedLiveButKeepsTheChosenSkips() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
        var session = partsWorkout().resolved(PlanSelection(skipParts: [.strength]), programWeek: nil, plan: nil)
        let rower = session.allItems.first { $0.name == "Rower" }!.sets[0].id
        let zone2 = session.allItems.first { $0.phase?.kind == .zone2 }!.sets[0].id
        let easy = session.allItems.first { $0.phase?.kind == .easy }!.sets[0].id
        session.toggleSet(id: rower, at: at(5))
        session.stopSet(id: zone2, elapsedSeconds: 600, at: at(20))
        session.skipSet(id: easy, at: at(50))

        // Continued on another device after minute 30: only what happened since is taken back.
        let earlier = session.takingBackSets(doneAfter: at(30))
        XCTAssertEqual(earlier.set(id: rower)?.isDone, true)
        XCTAssertEqual(earlier.set(id: zone2)?.outcome, .stopped)
        XCTAssertEqual(earlier.set(id: easy)?.isClosed, false, "skipped after continuing: open again")
        XCTAssertNil(earlier.set(id: easy)?.doneAt)

        // Back to the plan: every tick, stop and skip of the workout goes – the part left out when it
        // was planned stays left out.
        let plan = session.takingBackSets(doneAfter: nil)
        XCTAssertEqual(plan.set(id: zone2)?.isClosed, false)
        XCTAssertEqual(plan.set(id: easy)?.isClosed, false)
        XCTAssertEqual(plan.set(id: rower)?.isDone, false)
        XCTAssertTrue(plan.allItems[0].sets.allSatisfy { $0.outcome == .skipped }, "the chosen skip has no time: it stays")
    }

    func testSwappingKeepsSkippedSetsWithTheExerciseThatWasSkipped() throws {
        var session = partsWorkout().sessionCopy()
        let squat = id(of: "Goblet Squat", in: session)
        let sets = session.item(id: squat)!.sets
        session.toggleSet(id: sets[0].id)
        session.skipOpenSets(in: .strength, at: Date())
        XCTAssertEqual(session.item(id: squat)?.sets[1].outcome, .skipped)
        // Nothing open is left: nothing to swap, and the skip is not undone.
        XCTAssertNil(session.swapRemaining(itemID: squat, with: WorkoutItem(name: "Leg Press", sets: [WorkoutSet(targetReps: "10")])))
        XCTAssertEqual(session.item(id: squat)?.sets[1].outcome, .skipped)
        XCTAssertNil(session.allItems.first { $0.name == "Leg Press" })
    }

    // MARK: - Blocks keep their part

    func testBlocksSplitOffABlockKeepTheirPartAndRole() throws {
        let workout = partsWorkout()

        // A live swap of straight sets after a done set: the replacement's block is still cardio.
        var swapped = workout.sessionCopy()
        let rower = id(of: "Rower", in: swapped)
        swapped.toggleSet(id: swapped.item(id: rower)!.sets[0].id)
        swapped.updateItem(id: rower) { $0.sets.append($0.makeNextSet()) }
        let airBike = WorkoutItem(name: "Air Bike", mode: .time, sets: [WorkoutSet(targetSeconds: 300)])
        let bike = try XCTUnwrap(swapped.swapRemaining(itemID: rower, with: airBike))
        let swappedBlock = try XCTUnwrap(swapped.blocks.first { $0.items.contains { $0.id == bike } })
        XCTAssertEqual(swappedBlock.slot, BlockSlot(part: .cardio))
        XCTAssertEqual(swapped.countingSets(of: .strength).count, workout.countingSets(of: .strength).count,
                       "the cardio exercise never turns into strength")

        // Ungroup, detach, leave a group, duplicate, insert after: the same part and role.
        var edited = workout
        edited.ungroup(blockID: block(containing: "Split Squat", in: edited).id)
        XCTAssertEqual(block(containing: "Cable Row", in: edited).slot, BlockSlot(part: .strength))
        edited = workout
        let cooldown = edited.allItems.first { $0.phase?.kind == .coolDown }!.id
        edited.detach(itemID: cooldown)
        XCTAssertEqual(edited.blocks.first { $0.items.contains { $0.id == cooldown } }?.slot, BlockSlot(part: .cardio, role: .coolDown))
        edited = workout
        let row = id(of: "Cable Row", in: edited)
        edited.moveItem(id: row, by: 1)
        XCTAssertEqual(block(containing: "Cable Row", in: edited).slot, BlockSlot(part: .strength))
        edited.duplicateItem(id: row)
        XCTAssertEqual(edited.blocks.filter { $0.items.contains { $0.name == "Cable Row" } }.map(\.slot),
                       [BlockSlot(part: .strength), BlockSlot(part: .strength)])
        edited = workout
        edited.insert(items: [exercise("Face Pull")], afterItem: id(of: "Band Pull-apart", in: edited))
        XCTAssertEqual(block(containing: "Face Pull", in: edited).slot, BlockSlot(part: .strength, role: .warmUp))
        // Appended at the end: the part of the block before it, as the main work.
        edited.append(items: [exercise("Farmer Carry")])
        XCTAssertEqual(block(containing: "Farmer Carry", in: edited).slot, BlockSlot(part: .cardio))

        // A workout without parts gets none: still format 2.
        let pair = ["Curl", "Dip"].map { WorkoutItem(name: $0, sets: [WorkoutSet(targetReps: "10")]) }
        var plain = WorkoutContent(blocks: [WorkoutBlock(style: .superset, items: pair)])
        plain.ungroup(blockID: plain.blocks[0].id)
        plain.append(items: [WorkoutItem(name: "Plank", mode: .time, sets: [WorkoutSet(targetSeconds: 30)])])
        plain.insert(items: [WorkoutItem(name: "Shrug", sets: [WorkoutSet(targetReps: "10")])], afterItem: plain.allItems[0].id)
        XCTAssertTrue(plain.blocks.allSatisfy { $0.part == nil && $0.role == nil })
        XCTAssertEqual(plain.requiredVersion, 2)
    }

    // MARK: - Progression

    func testAWorkoutWithPartsButNoPlanKeepsTheGeneralProgressionRules() throws {
        // Sessions of a workout with parts get an origin, but there is no plan to follow.
        let template = partsWorkout()
        let session = template.resolved(PlanSelection(), programWeek: nil, plan: nil)
        XCTAssertNotNil(session.origin)
        let squat = try XCTUnwrap(session.allItems.first { $0.name == "Goblet Squat" })
        XCTAssertNil(ProgressionContext.make(session: session, item: squat, template: template, plan: nil, last: nil))

        // A plan – the template's versions, the program's calendar or a stage – does get one.
        let planned = WorkoutContent(blocks: template.blocks, plan: TemplatePlan(variants: [
            PlanVariant(id: "w1", weeks: [1], slots: [BlockSlot(part: .strength)], blocks: [template.blocks[1]]),
        ]))
        let fromPlan = planned.resolved(PlanSelection(stage: 1), programWeek: nil, plan: nil)
        let planSquat = try XCTUnwrap(fromPlan.allItems.first { $0.name == "Goblet Squat" })
        XCTAssertNotNil(ProgressionContext.make(session: fromPlan, item: planSquat, template: planned, plan: nil, last: nil))
        XCTAssertNotNil(ProgressionContext.make(session: session, item: squat, template: template,
                                                plan: ProgramPlan(start: "2027-03-01", weekCount: 4), last: nil))
        XCTAssertNotNil(ProgressionContext.make(session: fromPlan, item: planSquat, template: nil, plan: nil, last: nil),
                        "the stage says it came from a plan when the template is gone")
    }

    // MARK: - Adapted parts

    func testTempoAsZoneTwoIsNotTakenForAnAlternative() {
        var template = partsWorkout()
        template.blocks[4].items[0].phase = CardioPhase(kind: .tempo)
        template.plan = TemplatePlan(variants: [
            PlanVariant(id: "short", alternative: "short", title: "Short version", slots: [BlockSlot(part: .strength)],
                        blocks: [WorkoutBlock(section: "STRENGTH", items: [exercise("Goblet Squat", sets: 1)], part: .strength)]),
        ])
        let session = template.resolved(PlanSelection(alternatives: ["short"], easyTempo: true), programWeek: nil, plan: nil)
        let summaries = session.partSummaries()
        XCTAssertEqual(summaries.first { $0.part == .strength }?.adaptation, "Short version")
        XCTAssertEqual(summaries.first { $0.part == .cardio }?.adaptation, "Tempo as Zone 2", "the short version left cardio alone")
        // Tempo as zone 2 alone still adapts the cardio part only.
        let tempoOnly = template.resolved(PlanSelection(easyTempo: true), programWeek: nil, plan: nil).partSummaries()
        XCTAssertEqual(tempoOnly.map(\.isAdapted), [false, true])
    }

    // MARK: - Fewer rounds or sets

    func testFewerRoundsOrSetsNeverDropASkippedSet() {
        // Rounds of an interval cut to 3 after its fourth hard phase was skipped: the skip stays.
        var block = WorkoutBlock(style: .interval, rounds: 4, restAfterRoundSeconds: 0,
                                 items: [phase(.hard, minutes: 4, sets: 4), phase(.activeRecovery, minutes: 3, sets: 3)],
                                 part: .cardio, roundRest: .betweenRounds)
        block.items[0].sets[3].outcome = .skipped
        block.matchRounds(to: 3)
        XCTAssertEqual(block.items[0].sets.count, 4)
        XCTAssertEqual(block.items[0].sets[3].outcome, .skipped)
        XCTAssertEqual(block.items[1].sets.count, 2, "the open recovery goes: one fewer than the rounds")

        // Fewer sets of an exercise: open ones go from the end, a skipped one stays.
        var content = WorkoutContent(blocks: [WorkoutBlock(items: [exercise("Goblet Squat", sets: 3)], part: .strength)])
        let squat = content.allItems[0].id
        let skipped = content.allItems[0].sets[2].id
        content.skipSet(id: skipped, at: Date())
        content.setSetCount(of: squat, to: 2)
        XCTAssertEqual(content.allItems[0].sets.map(\.id).last, skipped)
        XCTAssertEqual(content.allItems[0].sets.count, 2)
    }
}
