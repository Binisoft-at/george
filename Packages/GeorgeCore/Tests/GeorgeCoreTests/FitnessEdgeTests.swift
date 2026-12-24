import XCTest
@testable import GeorgeCore

/// Edge cases of the fitness score: the week's arrow across a restart, a new user's weekly rates, the heart
/// rate medicine, data that never lowers trust, coverage at the line, the kept baseline, stale Hera days,
/// the device cache, the explanation of the George-only score, clock changes and leap days. Made-up people.
final class FitnessEdgeTests: XCTestCase {
    typealias FS = FitnessScore
    let vienna = TimeZone(identifier: "Europe/Vienna")!
    var calendar: Calendar { Calendar.training(timeZone: vienna) }
    var now: Date { date(2026, 12, 22, 20) }

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = vienna
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func daysBack(_ n: Int) -> Date { calendar.addingDays(-n, to: date(2026, 12, 22, 18)) }

    func session(_ date: Date, kind: WorkoutKind = .gym, seconds: Double = 3600, _ blocks: [WorkoutBlock] = []) -> SessionRecord {
        SessionRecord(id: UUID(), date: date, title: "Made-up", kind: kind, durationSeconds: seconds, isCompleted: true,
                      content: WorkoutContent(blocks: blocks))
    }

    // MARK: Over time

    func testTheWeeksChangeNeverSpansARestart() throws {
        // Eight days at 60 with little data, then a first VO₂ max lifts coverage and the score to 75.
        var days = FitnessTrackTests.days(Array(repeating: 60, count: 8), coverage: 0.55)
        days += (8..<22).map { FS.DayResult(day: FitnessTrackTests.day($0), result: FitnessTrackTests.result(75, coverage: 0.85)) }
        let track = FS.track(days)
        XCTAssertEqual(track[8].restart, .newData)
        for index in 8..<15 {
            XCTAssertNil(track[index].weekChange, "day \(index): the jump is \"updated\", never \"improved\"")
            XCTAssertFalse(track[index].showsWeekArrow)
        }
        XCTAssertEqual(try XCTUnwrap(track[15].weekChange), 0, accuracy: 1e-9, "a week after the restart it compares again")
        XCTAssertEqual(try XCTUnwrap(track[7].weekChange), 0, accuracy: 1e-9, "before the restart as usual")
        // The same after a long gap.
        let gap = FS.track([FS.DayResult(day: "2026-10-01", result: FitnessTrackTests.result(50))]
            + (40..<50).map { FS.DayResult(day: FitnessTrackTests.day($0), result: FitnessTrackTests.result(80)) })
        XCTAssertEqual(gap[1].restart, .longGap)
        XCTAssertTrue(gap[1...7].allSatisfy { $0.weekChange == nil })
        XCTAssertNotNil(gap[8].weekChange)
    }

    func testTrackAndBaselineOverALeapDay() throws {
        let days = ["2028-02-27", "2028-02-28", "2028-02-29", "2028-03-01"].enumerated().map { index, day in
            FS.DayResult(day: day, result: FitnessTrackTests.result(index == 3 ? 80 : 60))
        }
        let track = FS.track(days)
        XCTAssertEqual(track.map(\.day), ["2028-02-27", "2028-02-28", "2028-02-29", "2028-03-01"])
        XCTAssertEqual(try XCTUnwrap(track[3].shown), 60 + 20 * FS.smoothing, accuracy: 1e-9, "29 Feb is one day")
        let sparse = FS.track([days[1], days[3]])
        XCTAssertEqual(try XCTUnwrap(sparse[1].shown), 60 + 20 * (1 - pow(1 - FS.smoothing, 2)), accuracy: 1e-9)
        let week = FS.track((0..<8).map { FS.DayResult(day: BinisoftExchange.day("2028-02-22", adding: $0) ?? "", result: FitnessTrackTests.result(70)) })
        XCTAssertEqual(week.last?.day, "2028-02-29")
        XCTAssertEqual(try XCTUnwrap(week.last?.weekChange), 0, accuracy: 1e-9)
    }

