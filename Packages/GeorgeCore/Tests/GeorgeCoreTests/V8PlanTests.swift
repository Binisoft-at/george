import XCTest
@testable import GeorgeCore

/// v8 planning screens: the week overview of a 12-week plan, alternatives per week, the default week
/// when behind or in the review days, moving a planned session, making it again for another choice,
/// Do again, what a hand edit of a planned session records, and the wording of the week header, list
/// lines and unit counts. Templates are built in Swift with neutral exercises and no loads from any
/// real plan.
final class V8PlanTests: XCTestCase {
    // MARK: - Fixtures

    private let strengthMain = BlockSlot(part: .strength)
    private let cardioMain = BlockSlot(part: .cardio)

    /// Gregorian, UTC, English month and weekday names.
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func bike(_ kind: PhaseKind, minutes: Int, sets count: Int = 1) -> WorkoutItem {
        WorkoutItem(name: "Bike", kind: .cardio, mode: .time, sets: (0..<count).map { _ in WorkoutSet(targetSeconds: minutes * 60) },
                    restSeconds: 0, phase: CardioPhase(kind: kind))
    }

    private func steady(_ phases: [(PhaseKind, Int)]) -> [WorkoutBlock] {
        phases.map { WorkoutBlock(section: "CARDIO", items: [bike($0.0, minutes: $0.1)], part: .cardio) }
    }

    /// 8 warm-up, 4 × 4 hard with 3 minutes active recovery between, 5 cool-down: 38 minutes.
    private func fourByFour() -> [WorkoutBlock] {
        [
            WorkoutBlock(section: "CARDIO", items: [bike(.warmUp, minutes: 8)], part: .cardio),
            WorkoutBlock(section: "CARDIO", style: .interval, rounds: 4, restAfterRoundSeconds: 0,
                         items: [bike(.hard, minutes: 4, sets: 4), bike(.activeRecovery, minutes: 3, sets: 3)],
                         part: .cardio, roundRest: .betweenRounds),
            WorkoutBlock(section: "CARDIO", items: [bike(.coolDown, minutes: 5)], part: .cardio),
        ]
    }

    private func strength(sets: Int, reps: String, rir: String, part: WorkoutPart? = .strength,
                          names: [String] = ["Hack Squat", "Dumbbell Bench Press", "Cable Row"]) -> [WorkoutBlock] {
        names.map { name in
            WorkoutBlock(section: "STRENGTH",
                         items: [WorkoutItem(name: name, sets: (0..<sets).map { _ in WorkoutSet(targetReps: reps, targetRIR: rir) },
                                             restSeconds: 120)],
                         part: part)
        }
    }

    /// The bike before lifting: an exercise in the strength warm-up, never cardio.
    private func warmUp() -> WorkoutBlock {
        WorkoutBlock(section: "WARM-UP",
                     items: [WorkoutItem(name: "Bike", kind: .cardio, mode: .time, sets: [WorkoutSet(targetSeconds: 300)], restSeconds: 0)],
                     part: .strength, role: .warmUp)
    }

    /// Strength and cardio over 12 weeks: strength versions in weeks 1, 7 (deload) and 12 (test);
    /// cardio 30 min (base), tempo 25 in weeks 3–6, easy 25 in weeks 7 and 12, a 4 × 4 benchmark
    /// in weeks 9–11; a "short" version (strength by week in weeks 1–2, short cardio every week) and
    /// an "easy" alternative offered in weeks 9–11 only.
    private func template() -> WorkoutContent {
        WorkoutContent(
            blocks: [warmUp()] + strength(sets: 3, reps: "8-10", rir: "2") + steady([(.warmUp, 5), (.zone2, 20), (.coolDown, 5)]),
            plan: TemplatePlan(variants: [
                PlanVariant(id: "w1", weeks: [1], slots: [strengthMain], blocks: strength(sets: 2, reps: "8", rir: "3-4")),
                PlanVariant(id: "w7", weeks: [7], slots: [strengthMain], blocks: strength(sets: 2, reps: "8", rir: "4")),
                PlanVariant(id: "w12", weeks: [12], slots: [strengthMain], blocks: strength(sets: 2, reps: "6", rir: "1-2")),
                PlanVariant(id: "w3-6", weeks: [3, 4, 5, 6], slots: [cardioMain], blocks: steady([(.warmUp, 5), (.tempo, 15), (.coolDown, 5)])),
                PlanVariant(id: "w7/12", weeks: [7, 12], slots: [cardioMain], blocks: steady([(.warmUp, 5), (.zone2, 15), (.coolDown, 5)])),
                PlanVariant(id: "w9-11", title: "Interval benchmark", weeks: [9, 10, 11], slots: [cardioMain], blocks: fourByFour()),
                PlanVariant(id: "short@w1", alternative: "short", title: "Short version", weeks: [1], slots: [strengthMain],
                            blocks: strength(sets: 1, reps: "8", rir: "3-4")),
                PlanVariant(id: "short@w2", alternative: "short", title: "Short version", weeks: [2], slots: [strengthMain],
                            blocks: strength(sets: 2, reps: "8-10", rir: "2")),
                PlanVariant(id: "short", alternative: "short", title: "Short version", slots: [cardioMain],
                            blocks: steady([(.warmUp, 5), (.zone2, 10), (.coolDown, 5)])),
                PlanVariant(id: "easy@w9-11", alternative: "easy", title: "Easy aerobic instead of intervals", weeks: [9, 10, 11],
                            slots: [cardioMain], blocks: steady([(.warmUp, 5), (.zone2, 20), (.coolDown, 5)])),
            ])
        )
    }

