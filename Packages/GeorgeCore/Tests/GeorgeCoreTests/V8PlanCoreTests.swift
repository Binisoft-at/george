import XCTest
@testable import GeorgeCore

/// v8 Lane 0: plan behaviour – the program calendar, resolving a template for a week (versions,
/// alternatives, tempo as zone 2, skipped parts, origin), the default week, editing one version,
/// counting gym and cardio units, "last time" and progression in plan mode, and saving loads into a
/// plan template. Templates are built in Swift (neutral exercises, no loads from any real plan).
final class V8PlanCoreTests: XCTestCase {
    // MARK: - Fixtures

    private let strengthMain = BlockSlot(part: .strength)
    private let cardioMain = BlockSlot(part: .cardio)

    private func bike(_ kind: PhaseKind, minutes: Int, sets count: Int = 1) -> WorkoutItem {
        WorkoutItem(name: "Bike", kind: .cardio, mode: .time,
                    sets: (0..<count).map { _ in WorkoutSet(targetSeconds: minutes * 60) },
                    restSeconds: 0, phase: CardioPhase(kind: kind))
    }

    /// One block per steady phase: [(kind, minutes)].
    private func steady(_ phases: [(PhaseKind, Int)]) -> [WorkoutBlock] {
        phases.map { WorkoutBlock(section: "CARDIO", items: [bike($0.0, minutes: $0.1)], part: .cardio) }
    }

    /// 8 warm-up, `rounds` × `hard` minutes hard with 3 minutes active recovery between, 5 cool-down.
    private func intervals(rounds: Int, hard: Int) -> [WorkoutBlock] {
        [
            WorkoutBlock(section: "CARDIO", items: [bike(.warmUp, minutes: 8)], part: .cardio),
            WorkoutBlock(section: "CARDIO", style: .interval, rounds: rounds, restAfterRoundSeconds: 0,
                         items: [bike(.hard, minutes: hard, sets: rounds), bike(.activeRecovery, minutes: 3, sets: rounds - 1)],
                         part: .cardio, roundRest: .betweenRounds),
            WorkoutBlock(section: "CARDIO", items: [bike(.coolDown, minutes: 5)], part: .cardio),
        ]
    }

    /// The bike before lifting: an exercise (not a phase) in the strength warm-up.
    private func warmUpBlock() -> WorkoutBlock {
        WorkoutBlock(section: "WARM-UP",
                     items: [WorkoutItem(name: "Bike", kind: .cardio, mode: .time, sets: [WorkoutSet(targetSeconds: 300)], restSeconds: 0)],
                     part: .strength, role: .warmUp)
    }

    private func strength(sets: Int, reps: String, rir: String,
                          names: [String] = ["Goblet Squat", "Dumbbell Bench Press", "Cable Row"]) -> [WorkoutBlock] {
        names.map { name in
            WorkoutBlock(section: "STRENGTH",
                         items: [WorkoutItem(name: name, sets: (0..<sets).map { _ in WorkoutSet(targetReps: reps, targetRIR: rir) },
                                             restSeconds: 120)],
                         part: .strength)
        }
    }

    /// A 12-week template: strength week versions for weeks 1, 7 (deload) and 12 (test), the base
    /// for the other weeks; cardio by week (30 / 28 / 25 / 31 / 38 min); a "short" alternative whose
    /// strength differs in weeks 1 and 2 and an "easy" alternative for every week.
    private func template() -> WorkoutContent {
        WorkoutContent(
            blocks: [warmUpBlock()] + strength(sets: 3, reps: "8-10", rir: "2") + steady([(.warmUp, 5), (.zone2, 20), (.coolDown, 5)]),
            plan: TemplatePlan(variants: [
                PlanVariant(id: "w1", weeks: [1], slots: [strengthMain], blocks: strength(sets: 2, reps: "8", rir: "3-4")),
                PlanVariant(id: "w7", weeks: [7], slots: [strengthMain], blocks: strength(sets: 2, reps: "8", rir: "4")),
                PlanVariant(id: "w12", weeks: [12], slots: [strengthMain], blocks: strength(sets: 2, reps: "6", rir: "1-2")),
                PlanVariant(id: "w1-2", weeks: [1, 2], slots: [cardioMain], blocks: steady([(.warmUp, 5), (.zone2, 20), (.coolDown, 5)])),
                PlanVariant(id: "w3-6", weeks: [3, 4, 5, 6], slots: [cardioMain], blocks: intervals(rounds: 3, hard: 3)),
                PlanVariant(id: "w7/12", weeks: [7, 12], slots: [cardioMain], blocks: steady([(.warmUp, 5), (.zone2, 15), (.coolDown, 5)])),
                PlanVariant(id: "w8", weeks: [8], slots: [cardioMain], blocks: intervals(rounds: 3, hard: 4)),
                PlanVariant(id: "w9-11", title: "Interval benchmark", note: "Same bike and settings each time", weeks: [9, 10, 11],
                            slots: [cardioMain], blocks: intervals(rounds: 4, hard: 4)),
                PlanVariant(id: "short@w1", alternative: "short", title: "Short version", weeks: [1], slots: [strengthMain],
                            blocks: strength(sets: 1, reps: "8", rir: "3-4", names: ["Split Squat", "Dumbbell Bench Press", "Cable Row"])),
                PlanVariant(id: "short@w2", alternative: "short", title: "Short version", weeks: [2], slots: [strengthMain],
                            blocks: strength(sets: 2, reps: "8-10", rir: "2")),
                PlanVariant(id: "short", alternative: "short", title: "Short version", slots: [cardioMain],
                            blocks: steady([(.warmUp, 5), (.zone2, 10), (.coolDown, 5)])),
                PlanVariant(id: "easy", alternative: "easy", title: "Easy aerobic instead of intervals", slots: [cardioMain],
                            blocks: steady([(.warmUp, 5), (.zone2, 20), (.coolDown, 5)])),
            ])
        )
    }

    private func programPlan() -> ProgramPlan {
        ProgramPlan(
            key: "sample-block", start: "2027-03-01", weekCount: 12, end: "2027-05-25",
            specialWeeks: [PlanWeek(week: 7, kind: .deload, label: "Deload"), PlanWeek(week: 12, kind: .test, label: "Test week")],
            zones: [
                ZoneGuide(kind: .warmUp, rpe: IntensityRange(low: 1, high: 2)),
                ZoneGuide(kind: .zone2, zone: "Z2", rpe: IntensityRange(low: 3, high: 4)),
                ZoneGuide(kind: .tempo, zone: "Z3", rpe: IntensityRange(low: 5, high: 6)),
                ZoneGuide(kind: .hard, zone: "Z4", rpe: IntensityRange(low: 7, high: 8)),
                ZoneGuide(kind: .activeRecovery, rpe: IntensityRange(low: 1, high: 2)),
                ZoneGuide(kind: .coolDown, rpe: IntensityRange(low: 1, high: 2)),
            ]
        )
    }

    private func session(stage: Int?, programWeek: Int? = nil, alternatives: [String] = [], easyTempo: Bool = false,
                         skipParts: [WorkoutPart] = [], reason: String? = nil, from content: WorkoutContent? = nil) -> WorkoutContent {
        let selection = PlanSelection(stage: stage, alternatives: alternatives, easyTempo: easyTempo, skipParts: skipParts, reason: reason)
        return (content ?? template()).resolved(selection, programWeek: programWeek ?? stage, plan: programPlan())
    }

    private func blocks(_ content: WorkoutContent, part: WorkoutPart, role: BlockRole = .main) -> [WorkoutBlock] {
        content.blocks.indices.filter { content.part(ofBlock: $0) == part && (content.blocks[$0].role ?? .main) == role }
            .map { content.blocks[$0] }
    }

    private func setCounts(_ blocks: [WorkoutBlock]) -> [Int] {
        blocks.flatMap(\.items).map(\.sets.count)
    }

    private func phaseKinds(_ content: WorkoutContent) -> [PhaseKind] {
        content.phaseSteps(in: .cardio).map(\.kind)
    }

    /// Every strength main set done with these numbers.
    private func performStrength(_ content: inout WorkoutContent, reps: Int, weight: Double, rir: Int?, at date: Date = Date()) {
        for b in content.blocks.indices where content.part(ofBlock: b) == .strength && (content.blocks[b].role ?? .main) == .main {
            for i in content.blocks[b].items.indices {
                for s in content.blocks[b].items[i].sets.indices {
                    content.blocks[b].items[i].sets[s].reps = reps
                    content.blocks[b].items[i].sets[s].weight = weight
                    content.blocks[b].items[i].sets[s].rir = rir
                    content.blocks[b].items[i].sets[s].isDone = true
                    content.blocks[b].items[i].sets[s].doneAt = date
                }
            }
        }
    }

    private func item(named name: String, in content: WorkoutContent) -> WorkoutItem? {
        content.allItems.first { $0.name == name }
    }

    private func variant(_ id: String, in content: WorkoutContent) -> PlanVariant? {
        content.plan?.variants.first { $0.id == id }
    }

    // MARK: - Program plan

    func testProgramPlanCalendarAcrossDaylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Vienna"))
        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
        }
        // Clocks go forward in the night to Sunday 28 March 2027 and back on Sunday 31 October 2027.
        let spring = ProgramPlan(start: "2027-03-22", weekCount: 2, end: "2027-04-06")
        XCTAssertEqual(spring.position(on: at(2027, 3, 21, 23, 59), calendar: calendar), .before(days: 1))
        XCTAssertEqual(spring.position(on: at(2027, 3, 22, 0, 1), calendar: calendar), .week(1))
        XCTAssertEqual(spring.position(on: at(2027, 3, 28, 23, 30), calendar: calendar), .week(1))
        XCTAssertEqual(spring.position(on: at(2027, 3, 29, 0, 30), calendar: calendar), .week(2))
        XCTAssertEqual(spring.position(on: at(2027, 4, 4, 23, 59), calendar: calendar), .week(2))
        XCTAssertEqual(spring.position(on: at(2027, 4, 5, 8), calendar: calendar), .review(day: 1))
        XCTAssertEqual(spring.position(on: at(2027, 4, 6, 20), calendar: calendar), .review(day: 2))
        XCTAssertEqual(spring.position(on: at(2027, 4, 7, 8), calendar: calendar), .after)
        let week1 = try XCTUnwrap(spring.dates(ofWeek: 1, calendar: calendar))
        XCTAssertEqual(week1.start, at(2027, 3, 22, 0))
        XCTAssertEqual(week1.end, at(2027, 3, 29, 0))
        XCTAssertEqual(week1.duration, 7 * 86_400 - 3_600, "a week with the spring change is an hour short")

        let autumn = ProgramPlan(start: "2027-10-25", weekCount: 3)
        XCTAssertEqual(autumn.position(on: at(2027, 10, 31, 23, 30), calendar: calendar), .week(1))
        XCTAssertEqual(autumn.position(on: at(2027, 11, 1, 0, 10), calendar: calendar), .week(2))
        XCTAssertEqual(try XCTUnwrap(autumn.dates(ofWeek: 1, calendar: calendar)).duration, 7 * 86_400 + 3_600)
        XCTAssertEqual(autumn.position(on: at(2027, 11, 15, 9), calendar: calendar), .after, "no end: after the last week")

        // Weeks are 7-day blocks from the start, whatever weekday that is.
        let wednesday = ProgramPlan(start: "2027-03-03")
        XCTAssertEqual(wednesday.position(on: at(2027, 3, 9, 12), calendar: calendar), .week(1))
        XCTAssertEqual(wednesday.position(on: at(2027, 3, 10, 12), calendar: calendar), .week(2))
        XCTAssertEqual(wednesday.position(on: at(2028, 3, 1, 12), calendar: calendar), .week(53), "no week count: weeks go on")
        XCTAssertNil(ProgramPlan().position(on: Date(), calendar: calendar))
        XCTAssertNil(ProgramPlan(start: "2027-02-30").position(on: Date(), calendar: calendar))
        XCTAssertNil(ProgramPlan(start: "1 March").startDate(calendar: calendar))
    }

    func testProgramPlanWeeksStorageAndRemap() throws {
        let plan = programPlan()
        XCTAssertEqual(plan.kind(ofWeek: 7), .deload)
        XCTAssertEqual(plan.kind(ofWeek: 6), .normal)
        XCTAssertEqual(plan.label(ofWeek: 12), "Test week")
        XCTAssertNil(plan.label(ofWeek: 3))
        XCTAssertEqual(plan.title(ofWeek: 7), "Week 7 of 12 · Deload")
        XCTAssertEqual(plan.title(ofWeek: 12), "Week 12 of 12 · Test week")
        XCTAssertEqual(plan.title(ofWeek: 3), "Week 3 of 12")
        XCTAssertEqual(ProgramPlan(specialWeeks: [PlanWeek(week: 4, kind: .test)]).title(ofWeek: 4), "Week 4 · Test")
        XCTAssertEqual(plan.excludedFromProgression, [7, 12])
        XCTAssertEqual(plan.guide(for: .hard)?.rpe, IntensityRange(low: 7, high: 8))
        XCTAssertNil(plan.guide(for: .easy))

        let a = UUID(), b = UUID(), copyA = UUID()
        var keyed = plan
        keyed.templateKeys = ["A": a, "B": b]
        let data = try XCTUnwrap(keyed.encoded())
        XCTAssertEqual(ProgramPlan.decode(data), keyed)
        XCTAssertFalse(keyed.isNewerFormat)
        XCTAssertNil(ProgramPlan.decode(nil))
        XCTAssertNil(ProgramPlan.decode(Data()))
        XCTAssertNil(ProgramPlan.decode(Data("not json".utf8)))

        // Lenient: unknown kinds read as normal, a bad id costs only its key, a newer format is flagged.
        let json = #"{"version":2,"key":"k","weekCount":4,"specialWeeks":[{"week":3,"kind":"taper"}],"templateKeys":{"A":"\#(a.uuidString)","B":"nope"},"future":1}"#
        let newer = try XCTUnwrap(ProgramPlan.decode(Data(json.utf8)))
        XCTAssertTrue(newer.isNewerFormat)
        XCTAssertEqual(newer.kind(ofWeek: 3), .normal)
        XCTAssertEqual(newer.templateKeys, ["A": a])

        let copy = keyed.remapped(templates: [a: copyA])
        XCTAssertNil(copy.key, "the copy is a new program")
        XCTAssertEqual(copy.templateKeys, ["A": copyA], "keys of templates that weren't copied go")
        XCTAssertEqual(copy.zones, keyed.zones)
        XCTAssertEqual(copy.specialWeeks, keyed.specialWeeks)
    }

    // MARK: - Resolution

    func testResolutionPerStage() throws {
        let t = template()
        XCTAssertTrue(t.hasPlan)
        XCTAssertEqual(t.stageWeeks, Array(1...12))

        let w1 = session(stage: 1)
        XCTAssertEqual(setCounts(blocks(w1, part: .strength)), [2, 2, 2])
        XCTAssertEqual(blocks(w1, part: .strength).first?.items[0].sets[0].targetRIR, "3-4")
        XCTAssertEqual(w1.plannedSeconds(part: .cardio), 30 * 60)
        XCTAssertEqual(blocks(w1, part: .strength, role: .warmUp).count, 1, "the base warm-up stays in every week")

        let w5 = session(stage: 5)
        XCTAssertEqual(setCounts(blocks(w5, part: .strength)), [3, 3, 3], "weeks without a strength version use the base")
        XCTAssertEqual(w5.plannedSeconds(part: .cardio), 28 * 60)

        let w7 = session(stage: 7)
        XCTAssertEqual(setCounts(blocks(w7, part: .strength)), [2, 2, 2])
        XCTAssertEqual(blocks(w7, part: .strength).first?.items[0].sets[0].targetRIR, "4")
        XCTAssertNil(blocks(w7, part: .strength).first?.items[0].sets[0].targetRPE, "RIR is never RPE")
        XCTAssertEqual(w7.plannedSeconds(part: .cardio), 25 * 60)
        XCTAssertEqual(w7.origin?.weekKind, .deload)
        XCTAssertEqual(w7.origin?.weekLabel, "Deload")

        // A3: the 4 × 4 of week 9 is 38:00 everywhere.
        let w9 = session(stage: 9)
        XCTAssertEqual(w9.plannedSeconds(part: .cardio), 2280)
        let cardioOnly = WorkoutContent(blocks: blocks(w9, part: .cardio))
        XCTAssertEqual(cardioOnly.estimatedSeconds(), 2280)
        XCTAssertEqual(WorkoutPace.plannedSeconds(of: cardioOnly, defaultRest: 90), 2280)
        XCTAssertEqual(phaseKinds(w9), [.warmUp, .hard, .activeRecovery, .hard, .activeRecovery, .hard, .activeRecovery, .hard, .coolDown])
        XCTAssertEqual(w9.phaseSteps(in: .cardio).map(\.seconds), [480, 240, 180, 240, 180, 240, 180, 240, 300])
        XCTAssertEqual(t.estimatedSeconds(forWeek: 9), WorkoutContent(blocks: t.prescription(forWeek: 9)).estimatedSeconds())
        XCTAssertEqual(WorkoutContent(blocks: t.prescription(forWeek: 9)).plannedSeconds(part: .cardio), 2280)

        // The session: new ids, no plan, zone guides written in, origin of the week.
        XCTAssertNil(w9.plan)
        XCTAssertFalse(w9.hasPlan)
        XCTAssertEqual(w9.requiredVersion, 3)
        let templateIDs = Set(t.blocks.map(\.id) + (t.plan?.variants.flatMap { $0.blocks.map(\.id) } ?? []))
        XCTAssertTrue(Set(w9.blocks.map(\.id)).isDisjoint(with: templateIDs))
        let hard = try XCTUnwrap(w9.allItems.first { $0.phase?.kind == .hard }?.phase)
        XCTAssertEqual(hard.rpe, IntensityRange(low: 7, high: 8))
        XCTAssertEqual(hard.zone, "Z4")
        XCTAssertNil(t.plan?.variants.first { $0.id == "w9-11" }?.blocks[1].items[0].phase?.rpe, "the template keeps no guide")
        let origin = try XCTUnwrap(w9.origin)
        XCTAssertEqual(origin.programWeek, 9)
        XCTAssertEqual(origin.weekCount, 12)
        XCTAssertEqual(origin.weekKind, .normal)
        XCTAssertNil(origin.weekLabel)
        XCTAssertEqual(origin.versionNote, "Interval benchmark · Same bike and settings each time")
        XCTAssertEqual(origin.selection, PlanSelection(stage: 9))
        XCTAssertFalse(origin.isRepeat)
        XCTAssertFalse(origin.isAdjusted)
        XCTAssertEqual(WorkoutContent(blocks: origin.planned).structureSignature, w9.structureSignature)
        XCTAssertFalse(origin.planned.flatMap(\.items).flatMap(\.sets).contains { $0.isClosed || $0.hasActuals })

        // Without a stage: the base.
        XCTAssertEqual(setCounts(blocks(session(stage: nil), part: .strength)), [3, 3, 3])
    }

    func testPlainTemplateResolvesToAPlainSessionCopy() throws {
        let plain = WorkoutContent(blocks: [WorkoutBlock(items: [WorkoutItem(name: "Row", sets: [WorkoutSet(targetReps: "10", targetWeight: 20)])])])
        let resolved = plain.resolved(PlanSelection(), programWeek: nil, plan: nil)
        XCTAssertNil(resolved.origin)
        XCTAssertNil(resolved.plan)
        XCTAssertEqual(resolved.requiredVersion, 2)
        XCTAssertEqual(StoredContent.storedVersion(of: try resolved.encodedData()), 2)
        XCTAssertEqual(resolved.structureSignature, plain.sessionCopy().structureSignature)
        XCTAssertEqual(resolved.blocks[0].items[0].sets[0].targetWeight, 20)
        XCTAssertNotEqual(resolved.blocks[0].id, plain.blocks[0].id)
        XCTAssertEqual(plain.stageChoice(position: nil, plan: nil, lastStage: nil), StageChoice(selection: PlanSelection()))
        XCTAssertEqual(plain.editableVersions(weekCount: nil).map(\.key), [.base])
        XCTAssertTrue(plain.alternatives(forWeek: 3).isEmpty)
        XCTAssertEqual(plain.prescription(forWeek: 3), plain.blocks)
        XCTAssertFalse(plain.isUntouchedPlan, "no origin")
    }

    func testSlotReplacementKeepsOrder() {
        let warm = warmUpBlock()
        let main = strength(sets: 3, reps: "10", rir: "2", names: ["Goblet Squat"])
        let cardio = steady([(.zone2, 20)])
        func ids(_ blocks: [WorkoutBlock]) -> [UUID] { blocks.map(\.id) }
        let base = [warm] + main + cardio

        // In place of the first removed block.
        let newMain = strength(sets: 2, reps: "8", rir: "3", names: ["Split Squat", "Cable Row"])
        XCTAssertEqual(ids(WorkoutContent.replacing(strengthMain, with: newMain, in: base, parts: true)), ids([warm] + newMain + cardio))
        // A slot without blocks: a cool-down after the part's main work, before the next part.
        let coolDown = WorkoutBlock(items: [WorkoutItem(name: "Stretch", mode: .time, sets: [WorkoutSet(targetSeconds: 60)])],
                                    part: .strength, role: .coolDown)
        let cool = BlockSlot(part: .strength, role: .coolDown)
        XCTAssertEqual(ids(WorkoutContent.replacing(cool, with: [coolDown], in: base, parts: true)), ids([warm] + main + [coolDown] + cardio))
        // A warm-up goes before the main work of its part.
        let noWarmUp = main + cardio
        XCTAssertEqual(ids(WorkoutContent.replacing(BlockSlot(part: .strength, role: .warmUp), with: [warm], in: noWarmUp, parts: true)),
                       ids([warm] + main + cardio))
        // A part that isn't there yet: before a later part, else at the end.
        XCTAssertEqual(ids(WorkoutContent.replacing(strengthMain, with: main, in: cardio, parts: true)), ids(main + cardio))
        XCTAssertEqual(ids(WorkoutContent.replacing(cardioMain, with: cardio, in: [warm] + main, parts: true)), ids([warm] + main + cardio))
        // Empty replacement blocks remove the slot.
        XCTAssertEqual(ids(WorkoutContent.replacing(cardioMain, with: [], in: base, parts: true)), ids([warm] + main))
        // A block left without a part counts as strength in a workout with parts.
        var loose = main[0]
        loose.part = nil
        XCTAssertEqual(ids(WorkoutContent.replacing(strengthMain, with: newMain, in: [warm, loose] + cardio, parts: true)),
                       ids([warm] + newMain + cardio))

        // Through a template: week 2's version replaces the middle of three slots in place.
        let content = WorkoutContent(blocks: base, plan: TemplatePlan(variants: [
            PlanVariant(id: "w2", weeks: [2], slots: [strengthMain], blocks: newMain),
            PlanVariant(id: "w2c", weeks: [2], slots: [cool], blocks: [coolDown]),
        ]))
        XCTAssertEqual(ids(content.prescription(forWeek: 2)), ids([warm] + newMain + [coolDown] + cardio))
        XCTAssertEqual(ids(content.prescription(forWeek: 1)), ids(base))
    }

    func testAlternativesThatDifferByWeekAreOneEntry() {
        let t = template()
        let week1 = t.alternatives(forWeek: 1)
        XCTAssertEqual(week1.map(\.id), ["short", "easy"])
        XCTAssertEqual(week1[0].title, "Short version")
        XCTAssertEqual(week1[0].slots, [strengthMain, cardioMain])
        XCTAssertEqual(week1[1].title, "Easy aerobic instead of intervals")
        XCTAssertEqual(t.alternatives(forWeek: 2).map(\.id), ["short", "easy"])
        let week5 = t.alternatives(forWeek: 5)
        XCTAssertEqual(week5.map(\.id), ["short", "easy"])
        XCTAssertEqual(week5[0].slots, [cardioMain], "in week 5 the short version only shortens the cardio")
        XCTAssertEqual(t.alternatives(forWeek: nil).map(\.id), ["short", "easy"])

        let short1 = session(stage: 1, alternatives: ["short"])
        XCTAssertEqual(setCounts(blocks(short1, part: .strength)), [1, 1, 1])
        XCTAssertNotNil(item(named: "Split Squat", in: short1))
        XCTAssertEqual(short1.plannedSeconds(part: .cardio), 20 * 60)
        XCTAssertEqual(blocks(short1, part: .strength, role: .warmUp).count, 1)
        let short2 = session(stage: 2, alternatives: ["short"])
        XCTAssertEqual(setCounts(blocks(short2, part: .strength)), [2, 2, 2])
        XCTAssertNil(item(named: "Split Squat", in: short2))
        let short5 = session(stage: 5, alternatives: ["short"])
        XCTAssertEqual(setCounts(blocks(short5, part: .strength)), [3, 3, 3], "week 5 keeps its strength")
        XCTAssertEqual(short5.plannedSeconds(part: .cardio), 20 * 60)
        XCTAssertEqual(short5.origin?.alternativeTitles, ["Short version"])
        XCTAssertEqual(short5.origin?.isAdjusted, true)
        XCTAssertEqual(short5.origin?.isRepeat, false)

        // Alternatives apply in order: the later one wins its slots.
        let both = session(stage: 9, alternatives: ["short", "easy"])
        XCTAssertEqual(both.plannedSeconds(part: .cardio), 30 * 60)
        XCTAssertEqual(both.origin?.alternativeTitles, ["Short version", "Easy aerobic instead of intervals"])
    }

    func testTempoAsZoneTwoAndSkippedParts() throws {
        var t = template()
        // Week 3 with a tempo block that has its own guide.
        var tempo = steady([(.warmUp, 5), (.zone2, 20), (.tempo, 5), (.coolDown, 5)])
        tempo[2].items[0].phase = CardioPhase(kind: .tempo, zone: "Z3+", rpe: IntensityRange(low: 6, high: 6))
        t.plan?.variants.append(PlanVariant(id: "w3b", weeks: [3], slots: [cardioMain], blocks: tempo))
        t.plan?.variants.removeAll { $0.id == "w3-6" }

        let easy = session(stage: 3, easyTempo: true, from: t)
        XCTAssertEqual(phaseKinds(easy), [.warmUp, .zone2, .zone2, .coolDown])
        XCTAssertEqual(easy.plannedSeconds(part: .cardio), 35 * 60, "same durations")
        let former = try XCTUnwrap(blocks(easy, part: .cardio)[2].items[0].phase)
        XCTAssertEqual(former, CardioPhase(kind: .zone2, zone: "Z2", rpe: IntensityRange(low: 3, high: 4)), "own guide gone, zone 2 guide applied")
        XCTAssertEqual(easy.origin?.isAdjusted, true)
        XCTAssertEqual(session(stage: 3, from: t).phaseSteps(in: .cardio)[2].kind, .tempo)
        XCTAssertEqual(blocks(session(stage: 3, from: t), part: .cardio)[2].items[0].phase?.zone, "Z3+", "overrides win over the table")

        // "Strength only": every cardio set skipped, strength open; still untouched.
        let strengthOnly = session(stage: 5, skipParts: [.cardio])
        XCTAssertTrue(blocks(strengthOnly, part: .cardio).flatMap(\.items).flatMap(\.sets).allSatisfy { $0.outcome == .skipped && !$0.isDone })
        XCTAssertTrue(blocks(strengthOnly, part: .strength).flatMap(\.items).flatMap(\.sets).allSatisfy { !$0.isClosed })
        XCTAssertTrue(strengthOnly.isUntouchedPlan)
        XCTAssertEqual(strengthOnly.origin?.isAdjusted, true)
        XCTAssertEqual(strengthOnly.nextPendingSet().map { strengthOnly.part(ofBlock: $0.blockIndex) }, .strength)
        XCTAssertEqual(strengthOnly.partSummaries().map(\.outcome), [.notStarted, .skipped])
    }

    func testOriginKeepsTheCalendarWeekAsPlanned() throws {
        // Repeating week 8 in calendar week 9: the 3 × 4 runs, the 4 × 4 stays the plan.
        let repeat8 = session(stage: 8, programWeek: 9)
        let origin = try XCTUnwrap(repeat8.origin)
        XCTAssertEqual(repeat8.plannedSeconds(part: .cardio), 31 * 60)
        XCTAssertEqual(WorkoutContent(blocks: origin.planned).plannedSeconds(part: .cardio), 2280)
        XCTAssertEqual(origin.programWeek, 9)
        XCTAssertEqual(origin.selection.stage, 8)
        XCTAssertTrue(origin.isRepeat)
        XCTAssertTrue(origin.isAdjusted)
        XCTAssertNil(origin.versionNote, "week 8 has no titled version")
        // No calendar week: the stage is the plan.
        let noCalendar = template().resolved(PlanSelection(stage: 8), programWeek: nil, plan: nil)
        XCTAssertEqual(WorkoutContent(blocks: noCalendar.origin?.planned ?? []).plannedSeconds(part: .cardio), 31 * 60)
        XCTAssertNil(noCalendar.origin?.weekCount)
        XCTAssertNil(noCalendar.origin?.weekKind)
        XCTAssertEqual(noCalendar.origin?.isRepeat, false)
    }

    // MARK: - Default week

    func testStageChoice() {
        let t = template()
        let plan = programPlan()
        func choice(_ position: ProgramPosition?, last: Int?) -> StageChoice {
            t.stageChoice(position: position, plan: plan, lastStage: last)
        }
        let before = choice(.before(days: 3), last: nil)
        XCTAssertEqual(before.selection, PlanSelection(stage: 1))
        XCTAssertEqual(before.label, "W1")
        XCTAssertFalse(before.needsChoice)

        let during = choice(.week(4), last: 3)
        XCTAssertEqual(during.selection.stage, 4)
        XCTAssertEqual(during.calendarWeek, 4)
        XCTAssertFalse(during.isBehind)
        XCTAssertEqual(during.label, "W4")
        XCTAssertEqual(choice(.week(4), last: nil).selection.stage, 4)
        XCTAssertEqual(choice(.week(4), last: 6).selection.stage, 4, "ahead: the calendar week")

        let behind = choice(.week(8), last: 5)
        XCTAssertEqual(behind.selection.stage, 6, "the week after the last one done, not the calendar")
        XCTAssertTrue(behind.isBehind)
        XCTAssertTrue(behind.needsChoice)
        XCTAssertEqual(behind.lastStage, 5)
        XCTAssertEqual(behind.label, "W6 · calendar W8")
        XCTAssertEqual(choice(.week(9), last: 6).selection.stage, 8, "the deload in week 7 is not resumed")

        let deload = choice(.week(7), last: 4)
        XCTAssertEqual(deload.selection.stage, 7, "deload weeks follow the calendar")
        XCTAssertTrue(deload.isBehind)
        XCTAssertTrue(deload.needsChoice)
        XCTAssertEqual(deload.label, "W7 · Deload")
        XCTAssertEqual(choice(.week(12), last: 11).label, "W12 · Test")

        let review = choice(.review(day: 1), last: 10)
        XCTAssertEqual(review.selection.stage, 10, "repeat the last stage")
        XCTAssertTrue(review.needsChoice)
        XCTAssertEqual(review.label, "Review")
        XCTAssertEqual(choice(.review(day: 2), last: nil).selection.stage, 11, "the highest normal week")
        let after = choice(.after, last: 9)
        XCTAssertEqual(after.selection.stage, 9)
        XCTAssertTrue(after.needsChoice)
        XCTAssertEqual(after.label, "Plan ended")

        // No calendar (no start day): the week after the last one, capped; else the first.
        XCTAssertEqual(choice(nil, last: 3).selection.stage, 4)
        XCTAssertEqual(choice(nil, last: 12).selection.stage, 12)
        XCTAssertEqual(choice(nil, last: nil).selection.stage, 1)
        XCTAssertFalse(choice(nil, last: 3).needsChoice)
        // Without a program plan the template's own weeks count.
        XCTAssertEqual(t.stageChoice(position: nil, plan: nil, lastStage: 11).selection.stage, 12)
        XCTAssertEqual(t.stageChoice(position: nil, plan: nil, lastStage: nil).label, "W1")
    }

    // MARK: - Counting

    /// A5: three complete appointments count three gym and three cardio units.
    func testThreeFullSessionsCountThreeAndThree() {
        let a = WorkoutContent(blocks: [warmUpBlock()] + strength(sets: 3, reps: "10", rir: "2") + steady([(.warmUp, 5), (.zone2, 25), (.coolDown, 5)]))
        let b = WorkoutContent(blocks: [warmUpBlock()] + strength(sets: 3, reps: "8", rir: "2") + steady([(.warmUp, 5), (.zone2, 20), (.tempo, 5), (.coolDown, 5)]))
        var total = UnitCounts()
        for content in [a, b, template()] {
            var performed = content.resolved(PlanSelection(stage: 9), programWeek: 9, plan: programPlan())
            performed.markPerformed(parts: [.strength, .cardio], at: Date())
            XCTAssertTrue(performed.finishedCompletely())
            total += performed.units(sessionKind: .gym, isPerformed: true)
            let record = SessionRecord(id: UUID(), date: Date(), title: "W9", kind: .gym, durationSeconds: 5400, isCompleted: true, content: performed)
            XCTAssertEqual(record.units, UnitCounts(gym: 1, cardio: 1))
        }
        XCTAssertEqual(total, UnitCounts(gym: 3, cardio: 3))
        XCTAssertEqual(total.total, 6)
    }

    /// A6: gym without cardio is one gym unit; the warm-up bike never counts as cardio.
    func testGymOnlyCountsOneGym() {
        let base = session(stage: 5)
        // Strength done including the warm-up bike, cardio not started.
        var strengthDone = base
        for b in strengthDone.blocks.indices where strengthDone.part(ofBlock: b) == .strength {
            for item in strengthDone.blocks[b].items { strengthDone.setAllSets(of: item.id, done: true) }
        }
        XCTAssertEqual(strengthDone.units(sessionKind: .gym, isPerformed: true), UnitCounts(gym: 1, cardio: 0))
        XCTAssertEqual(strengthDone.partSummaries().map(\.outcome), [.completed, .notStarted])
        XCTAssertFalse(strengthDone.finishedCompletely())

        // Cardio skipped: still one gym unit, and finished as planned.
        var skipped = strengthDone
        skipped.skipOpenSets(in: .cardio, at: Date())
        XCTAssertEqual(skipped.units(sessionKind: .gym, isPerformed: true), UnitCounts(gym: 1, cardio: 0))
        XCTAssertEqual(skipped.partSummaries().map(\.outcome), [.completed, .skipped])
        XCTAssertTrue(skipped.finishedCompletely())

        // Cardio only.
        var cardioOnly = base
        cardioOnly.markPerformed(parts: [.cardio], at: Date())
        XCTAssertEqual(cardioOnly.units(sessionKind: .gym, isPerformed: true), UnitCounts(gym: 0, cardio: 1))
        XCTAssertTrue(cardioOnly.finishedCompletely())
        XCTAssertTrue(blocks(cardioOnly, part: .strength).flatMap(\.items).flatMap(\.sets).allSatisfy { $0.outcome == .skipped })

        // Only the warm-up bike: nothing counts.
        var warmUpOnly = base
        let warmUpItem = blocks(base, part: .strength, role: .warmUp)[0].items[0]
        warmUpOnly.setAllSets(of: warmUpItem.id, done: true)
        XCTAssertEqual(warmUpOnly.units(sessionKind: .gym, isPerformed: true), UnitCounts())
        XCTAssertEqual(warmUpOnly.partSummaries().map(\.outcome), [.notStarted, .notStarted])

        // Not performed: nothing; without parts: one unit of the kind, as before.
        XCTAssertEqual(strengthDone.units(sessionKind: .gym, isPerformed: false), UnitCounts())
        let legacy = WorkoutContent(blocks: [WorkoutBlock(items: [WorkoutItem(name: "Bike", mode: .time, sets: [WorkoutSet(targetSeconds: 600)])])])
        XCTAssertEqual(legacy.units(sessionKind: .cardio, isPerformed: true), UnitCounts(cardio: 1))
        XCTAssertEqual(legacy.units(sessionKind: .gym, isPerformed: true), UnitCounts(gym: 1))
        XCTAssertEqual(legacy.units(sessionKind: .yoga, isPerformed: true), UnitCounts(other: 1))
        XCTAssertTrue(legacy.partSummaries().isEmpty)
        XCTAssertEqual(WorkoutKind.band.unitCategory, .gym)
        XCTAssertEqual(WorkoutKind.hiit.unitCategory, .cardio)
        XCTAssertEqual(WorkoutKind("climbing").unitCategory, .other)
    }

    func testSkipStopAndPartialPhases() throws {
        var content = session(stage: 9)
        let steps = content.phaseSteps(in: .cardio)
        // Warm-up done, the first hard phase stopped after 2:10, End cardio skips the rest.
        content.toggleSet(id: steps[0].setID)
        content.stopSet(id: steps[1].setID, elapsedSeconds: 130, at: Date())
        content.skipOpenSets(in: .cardio, at: Date())
        let stopped = try XCTUnwrap(content.set(id: steps[1].setID))
        XCTAssertEqual(stopped.outcome, .stopped)
        XCTAssertEqual(stopped.seconds, 130)
        XCTAssertFalse(stopped.isDone)
        XCTAssertNotNil(stopped.doneAt)
        XCTAssertEqual(content.set(id: steps[2].setID)?.outcome, .skipped)
        let cardio = try XCTUnwrap(content.partSummaries().last)
        XCTAssertEqual(cardio.outcome, .partial, "a phase stopped after it ran counts")
        XCTAssertEqual(cardio.hardDone, 0)
        XCTAssertEqual(cardio.hardTotal, 4)
        XCTAssertEqual(cardio.doneSeconds, 480 + 130)
        XCTAssertEqual(cardio.plannedSeconds, 2280)
        XCTAssertEqual(cardio.countedTotal, 7)
        XCTAssertFalse(cardio.showsAsCompletedIntervals)
        XCTAssertEqual(content.units(sessionKind: .gym, isPerformed: true), UnitCounts(gym: 0, cardio: 1))
        // Skip and stop never touch a done set; skipping twice changes nothing.
        content.skipSet(id: steps[0].setID, at: Date())
        content.stopSet(id: steps[0].setID, elapsedSeconds: 5, at: Date())
        XCTAssertEqual(content.set(id: steps[0].setID)?.isDone, true)
        XCTAssertNil(content.set(id: steps[0].setID)?.outcome)

        // Ended before anything ran: skipped.
        var ended = session(stage: 9)
        let first = ended.phaseSteps(in: .cardio)[0].setID
        ended.stopSet(id: first, elapsedSeconds: 0, at: Date())
        ended.skipOpenSets(in: .cardio, at: Date())
        XCTAssertEqual(ended.partSummaries().last?.outcome, .skipped)

        // Every hard interval done as planned.
        var full = session(stage: 9)
        full.markPerformed(parts: [.strength, .cardio], at: Date())
        let done = try XCTUnwrap(full.partSummaries().last)
        XCTAssertEqual(done.outcome, .completed)
        XCTAssertTrue(done.showsAsCompletedIntervals)
        XCTAssertEqual(done.doneSeconds, 2280)
    }

    /// A8: an adapted session keeps the plan (Soll), the choice and what was done (Ist) apart.
    func testAdaptedSessionKeepsSollAndIst() throws {
        let t = template()
        let planned9 = session(stage: 9)
        let fresh = session(stage: 9, alternatives: ["easy"], reason: "busy week")
        var adapted = fresh
        let origin = try XCTUnwrap(adapted.origin)
        XCTAssertEqual(origin.selection.alternatives, ["easy"])
        XCTAssertEqual(origin.selection.reason, "busy week")
        XCTAssertEqual(origin.alternativeTitles, ["Easy aerobic instead of intervals"])
        let soll = WorkoutContent(blocks: origin.planned)
        XCTAssertEqual(soll.phaseSteps(in: .cardio).map(\.kind), phaseKinds(planned9))
        XCTAssertEqual(soll.plannedSeconds(part: .cardio), 2280)
        XCTAssertEqual(soll.cardioSummary(), "8 warm-up · 4 × 4 hard, 3 recovery between · 5 cool-down · 38 min")
        XCTAssertEqual(adapted.plannedSeconds(part: .cardio), 30 * 60)

        // Done: cardio counts, adapted, never as completed intervals.
        adapted.markPerformed(parts: [.strength, .cardio], at: Date())
        let summaries = adapted.partSummaries()
        XCTAssertEqual(summaries.map(\.part), [.strength, .cardio])
        let cardio = try XCTUnwrap(summaries.last)
        XCTAssertEqual(cardio.outcome, .completed)
        XCTAssertTrue(cardio.isAdapted)
        XCTAssertFalse(cardio.showsAsCompletedIntervals)
        XCTAssertEqual(cardio.adaptation, "Easy aerobic instead of intervals · busy week")
        XCTAssertEqual(cardio.plannedSummary, "8 warm-up · 4 × 4 hard, 3 recovery between · 5 cool-down · 38 min")
        XCTAssertNil(cardio.repeatedStage)
        XCTAssertFalse(summaries[0].isAdapted, "the strength part ran as planned")
        XCTAssertEqual(summaries[0].plannedSummary, "3 exercises · 9 sets · RIR 2")
        XCTAssertEqual(adapted.units(sessionKind: .gym, isPerformed: true), UnitCounts(gym: 1, cardio: 1))

        // Edited by hand before Start, or swapped live: the plan stays as it was.
        var edited = fresh
        let row = try XCTUnwrap(item(named: "Cable Row", in: edited))
        edited.removeSet(id: row.sets[0].id)
        edited.origin?.userEdited = true
        edited.origin?.editedParts = [.strength]
        edited.origin?.updateFlags()
        XCTAssertEqual(edited.origin?.planned, fresh.origin?.planned)
        XCTAssertEqual(edited.partSummaries().first?.isAdapted, true)
        XCTAssertEqual(edited.partSummaries().first?.adaptation, "Edited by hand · busy week")
        XCTAssertFalse(edited.isUntouchedPlan)
        var swapped = adapted
        let squat = try XCTUnwrap(item(named: "Goblet Squat", in: swapped))
        swapped.replaceExercise(itemID: squat.id, exerciseID: nil, name: "Leg Press", kind: .gym, mode: nil, muscles: [], equipment: nil, imageURL: nil)
        XCTAssertEqual(swapped.origin?.planned, adapted.origin?.planned)

        // The template changes later (a harder week 9): the performed session is untouched.
        let before = try adapted.encodedData()
        var copy9 = t.editingCopy(for: .week(9))
        let hardIndex = try XCTUnwrap(copy9.blocks.firstIndex { $0.items.contains { $0.phase?.kind == .hard } })
        for s in copy9.blocks[hardIndex].items[0].sets.indices { copy9.blocks[hardIndex].items[0].sets[s].targetSeconds = 300 }
        let changed = t.applyingEdit(copy9, for: .week(9))
        let again = changed.resolved(PlanSelection(stage: 9, alternatives: ["easy"]), programWeek: 9, plan: programPlan())
        XCTAssertEqual(WorkoutContent(blocks: again.origin?.planned ?? []).plannedSeconds(part: .cardio), 2280 + 4 * 60)
        XCTAssertNil(PlanResolution.refreshed(session: adapted, template: changed, programWeek: 9, plan: programPlan(), prefill: { _ in nil }))
        XCTAssertEqual(try adapted.encodedData(), before)
        XCTAssertEqual(WorkoutContent(blocks: adapted.origin?.planned ?? []).plannedSeconds(part: .cardio), 2280)
    }

    func testRepeatedStageIsNotAnAdaptation() throws {
        var repeat8 = session(stage: 8, programWeek: 9)
        repeat8.markPerformed(parts: [.strength, .cardio], at: Date())
        let summaries = repeat8.partSummaries()
        XCTAssertEqual(summaries.map(\.repeatedStage), [8, 8])
        XCTAssertEqual(summaries.map(\.isAdapted), [false, false])
        XCTAssertTrue(try XCTUnwrap(summaries.last).showsAsCompletedIntervals)
        XCTAssertEqual(PreviousPerformance.entries(in: repeat8).map(\.isAdapted).allSatisfy { !$0 }, true)
    }

    // MARK: - Editing one version

    func testEditableVersionsAndScopes() throws {
        let t = template()
        let versions = t.editableVersions(weekCount: 12)
        XCTAssertEqual(versions.map(\.key), [
            .base, .week(1), .week(2), .week(3), .week(7), .week(8), .week(9), .week(12),
            .alternative(id: "short", week: 1), .alternative(id: "short", week: 2), .alternative(id: "short", week: 3),
            .alternative(id: "easy", week: nil),
        ])
        XCTAssertEqual(versions.map(\.title), [
            "Base", "Week 1", "Week 2", "Weeks 3–6", "Week 7", "Week 8", "Weeks 9–11 · Interval benchmark", "Week 12",
            "Short version · week 1", "Short version · week 2", "Short version · weeks 3–12", "Easy aerobic instead of intervals",
        ])
        let scopes = Dictionary(uniqueKeysWithValues: versions.map { ($0.key, $0.scope) })
        XCTAssertEqual(scopes[.week(9)], "Strength warm-up: all weeks · Strength: weeks 2–6, 8–11 · Cardio: weeks 9–11")
        XCTAssertEqual(scopes[.week(7)], "Strength warm-up: all weeks · Strength: week 7 only · Cardio: weeks 7, 12")
        XCTAssertEqual(scopes[.base], "Strength warm-up: all weeks · Strength: weeks 2–6, 8–11 · Cardio: no week (older George only)")
        XCTAssertEqual(scopes[.alternative(id: "easy", week: nil)], "Strength warm-up: all weeks · Strength: weeks 2–6, 8–11 · Cardio: every week")
        XCTAssertEqual(scopes[.alternative(id: "short", week: 1)], "Strength warm-up: all weeks · Strength: week 1 only · Cardio: every week")

        // Every week has its own cardio and strength: the base is hidden.
        var covered = t
        covered.plan?.variants.append(PlanVariant(id: "w2-6", weeks: [2, 3, 4, 5, 6, 8, 9, 10, 11], slots: [strengthMain],
                                                  blocks: strength(sets: 3, reps: "8-10", rir: "2")))
        covered.blocks.removeFirst()
        XCTAssertFalse(covered.editableVersions(weekCount: 12).map(\.key).contains(.base))
        XCTAssertEqual(PlanResolution.weeksText([3, 1, 4, 9], only: true), "weeks 1, 3–4, 9")
        XCTAssertEqual(PlanResolution.weeksText([5], only: true), "week 5 only")
    }

    func testEditingCopyAndApplyingEditRouteToTheRightVersion() throws {
        let t = template()
        let w9 = try XCTUnwrap(variant("w9-11", in: t))
        var copy = t.editingCopy(for: .week(9))
        XCTAssertNil(copy.plan)
        XCTAssertNil(copy.origin)
        XCTAssertEqual(copy.blocks.map(\.id), [t.blocks[0].id] + t.blocks[1...3].map(\.id) + w9.blocks.map(\.id), "ids kept")

        // The hard phases (week 9's own) get longer, the warm-up bike (the base's) too, and a new
        // strength cool-down (a slot no version has) is added.
        let hard = try XCTUnwrap(copy.blocks.firstIndex { $0.items.contains { $0.phase?.kind == .hard } })
        for s in copy.blocks[hard].items[0].sets.indices { copy.blocks[hard].items[0].sets[s].targetSeconds = 300 }
        copy.blocks[0].items[0].sets[0].targetSeconds = 420
        let coolDown = WorkoutBlock(items: [WorkoutItem(name: "Stretch", mode: .time, sets: [WorkoutSet(targetSeconds: 60)])],
                                    part: .strength, role: .coolDown)
        copy.blocks.insert(coolDown, at: 4)
        let edited = t.applyingEdit(copy, for: .week(9))
        XCTAssertEqual(variant("w9-11", in: edited)?.blocks[1].items[0].sets.map(\.targetSeconds), [300, 300, 300, 300])
        XCTAssertEqual(variant("w8", in: edited), variant("w8", in: t), "other weeks unchanged")
        XCTAssertEqual(variant("w3-6", in: edited), variant("w3-6", in: t))
        XCTAssertEqual(edited.blocks[0].items[0].sets[0].targetSeconds, 420, "the base supplies the warm-up")
        XCTAssertEqual(edited.blocks.map(\.id), t.blocks[0...3].map(\.id) + [coolDown.id] + t.blocks[4...].map(\.id))
        XCTAssertEqual(Array(edited.blocks[5...]), Array(t.blocks[4...]), "the base cardio is untouched")
        XCTAssertEqual(edited.estimatedSeconds(forWeek: 10) - t.estimatedSeconds(forWeek: 10), 4 * 60 + 120 + (60 + 60))

        // Deload week: removing an exercise changes week 7 only.
        var deload = t.editingCopy(for: .week(7))
        let rowBlock = try XCTUnwrap(deload.blocks.firstIndex { $0.items.first?.name == "Cable Row" })
        deload.blocks.remove(at: rowBlock)
        let lighter = t.applyingEdit(deload, for: .week(7))
        XCTAssertEqual(variant("w7", in: lighter)?.blocks.count, 2)
        XCTAssertEqual(lighter.blocks, t.blocks)
        XCTAssertEqual(variant("w1", in: lighter), variant("w1", in: t))

        // An alternative offered every week.
        var easy = t.editingCopy(for: .alternative(id: "easy", week: nil))
        let zone2 = try XCTUnwrap(easy.blocks.firstIndex { $0.items.first?.phase?.kind == .zone2 })
        easy.blocks[zone2].items[0].sets[0].targetSeconds = 25 * 60
        let longerEasy = t.applyingEdit(easy, for: .alternative(id: "easy", week: nil))
        XCTAssertEqual(WorkoutContent(blocks: variant("easy", in: longerEasy)?.blocks ?? []).estimatedSeconds(), 35 * 60)
        XCTAssertEqual(longerEasy.blocks, t.blocks)

        // An alternative that differs by week: week 1's version only.
        var short1 = t.editingCopy(for: .alternative(id: "short", week: 1))
        XCTAssertNotNil(item(named: "Split Squat", in: short1))
        let split = try XCTUnwrap(item(named: "Split Squat", in: short1))
        short1.addSet(to: split.id)
        let shortEdited = t.applyingEdit(short1, for: .alternative(id: "short", week: 1))
        XCTAssertEqual(variant("short@w1", in: shortEdited)?.blocks[0].items[0].sets.count, 2)
        XCTAssertEqual(variant("short@w2", in: shortEdited), variant("short@w2", in: t))
        XCTAssertEqual(variant("short", in: shortEdited), variant("short", in: t))
        XCTAssertEqual(variant("w1", in: shortEdited), variant("w1", in: t))

        // The base.
        var base = t.editingCopy(for: .base)
        base.blocks.removeLast()
        let newBase = t.applyingEdit(base, for: .base)
        XCTAssertEqual(newBase.blocks.count, t.blocks.count - 1)
        XCTAssertEqual(newBase.plan, t.plan)
    }

    func testApplyToAllWeeks() throws {
        var t = template()
        // A light row in the warm-up too: another slot, so it keeps its name.
        t.blocks[0].items.append(WorkoutItem(name: "Cable Row", sets: [WorkoutSet(targetReps: "15")]))
        let old = try XCTUnwrap(t.editingCopy(for: .week(5)).blocks.first { $0.part == .strength && $0.role == nil && $0.items[0].name == "Cable Row" }?.items[0])
        var new = old
        new.name = "Seated Cable Row"
        new.exerciseID = "custom:seated-row"
        new.notes = "Elbows close"
        new.restSeconds = 90
        for s in new.sets.indices { new.sets[s].targetLoad = "Stack 7" }
        let result = t.applyingToAllVersions(from: old, to: new, fields: [.name, .notes, .rest, .bandLoad])
        let everyBlock = result.blocks + (result.plan?.variants.flatMap(\.blocks) ?? [])
        let renamed = everyBlock.flatMap(\.items).filter { $0.name == "Seated Cable Row" }
        XCTAssertEqual(renamed.count, 6, "base, weeks 1, 7, 12 and both short versions")
        XCTAssertTrue(renamed.allSatisfy { $0.notes == "Elbows close" && $0.restSeconds == 90 && $0.exerciseID == "custom:seated-row" })
        XCTAssertTrue(renamed.allSatisfy { $0.sets.allSatisfy { $0.targetLoad == "Stack 7" } })
        XCTAssertEqual(renamed.map(\.sets.count).sorted(), [1, 2, 2, 2, 2, 3], "sets stay as each week has them")
        XCTAssertEqual(result.blocks[0].items[1].name, "Cable Row", "the warm-up row is another slot")
        XCTAssertNil(everyBlock.flatMap(\.items).first { $0.name == "Goblet Squat" }?.notes)
        // Fields left out stay as they are.
        let onlyNotes = t.applyingToAllVersions(from: old, to: new, fields: [.notes])
        XCTAssertEqual(onlyNotes.allItems.filter { $0.notes == "Elbows close" }.map(\.name), ["Cable Row"])
    }

    // MARK: - Overview and lookups

    func testWeekOverviewAndLookups() throws {
        let t = template()
        let rows = t.weekOverview(plan: programPlan())
        XCTAssertEqual(rows.map(\.week), Array(1...12))
        let week9 = rows[8]
        XCTAssertEqual(week9.kind, .normal)
        XCTAssertEqual(week9.versionTitles, ["Interval benchmark"])
        XCTAssertEqual(week9.versionNotes, ["Same bike and settings each time"])
        XCTAssertEqual(week9.cardioSeconds, 2280)
        XCTAssertEqual(week9.cardioSummary, "8 warm-up · 4 × 4 hard, 3 recovery between · 5 cool-down · 38 min")
        XCTAssertEqual(week9.strengthLine, "3 exercises · 9 sets · RIR 2")
        XCTAssertEqual(week9.seconds, t.estimatedSeconds(forWeek: 9))
        XCTAssertNotNil(week9.dates)
        XCTAssertEqual(rows[6].kind, .deload)
        XCTAssertEqual(rows[6].label, "Deload")
        XCTAssertEqual(rows[6].strengthLine, "3 exercises · 6 sets · RIR 4")
        XCTAssertEqual(rows[0].strengthLine, "3 exercises · 6 sets · RIR 3–4")
        XCTAssertEqual(rows.map { $0.cardioSeconds / 60 }, [30, 30, 28, 28, 28, 28, 25, 31, 38, 38, 38, 25])
        XCTAssertTrue(t.weekOverview(plan: nil).count == 12, "the template's own weeks without a program plan")

        // Normal rep range: deload and test weeks left out, alternatives never count.
        XCTAssertEqual(t.normalRepRange(of: "name:goblet squat", excludingWeeks: [7, 12]), 8...10)
        XCTAssertEqual(t.normalRepRange(of: "name:goblet squat", excludingWeeks: []), 6...10)
        XCTAssertNil(t.normalRepRange(of: "name:split squat", excludingWeeks: []))
        XCTAssertNil(t.normalRepRange(of: "name:bike", excludingWeeks: []), "phases and timed sets have no reps")

        // Search names: the workout's own, then names only a version has.
        let names = t.searchableExerciseNames
        XCTAssertEqual(Array(names.prefix(t.allItems.count)), t.allItems.map(\.name))
        XCTAssertEqual(names.last, "Split Squat")
        XCTAssertEqual(names.filter { $0 == "Split Squat" }.count, 1)
        let plain = WorkoutContent(blocks: [WorkoutBlock(items: [WorkoutItem(name: "Row"), WorkoutItem(name: "Row")])])
        XCTAssertEqual(plain.searchableExerciseNames, ["Row", "Row"], "unchanged without a plan")

        // Prescription signature: per part, no ids, actuals or loads.
        let s = session(stage: 9)
        var other = session(stage: 9)
        XCTAssertEqual(s.prescriptionSignature(), other.prescriptionSignature())
        let squat = try XCTUnwrap(item(named: "Goblet Squat", in: other))
        other.updateSet(id: squat.sets[0].id) { $0.targetWeight = 40; $0.reps = 9; $0.isDone = true }
        XCTAssertEqual(s.prescriptionSignature(), other.prescriptionSignature(), "loads and actuals are not the plan")
        other.updateSet(id: squat.sets[0].id) { $0.targetReps = "6" }
        XCTAssertNotEqual(s.prescriptionSignature(part: .strength), other.prescriptionSignature(part: .strength))
        XCTAssertEqual(s.prescriptionSignature(part: .cardio), other.prescriptionSignature(part: .cardio))
        XCTAssertEqual(s.prescriptionSignature(part: .cardio).count, 3)
        XCTAssertEqual(s.prescriptionSignature().count, s.blocks.count)
    }

    // MARK: - Refreshing planned sessions

    func testRefreshedRebuildsOnlyUntouchedSessions() throws {
        let t = template()
        var planned = session(stage: 5)
        let firstPlannedDay = Date(timeIntervalSince1970: 1_800_000_000)
        planned.origin?.originalDate = firstPlannedDay
        XCTAssertTrue(planned.isUntouchedPlan)
        var asked: [WorkoutItem] = []
        let prefill: (WorkoutItem) -> [WorkoutSet]? = { item in
            asked.append(item)
            return item.name == "Goblet Squat" ? [WorkoutSet(reps: 8, weight: 40, isDone: true)] : nil
        }
        let refreshed = try XCTUnwrap(PlanResolution.refreshed(session: planned, template: t, programWeek: nil, plan: programPlan(), prefill: prefill))
        XCTAssertEqual(refreshed.origin?.selection, PlanSelection(stage: 5))
        XCTAssertEqual(refreshed.origin?.programWeek, 5, "the calendar week stays")
        XCTAssertEqual(refreshed.origin?.originalDate, firstPlannedDay)
        XCTAssertEqual(item(named: "Goblet Squat", in: refreshed)?.sets.map(\.targetWeight), [40, 40, 40], "prefill again")
        XCTAssertNil(item(named: "Cable Row", in: refreshed)?.sets[0].targetWeight)
        XCTAssertFalse(asked.isEmpty)
        XCTAssertTrue(asked.allSatisfy(\.isExerciseItem), "phases are never prefilled")
        XCTAssertTrue(Set(refreshed.blocks.map(\.id)).isDisjoint(with: planned.blocks.map(\.id)))

        // A new selection (another week, an alternative).
        let week9 = try XCTUnwrap(PlanResolution.refreshed(session: planned, template: t, selection: PlanSelection(stage: 9),
                                                         programWeek: 5, plan: programPlan(), prefill: { _ in nil }))
        XCTAssertEqual(week9.plannedSeconds(part: .cardio), 2280)
        XCTAssertEqual(week9.origin?.isRepeat, true)

        // Touched: a set ticked, a number typed, edited by hand – only with force.
        var ticked = planned
        ticked.toggleSet(id: planned.blocks[1].items[0].sets[0].id)
        XCTAssertFalse(ticked.isUntouchedPlan)
        XCTAssertNil(PlanResolution.refreshed(session: ticked, template: t, programWeek: 5, plan: programPlan(), prefill: { _ in nil }))
        XCTAssertNotNil(PlanResolution.refreshed(session: ticked, template: t, programWeek: 5, plan: programPlan(), force: true, prefill: { _ in nil }))
        var typed = planned
        typed.updateSet(id: planned.blocks[1].items[0].sets[0].id) { $0.rpe = 8 }
        XCTAssertFalse(typed.isUntouchedPlan)
        var handEdited = planned
        handEdited.origin?.userEdited = true
        XCTAssertFalse(handEdited.isUntouchedPlan)
        let forced = try XCTUnwrap(PlanResolution.refreshed(session: handEdited, template: t, programWeek: 5, plan: programPlan(), force: true, prefill: { _ in nil }))
        XCTAssertNil(forced.origin?.userEdited, "a forced rebuild replaces the hand edits")
        var skippedByHand = session(stage: 5, skipParts: [.cardio])
        XCTAssertTrue(skippedByHand.isUntouchedPlan)
        skippedByHand.skipSet(id: skippedByHand.blocks[1].items[0].sets[0].id, at: Date())
        XCTAssertFalse(skippedByHand.isUntouchedPlan)
        XCTAssertFalse(WorkoutContent(blocks: planned.blocks).isUntouchedPlan, "no origin")
    }

    // MARK: - Last time and progression

    func testPreviousPerformanceSkipsDeloadTestAndPhases() throws {
        var w6 = session(stage: 6)
        performStrength(&w6, reps: 9, weight: 40, rir: 2)
        w6.markPerformed(parts: [.strength, .cardio], at: Date())
        let entries = PreviousPerformance.entries(in: w6)
        XCTAssertEqual(entries.map(\.exerciseKey), ["name:bike", "name:goblet squat", "name:dumbbell bench press", "name:cable row"])
        let bike = try XCTUnwrap(entries.first)
        XCTAssertEqual(bike.sets.map(\.targetSeconds), [300], "the warm-up exercise, never the cardio phases")
        XCTAssertEqual(entries[1].stage, 6)
        XCTAssertEqual(entries[1].weekKind, .normal)
        XCTAssertFalse(entries[1].isAdapted)
        XCTAssertEqual(entries[1].sets.compactMap(\.weight), [40, 40, 40])

        var w7 = session(stage: 7)
        performStrength(&w7, reps: 8, weight: 35, rir: 4)
        XCTAssertTrue(PreviousPerformance.entries(in: w7).isEmpty, "nothing from a deload week")
        var w12 = session(stage: 12)
        performStrength(&w12, reps: 6, weight: 45, rir: 1)
        XCTAssertTrue(PreviousPerformance.entries(in: w12).isEmpty, "nothing from a test week")

        // Short version: its strength is adapted; easy cardio leaves the strength as planned.
        var short = session(stage: 1, alternatives: ["short"])
        performStrength(&short, reps: 8, weight: 40, rir: 3)
        XCTAssertTrue(PreviousPerformance.entries(in: short).filter { $0.exerciseKey != "name:bike" }.allSatisfy(\.isAdapted))
        var easy = session(stage: 9, alternatives: ["easy"])
        performStrength(&easy, reps: 8, weight: 40, rir: 3)
        XCTAssertTrue(PreviousPerformance.entries(in: easy).allSatisfy { !$0.isAdapted })

        // Sessions without a plan: as the history always picked it (first item with a done set).
        var legacy = WorkoutContent(blocks: [WorkoutBlock(items: [
            WorkoutItem(name: "Row", sets: [WorkoutSet(targetReps: "10")]),
            WorkoutItem(name: "Row", sets: [WorkoutSet(targetReps: "10", reps: 10, weight: 30, isDone: true)]),
        ])])
        XCTAssertEqual(PreviousPerformance.entries(in: legacy).map { $0.sets[0].weight }, [30])
        legacy.blocks[0].items[0].sets[0].isDone = true
        XCTAssertEqual(PreviousPerformance.entries(in: legacy).count, 1)
        XCTAssertNil(PreviousPerformance.entries(in: legacy)[0].stage)
    }

    func testProgressionFollowsThePlan() throws {
        let t = template()
        let plan = programPlan()
        func lastEntry(stage: Int, reps: Int, rir: Int?, alternatives: [String] = []) throws -> PreviousPerformance.Entry {
            var performed = session(stage: stage, alternatives: alternatives)
            performStrength(&performed, reps: reps, weight: 40, rir: rir)
            return try XCTUnwrap(PreviousPerformance.entries(in: performed).first { $0.exerciseKey == "name:goblet squat" })
        }
        func suggestion(upcoming stage: Int, last: PreviousPerformance.Entry?, alternatives: [String] = []) throws -> ProgressionSuggestion? {
            let upcoming = session(stage: stage, alternatives: alternatives)
            let squat = try XCTUnwrap(item(named: "Goblet Squat", in: upcoming))
            let context = try XCTUnwrap(ProgressionContext.make(session: upcoming, item: squat, template: t, plan: plan, last: last))
            XCTAssertEqual(context.repRange, 8...10)
            return ProgressionAdvisor.suggest(lastSets: last?.sets, mode: .reps, plan: squat.sets.first, incrementKg: 2.5,
                                              intensity: .normal, loadStatus: nil, context: context)
        }

        // Week 1 at 3 RIR with 8 reps: keep – the general rule would add weight for 3 reps left.
        let week1 = try lastEntry(stage: 1, reps: 8, rir: 3)
        let afterWeek1 = try XCTUnwrap(suggestion(upcoming: 2, last: week1))
        XCTAssertEqual(afterWeek1.kind, .keep)
        XCTAssertEqual(afterWeek1.weightKg, 40)
        XCTAssertEqual(afterWeek1.reps, 8)
        XCTAssertEqual(afterWeek1.reason, "Same load – aim for 8–10 reps")
        let general = ProgressionAdvisor.suggest(lastSets: week1.sets, mode: .reps, plan: nil, incrementKg: 2.5, intensity: .normal, loadStatus: nil)
        XCTAssertEqual(general?.kind, .addWeight, "legacy sessions keep today's rules")

        // Week 4: every set at the top of the normal range at the planned RIR → the next small step.
        let week4 = try lastEntry(stage: 4, reps: 10, rir: 2)
        let afterWeek4 = try XCTUnwrap(suggestion(upcoming: 5, last: week4))
        XCTAssertEqual(afterWeek4.kind, .addWeight)
        XCTAssertEqual(afterWeek4.weightKg, 42.5)
        XCTAssertEqual(afterWeek4.reps, 8)
        XCTAssertEqual(afterWeek4.reason, "Every set reached 10 reps at the planned effort (week 4) – the plan allows the next small step")
        // Harder than planned (RIR 1 for a target of 2): not yet.
        XCTAssertEqual(try suggestion(upcoming: 5, last: try lastEntry(stage: 4, reps: 10, rir: 1))?.kind, .keep)
        // Easier than planned: keep, aim for the top.
        let easier = try XCTUnwrap(suggestion(upcoming: 5, last: try lastEntry(stage: 4, reps: 9, rir: 4)))
        XCTAssertEqual(easier.kind, .keep)
        XCTAssertEqual(easier.reason, "Felt easier than planned – same load, aim for the top")
        XCTAssertEqual(easier.reps, 10)
        // Missed at full effort: lighter.
        XCTAssertEqual(try suggestion(upcoming: 5, last: try lastEntry(stage: 4, reps: 6, rir: 0))?.kind, .lighten)
        // The day still matters: low energy holds.
        let upcoming = session(stage: 5)
        let squat = try XCTUnwrap(item(named: "Goblet Squat", in: upcoming))
        let context = ProgressionContext.make(session: upcoming, item: squat, template: t, plan: plan, last: week4)
        XCTAssertEqual(ProgressionAdvisor.suggest(lastSets: week4.sets, mode: .reps, plan: squat.sets[0], incrementKg: 2.5,
                                                  intensity: .calm, loadStatus: nil, context: context)?.kind, .keep)

        // Deload and test weeks: no suggestion. An adapted upcoming part: none either.
        XCTAssertNil(try suggestion(upcoming: 7, last: week4))
        XCTAssertNil(try suggestion(upcoming: 12, last: week4))
        XCTAssertNil(try suggestion(upcoming: 2, last: week4, alternatives: ["short"]))
        XCTAssertNotNil(try suggestion(upcoming: 9, last: week4, alternatives: ["easy"]), "the cardio alternative leaves strength alone")
        // Last time adapted: never the step up.
        let adaptedTop = try lastEntry(stage: 2, reps: 10, rir: 2, alternatives: ["short"])
        XCTAssertTrue(adaptedTop.isAdapted)
        XCTAssertEqual(try suggestion(upcoming: 3, last: adaptedTop)?.kind, .keep)

        // Week 8 after the week 7 deload is judged against week 6.
        var w6 = session(stage: 6)
        performStrength(&w6, reps: 10, weight: 40, rir: 2)
        var w7 = session(stage: 7)
        performStrength(&w7, reps: 8, weight: 35, rir: 4)
        let history = [w7, w6].flatMap { PreviousPerformance.entries(in: $0) }
        let last = try XCTUnwrap(history.first { $0.exerciseKey == "name:goblet squat" })
        XCTAssertEqual(last.stage, 6)
        let afterDeload = try XCTUnwrap(suggestion(upcoming: 8, last: last))
        XCTAssertEqual(afterDeload.kind, .addWeight)
        XCTAssertTrue(afterDeload.reason.contains("(week 6)"))

        // Sessions without a plan get no context and keep today's rules.
        XCTAssertNil(ProgressionContext.make(session: WorkoutContent(blocks: upcoming.blocks), item: squat, template: t, plan: plan, last: week4))
        let legacy = ProgressionAdvisor.suggest(lastSets: week4.sets, mode: .reps, plan: nil, incrementKg: 2.5, intensity: .normal, loadStatus: nil)
        XCTAssertEqual(legacy, ProgressionAdvisor.suggest(lastSets: week4.sets, mode: .reps, plan: nil, incrementKg: 2.5,
                                                          intensity: .normal, loadStatus: nil, context: nil))
    }

    // MARK: - Updating a plan template

    func testTemplateUpdateWritesLoadsIntoEveryVersion() throws {
        let t = template()
        XCTAssertEqual(WorkoutContent.templateUpdateModes(template: t), [.loads])
        let plainTemplate = WorkoutContent(blocks: strength(sets: 3, reps: "10", rir: "2"))
        XCTAssertEqual(WorkoutContent.templateUpdateModes(template: plainTemplate), [.loads, .everything])

        var performed = session(stage: 5)
        performStrength(&performed, reps: 10, weight: 45, rir: 2)
        performed.markPerformed(parts: [.strength, .cardio], at: Date())
        let updated = performed.asTemplate(mode: .loads, base: t, skippingWeeks: [7, 12])
        func squatWeights(_ blocks: [WorkoutBlock]) -> [Double?] {
            blocks.flatMap(\.items).filter { $0.name == "Goblet Squat" }.flatMap(\.sets).map(\.targetWeight)
        }
        XCTAssertEqual(squatWeights(updated.blocks), [45, 45, 45])
        XCTAssertEqual(squatWeights(variant("w1", in: updated)?.blocks ?? []), [45, 45])
        XCTAssertEqual(squatWeights(variant("short@w2", in: updated)?.blocks ?? []), [45, 45])
        XCTAssertEqual(squatWeights(variant("w7", in: updated)?.blocks ?? []), [nil, nil], "the deload keeps its own")
        XCTAssertEqual(squatWeights(variant("w12", in: updated)?.blocks ?? []), [nil, nil], "the test week keeps its own")
        XCTAssertEqual(variant("w9-11", in: updated), variant("w9-11", in: t), "cardio phases take no loads")
        XCTAssertEqual(updated.plan?.variants.map(\.id), t.plan?.variants.map(\.id))
        XCTAssertEqual(updated.blocks.map(\.id), t.blocks.map(\.id), "ids and structure kept")
        // "Save all changes" never flattens a plan: it takes loads only.
        XCTAssertEqual(performed.asTemplate(mode: .everything, base: t, skippingWeeks: [7, 12]), updated)
        XCTAssertFalse(performed.changesTemplateStructure(t))
        // The lines cover every version, each once.
        let lines = performed.templateChanges(into: t, mode: .loads, skippingWeeks: [7, 12])
        XCTAssertEqual(lines.filter { $0.hasPrefix("Goblet Squat") }, ["Goblet Squat now 45 kg"])
        XCTAssertEqual(Set(lines).count, lines.count)

        // Save as template: the session's origin stays with the session.
        XCTAssertNotNil(performed.origin)
        XCTAssertNil(performed.asTemplate().origin)
        XCTAssertNil(performed.asTemplate(mode: .everything, base: nil).origin)
        XCTAssertNil(performed.asTemplate().plan)
        // Plain templates: as before.
        var plainSession = plainTemplate.sessionCopy()
        plainSession.markPerformed(parts: [], at: Date())
        XCTAssertEqual(plainSession.asTemplate(mode: .everything, base: plainTemplate).blocks.count, plainTemplate.blocks.count)
    }
}