    func testTheKeptBaselineNeverMovesOnceSettled() throws {
        let settled = try XCTUnwrap(FS.baseline(FitnessTrackTests.days(Array(repeating: 60, count: 28))))
        XCTAssertTrue(settled.isSettled)
        // Later only the last weeks are at hand, with other scores: made anew they would say 80.
        let later = (40..<100).map { FS.DayResult(day: FitnessTrackTests.day($0), result: FitnessTrackTests.result(80)) }
        XCTAssertEqual(try XCTUnwrap(FS.baseline(later)).score, 80, accuracy: 1e-9)
        XCTAssertEqual(FS.baseline(later, keeping: settled), settled)
        // A provisional one grows from its own first day.
        let provisional = try XCTUnwrap(FS.baseline(FitnessTrackTests.days(Array(repeating: 60, count: 10))))
        let more = FitnessTrackTests.days(Array(repeating: 60, count: 10) + Array(repeating: 70, count: 10))
        let grown = try XCTUnwrap(FS.baseline(more, keeping: provisional))
        XCTAssertEqual(grown.days, 20)
        XCTAssertEqual(grown.score, 65, accuracy: 1e-9)
        XCTAssertEqual(grown.firstDay, provisional.firstDay)
        // Its first days gone from the history: the stored one stays rather than starting later.
        XCTAssertEqual(FS.baseline(Array(more.dropFirst(3)), keeping: provisional), provisional)
        // Another formula version, or nothing stored: made anew.
        var old = settled
        old.version = "gfs-0"
        XCTAssertEqual(try XCTUnwrap(FS.baseline(later, keeping: old)).score, 80, accuracy: 1e-9)
        XCTAssertEqual(FS.baseline(later, keeping: nil), FS.baseline(later))
        XCTAssertNil(FS.baseline([], keeping: nil))
    }

    // MARK: Consistency of a new user

    func testANewUsersWeeksAreRatesOverTheirOwnWeeks() throws {
        let squat = [WorkoutBlock(items: [WorkoutItem(name: "Back Squat", sets: [WorkoutSet(kind: .working, reps: 5, weight: 60, isDone: true)])])]
        // Six days with George: three strength days and 150 minutes of cardio.
        let sessions = [
            session(daysBack(1), squat), session(daysBack(3), squat), session(daysBack(5), squat),
            session(daysBack(2), kind: .cardio, seconds: 3000), session(daysBack(4), kind: .cardio, seconds: 3000),
            session(daysBack(6), kind: .cardio, seconds: 3000),
        ]
        let week = try XCTUnwrap(FS.consistency(of: sessions, asOf: now, calendar: calendar))
        XCTAssertEqual(week.trackedDays, 7)
        XCTAssertEqual(week.aerobicMinutesPerWeek, 150, accuracy: 1e-9, "not 150 spread over four weeks")
        XCTAssertEqual(week.strengthDaysPerWeek, 3, accuracy: 1e-9)
        XCTAssertEqual(week.activeWeeksShare, 1, accuracy: 1e-9)
        var inputs = FS.Inputs()
        week.apply(to: &inputs)
        let part = try XCTUnwrap(FS.compute(inputs).part(.consistency))
        XCTAssertEqual(try XCTUnwrap(part.points), 100, accuracy: 1e-9, "a good first week scores as one")
        XCTAssertEqual(part.confidence, 0.25, accuracy: 1e-9, "but is trusted for one week of four")
        // Two weeks in: the same work over two weeks.
        let twoWeeks = try XCTUnwrap(FS.consistency(of: sessions, asOf: now, calendar: calendar, firstRecord: daysBack(13)))
        XCTAssertEqual(twoWeeks.aerobicMinutesPerWeek, 75, accuracy: 1e-9)
        XCTAssertEqual(twoWeeks.activeWeeksShare, 0.5, accuracy: 1e-9)
        // A first day only: one week, never more than the day's work.
        let first = try XCTUnwrap(FS.consistency(of: [session(daysBack(0), kind: .cardio, seconds: 1800)], asOf: now, calendar: calendar))
        XCTAssertEqual(first.aerobicMinutesPerWeek, 30, accuracy: 1e-9)
        XCTAssertEqual(first.trackedDays, 1)
    }

    // MARK: Trust