    /// A strength workout without parts that changes in week 1 only.
    private func plainPlanTemplate() -> WorkoutContent {
        WorkoutContent(
            blocks: strength(sets: 3, reps: "10", rir: "2", part: nil, names: ["Leg Press", "Lat Pulldown"]),
            plan: TemplatePlan(variants: [
                PlanVariant(id: "w1", weeks: [1], slots: [BlockSlot(part: nil)],
                            blocks: strength(sets: 2, reps: "10", rir: "3", part: nil, names: ["Leg Press", "Lat Pulldown"])),
            ])
        )
    }

    /// 12 weeks from a Tuesday (week 9 = 25–31 Jan), week 7 deload, week 12 a test week, two review days.
    private func plan() -> ProgramPlan {
        ProgramPlan(
            key: "sample-block", start: "2027-11-30", weekCount: 12, end: "2028-02-23",
            specialWeeks: [PlanWeek(week: 7, kind: .deload), PlanWeek(week: 12, kind: .test, label: "Test week")],
            zones: [
                ZoneGuide(kind: .zone2, zone: "Z2", rpe: IntensityRange(low: 3, high: 4)),
                ZoneGuide(kind: .tempo, zone: "Z3", rpe: IntensityRange(low: 5, high: 6)),
                ZoneGuide(kind: .hard, zone: "Z4", rpe: IntensityRange(low: 7, high: 8)),
            ]
        )
    }

    private func session(_ content: WorkoutContent? = nil, stage: Int?, programWeek: Int?, alternatives: [String] = [],
                         skipParts: [WorkoutPart] = [], reason: String? = nil) -> WorkoutContent {
        (content ?? template()).resolved(PlanSelection(stage: stage, alternatives: alternatives, skipParts: skipParts, reason: reason),
                                         programWeek: programWeek, plan: plan())
    }

    /// What a session planned (Soll), without ids: each resolution gives its blocks new ids.
    private func plannedSignature(_ content: WorkoutContent) -> [String] {
        WorkoutContent(blocks: content.origin?.planned ?? []).prescriptionSignature()
    }

    private func firstSet(named name: String, in content: WorkoutContent) -> WorkoutSet? {
        content.allItems.first { $0.name == name }?.sets.first
    }

    private func doAll(_ content: inout WorkoutContent) {
        for b in content.blocks.indices {
            for i in content.blocks[b].items.indices {
                for s in content.blocks[b].items[i].sets.indices where !content.blocks[b].items[i].sets[s].isClosed {
                    content.blocks[b].items[i].sets[s].isDone = true
                    content.blocks[b].items[i].sets[s].doneAt = Date(timeIntervalSince1970: 1_800_000_000)
                }
            }
        }
    }

    // MARK: - Week overview

