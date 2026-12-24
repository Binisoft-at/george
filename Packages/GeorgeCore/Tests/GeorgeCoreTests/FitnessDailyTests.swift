import XCTest
import BinisoftKitCore
@testable import GeorgeCore

/// A day's inputs from what the app gathers (FitnessScore+Daily.swift) and the values for Thalia
/// (FitnessScore+Exchange.swift). Made-up people and workouts only.
final class FitnessDailyTests: XCTestCase {
    typealias FS = FitnessScore
    let vienna = TimeZone(identifier: "Europe/Vienna")!
    var calendar: Calendar { Calendar.training(timeZone: vienna) }
    var now: Date { date(2026, 12, 24, 20) }

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 18, _ min: Int = 0) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = vienna
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func back(_ days: Int, hour: Int = 18) -> Date { calendar.addingDays(-days, to: date(2026, 12, 24, hour)) }

    func squats(_ when: Date, kg: Double = 100, reps: Int = 5) -> SessionRecord {
        let sets = (0..<3).map { _ in WorkoutSet(kind: .working, reps: reps, weight: kg, isDone: true) }
        let item = WorkoutItem(exerciseID: "fedb:Barbell_Squat", name: "Barbell Squat", kind: .gym, sets: sets)
        return SessionRecord(id: UUID(), date: when, title: "Legs", kind: .gym, durationSeconds: 3000, isCompleted: true,
                             content: WorkoutContent(blocks: [WorkoutBlock(items: [item])]))
    }

    func run(_ when: Date, minutes: Double = 35) -> SessionRecord {
        SessionRecord(id: UUID(), date: when, title: "Run", kind: .cardio, durationSeconds: minutes * 60, isCompleted: true,
                      content: WorkoutContent(blocks: []))
    }

    var records: [SessionRecord] {
        (0..<40).flatMap { n -> [SessionRecord] in
            n % 3 == 0 ? [squats(back(n), kg: 90 + Double(40 - n) / 4)] : (n % 3 == 1 ? [run(back(n))] : [])
        }
    }

    var george: FS.GeorgeData {
        FS.GeorgeData(records: records, goal: .fitness, birthYear: 1990, sex: .female, bodyMassKg: 64, bodyMassTyped: true,
                      typedHeight: FS.TypedBodyValue(value: 168, date: back(30)), typedWaist: FS.TypedBodyValue(value: 74, date: back(5)))
    }

    var health: FS.HealthData {
        FS.HealthData(
            vo2max: [FS.DatedValue(date: back(40), value: 30), FS.DatedValue(date: back(12), value: 41),
                     FS.DatedValue(date: back(6), value: 39), FS.DatedValue(date: back(2), value: 44)],
            heightCm: [FS.DatedValue(date: back(400), value: 167)],
            waistCm: [FS.DatedValue(date: back(1), value: 73)],
            bodyFatPercent: [FS.DatedValue(date: back(3), value: 26)],
            bodyMassKg: [FS.DatedValue(date: back(10), value: 63.2)],
            sex: .male, birthYear: 1985,
            signals: (0..<30).map { DailyHealthSignal(day: calendar.startOfDay(for: back($0)), hrvMs: 50 + Double($0 % 5),
                                                      restingHeartRate: 58, sleepHours: 7) },
            sleep: [FS.SleepSpan(start: back(1, hour: 23), end: back(0, hour: 7), asleepMinutes: 450)],
            workouts: [ExternalWorkout(id: UUID(), activity: "running", name: "Running", start: back(3), durationSeconds: 1800,
                                       energyKcal: 300, effort: 8)])
    }

    // MARK: Variants

    func testFullUsesHealthGeorgeOnlyNever() {
        let inputs = FS.inputs(george: george, health: health, hera: [FS.HeraDay(day: "2026-12-23", recovery: 70, sleep: 80)],
                               on: now, calendar: calendar)
        let full = inputs.full
        XCTAssertEqual(full.age, .george(36), "the year from George's profile beats Health's")
        XCTAssertEqual(full.sex, .george(.female))
        XCTAssertEqual(full.bodyMass?.source, .appleHealth)
        XCTAssertEqual(full.bodyMass?.kg, 63.2)
        XCTAssertEqual(full.heightCm, .george(FS.Reading(168, daysAgo: 30)), "typed later than Health's")
        XCTAssertEqual(full.waistCm, .health(FS.Reading(73, daysAgo: 1)), "Health's is newer")
        XCTAssertEqual(full.bodyFatPercent, .health(FS.Reading(26, daysAgo: 3)))
        XCTAssertEqual(full.vo2max?.value.daysAgo, 2)
        XCTAssertEqual(full.vo2max?.value.value, 41, "the median of the 30 days up to the newest")
        XCTAssertNotNil(full.restingHeartRate)
        XCTAssertNotNil(full.hrv)
        XCTAssertEqual(full.sleep?.value.count, 1)
        XCTAssertNotNil(full.sleep?.value.first?.midSleepMinute)
        XCTAssertEqual(full.heraDays?.value.count, 1)
        XCTAssertFalse(full.lifts.isEmpty)
        XCTAssertEqual(full.aerobicMinutesPerWeek.count, 2, "George's and Health's")
        XCTAssertTrue(full.hasHealthData)

        let own = inputs.georgeOnly
        XCTAssertFalse(own.hasHealthData)
        XCTAssertEqual(own.bodyMass, FS.BodyMass.fromSettings(kg: 64, typed: true))
        XCTAssertNil(own.heightCm)
        XCTAssertNil(own.waistCm)
        XCTAssertNil(own.vo2max)
        XCTAssertNil(own.heraDays)
        XCTAssertEqual(own.sex, .george(.female))
        XCTAssertEqual(own.aerobicMinutesPerWeek.count, 1)
        XCTAssertEqual(own.lifts, full.lifts)
    }

    func testGeorgeOnlyScoreNeverMovesWithHealth() {
        let with = FS.inputs(george: george, health: health, hera: [FS.HeraDay(day: "2026-12-23", recovery: 10)], on: now, calendar: calendar)
        let without = FS.inputs(george: george, health: .none, hera: [], on: now, calendar: calendar)
        XCTAssertEqual(FS.compute(with.georgeOnly, variant: .georgeOnly), FS.compute(without.georgeOnly, variant: .georgeOnly))
        XCTAssertTrue(FS.compute(without.georgeOnly, variant: .georgeOnly).mayLeaveDevice)
        XCTAssertNotEqual(FS.compute(with.full), FS.compute(without.full))
    }

    func testHealthFallbacks() {
        var own = george
        own.birthYear = 0
        own.sex = nil
        own.bodyMassTyped = nil
        own.bodyMassKg = 75
        var old = health
        old.bodyMassKg = [FS.DatedValue(date: back(200), value: 70)]
        let inputs = FS.inputs(george: own, health: old, hera: [], on: now, calendar: calendar)
        XCTAssertEqual(inputs.full.age, .health(41))
        XCTAssertEqual(inputs.full.sex, .health(.male))
        XCTAssertEqual(inputs.full.bodyMass?.source, .georgeDefault, "Health's weight is too old; 75 kg untyped is the default")
        XCTAssertNil(inputs.georgeOnly.age)
        XCTAssertNil(inputs.georgeOnly.sex)
    }

    func testOnlyRecordsUpToTheDayCount() {
        let day = back(20)
        let inputs = FS.inputs(george: george, health: .none, hera: [], on: day, calendar: calendar)
        let laterOnly = FS.GeorgeData(records: records.filter { $0.date <= calendar.addingDays(1, to: calendar.startOfDay(for: day)) })
        let same = FS.inputs(george: FS.GeorgeData(records: laterOnly.records, goal: .fitness, birthYear: 1990, sex: .female,
                                                   bodyMassKg: 64, bodyMassTyped: true, firstRecord: records.map(\.date).min()),
                             health: .none, hera: [], on: day, calendar: calendar)
        XCTAssertEqual(inputs.georgeOnly.lifts, same.georgeOnly.lifts)
        XCTAssertEqual(inputs.georgeOnly.aerobicMinutesPerWeek, same.georgeOnly.aerobicMinutesPerWeek)
        XCTAssertNil(inputs.full.waistCm, "typed 5 days ago: not yet on that day")
        XCTAssertEqual(inputs.full.heightCm, .george(FS.Reading(168, daysAgo: 10)))
    }

    // MARK: Plan

    func testPlanbasisBeatsTheWeeklyGoal() {
        var own = george
        own.goalWeeks = (1...4).map { FS.GoalWeek(weekStart: calendar.addingWeeks(-$0, to: calendar.weekStart(for: now)), goal: 3, days: 3) }
        XCTAssertEqual(FS.inputs(george: own, health: .none, hera: [], on: now, calendar: calendar).full.planAdherence, .george(1))
        own.planBasis = ThaliaPlanBasisFile(entries: [ThaliaPlanBasisEntry(id: "a", title: "Sport", text: "Siebenmal pro Woche je 30 Minuten")])
        XCTAssertEqual(FS.inputs(george: own, health: .none, hera: [], on: now, calendar: calendar).full.planAdherence, .george(0))
        XCTAssertEqual(FS.inputs(george: own, health: .none, hera: [], on: now, calendar: calendar).georgeOnly.planAdherence, .george(0))
    }

    func testGoalAdherenceUsesTheFourFullWeeksBefore() {
        let thisWeek = calendar.weekStart(for: now)
        let weeks = [
            FS.GoalWeek(weekStart: calendar.addingWeeks(-5, to: thisWeek), goal: 3, days: 0),
            FS.GoalWeek(weekStart: calendar.addingWeeks(-4, to: thisWeek), goal: 3, days: 3),
            FS.GoalWeek(weekStart: calendar.addingWeeks(-3, to: thisWeek), goal: 3, days: 1),
            FS.GoalWeek(weekStart: calendar.addingWeeks(-2, to: thisWeek), goal: 3, days: 0, isBreak: true),
            FS.GoalWeek(weekStart: calendar.addingWeeks(-1, to: thisWeek), goal: 3, days: 2),
            FS.GoalWeek(weekStart: thisWeek, goal: 3, days: 0),
        ]
        XCTAssertEqual(FS.goalAdherence(weeks, asOf: now, calendar: calendar)?.value ?? -1, 6.0 / 9.0, accuracy: 1e-9)
        XCTAssertNil(FS.goalAdherence([], asOf: now, calendar: calendar))
    }

    // MARK: History

    func testHistoryHasBothVariantsForEveryDay() {
        let history = FS.history(george: george, health: health, hera: [], today: now, calendar: calendar, days: 10)
        XCTAssertEqual(history.full.count, 10)
        XCTAssertEqual(history.georgeOnly.count, 10)
        XCTAssertEqual(history.full.last?.day, "2026-12-24")
        XCTAssertEqual(history.full.first?.day, "2026-12-15")
        XCTAssertTrue(history.full.allSatisfy { $0.result.variant == .full })
        XCTAssertTrue(history.georgeOnly.allSatisfy { $0.result.variant == .georgeOnly && $0.result.mayLeaveDevice })
    }

    // MARK: Health values as of a day

    func testLatestAndVO2max() {
        let values = [FS.DatedValue(date: back(10), value: 1), FS.DatedValue(date: back(3), value: 2), FS.DatedValue(date: back(-2), value: 3)]
        XCTAssertEqual(FS.latest(values, asOf: now, calendar: calendar)?.value, 2, "a later value doesn't count yet")
        XCTAssertEqual(FS.latest(values, asOf: now, calendar: calendar)?.daysAgo, 3)
        XCTAssertNil(FS.latest(values, asOf: back(11), calendar: calendar))
        XCTAssertNil(FS.vo2maxReading([], asOf: now, calendar: calendar))
        let two = [FS.DatedValue(date: back(5), value: 40), FS.DatedValue(date: back(1), value: 44)]
        XCTAssertEqual(FS.vo2maxReading(two, asOf: now, calendar: calendar), FS.Reading(42, daysAgo: 1))
    }

    func testSleepSpansGroupANightAndTakeTheBestSource() {
        let watch = "com.apple.health.watch"
        let ring = "com.example.ring"
        let samples = [
            FS.SleepSample(start: date(2026, 12, 23, 22, 50), end: date(2026, 12, 23, 23, 50), source: watch),
            FS.SleepSample(start: date(2026, 12, 24, 0, 5), end: date(2026, 12, 24, 6, 35), source: watch),
            FS.SleepSample(start: date(2026, 12, 23, 23, 30), end: date(2026, 12, 24, 5, 0), source: ring),
            FS.SleepSample(start: date(2026, 12, 24, 14, 0), end: date(2026, 12, 24, 14, 30), source: watch),
            FS.SleepSample(start: date(2026, 12, 24, 15, 0), end: date(2026, 12, 24, 14, 0), source: watch),
        ]
        let spans = FS.sleepSpans(samples, calendar: calendar)
        XCTAssertEqual(spans.count, 2, "the night, and the afternoon nap as its own")
        XCTAssertEqual(spans[0].start, date(2026, 12, 23, 22, 50))
        XCTAssertEqual(spans[0].end, date(2026, 12, 24, 6, 35))
        XCTAssertEqual(spans[0].asleepMinutes, 450, accuracy: 0.001)
        let nights = FS.sleepNights(spans: spans, asOf: now, calendar: calendar)
        XCTAssertEqual(nights?.origin, .health)
        XCTAssertEqual(nights?.value.count, 2)
        XCTAssertNil(FS.sleepNights(spans: spans, asOf: back(20), calendar: calendar))
    }

    // MARK: Thalia's values

    func testExchangeDaysAreTheGeorgeOnlyTrack() {
        let history = FS.history(george: george, health: health, hera: [], today: now, calendar: calendar, days: 5)
        let days = FS.exchangeDays(history.georgeOnly)
        XCTAssertEqual(days.count, 5)
        XCTAssertEqual(days.map(\.day), history.georgeOnly.map(\.day))
        let shown = FS.track(history.georgeOnly)
        XCTAssertEqual(days.last?.score, shown.last?.shownScore)
        XCTAssertEqual(days.last?.strength, history.georgeOnly.last?.result.part(.strength)?.rounded)
        XCTAssertTrue(FS.exchangeDays(history.full).isEmpty, "the full score never leaves the device")
        XCTAssertEqual(days.last?.facts, FitnessDayFacts(day: "2026-12-24", score: days.last?.score, strength: days.last?.strength,
                                                        consistency: days.last?.consistency))
    }

    func testFreezeKeepsPastDays() {
        let stored = [FS.ExchangeDay(day: "2026-12-22", score: 50), FS.ExchangeDay(day: "2026-12-24", score: 51),
                      FS.ExchangeDay(day: "2026-09-01", score: 10)]
        let fresh = [FS.ExchangeDay(day: "2026-12-21", score: 40), FS.ExchangeDay(day: "2026-12-22", score: 60),
                     FS.ExchangeDay(day: "2026-12-24", score: 62), FS.ExchangeDay(day: "2026-12-25", score: 70)]
        let kept = FS.freeze(stored: stored, fresh: fresh, today: "2026-12-24")
        XCTAssertEqual(kept, [FS.ExchangeDay(day: "2026-12-21", score: 40), FS.ExchangeDay(day: "2026-12-22", score: 50),
                              FS.ExchangeDay(day: "2026-12-24", score: 62)])
        let encoded = try? JSONEncoder().encode(kept)
        XCTAssertEqual(encoded.flatMap { try? JSONDecoder().decode([FS.ExchangeDay].self, from: $0) }, kept)
    }
}