    func testAHeartRateMedicineDoesNotLowerTrust() throws {
        let base = FS.Inputs(age: .george(50), sex: .health(.male), vo2max: .health(FS.Reading(35)))
        var medicine = base
        medicine.heartRateMedication = .health(true)
        medicine.restingHeartRate = .health(FS.RestingHeartRate(recentBpm: 52, baselineBpm: 50, days: 40))
        XCTAssertEqual(try XCTUnwrap(FS.compute(base).part(.cardio)).confidence, 0.8, accuracy: 1e-9)
        let cardio = try XCTUnwrap(FS.compute(medicine).part(.cardio))
        XCTAssertEqual(cardio.confidence, 1, accuracy: 1e-9, "VO₂ max counts for the whole part")
        XCTAssertEqual(cardio.components.map(\.measure), [.vo2max])
        XCTAssertEqual(cardio.points, FS.compute(base).part(.cardio)?.points)
        // Recovery: sleep, its timing and HRV are the whole part.
        var nights = medicine
        nights.sleep = .health((0..<14).map { FS.SleepNight(asleepMinutes: 460, midSleepMinute: 200 + Double($0 % 3) * 5) })
        nights.hrv = .health(FS.HRVTrend(recentMs: 50, baselineMs: 50, baselineLogSD: 0.2, days: 40))
        let recovery = try XCTUnwrap(FS.compute(nights).part(.recovery))
        XCTAssertEqual(recovery.components.map(\.measure), [.sleepDuration, .sleepRegularity, .hrv])
        XCTAssertEqual(recovery.confidence, 1, accuracy: 1e-9)
        XCTAssertTrue(recovery.inputs.contains(.heartRateMedication))
    }

    func testPushUpsNeverLowerTheTrustOfTheLifts() throws {
        let lifts: [FS.LiftPattern: FS.Sourced<FS.Lift>] = [.squat: .george(FS.Lift(e1RMKg: 120)), .hinge: .george(FS.Lift(e1RMKg: 160)),
                                                            .push: .george(FS.Lift(e1RMKg: 80))]
        let inputs = FS.Inputs(sex: .george(.male), bodyMass: FS.BodyMass(kg: 80, source: .typedInGeorge), lifts: lifts)
        var withPushUps = inputs
        withPushUps.pushUps = .george(FS.Reading(40, daysAgo: 120))
        let before = try XCTUnwrap(FS.compute(inputs).part(.strength))
        let after = try XCTUnwrap(FS.compute(withPushUps).part(.strength))
        XCTAssertEqual(before.confidence, 1, accuracy: 1e-9)
        XCTAssertEqual(after.confidence, 1, accuracy: 1e-9, "older push-ups on top of fresh lifts")
        XCTAssertGreaterThan(try XCTUnwrap(after.points), try XCTUnwrap(before.points))
        XCTAssertTrue(after.inputs.contains(.pushUps))
    }

    /// Over many random inputs: push-ups and Hera's days only ever add trust.
    func testMoreDataNeverLowersCoverage() {
        var r = FitnessVariantTests.Random(state: 4_242)
        for round in 0..<400 {
            var inputs = FitnessVariantTests.inputs(&r)
            inputs.pushUps = nil
            inputs.heraDays = nil
            let without = FS.compute(inputs)
            var more = inputs
            more.pushUps = .george(FS.Reading(Double.random(in: 0...60, using: &r), daysAgo: Int.random(in: 0...200, using: &r)))
            XCTAssertGreaterThanOrEqual(FS.compute(more).part(.strength)?.confidence ?? 0,
                                        (without.part(.strength)?.confidence ?? 0) - 1e-9, "round \(round)")
            more = inputs
            more.heraDays = .hera((0..<Int.random(in: 1...14, using: &r)).map { n in
                FS.HeraDay(day: String(format: "2026-12-%02d", n + 1), recovery: Int.random(in: 0...100, using: &r),
                           sleep: Int.random(in: 0...100, using: &r))
            })
            XCTAssertGreaterThanOrEqual(FS.compute(more).part(.recovery)?.confidence ?? 0,
                                        (without.part(.recovery)?.confidence ?? 0) - 1e-9, "round \(round)")
            XCTAssertGreaterThanOrEqual(FS.compute(more).coverage, without.coverage - 1e-9, "round \(round)")
        }
    }