    func testWeekOverviewOfATwelveWeekPlan() throws {
        let t = template()
        let rows = t.weekOverview(plan: plan())
        XCTAssertEqual(rows.map(\.week), Array(1...12))
        XCTAssertEqual(rows[6].kind, .deload)
        XCTAssertEqual(rows[11].kind, .test)
        XCTAssertEqual(rows[11].label, "Test week")
        XCTAssertEqual(rows.filter { $0.kind == .normal }.count, 10)

        XCTAssertEqual(rows.map { $0.cardioSeconds / 60 }, [30, 30, 25, 25, 25, 25, 25, 30, 38, 38, 38, 25])
        XCTAssertEqual(rows.map(\.strengthLine), [
            "3 exercises · 6 sets · RIR 3–4",
            "3 exercises · 9 sets · RIR 2", "3 exercises · 9 sets · RIR 2", "3 exercises · 9 sets · RIR 2",
            "3 exercises · 9 sets · RIR 2", "3 exercises · 9 sets · RIR 2",
            "3 exercises · 6 sets · RIR 4",
            "3 exercises · 9 sets · RIR 2", "3 exercises · 9 sets · RIR 2", "3 exercises · 9 sets · RIR 2",
            "3 exercises · 9 sets · RIR 2",
            "3 exercises · 6 sets · RIR 1–2",
        ])
        XCTAssertEqual(rows[8].cardioSummary, "8 warm-up · 4 × 4 hard, 3 recovery between · 5 cool-down · 38 min")
        XCTAssertEqual(rows[8].versionTitles, ["Interval benchmark"])
        XCTAssertEqual(rows[8].summaryLine, "Interval benchmark · 3 exercises · 9 sets · RIR 2 · cardio 38 min")
        XCTAssertEqual(rows[1].summaryLine, "3 exercises · 9 sets · RIR 2 · cardio 30 min")
        for row in rows { XCTAssertEqual(row.seconds, t.estimatedSeconds(forWeek: row.week), "week \(row.week)") }

        // Dates: 7-day blocks from the start day, whatever weekday it is.
        let week9 = try XCTUnwrap(rows[8].dates)
        XCTAssertEqual(week9.start, day(2028, 1, 25))
        XCTAssertEqual(week9.end, day(2028, 2, 1))
        XCTAssertEqual(PlanText.weekHeader(week: 9, plan: plan(), calendar: calendar), "Week 9 of 12 · 25–31 Jan")
        XCTAssertEqual(PlanText.weekHeader(week: 1, plan: plan(), calendar: calendar), "Week 1 of 12 · 30 Nov – 6 Dec")
        XCTAssertEqual(PlanText.weekHeader(week: 5, plan: plan(), calendar: calendar), "Week 5 of 12 · 28 Dec – 3 Jan")
        XCTAssertEqual(PlanText.weekBadge(week: 7, plan: plan()), "Deload")
        XCTAssertEqual(PlanText.weekBadge(week: 12, plan: plan()), "Test week")
        XCTAssertNil(PlanText.weekBadge(week: 9, plan: plan()))
        let review = try XCTUnwrap(PlanText.reviewDays(of: plan(), calendar: calendar))
        XCTAssertEqual(PlanText.dayRange(review, calendar: calendar), "22–23 Feb")

        // The Plan screen's cardio line: minutes per workout and the week's total.
        let b = WorkoutContent(blocks: strength(sets: 3, reps: "10", rir: "2") + steady([(.warmUp, 5), (.zone2, 37), (.coolDown, 5)]))
        let week9Cardio = [("A", t.weekOverview(plan: plan())[8].cardioSeconds), ("B", b.weekOverview(plan: plan())[8].cardioSeconds),
                           ("Mobility", 0)]
        XCTAssertEqual(PlanText.cardioLine(week9Cardio.map { (name: $0.0, seconds: $0.1) }), "A 38 · B 47 · 85 min cardio")
        XCTAssertNil(PlanText.cardioLine([(name: "Mobility", seconds: 0)]))

        // The version a week runs: the group of weeks with the same versions, else the base.
        let versions = t.editableVersions(weekCount: 12)
        XCTAssertEqual(t.versionKey(forWeek: 10, among: versions), .week(9))
        XCTAssertEqual(t.versionKey(forWeek: 4, among: versions), .week(3))
        XCTAssertEqual(t.versionKey(forWeek: 1, among: versions), .week(1))
        XCTAssertEqual(t.versionKey(forWeek: 8, among: versions), .base)
        XCTAssertEqual(t.versionKey(forWeek: 2, among: versions), .base)
    }

    func testAlternativesOfferedPerWeek() {
        let t = template()
        XCTAssertEqual(t.alternatives(forWeek: 1).map(\.id), ["short"])
        XCTAssertEqual(t.alternatives(forWeek: 1).first?.slots, [strengthMain, cardioMain], "week 1 shortens strength and cardio")
        XCTAssertEqual(t.alternatives(forWeek: 5).first?.slots, [cardioMain], "later weeks only the cardio")
        for week in 9...11 { XCTAssertEqual(t.alternatives(forWeek: week).map(\.id), ["short", "easy"], "week \(week)") }
        XCTAssertEqual(t.alternatives(forWeek: 9).last?.title, "Easy aerobic instead of intervals")
        XCTAssertEqual(t.alternatives(forWeek: 8).map(\.id), ["short"])
        XCTAssertEqual(t.alternatives(forWeek: nil).map(\.id), ["short"], "without a week: only what every week offers")
        XCTAssertEqual(Set((1...12).map { t.alternatives(forWeek: $0).count }), [1, 2], "one entry per alternative")

        // "Tempo as Zone 2" only where tempo runs (and not when an alternative replaced it).
        XCTAssertEqual((1...12).filter { t.hasTempoPhases(week: $0, alternatives: []) }, [3, 4, 5, 6])
        XCTAssertFalse(t.hasTempoPhases(week: 4, alternatives: ["short"]))
    }

    // MARK: - Default week

