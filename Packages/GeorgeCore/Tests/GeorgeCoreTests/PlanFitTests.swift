import XCTest
import BinisoftKitCore
@testable import GeorgeCore

/// George's own workouts against the Planbasis (PlanFit.swift), the sex and typed body settings, and the effort
/// George reports. Made-up workouts only.
final class PlanFitTests: XCTestCase {
    let vienna = TimeZone(identifier: "Europe/Vienna")!
    var calendar: Calendar { Calendar.training(timeZone: vienna) }

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 18) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = vienna
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    func record(_ date: Date, minutes: Double, kind: WorkoutKind = .gym) -> SessionRecord {
        SessionRecord(id: UUID(), date: date, title: "Made-up", kind: kind, durationSeconds: minutes * 60, isCompleted: true,
                      content: WorkoutContent(blocks: []))
    }

    let threeTimesThirty = PlanBasisTargets.Weekly(sessionsPerWeek: 3, minutesPerSession: 30)

    var plan: ThaliaPlanBasisFile {
        ThaliaPlanBasisFile(entries: [
            ThaliaPlanBasisEntry(id: "A1", title: "Sport", text: "Dreimal pro Woche Bewegung, je mindestens 30 Minuten."),
        ])
    }

    // MARK: This week

    func testThisWeekCountsTrainingDaysOfEnoughMinutes() throws {
        // Week of Mon 2026-12-21.
        let records = [
            record(date(2026, 12, 21, 8), minutes: 20), record(date(2026, 12, 21, 18), minutes: 15), // one day, 35 min
            record(date(2026, 12, 22), minutes: 25),                                                 // too short
            record(date(2026, 12, 23), minutes: 40),
            record(date(2026, 12, 20), minutes: 60),                                                 // last week
            record(date(2026, 12, 27, 12), minutes: 60),                                             // later this week
        ]
        let week = try XCTUnwrap(PlanFit.week(records, targets: threeTimesThirty, containing: date(2026, 12, 24, 9), calendar: calendar))
        XCTAssertEqual(week.weekStart, "2026-12-21")
        XCTAssertEqual(week.trainingDays, 3)
        XCTAssertEqual(week.countedDays, 2)
        XCTAssertEqual(week.minutes, 100)
        XCTAssertFalse(week.isMet)
        XCTAssertEqual(week.sessionsLeft, 1)
        XCTAssertNil(week.minutesLeft)
        XCTAssertEqual(week.line, "2 of 3 sessions of 30+ min")
        XCTAssertNil(PlanFit.week(records, targets: PlanBasisTargets.Weekly(), containing: date(2026, 12, 24), calendar: calendar))
    }

    func testWeekMinutesAndOnlyASessionsMinutes() throws {
        let records = [record(date(2026, 12, 21), minutes: 50), record(date(2026, 12, 22), minutes: 50)]
        let perWeek = try XCTUnwrap(PlanFit.week(records, targets: PlanBasisTargets.Weekly(minutesPerWeek: 150),
                                                 containing: date(2026, 12, 23), calendar: calendar))
        XCTAssertFalse(perWeek.isMet)
        XCTAssertEqual(perWeek.minutesLeft, 50)
        XCTAssertNil(perWeek.sessionsTarget)
        XCTAssertEqual(perWeek.line, "100 of 150 min")

        let onlyLength = try XCTUnwrap(PlanFit.week(records, targets: PlanBasisTargets.Weekly(minutesPerSession: 45),
                                                    containing: date(2026, 12, 23), calendar: calendar))
        XCTAssertEqual(onlyLength.sessionsTarget, 1)
        XCTAssertTrue(onlyLength.isMet)
        XCTAssertEqual(onlyLength.line, "2 of 1 session of 45+ min")
        let summary = onlyLength.aiSummary()
        XCTAssertEqual(summary["met"]?.boolValue, true)
        XCTAssertEqual(summary["sessions_left"]?.intValue, 0)
    }

    // MARK: The last 4 weeks

    /// Three training days of 30+ min in each of the weeks starting `mondays`.
    func metWeeks(_ mondays: [Date]) -> [SessionRecord] {
        mondays.flatMap { monday in (0..<3).map { record(calendar.addingDays($0 * 2, to: monday), minutes: 35) } }
    }

    func testAdherenceIsTheShareOfWeeksThatMet() {
        let now = date(2026, 12, 24)  // Thursday; full weeks: Nov 23, Nov 30, Dec 7, Dec 14
        var records = metWeeks([date(2026, 11, 23, 9), date(2026, 12, 7, 9)])
        records.append(record(date(2026, 11, 30), minutes: 35))
        records.append(record(date(2026, 12, 14), minutes: 90))
        records += metWeeks([date(2026, 12, 21, 9)]) // this week doesn't count
        XCTAssertEqual(PlanFit.adherence(records, file: plan, asOf: now, calendar: calendar), 0.5)
        let weeks = PlanFit.pastWeeks(records, file: plan, asOf: now, calendar: calendar)
        XCTAssertEqual(weeks.map(\.weekStart), ["2026-12-14", "2026-12-07", "2026-11-30", "2026-11-23"])
        XCTAssertEqual(weeks.map(\.isMet), [false, true, false, true])
        XCTAssertEqual(PlanFit.scoreInput(records, file: plan, asOf: now, calendar: calendar), .george(0.5))
    }

    func testBreakWeeksAndWeeksBeforeTheFirstWorkoutDontCount() {
        let now = date(2026, 12, 24)
        let records = metWeeks([date(2026, 12, 7, 9)]) + [record(date(2026, 12, 14), minutes: 10)]
        XCTAssertEqual(PlanFit.adherence(records, file: plan, asOf: now, calendar: calendar), 0.5, "two weeks since the first workout")
        XCTAssertEqual(PlanFit.adherence(records, file: plan, asOf: now, calendar: calendar,
                                         breakWeeks: [date(2026, 12, 14, 0)]), 1)
        XCTAssertEqual(PlanFit.adherence(records, file: plan, asOf: now, calendar: calendar,
                                         firstRecord: date(2026, 11, 1)), 0.25, "an older first record: four weeks count")
        XCTAssertNil(PlanFit.adherence([], file: plan, asOf: now, calendar: calendar))
        XCTAssertNil(PlanFit.adherence(records, file: nil, asOf: now, calendar: calendar))
        let noNumbers = ThaliaPlanBasisFile(entries: [ThaliaPlanBasisEntry(id: "a", title: "Sport", text: "Mehr bewegen")])
        XCTAssertNil(PlanFit.adherence(records, file: noNumbers, asOf: now, calendar: calendar))
    }

    func testEachWeekUsesItsOwnTargets() {
        let now = date(2026, 12, 24)
        let file = ThaliaPlanBasisFile(entries: [
            ThaliaPlanBasisEntry(id: "a", title: "Sport", text: "Dreimal pro Woche je 30 Minuten", to: "2026-12-12"),
            ThaliaPlanBasisEntry(id: "b", title: "Sport", text: "Einmal pro Woche 30 Minuten", from: "2026-12-13"),
        ])
        let records = [record(date(2026, 12, 7), minutes: 40), record(date(2026, 12, 14), minutes: 40)]
        let weeks = PlanFit.pastWeeks(records, file: file, asOf: now, calendar: calendar)
        XCTAssertEqual(weeks.map(\.weekStart), ["2026-12-14", "2026-12-07"])
        XCTAssertEqual(weeks.map(\.isMet), [true, true], "Dec 7's week ends on the 13th, when the new rule applies")
        let earlier = PlanFit.pastWeeks(records, file: file, asOf: date(2026, 12, 17), calendar: calendar)
        XCTAssertEqual(earlier.map(\.isMet), [true])
    }

    // MARK: Settings

    func testSexSetting() {
        var extras = SettingsExtras()
        XCTAssertNil(extras.fitnessSex)
        extras.fitnessSex = .female
        XCTAssertEqual(extras.string(SettingsExtras.Key.fitnessSex), "female")
        XCTAssertEqual(extras.fitnessSex, .female)
        extras.set("MALE", for: SettingsExtras.Key.fitnessSex)
        XCTAssertEqual(extras.fitnessSex, .male)
        extras.set("other", for: SettingsExtras.Key.fitnessSex)
        XCTAssertNil(extras.fitnessSex)
        extras.fitnessSex = nil
        XCTAssertNil(extras[SettingsExtras.Key.fitnessSex])
        XCTAssertFalse(extras.hasTypedBodyInputs)
    }

    func testTypedBodyValues() throws {
        var extras = SettingsExtras()
        let typed = date(2026, 12, 1, 9)
        XCTAssertTrue(extras.setTypedBody(.height, 181.04, at: typed))
        XCTAssertFalse(extras.setTypedBody(.waist, 20))
        XCTAssertFalse(extras.setTypedBody(.bodyFat, .nan))
        XCTAssertTrue(extras.setTypedBody(.bodyFat, 18))
        XCTAssertEqual(extras.typedBody(.height)?.value, 181)
        XCTAssertEqual(extras.typedBody(.height)?.date, typed)
        XCTAssertNil(extras.typedBody(.waist))
        XCTAssertTrue(extras.hasTypedBodyInputs)
        // Synced as plain numbers: an older George keeps them as unknown keys.
        let decoded = SettingsExtras(data: extras.encoded())
        XCTAssertEqual(decoded.typedBody(.height)?.value, 181)
        XCTAssertEqual(decoded.number("body.heightCm"), 181)

        let height = try XCTUnwrap(extras.typedBody(.height))
        XCTAssertEqual(height.daysAgo(asOf: date(2026, 12, 24), calendar: calendar), 23)
        XCTAssertEqual(height.reading(asOf: date(2026, 12, 24), calendar: calendar), .george(FitnessScore.Reading(181, daysAgo: 23)))
        XCTAssertNil(height.reading(asOf: date(2026, 11, 30), calendar: calendar), "not typed yet on that day")

        extras.set(500, for: SettingsExtras.Key.bodyHeightCm)
        XCTAssertNil(extras.typedBody(.height), "a stored value out of range is ignored")
        XCTAssertTrue(extras.setTypedBody(.height, nil))
        XCTAssertNil(extras[SettingsExtras.Key.bodyHeightCm])
        XCTAssertNil(extras[SettingsExtras.Key.bodyHeightCmAt])
        XCTAssertEqual(FitnessScore.BodyField.bodyFat.unit, "%")
        XCTAssertEqual(FitnessScore.BodyField.waist.validRange, 40...200)
    }

    func testTypedBodyCountsOnlyInTheFullScore() {
        var inputs = FitnessScore.Inputs(goal: .fitness, sex: .george(.female), bodyMass: .fromSettings(kg: 64, typed: true),
                                         heightCm: .george(FitnessScore.Reading(170)), waistCm: .george(FitnessScore.Reading(72)),
                                         bodyFatPercent: .george(FitnessScore.Reading(24)), vo2max: .health(FitnessScore.Reading(40)))
        inputs.planAdherence = .george(0.75)
        let own = inputs.forGeorgeOnly()
        XCTAssertNil(own.heightCm)
        XCTAssertNil(own.waistCm)
        XCTAssertNil(own.bodyFatPercent)
        XCTAssertNil(own.vo2max)
        XCTAssertEqual(own.sex, .george(.female), "the sex typed in George stays")
        XCTAssertEqual(own.bodyMass, inputs.bodyMass)
        XCTAssertEqual(own.planAdherence, .george(0.75))
        XCTAssertEqual(FitnessScore.compute(inputs, variant: .georgeOnly), FitnessScore.compute(own, variant: .georgeOnly))
    }

    // MARK: Effort

    func testReportedEffort() {
        XCTAssertEqual(ThaliaExport.reportedEffort(stored: 0, kind: .gym, setCount: 12, hasTemplate: true), 0)
        XCTAssertEqual(ThaliaExport.reportedEffort(stored: 11, kind: .gym, setCount: 12, hasTemplate: true), 0)
        XCTAssertEqual(ThaliaExport.reportedEffort(stored: 6, kind: .gym, setCount: 12, hasTemplate: true), 6, "the finish sheet: rated")
        XCTAssertEqual(ThaliaExport.reportedEffort(stored: 6, kind: .gym, setCount: 0, hasTemplate: false), 0, "a logged activity's untouched default")
        XCTAssertEqual(ThaliaExport.reportedEffort(stored: 5, kind: .cardio, setCount: 0, hasTemplate: false), 0)
        XCTAssertEqual(ThaliaExport.reportedEffort(stored: 7, kind: .cardio, setCount: 0, hasTemplate: false), 7)
        XCTAssertEqual(ThaliaExport.reportedEffort(stored: 3, kind: .yoga, setCount: 0, hasTemplate: true), 3)
        XCTAssertEqual(ThaliaExport.reportedEnergyBefore(-1), 0)
        XCTAssertEqual(ThaliaExport.reportedEnergyBefore(0), 0)
        XCTAssertEqual(ThaliaExport.reportedEnergyBefore(4), 4)
        XCTAssertEqual(ThaliaExport.reportedEnergyBefore(6), 0)
    }
}