    func testAFewHeraDaysDontPushTwoWeeksOfNightsAside() throws {
        func hera(_ count: Int) -> FS.Sourced<[FS.HeraDay]> {
            .hera((1...count).map { FS.HeraDay(day: String(format: "2026-12-%02d", $0), recovery: 90, sleep: 90) })
        }
        var inputs = FitnessScoreTests.person()
        let own = try XCTUnwrap(FS.compute(inputs).part(.recovery))
        inputs.heraDays = hera(4)
        let early = try XCTUnwrap(FS.compute(inputs).part(.recovery))
        XCTAssertEqual(early.components.map(\.measure), own.components.map(\.measure))
        XCTAssertEqual(early.confidence, own.confidence, accuracy: 1e-9)
        // Ten days of Hera are trusted as much: Hera stands in.
        inputs.heraDays = hera(10)
        XCTAssertEqual(FS.compute(inputs).part(.recovery)?.components.map(\.measure), [.heraSleep, .heraRecovery])
        // Hera alone, or against only three short nights: its few days count.
        let alone = try XCTUnwrap(FS.compute(FS.Inputs(heraDays: hera(4))).part(.recovery))
        XCTAssertEqual(alone.components.map(\.measure), [.heraSleep, .heraRecovery])
        XCTAssertEqual(alone.confidence, 0.4, accuracy: 1e-9)
        let short = FS.compute(FS.Inputs(sleep: .health((0..<3).map { _ in FS.SleepNight(asleepMinutes: 400) }), heraDays: hera(5)))
        XCTAssertEqual(short.part(.recovery)?.components.map(\.measure), [.heraSleep, .heraRecovery])
    }

    func testAFresherBodyFatBeatsAStaleWaist() throws {
        var inputs = FS.Inputs(sex: .health(.male), heightCm: .health(FS.Reading(180)), waistCm: .health(FS.Reading(85, daysAgo: 300)),
                               bodyFatPercent: .health(FS.Reading(18, daysAgo: 5)))
        XCTAssertEqual(FS.compute(inputs).part(.body)?.components.map(\.measure), [.bodyFat])
        XCTAssertEqual(try XCTUnwrap(FS.compute(inputs).part(.body)).inputs, [.sex, .bodyFat])
        // Both fresh: waist to height first.
        inputs.waistCm = .health(FS.Reading(85, daysAgo: 30))
        XCTAssertEqual(FS.compute(inputs).part(.body)?.components.map(\.measure), [.waistToHeight])
        XCTAssertEqual(try XCTUnwrap(FS.compute(inputs).part(.body)).inputs, [.height, .waist])
        // Without a sex body fat is trusted 80 %: it still beats a waist of a hundred days (70 %).
        inputs.sex = nil
        inputs.waistCm = .health(FS.Reading(85, daysAgo: 100))
        XCTAssertEqual(FS.compute(inputs).part(.body)?.components.map(\.measure), [.bodyFat])
    }

    // MARK: Coverage, hints and settings

    func testCoverageShownNeverSaysHalfWithoutAScore() {
        func percent(_ coverage: Double) -> Int {
            FS.Result(variant: .full, goal: .fitness, score: nil, exactScore: nil, coverage: coverage, parts: []).coveragePercent
        }
        XCTAssertEqual(percent(0.4999), 49)
        XCTAssertEqual(percent(0.5), 50)
        XCTAssertEqual(percent(0.29), 29)
        XCTAssertEqual(percent(0.55), 55)
        XCTAssertEqual(percent(0.849), 84)
        XCTAssertEqual(percent(0.85), 85)
        XCTAssertEqual(percent(1), 100)
        XCTAssertEqual(percent(0), 0)
        // At exactly half there is a score – and "50 %".
        let half = FS.compute(FS.Inputs(age: .george(40), sex: .health(.male), vo2max: .health(FS.Reading(40)),
                                        restingHeartRate: .health(FS.RestingHeartRate(recentBpm: 60, days: 30)),
                                        aerobicMinutesPerWeek: [.george(200)], strengthDaysPerWeek: [.george(3)], planAdherence: .george(1)))
        XCTAssertEqual(half.coveragePercent, 50)
        XCTAssertNotNil(half.score)
    }