    func testStageChoiceWhenBehindAndInTheReviewDays() throws {
        let t = template()
        let p = plan()
        func choice(on date: Date, last: Int?) -> StageChoice {
            t.stageChoice(position: p.position(on: date, calendar: calendar), plan: p, lastStage: last)
        }
        // On time: the calendar week.
        var c = choice(on: day(2028, 1, 27), last: 8)
        XCTAssertEqual(c.selection.stage, 9)
        XCTAssertEqual(c.label, "W9")
        XCTAssertFalse(c.needsChoice)
        XCTAssertNil(PlanText.behindHint(c))
        // Behind: last done 5, calendar 8 → 6, and Start asks.
        c = choice(on: day(2028, 1, 19), last: 5)
        XCTAssertEqual(c.calendarWeek, 8)
        XCTAssertEqual(c.selection.stage, 6)
        XCTAssertTrue(c.isBehind)
        XCTAssertTrue(c.needsChoice)
        XCTAssertEqual(c.label, "W6 · calendar W8")
        XCTAssertEqual(PlanText.behindHint(c), "behind: last done week 5")
        // Behind across the deload: last done 6, calendar 9 → 8 (week 7 follows the calendar only).
        c = choice(on: day(2028, 1, 27), last: 6)
        XCTAssertEqual(c.selection.stage, 8)
        XCTAssertEqual(c.label, "W8 · calendar W9")
        // In the deload week itself the deload runs, even when behind.
        c = choice(on: day(2028, 1, 12), last: 4)
        XCTAssertEqual(c.selection.stage, 7)
        XCTAssertEqual(c.label, "W7 · Deload")
        // Review days: the last stage again (or the highest normal week), and Start asks.
        c = choice(on: day(2028, 2, 22), last: 11)
        XCTAssertEqual(c.selection.stage, 11)
        XCTAssertEqual(c.label, "Review")
        XCTAssertTrue(c.needsChoice)
        XCTAssertEqual(choice(on: day(2028, 2, 23), last: nil).selection.stage, 11, "week 12 is a test week")
        XCTAssertEqual(choice(on: day(2028, 3, 1), last: 12).label, "Plan ended")
        XCTAssertEqual(choice(on: day(2027, 11, 20), last: nil).selection.stage, 1)

        // The program page's line for each of these days.
        XCTAssertEqual(PlanText.programLine(plan: p, on: day(2028, 1, 27), calendar: calendar), "Week 9 of 12 · 25–31 Jan")
        XCTAssertEqual(PlanText.programLine(plan: p, on: day(2027, 11, 27), calendar: calendar), "Starts Tue 30 Nov · in 3 days")
        XCTAssertEqual(PlanText.programLine(plan: p, on: day(2027, 11, 29), calendar: calendar), "Starts Tue 30 Nov · tomorrow")
        XCTAssertEqual(PlanText.programLine(plan: p, on: day(2028, 2, 22), calendar: calendar), "Review days · until Wed 23 Feb")
        XCTAssertEqual(PlanText.programLine(plan: p, on: day(2028, 3, 1), calendar: calendar), "Plan ended")
        var undated = p
        undated.start = nil
        XCTAssertEqual(PlanText.programLine(plan: undated, on: day(2028, 1, 27), calendar: calendar), "12 weeks")
    }

    // MARK: - Moving, making again, Do again

    func testMovingKeepsTheCalendarWeek() throws {
        let t = template()
        let p = plan()
        let planned = session(stage: 5, programWeek: 5)
        let firstDay = day(2028, 1, 1)
        let moved = try XCTUnwrap(planned.recordingMove(from: firstDay))
        XCTAssertEqual(moved.origin?.originalDate, firstDay)
        XCTAssertEqual(moved.origin?.programWeek, 5, "the calendar week stays")
        XCTAssertEqual(moved.origin?.selection.stage, 5, "and so does the stage")
        XCTAssertEqual(moved.origin?.planned, planned.origin?.planned)
        XCTAssertEqual(moved.blocks, planned.blocks)
        XCTAssertNil(moved.recordingMove(from: day(2028, 1, 4)), "only the first planned day is kept")
        XCTAssertNil(t.sessionCopy().recordingMove(from: firstDay), "a plain workout has nothing to record")

        let newDay = day(2028, 1, 4)
        XCTAssertEqual(PlanText.movedLine(origin: try XCTUnwrap(moved.origin), plannedDay: newDay, plan: p, calendar: calendar),
                       "Week 5 plan · moved to Tue 4 Jan (week 6)")
        XCTAssertNil(PlanText.movedLine(origin: try XCTUnwrap(moved.origin), plannedDay: firstDay, plan: p, calendar: calendar),
                     "back on its day")
        var noWeek = try XCTUnwrap(moved.origin)
        noWeek.programWeek = nil
        XCTAssertEqual(PlanText.movedLine(origin: noWeek, plannedDay: newDay, plan: p, calendar: calendar), "Moved from Sat 1 Jan to Tue 4 Jan")

        // Made again after a re-import: same calendar week, same first day – not the new date's week.
        let refreshed = try XCTUnwrap(PlanResolution.refreshed(session: moved, template: t, programWeek: nil, plan: p, prefill: { _ in nil }))
        XCTAssertEqual(refreshed.origin?.programWeek, 5)
        XCTAssertEqual(refreshed.origin?.originalDate, firstDay)
        XCTAssertEqual(refreshed.origin?.stageLabel, "W5")
        XCTAssertTrue(moved.isUntouchedPlan, "a move is not an edit")
    }

