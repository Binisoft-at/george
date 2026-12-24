import XCTest
@testable import GeorgeCore

/// Score inputs from George's own records and the daily Health signals. Made-up workouts only.
final class FitnessBuildersTests: XCTestCase {
    typealias FS = FitnessScore
    let vienna = TimeZone(identifier: "Europe/Vienna")!
    var calendar: Calendar { Calendar.training(timeZone: vienna) }
    var now: Date { date(2026, 12, 22, 20) }

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 18, _ min: Int = 0) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = vienna
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func daysBack(_ n: Int, hour: Int = 18) -> Date {
        calendar.addingDays(-n, to: date(2026, 12, 22, hour))
    }

    func set(_ reps: Int, _ kg: Double?, done: Bool = true, kind: SetKind = .working, rir: Int? = nil) -> WorkoutSet {
        WorkoutSet(kind: kind, reps: reps, weight: kg, isDone: done, rir: rir)
    }

    func session(_ date: Date, kind: WorkoutKind = .gym, seconds: Double = 3600, _ blocks: [WorkoutBlock]) -> SessionRecord {
        SessionRecord(id: UUID(), date: date, title: "Made-up", kind: kind, durationSeconds: seconds, isCompleted: true,
                      content: WorkoutContent(blocks: blocks))
    }

    func lifting(_ date: Date, _ items: [WorkoutItem]) -> SessionRecord {
        session(date, items.map { WorkoutBlock(items: [$0]) })
    }

    // MARK: Lift patterns

    func testLiftPatternsFromLibraryIDsAndNames() {
        func match(_ id: String?, _ name: String) -> String? {
            FS.liftPattern(exerciseID: id, name: name).map { "\($0.pattern.rawValue) \($0.factor)" }
        }
        XCTAssertEqual(match("fedb:Barbell_Squat", "Barbell Squat"), "squat 1.0")
        XCTAssertEqual(match("fedb:Front_Barbell_Squat", "Front Barbell Squat"), "squat 1.15")
        XCTAssertEqual(match("fedb:Trap_Bar_Deadlift", "Trap Bar Deadlift"), "hinge 1.0")
        XCTAssertEqual(match("fedb:Barbell_Bench_Press_-_Medium_Grip", "x"), "push 1.0")
        XCTAssertEqual(match("fedb:Standing_Military_Press", "Standing Military Press"), "push 1.33")
        XCTAssertEqual(match("fedb:Bent_Over_Barbell_Row", "Bent Over Barbell Row"), "pull 1.0")
        // Plain names, any case and punctuation; a few German ones.
        XCTAssertEqual(match(nil, "Back Squat"), "squat 1.0")
        XCTAssertEqual(match("custom:1", "  front-squat "), "squat 1.15")
        XCTAssertEqual(match(nil, "Deadlift"), "hinge 1.0")
        XCTAssertEqual(match(nil, "Bench Press"), "push 1.0")
        XCTAssertEqual(match(nil, "OHP"), "push 1.33")
        XCTAssertEqual(match(nil, "Pendlay Row"), "pull 1.0")
        XCTAssertEqual(match(nil, "Kniebeuge"), "squat 1.0")
        XCTAssertEqual(match(nil, "Kreuzheben"), "hinge 1.0")
        XCTAssertEqual(match(nil, "Bankdrücken"), "push 1.0")
        // Machines, dumbbells and variations are left out of version 1.
        for name in ["Dumbbell Bench Press", "Romanian Deadlift", "Leg Press", "Smith Machine Squat", "Goblet Squat", "Incline Bench Press"] {
            XCTAssertNil(match(nil, name), name)
        }
        XCTAssertNil(match("fedb:Smith_Machine_Squat", "Smith Machine Squat"))
        XCTAssertTrue(FS.isPushUp(exerciseID: "fedb:Pushups", name: "Pushups"))
        XCTAssertTrue(FS.isPushUp(exerciseID: nil, name: "Push-ups"))
        XCTAssertTrue(FS.isPushUp(exerciseID: nil, name: "push up"))
        XCTAssertFalse(FS.isPushUp(exerciseID: "fedb:Incline_Push-Up", name: "Incline Push-Up"))
    }

    func testBestLiftsTakeTheBestDoneWorkingSetOf1To10Reps() throws {
        let sessions = [
            lifting(daysBack(3), [
                WorkoutItem(exerciseID: "fedb:Barbell_Squat", name: "Back Squat", sets: [
                    set(1, 120, kind: .warmup), set(5, 100), set(12, 140), set(3, 130, done: false),
                ]),
                WorkoutItem(name: "Bench Press", sets: [set(8, 80, rir: 2), set(8, 85, rir: 4)]),
                WorkoutItem(name: "Barbell Row", sets: [set(5, 200)], equipment: "Resistance band"),
            ]),
            lifting(daysBack(20), [WorkoutItem(name: "Front Squat", sets: [set(3, 90)])]),
            lifting(daysBack(100), [WorkoutItem(name: "Back Squat", sets: [set(1, 200)]), WorkoutItem(name: "Deadlift", sets: [set(1, 220)])]),
            lifting(daysBack(-2), [WorkoutItem(name: "Deadlift", sets: [set(1, 250)])]),
        ]
        let best = FS.bestLifts(in: sessions, asOf: now, calendar: calendar)
        XCTAssertEqual(Set(best.keys), [.squat, .push], "deadlifts only outside the 12 weeks or in the future, the band row never")
        let squat = try XCTUnwrap(best[.squat])
        XCTAssertEqual(squat.origin, .george)
        XCTAssertEqual(squat.value.e1RMKg, 100 * (1 + 5.0 / 30), accuracy: 1e-9, "beats the front squat's 90 × 1.1 × 1.15")
        XCTAssertEqual(squat.value.daysAgo, 3)
        XCTAssertEqual(squat.value.exercise, "Back Squat")
        // Reps in reserve count when the total stays ≤ 10: 8 + 2 = 10 at 80 kg beats 8 at 85 kg (8 + 4 is too many).
        XCTAssertEqual(try XCTUnwrap(best[.push]).value.e1RMKg, max(80 * (1 + 10.0 / 30), 85 * (1 + 8.0 / 30)), accuracy: 1e-9)
        // A shorter window keeps only what is in it.
        XCTAssertEqual(Set(FS.bestLifts(in: sessions, asOf: now, calendar: calendar, weeks: 1).keys), [.squat, .push])
        let front = FS.bestLifts(in: [sessions[1]], asOf: now, calendar: calendar)[.squat]
        XCTAssertEqual(try XCTUnwrap(front).value.e1RMKg, 90 * 1.1 * 1.15, accuracy: 1e-9)
        XCTAssertTrue(FS.bestLifts(in: [], asOf: now, calendar: calendar).isEmpty)
    }

    func testBestPushUpsWithoutAddedWeight() throws {
        let sessions = [
            lifting(daysBack(2), [WorkoutItem(name: "Push-ups", sets: [set(25, nil), set(30, 10), set(28, nil, done: false)])]),
            lifting(daysBack(9), [WorkoutItem(exerciseID: "fedb:Pushups", name: "Pushups", sets: [set(22, 0)])]),
            lifting(daysBack(200), [WorkoutItem(name: "Push-ups", sets: [set(60, nil)])]),
        ]
        let best = try XCTUnwrap(FS.bestPushUps(in: sessions, asOf: now, calendar: calendar))
        XCTAssertEqual(best.value, FS.Reading(25, daysAgo: 2))
        XCTAssertEqual(best.origin, .george)
        XCTAssertNil(FS.bestPushUps(in: [sessions[2]], asOf: now, calendar: calendar))
    }

    // MARK: Consistency

    func testConsistencyFromGeorgesSessions() throws {
        let gym = [WorkoutBlock(items: [WorkoutItem(name: "Back Squat", sets: [set(5, 100)])])]
        let withParts = [
            WorkoutBlock(items: [WorkoutItem(name: "Bench Press", sets: [set(5, 70)])], part: .strength),
            WorkoutBlock(items: [WorkoutItem(name: "Bike", kind: .cardio, mode: .time,
                                             sets: [WorkoutSet(targetSeconds: 1200, isDone: true)], restSeconds: 0,
                                             phase: CardioPhase(kind: .easy))], part: .cardio),
        ]
        let run = session(daysBack(2), kind: .cardio, seconds: 2400, [])
        let sessions = [
            session(daysBack(1, hour: 7), gym), session(daysBack(1, hour: 19), gym), session(daysBack(8), gym), session(daysBack(15), gym),
            run, session(daysBack(5), withParts), session(daysBack(40), gym), session(daysBack(-3), gym),
        ]
        let c = try XCTUnwrap(FS.consistency(of: sessions, asOf: now, calendar: calendar, vigorous: { $0.id == run.id }))
        // The run counts twice (vigorous), the cardio part 20 minutes: (80 + 20) / 4 weeks.
        XCTAssertEqual(c.aerobicMinutesPerWeek, 25, accuracy: 1e-9)
        // Days with strength work: 21, 14, 7 Dec and the workout with parts on 17 Dec – 4 days in 4 weeks.
        XCTAssertEqual(c.strengthDaysPerWeek, 1, accuracy: 1e-9)
        XCTAssertEqual(c.strengthDays, ["2026-12-21", "2026-12-14", "2026-12-07", "2026-12-17"])
        // Weeks back 0, 1, 2 and 5 had a workout – of the 6 weeks since the first record (41 days).
        XCTAssertEqual(c.activeWeeksShare, 4.0 / 6, accuracy: 1e-9)
        XCTAssertEqual(c.trackedDays, 41)
        let longer = try XCTUnwrap(FS.consistency(of: sessions, asOf: now, calendar: calendar, firstRecord: date(2025, 12, 22)))
        XCTAssertEqual(longer.trackedDays, 366)
        XCTAssertEqual(longer.activeWeeksShare, 0.5, accuracy: 1e-9, "a year with George: weeks 0, 1, 2 and 5 of the last 8")
        XCTAssertNil(FS.consistency(of: [], asOf: now, calendar: calendar))
        XCTAssertNil(FS.consistency(of: [session(daysBack(-3), gym)], asOf: now, calendar: calendar), "only future workouts")
        // Into the inputs: George's own entries replaced, Health's kept.
        var inputs = FS.Inputs(aerobicMinutesPerWeek: [.george(999), .health(30)], strengthDaysPerWeek: [.george(9)])
        c.apply(to: &inputs)
        XCTAssertEqual(inputs.aerobicMinutesPerWeek, [.health(30), .george(25)])
        XCTAssertEqual(inputs.strengthDaysPerWeek, [.george(1)])
        XCTAssertEqual(inputs.activeWeeksShare, .george(4.0 / 6))
        XCTAssertEqual(inputs.trackedDays, .george(41))
        XCTAssertFalse(inputs.withoutHealthData().aerobicMinutesPerWeek.contains { $0.origin == .health })
    }

    func testOutsideWorkoutsFromHealthAreTaggedAndNotCountedTwice() {
        let workouts = [
            ExternalWorkout(activity: "running", name: "Running", start: daysBack(3), durationSeconds: 1800, effort: 8),
            ExternalWorkout(activity: "cycling", name: "Cycling", start: daysBack(10), durationSeconds: 2700),
            ExternalWorkout(activity: "yoga", name: "Yoga", start: daysBack(4), durationSeconds: 3600),
            ExternalWorkout(activity: "strength", name: "Strength Training", start: daysBack(1), durationSeconds: 3600),
            ExternalWorkout(activity: "functional-strength", name: "Functional Strength", start: daysBack(6), durationSeconds: 2400),
            ExternalWorkout(activity: "running", name: "Running", start: daysBack(40), durationSeconds: 3600),
        ]
        let outside = FS.outsideConsistency(workouts, asOf: now, calendar: calendar, georgeStrengthDays: ["2026-12-21"])
        XCTAssertEqual(outside.aerobicMinutesPerWeek, .health((60 + 45) / 4.0))
        XCTAssertEqual(outside.strengthDaysPerWeek, .health(0.25))
        XCTAssertTrue(outside.aerobicMinutesPerWeek.isHealthDerived)
    }

    func testPlanAdherenceFromTheWeeklyGoal() throws {
        let weeks = [FS.PlanWeek(goal: 3, days: 3), FS.PlanWeek(goal: 3, days: 1), FS.PlanWeek(goal: 3, days: 5),
                     FS.PlanWeek(goal: 3, days: 0, isBreak: true)]
        XCTAssertEqual(try XCTUnwrap(FS.planAdherence(weeks)), 7.0 / 9, accuracy: 1e-9)
        XCTAssertNil(FS.planAdherence([]))
        XCTAssertNil(FS.planAdherence([FS.PlanWeek(goal: 0, days: 2)]))
    }

    // MARK: Health signals

    func testRestingHeartRateHRVAndSleepFromTheDailySignals() throws {
        let signals = (0..<70).map { back -> DailyHealthSignal in
            DailyHealthSignal(day: calendar.startOfDay(for: daysBack(back)), hrvMs: back < 7 ? 40 : 50,
                              restingHeartRate: back < 7 ? 60 : 55, sleepHours: back < 20 ? 7 : nil)
        }
        let rhr = try XCTUnwrap(FS.restingHeartRate(from: signals, asOf: now, calendar: calendar))
        XCTAssertEqual(rhr.origin, .health)
        XCTAssertEqual(rhr.value, FS.RestingHeartRate(recentBpm: 60, baselineBpm: 55, days: 60))
        let hrv = try XCTUnwrap(FS.hrv(from: signals, asOf: now, calendar: calendar))
        XCTAssertEqual(hrv.value.recentMs, 40, accuracy: 1e-9)
        XCTAssertEqual(hrv.value.days, 60)
        XCTAssertEqual(hrv.value.baselineMs, exp((7 * log(40.0) + 53 * log(50.0)) / 60), accuracy: 1e-9)
        XCTAssertGreaterThan(hrv.value.baselineLogSD ?? 0, 0)
        let nights = try XCTUnwrap(FS.sleepNights(from: signals, asOf: now, calendar: calendar))
        XCTAssertEqual(nights.value.count, 14)
        XCTAssertEqual(nights.value.first?.asleepMinutes, 420)
        // The recovery part from them: HRV 20 % under the usual scores lower than as usual.
        let below = FS.compute(FS.Inputs(hrv: hrv)).part(.recovery)?.points ?? 100
        XCTAssertLessThan(below, 100)
        // Too little: no reading.
        let few = Array(signals.prefix(5))
        XCTAssertNil(FS.hrv(from: few, asOf: now, calendar: calendar))
        XCTAssertNil(FS.restingHeartRate(from: few, asOf: now, calendar: calendar)?.value.baselineBpm)
        let stale = signals.filter { calendar.daysBetween($0.day, now) >= 7 }
        XCTAssertNil(FS.restingHeartRate(from: stale, asOf: now, calendar: calendar), "nothing in the last week")
        XCTAssertNil(FS.sleepNights(from: [], asOf: now, calendar: calendar))
    }

    func testMidSleepIsALocalClockTime() throws {
        let night = FS.SleepNight(asleepMinutes: 450, start: date(2026, 12, 21, 23), end: date(2026, 12, 22, 7), timeZone: vienna)
        XCTAssertEqual(try XCTUnwrap(night.midSleepMinute), 180, accuracy: 1e-6)
        let late = FS.SleepNight(asleepMinutes: 100, start: date(2026, 12, 21, 22), end: date(2026, 12, 22, 0), timeZone: vienna)
        XCTAssertEqual(try XCTUnwrap(late.midSleepMinute), 23 * 60, accuracy: 1e-6)
        let utc = FS.SleepNight(asleepMinutes: 450, start: date(2026, 12, 21, 23), end: date(2026, 12, 22, 7),
                                timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertEqual(try XCTUnwrap(utc.midSleepMinute), 120, accuracy: 1e-6)
    }

    // MARK: Settings and the whole way

    func testSettingsForTheScore() {
        var extras = SettingsExtras()
        XCTAssertNil(extras.bodyMassTyped)
        XCTAssertTrue(extras.fitnessIncludesBody)
        extras.set(true, for: SettingsExtras.Key.bodyMassTyped)
        extras.set(false, for: SettingsExtras.Key.fitnessIncludesBody)
        let read = SettingsExtras(data: extras.encoded())
        XCTAssertEqual(read.bodyMassTyped, true)
        XCTAssertFalse(read.fitnessIncludesBody)
        XCTAssertEqual(SettingsExtras.Key.bodyMassTyped, "bodyMass.typed")
        XCTAssertEqual(SettingsExtras.Key.fitnessIncludesBody, "fitness.includeBody")
    }

    func testAGeorgeOnlyScoreFromGeorgesRecordsAlone() throws {
        var sessions: [SessionRecord] = []
        for week in 0..<6 {
            sessions.append(lifting(daysBack(week * 7 + 1), [
                WorkoutItem(name: "Back Squat", sets: [set(5, 100 + Double(week))]),
                WorkoutItem(name: "Deadlift", sets: [set(5, 130)]),
                WorkoutItem(name: "Bench Press", sets: [set(5, 70)]),
            ]))
            sessions.append(session(daysBack(week * 7 + 3), kind: .cardio, seconds: 2700, []))
            sessions.append(lifting(daysBack(week * 7 + 5), [WorkoutItem(name: "Barbell Row", sets: [set(8, 60)])]))
        }
        var inputs = FS.Inputs(goal: .strength, bodyMass: FS.BodyMass.fromSettings(kg: 78, typed: true))
        inputs.lifts = FS.bestLifts(in: sessions, asOf: now, calendar: calendar)
        try XCTUnwrap(FS.consistency(of: sessions, asOf: now, calendar: calendar)).apply(to: &inputs)
        // A Health reading on top changes nothing for George-only.
        inputs.vo2max = .health(FS.Reading(44))
        let own = FS.compute(inputs, variant: .georgeOnly)
        XCTAssertNotNil(own.score)
        // Without a sex the tables fit less well: strength is trusted 80 %, so coverage is 2/3 × 0.8 + 1/3.
        XCTAssertEqual(own.coverage, 2.0 / 3 * 0.8 + 1.0 / 3, accuracy: 1e-9)
        XCTAssertFalse(own.usesHealthData)
        let used = try XCTUnwrap(own.part(.strength)?.inputs)
        XCTAssertEqual(used.first, .bodyMass)
        XCTAssertEqual(used.filter { [.squat, .hinge, .push, .pull].contains($0) }.count, 3, "the best three of four")
    }
}