    func testHintsNameOnlyWhatIsMissingFromTheScore() {
        let mass = FS.BodyMass(kg: 80, source: .typedInGeorge)
        // The deadlift and bench press are too old to count: they are asked for again.
        let stale = FS.compute(FS.Inputs(sex: .george(.male), bodyMass: mass, lifts: [
            .squat: .george(FS.Lift(e1RMKg: 100)), .hinge: .george(FS.Lift(e1RMKg: 140, daysAgo: 300)),
            .push: .george(FS.Lift(e1RMKg: 70, daysAgo: 250)),
        ]))
        XCTAssertEqual(stale.hints.first { $0.id == "add_more_lifts" }?.text,
                       "Add a deadlift, bench press or barbell row to your training now and then for a fuller strength picture.")
        // A Health weight older than a year: the weight is what's missing, not the lifts.
        let oldWeight = FS.compute(FS.Inputs(bodyMass: FS.BodyMass(kg: 80, source: .appleHealth, daysAgo: 400),
                                             lifts: [.squat: .george(FS.Lift(e1RMKg: 100))]))
        XCTAssertNil(oldWeight.part(.strength)?.points)
        XCTAssertTrue(oldWeight.hints.contains { $0.id == "add_body_mass" })
        XCTAssertFalse(oldWeight.hints.contains { $0.id == "add_lifts" })
    }

    func testTheScoreSettingsCanBeSet() {
        var extras = SettingsExtras()
        extras.bodyMassTyped = true
        extras.fitnessIncludesBody = false
        let read = SettingsExtras(data: extras.encoded())
        XCTAssertEqual(read.bodyMassTyped, true)
        XCTAssertFalse(read.fitnessIncludesBody)
        extras.bodyMassTyped = nil
        extras.fitnessIncludesBody = true
        XCTAssertNil(extras.bodyMassTyped)
        XCTAssertNil(extras.bool(SettingsExtras.Key.bodyMassTyped), "nil removes the key")
        XCTAssertTrue(extras.fitnessIncludesBody)
    }

    func testRecentHeraDaysDropAStaleFile() throws {
        let days = [
            FS.HeraDay(day: "2026-12-22", recovery: 10), FS.HeraDay(day: "2026-12-09", recovery: 70, sleep: 60),
            FS.HeraDay(day: "2026-12-08", recovery: 50), FS.HeraDay(day: "2026-12-23", recovery: 50),
            FS.HeraDay(day: "not a day", recovery: 50), FS.HeraDay(day: "2026-12-22", recovery: 80, sleep: 75),
        ]
        let recent = try XCTUnwrap(FS.recentHeraDays(days, today: "2026-12-22"))
        XCTAssertEqual(recent.origin, .hera)
        XCTAssertTrue(recent.isHealthDerived)
        XCTAssertEqual(recent.value, [FS.HeraDay(day: "2026-12-09", recovery: 70, sleep: 60), FS.HeraDay(day: "2026-12-22", recovery: 80, sleep: 75)])
        XCTAssertNil(FS.recentHeraDays([FS.HeraDay(day: "2026-11-01", recovery: 80)], today: "2026-12-22"), "a stale file counts no more")
        XCTAssertNil(FS.recentHeraDays(days, today: "not a day"))
        XCTAssertEqual(FS.recentHeraDays(days, today: "2026-12-22", window: 1)?.value.map(\.day), ["2026-12-22"])
    }

    // MARK: The cache, the explanation, the clock