    func testRefreshedWithANewSelection() throws {
        let t = template()
        let p = plan()
        let planned = session(stage: 9, programWeek: 9)
        XCTAssertEqual(planned.plannedSeconds(part: .cardio), 2280)

        // Week 8 again in calendar week 9: a repeat, with week 9's prescription kept as planned.
        let repeated = try XCTUnwrap(PlanResolution.refreshed(session: planned, template: t, selection: PlanSelection(stage: 8),
                                                              programWeek: 9, plan: p, prefill: { _ in nil }))
        XCTAssertEqual(repeated.origin?.selection.stage, 8)
        XCTAssertEqual(repeated.origin?.programWeek, 9)
        XCTAssertEqual(repeated.origin?.isRepeat, true)
        XCTAssertEqual(repeated.origin?.stageLabel, "W8 · calendar W9")
        XCTAssertEqual(repeated.plannedSeconds(part: .cardio), 1800)
        XCTAssertEqual(plannedSignature(repeated), plannedSignature(planned), "planned stays calendar week 9's")
        XCTAssertEqual(repeated.planSummary(isPerformed: false)?.chosen, "Week 8 again")

        // The easy alternative with a reason, and last time's loads filled in again (exercises only).
        let easy = try XCTUnwrap(PlanResolution.refreshed(
            session: planned, template: t, selection: PlanSelection(stage: 9, alternatives: ["easy"], reason: "busy week"),
            programWeek: 9, plan: p, prefill: { _ in [WorkoutSet(targetReps: "10", targetWeight: 20, weight: 20, isDone: true)] }
        ))
        XCTAssertEqual(easy.plannedSeconds(part: .cardio), 1800)
        XCTAssertEqual(easy.origin?.alternativeTitles, ["Easy aerobic instead of intervals"])
        XCTAssertEqual(firstSet(named: "Hack Squat", in: easy)?.targetWeight, 20)
        XCTAssertTrue(easy.allItems.filter { $0.phase != nil }.allSatisfy { $0.sets.allSatisfy { $0.targetWeight == nil } })
        let summary = try XCTUnwrap(easy.planSummary(isPerformed: false))
        XCTAssertEqual(summary.plannedTitle, "Planned (week 9)")
        XCTAssertEqual(summary.planned, ["Strength: 3 exercises · 9 sets · RIR 2",
                                         "Cardio: 8 warm-up · 4 × 4 hard, 3 recovery between · 5 cool-down · 38 min"])
        XCTAssertEqual(summary.versionNote, "Interval benchmark")
        XCTAssertEqual(summary.chosen, "Easy aerobic instead of intervals · busy week")
        XCTAssertEqual(summary.chips, [], "chips once it was done")

        // Strength only: the cardio sets are skipped from the start.
        let strengthOnly = try XCTUnwrap(PlanResolution.refreshed(session: planned, template: t,
                                                                  selection: PlanSelection(stage: 9, skipParts: [.cardio]),
                                                                  programWeek: 9, plan: p, prefill: { _ in nil }))
        XCTAssertEqual(strengthOnly.planSummary(isPerformed: false)?.chosen, "Strength only")
        XCTAssertTrue(strengthOnly.isUntouchedPlan)

        // Edited by hand: only with "Replace your changes?" (force), which drops the edit.
        var edited = planned
        let row = try XCTUnwrap(edited.allItems.first { $0.name == "Cable Row" })
        edited.removeSet(id: row.sets[0].id)
        edited = edited.recordingHandEdit(from: planned)
        XCTAssertNil(PlanResolution.refreshed(session: edited, template: t, selection: PlanSelection(stage: 8), programWeek: 9,
                                              plan: p, prefill: { _ in nil }))
        let forced = try XCTUnwrap(PlanResolution.refreshed(session: edited, template: t, selection: PlanSelection(stage: 8),
                                                            programWeek: 9, plan: p, force: true, prefill: { _ in nil }))
        XCTAssertNil(forced.origin?.userEdited)
        XCTAssertEqual(forced.origin?.selection.stage, 8)
    }

    func testDoAgainRepeatsTheStageAndAlternatives() throws {
        // Done in week 8 as the short version, cardio left out, with a reason.
        var done = session(stage: 8, programWeek: 8, alternatives: ["short"], skipParts: [.cardio], reason: "busy week")
        doAll(&done)
        let origin = try XCTUnwrap(done.origin)
        let performed = try XCTUnwrap(done.planSummary(isPerformed: true))
        XCTAssertEqual(performed.chosen, "Short version · Strength only · busy week")
        XCTAssertEqual(performed.chips, ["Strength ✓", "Cardio skipped"])
        XCTAssertEqual(done.partChipsLine(), "Strength ✓ · Cardio skipped")

        // Do again (two weeks later): the same stage and alternatives; the one-off choices stay behind.
        let again = PlanSelection(stage: origin.selection.stage, alternatives: origin.selection.alternatives)
        let copy = template().resolved(again, programWeek: 10, plan: plan())
        XCTAssertEqual(copy.origin?.selection, PlanSelection(stage: 8, alternatives: ["short"]))
        XCTAssertEqual(copy.origin?.programWeek, 10)
        XCTAssertEqual(copy.origin?.isRepeat, true)
        XCTAssertEqual(copy.origin?.stageLabel, "W8 · calendar W10")
        XCTAssertEqual(copy.planSummary(isPerformed: false)?.chosen, "Week 8 again · Short version")
        XCTAssertEqual(copy.plannedSeconds(part: .cardio), 1200, "the short cardio")
        XCTAssertFalse(copy.allItems.contains { $0.sets.contains { $0.isClosed || $0.hasActuals } }, "nothing done or skipped")
        XCTAssertEqual(plannedSignature(copy), plannedSignature(session(stage: 10, programWeek: 10)), "planned is the new calendar week's")
    }

    // MARK: - Hand edits