    func testResultsRoundTripAsACacheOnTheDevice() throws {
        let result = FS.compute(FitnessScoreTests.person(goal: .endurance))
        let data = try JSONEncoder().encode(result)
        XCTAssertEqual(try JSONDecoder().decode(FS.Result.self, from: data), result)
        let empty = FS.compute(FS.Inputs(), variant: .georgeOnly)
        XCTAssertEqual(try JSONDecoder().decode(FS.Result.self, from: try JSONEncoder().encode(empty)), empty)
        let day = FS.DayResult(day: "2026-12-22", result: result)
        XCTAssertEqual(try JSONDecoder().decode(FS.DayResult.self, from: try JSONEncoder().encode(day)), day)
        let shown = FS.track([day])
        XCTAssertEqual(try JSONDecoder().decode([FS.ShownDay].self, from: try JSONEncoder().encode(shown)), shown)
        XCTAssertEqual(shown.first?.id, "2026-12-22")
        XCTAssertEqual(result.parts.map(\.id), FS.Part.allCases)
        // An unknown goal is refused, not guessed.
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: #""goal":"endurance""#, with: #""goal":"yoga""#)
        XCTAssertNotEqual(text, String(decoding: data, as: UTF8.self))
        XCTAssertThrowsError(try JSONDecoder().decode(FS.Result.self, from: Data(text.utf8)))
    }

    func testTheExplanationOfTheGeorgeOnlyScoreListsItsOwnPartsAndWeights() throws {
        let own = FS.explanation(goal: .strength, variant: .georgeOnly)
        XCTAssertEqual(own.sections.compactMap(\.part), [.strength, .consistency])
        XCTAssertEqual(own.section(.strength)?.weights.first { $0.goal == .strength }?.percent, 67)
        XCTAssertEqual(own.section(.consistency)?.weights.first { $0.goal == .strength }?.percent, 33)
        XCTAssertEqual(own.section(.strength)?.weights.first { $0.goal == .fitness }?.percent, 50)
        XCTAssertTrue(own.intro.hasPrefix("Your George-only fitness score combines two parts – strength and consistency – into one number from 0 to 100."))
        XCTAssertTrue(own.section(.strength)?.uses.contains { $0.contains("never one from Apple Health") } == true)
        for text in own.sections.compactMap({ $0.part == nil ? nil : $0 }).flatMap(\.uses) {
            XCTAssertFalse(text.contains("Apple Watch") || text.contains("Hera"), text)
        }
        // Without the body part: four parts, renormalised, still 100 % in whole percents.
        let noBody = FS.explanation(goal: .fitness, includesBody: false)
        XCTAssertNil(noBody.section(.body))
        XCTAssertEqual(noBody.sections.compactMap(\.part).map { part in noBody.section(part)?.weights.first { $0.goal == .fitness }?.percent },
                       [35, 24, 23, 18])
        XCTAssertTrue(noBody.intro.contains("four parts – cardio, strength, consistency and recovery"))
        XCTAssertTrue(FS.explanation().intro.contains("five parts – cardio, strength, consistency, body and recovery"))
        // Every variant, switch and goal adds up to 100, each within a point of the exact weight.
        for variant in FS.Variant.allCases {
            for body in [true, false] {
                let explanation = FS.explanation(variant: variant, includesBody: body)
                for goal in TrainingGoal.allCases {
                    let exact = FS.weights(for: goal, parts: FS.parts(variant, includesBody: body))
                    var total = 0
                    for section in explanation.sections {
                        guard let part = section.part, let percent = section.weights.first(where: { $0.goal == goal })?.percent else { continue }
                        XCTAssertEqual(Double(percent), (exact[part] ?? 0) * 100, accuracy: 1, "\(variant) \(body) \(goal) \(part)")
                        total += percent
                    }
                    XCTAssertEqual(total, 100, "\(variant) \(body) \(goal)")
                }
            }
        }
    }

    func testMidSleepAcrossTheClockChanges() throws {
        // Vienna, 29 March 2026: 02:00 becomes 03:00. Seven real hours from 23:00; the middle is 03:30.
        let spring = FS.SleepNight(asleepMinutes: 420, start: date(2026, 3, 28, 23), end: date(2026, 3, 29, 7), timeZone: vienna)
        XCTAssertEqual(try XCTUnwrap(spring.midSleepMinute), 210, accuracy: 1e-6)
        // 25 October 2026: 03:00 becomes 02:00. Nine real hours from 23:00; the middle is 02:30.
        let autumn = FS.SleepNight(asleepMinutes: 520, start: date(2026, 10, 24, 23), end: date(2026, 10, 25, 7), timeZone: vienna)
        XCTAssertEqual(try XCTUnwrap(autumn.midSleepMinute), 150, accuracy: 1e-6)
    }
}