    func testHandEditRule() throws {
        let p = plan()
        let planned = session(stage: 9, programWeek: 9)
        let squat = try XCTUnwrap(planned.allItems.first { $0.name == "Hack Squat" })

        // Ticks or logged numbers alone are no edit of the plan.
        var ticked = planned
        _ = ticked.toggleSet(id: squat.sets[0].id)
        XCTAssertNil(ticked.recordingHandEdit(from: planned).origin?.userEdited)
        XCTAssertEqual(planned.recordingHandEdit(from: planned), planned)

        // A load typed in: kept by a re-import (no refresh), but the plan still runs as planned.
        var loaded = planned
        loaded.updateSet(id: squat.sets[0].id) { $0.targetWeight = 40 }
        loaded = loaded.recordingHandEdit(from: planned)
        XCTAssertEqual(loaded.origin?.userEdited, true)
        XCTAssertEqual(loaded.origin?.editedParts, [])
        XCTAssertEqual(loaded.origin?.changedByHand, false)
        XCTAssertEqual(loaded.origin?.isAdjusted, false)
        XCTAssertFalse(loaded.isUntouchedPlan)
        XCTAssertNil(PlanResolution.refreshed(session: loaded, template: template(), programWeek: 9, plan: p, prefill: { _ in nil }),
                     "a re-import doesn't wipe the typed load")
        XCTAssertEqual(loaded.partSummaries().map(\.isAdapted), [false, false])
        XCTAssertNil(loaded.planSummary(isPerformed: false)?.chosen)
        let context = try XCTUnwrap(ProgressionContext.make(session: loaded, item: squat, template: template(), plan: p, last: nil))
        XCTAssertFalse(context.upcomingIsAdapted, "progression suggestions stay")
        XCTAssertEqual(loaded.origin?.planned, planned.origin?.planned)

        // A set removed: the strength part was edited – adapted, no progression step.
        var shorter = loaded
        shorter.removeSet(id: squat.sets[2].id)
        shorter = shorter.recordingHandEdit(from: loaded)
        XCTAssertEqual(shorter.origin?.editedParts, [.strength])
        XCTAssertEqual(shorter.origin?.changedByHand, true)
        XCTAssertEqual(shorter.origin?.isAdjusted, true)
        XCTAssertEqual(shorter.partSummaries().map(\.isAdapted), [true, false])
        XCTAssertEqual(shorter.partSummaries().first?.adaptation, "Edited by hand")
        XCTAssertEqual(shorter.planSummary(isPerformed: false)?.chosen, "edited by hand")
        let squatAfter = try XCTUnwrap(shorter.allItems.first { $0.name == "Hack Squat" })
        XCTAssertEqual(ProgressionContext.make(session: shorter, item: squatAfter, template: template(), plan: p, last: nil)?.upcomingIsAdapted,
                       true)
        // A later load-only edit keeps what was recorded; a cardio change adds the cardio part.
        var again = shorter
        again.updateSet(id: squat.sets[0].id) { $0.targetWeight = 42.5 }
        XCTAssertEqual(again.recordingHandEdit(from: shorter).origin?.editedParts, [.strength])
        var cardio = shorter
        let hard = try XCTUnwrap(cardio.allItems.first { $0.phase?.kind == .hard })
        cardio.updateSet(id: hard.sets[0].id) { $0.targetSeconds = 180 }
        XCTAssertEqual(cardio.recordingHandEdit(from: shorter).origin?.editedParts, [.strength, .cardio])
        XCTAssertEqual(shorter.origin?.planned, planned.origin?.planned, "the plan (Soll) never changes")

        // Without parts: a load-only edit records [] (not adapted), a change of sets nil (the whole workout).
        let plain = session(plainPlanTemplate(), stage: 3, programWeek: 3)
        let press = try XCTUnwrap(plain.allItems.first)
        var plainLoad = plain
        plainLoad.updateSet(id: press.sets[0].id) { $0.targetWeight = 60 }
        plainLoad = plainLoad.recordingHandEdit(from: plain)
        XCTAssertEqual(plainLoad.origin?.editedParts, [])
        XCTAssertFalse(plainLoad.isAdapted(part: nil))
        XCTAssertFalse(plainLoad.isUntouchedPlan)
        var plainSets = plainLoad
        plainSets.removeSet(id: press.sets[2].id)
        plainSets = plainSets.recordingHandEdit(from: plainLoad)
        XCTAssertNil(plainSets.origin?.editedParts)
        XCTAssertEqual(plainSets.origin?.userEdited, true)
        XCTAssertTrue(plainSets.isAdapted(part: nil))
        XCTAssertEqual(plainSets.adaptation(of: nil), ["Edited by hand"])
        var plainLater = plainSets
        plainLater.updateSet(id: press.sets[0].id) { $0.targetWeight = 62.5 }
        XCTAssertNil(plainLater.recordingHandEdit(from: plainSets).origin?.editedParts, "once changed, it stays changed")
        // An older record without `editedParts` reads as the whole workout, as before.
        var older = plain
        older.origin?.userEdited = true
        XCTAssertTrue(older.isAdapted(part: nil))

        // A workout that isn't from a plan is never marked.
        let free = plainPlanTemplate().sessionCopy()
        var freeEdited = free
        freeEdited.removeSet(id: free.allItems[0].sets[0].id)
        XCTAssertNil(freeEdited.recordingHandEdit(from: free).origin)
    }

    // MARK: - Marking done afterwards

    func testMarkingDoneAskedPerPart() {
        let full = session(stage: 9, programWeek: 9)
        XCTAssertEqual(full.presentParts, [.strength, .cardio])
        XCTAssertEqual(full.plannedParts, [.strength, .cardio])
        XCTAssertEqual(session(stage: 9, programWeek: 9, skipParts: [.cardio]).plannedParts, [.strength], "the choice made before")
        XCTAssertEqual(session(stage: 9, programWeek: 9, skipParts: [.strength, .cardio]).plannedParts, [.strength, .cardio])
        XCTAssertEqual(session(plainPlanTemplate(), stage: 2, programWeek: 2).presentParts, [], "no parts, no question")

        // A planned "Strength only" session's line has its strength minutes, not the skipped 4 × 4.
        let strengthPlanned = session(stage: 9, programWeek: 9, skipParts: [.cardio])
        XCTAssertEqual(full.chosenPartsSeconds, full.estimatedSeconds())
        XCTAssertEqual(strengthPlanned.chosenPartsSeconds, strengthPlanned.plannedSeconds(part: .strength))
        XCTAssertEqual(full.chosenPartsSeconds - strengthPlanned.chosenPartsSeconds, 2280)
        let plainPlanned = session(plainPlanTemplate(), stage: 2, programWeek: 2)
        XCTAssertEqual(plainPlanned.chosenPartsSeconds, plainPlanned.estimatedSeconds())

        // "Strength only": the strength part ticked with its planned numbers, cardio skipped – a gym unit, finished.
        var strengthOnly = full
        strengthOnly.markPerformed(parts: [.strength], at: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(strengthOnly.units(sessionKind: .gym, isPerformed: true), UnitCounts(gym: 1))
        XCTAssertTrue(strengthOnly.finishedCompletely())
        XCTAssertEqual(strengthOnly.partChipsLine(), "Strength ✓ · Cardio skipped")
        XCTAssertEqual(strengthOnly.allItems.first { $0.name == "Hack Squat" }?.sets.first?.reps, 8)
        // "Cardio only" after a planned "Strength only": the left-out cardio is done after all.
        var cardioOnly = session(stage: 9, programWeek: 9, skipParts: [.cardio])
        cardioOnly.markPerformed(parts: [.cardio], at: Date())
        XCTAssertEqual(cardioOnly.units(sessionKind: .gym, isPerformed: true), UnitCounts(cardio: 1))
        XCTAssertEqual(cardioOnly.partChipsLine(), "Strength skipped · Cardio ✓")
    }

    // MARK: - Intensity guide

    func testEditingTheIntensityGuideKeepsTheRowsNotEdited() {
        // Stored in import order, with a number the editor would show rounded.
        var stored = plan()
        stored.zones = [
            ZoneGuide(kind: .hard, zone: "Z4", rpe: IntensityRange(low: 7, high: 8)),
            ZoneGuide(kind: .zone2, zone: "Z2", rpe: IntensityRange(low: 3.25, high: 4)),
            ZoneGuide(kind: .tempo, zone: "Z3", rpe: IntensityRange(low: 5, high: 6)),
        ]
        XCTAssertEqual(stored.replacingGuides(of: [], with: []), stored, "nothing edited, nothing rewritten")

        // Tempo edited, hard cleared, easy added: zone 2 stays exactly as stored, in its place.
        let edited = stored.replacingGuides(
            of: [.tempo, .hard, .easy],
            with: [ZoneGuide(kind: .tempo, zone: "Z3", rpe: IntensityRange(low: 5, high: 7)),
                   ZoneGuide(kind: .easy, rpe: IntensityRange(low: 1, high: 2))]
        )
        XCTAssertEqual(edited.zones, [
            ZoneGuide(kind: .zone2, zone: "Z2", rpe: IntensityRange(low: 3.25, high: 4)),
            ZoneGuide(kind: .tempo, zone: "Z3", rpe: IntensityRange(low: 5, high: 7)),
            ZoneGuide(kind: .easy, rpe: IntensityRange(low: 1, high: 2)),
        ])
        XCTAssertEqual(edited.weekCount, stored.weekCount)
        XCTAssertEqual(edited.specialWeeks, stored.specialWeeks)

        // A table that synced in while the screen was open keeps its other rows.
        var synced = stored
        synced.zones.append(ZoneGuide(kind: .coolDown, zone: "Z1"))
        let afterSync = synced.replacingGuides(of: [.tempo], with: [ZoneGuide(kind: .tempo, zone: "T")])
        XCTAssertEqual(afterSync.guide(for: .coolDown)?.zone, "Z1")
        XCTAssertEqual(afterSync.guide(for: .tempo), ZoneGuide(kind: .tempo, zone: "T"))
        XCTAssertEqual(afterSync.guide(for: .hard), stored.guide(for: .hard))
    }

    // MARK: - Wording

    func testListLinesAndUnits() throws {
        XCTAssertEqual(PlanText.line(label: "W9", name: "FULL BODY C", seconds: 6600), "W9 · FULL BODY C · ~110 min")
        XCTAssertEqual(PlanText.line(label: nil, name: "UPPER", seconds: 0), "UPPER")
        XCTAssertEqual(PlanText.line(label: "W7 · Deload", name: " ", seconds: 2730), "W7 · Deload · ~46 min")

        XCTAssertEqual(PlanText.dayRange(DateInterval(start: day(2028, 1, 25), end: day(2028, 2, 1)), calendar: calendar), "25–31 Jan")
        XCTAssertEqual(PlanText.dayRange(DateInterval(start: day(2027, 12, 28), end: day(2028, 1, 4)), calendar: calendar), "28 Dec – 3 Jan")
        XCTAssertEqual(PlanText.dayRange(DateInterval(start: day(2028, 2, 22), end: day(2028, 2, 23)), calendar: calendar), "22 Feb")
        XCTAssertEqual(PlanText.day(day(2028, 1, 4), calendar: calendar), "Tue 4 Jan")

        // "Of": the workouts of the program that prescribe the part that week.
        let full = template()
        let gymOnly = plainPlanTemplate()
        let cardioOnly = WorkoutContent(blocks: steady([(.warmUp, 5), (.zone2, 30), (.coolDown, 5)]))
        XCTAssertEqual(full.plannedUnits(forWeek: 9, kind: .gym), UnitCounts(gym: 1, cardio: 1))
        XCTAssertEqual(gymOnly.plannedUnits(forWeek: 9, kind: .gym), UnitCounts(gym: 1))
        XCTAssertEqual(cardioOnly.plannedUnits(forWeek: 9, kind: .cardio), UnitCounts(cardio: 1))
        XCTAssertEqual(WorkoutContent().plannedUnits(forWeek: 9, kind: .gym), UnitCounts())
        let planned = [full, full, gymOnly].map { $0.plannedUnits(forWeek: 9, kind: .gym) }.reduce(UnitCounts(), +)
        XCTAssertEqual(planned, UnitCounts(gym: 3, cardio: 2))

        // Done: two full sessions, one of them strength only.
        var a = session(stage: 9, programWeek: 9)
        doAll(&a)
        var b = session(stage: 9, programWeek: 9, skipParts: [.cardio])
        doAll(&b)
        let done = a.units(sessionKind: .gym, isPerformed: true) + b.units(sessionKind: .gym, isPerformed: true)
        XCTAssertEqual(PlanText.unitsLine(week: 9, done: done, planned: planned), "Week 9 · Gym 2 of 3 · Cardio 1 of 2")
        XCTAssertEqual(PlanText.unitsLine(week: nil, done: UnitCounts(cardio: 1), planned: UnitCounts(gym: 2)), "Gym 0 of 2 · Cardio 1")
        XCTAssertEqual(PlanText.unitsLine(week: 3, done: UnitCounts(other: 2), planned: UnitCounts()), "Week 3")

        // Done lines and chips of a performed session.
        var adapted = session(stage: 9, programWeek: 9, alternatives: ["easy"])
        doAll(&adapted)
        let summary = try XCTUnwrap(adapted.planSummary(isPerformed: true))
        XCTAssertEqual(summary.chips, ["Strength ✓", "Cardio adapted ✓"])
        XCTAssertEqual(summary.done, ["Strength: 9 of 9 sets", "Cardio: 30:00 · 3 of 3 phases"])
        var stopped = session(stage: 9, programWeek: 9)
        let steps = stopped.phaseSteps(in: .cardio)
        _ = stopped.toggleSet(id: steps[0].setID)
        stopped.stopSet(id: steps[1].setID, elapsedSeconds: 125, at: Date())
        stopped.skipOpenSets(in: .cardio, at: Date())
        stopped.skipOpenSets(in: .strength, at: Date())
        XCTAssertEqual(stopped.partChipsLine(), "Strength skipped · Cardio stopped early")
        XCTAssertEqual(stopped.planSummary(isPerformed: true)?.done, ["Cardio: 10:05 · 1 of 9 phases"])
        XCTAssertNil(WorkoutContent(blocks: strength(sets: 1, reps: "8", rir: "2", part: nil)).partChipsLine())
        XCTAssertNil(full.sessionCopy().planSummary(isPerformed: true), "no origin, no Plan section")

        // A session's own week label.
        var deload = session(stage: 7, programWeek: 7)
        XCTAssertEqual(deload.origin?.stageLabel, "W7 · Deload")
        deload.origin?.selection.stage = nil
        XCTAssertNil(deload.origin?.stageLabel)

        // Lists skip decoding plain workouts: the keys are found in the stored bytes.
        let templateData = try full.encodedData()
        XCTAssertTrue(WorkoutContent.storedData(templateData, mayContain: .plan))
        XCTAssertFalse(WorkoutContent.storedData(templateData, mayContain: .origin))
        let sessionData = try a.encodedData()
        XCTAssertTrue(WorkoutContent.storedData(sessionData, mayContain: .origin))
        XCTAssertFalse(WorkoutContent.storedData(sessionData, mayContain: .plan))
        var noted = WorkoutContent(blocks: strength(sets: 1, reps: "8", rir: "2", part: nil))
        noted.blocks[0].items[0].notes = #"see "plan": week 2 and "origin": old"#
        XCTAssertFalse(WorkoutContent.storedData(try noted.encodedData(), mayContain: .plan), "a quote in a note is escaped")
        XCTAssertFalse(WorkoutContent.storedData(try noted.encodedData(), mayContain: .origin))
        XCTAssertFalse(WorkoutContent.storedData(nil, mayContain: .plan))
    }
}
