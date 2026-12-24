import XCTest
@testable import GeorgeCore

/// The fitness score "gfs-1" (docs/PLAN-2.0.md §1): parts, weights, renormalisation, coverage, bands and
/// the body-weight rule. Made-up people only.
final class FitnessScoreTests: XCTestCase {
    typealias FS = FitnessScore

    /// A made-up person with a bit of everything.
    static func person(goal: TrainingGoal = .fitness) -> FS.Inputs {
        FS.Inputs(
            goal: goal, age: .george(35), sex: .health(.female),
            bodyMass: FS.BodyMass(kg: 62, source: .appleHealth, daysAgo: 2),
            heightCm: .health(FS.Reading(168)), waistCm: .health(FS.Reading(74, daysAgo: 10)),
            vo2max: .health(FS.Reading(36, daysAgo: 5)),
            restingHeartRate: .health(FS.RestingHeartRate(recentBpm: 58, baselineBpm: 57, days: 50)),
            hrv: .health(FS.HRVTrend(recentMs: 48, baselineMs: 50, baselineLogSD: 0.2, days: 50)),
            sleep: .health((0..<14).map { FS.SleepNight(asleepMinutes: 450 + Double($0 % 3) * 10, midSleepMinute: 180 + Double($0 % 4) * 10) }),
            lifts: [.squat: .george(FS.Lift(e1RMKg: 80, daysAgo: 3)), .hinge: .george(FS.Lift(e1RMKg: 95)),
                    .push: .george(FS.Lift(e1RMKg: 45))],
            pushUps: .george(FS.Reading(15)), aerobicMinutesPerWeek: [.george(90), .health(40)],
            strengthDaysPerWeek: [.george(2)], planAdherence: .george(0.8), trackedDays: .george(200))
    }

    // MARK: Weights and bands

    func testGoalWeightsSumToOneForEveryGoalVariantAndBodySwitch() {
        for goal in TrainingGoal.allCases {
            let weights = FS.weights(for: goal)
            XCTAssertEqual(Set(weights.keys), Set(FS.Part.allCases), "\(goal)")
            XCTAssertEqual(weights.values.reduce(0, +), 1, accuracy: 1e-9, "\(goal)")
            XCTAssertTrue(weights.values.allSatisfy { $0 > 0 })
            for variant in FS.Variant.allCases {
                for body in [true, false] {
                    let parts = FS.parts(variant, includesBody: body)
                    let renormalised = FS.weights(for: goal, parts: parts)
                    XCTAssertEqual(renormalised.values.reduce(0, +), 1, accuracy: 1e-9, "\(goal) \(variant) \(body)")
                    XCTAssertEqual(Set(renormalised.keys), Set(parts))
                    // The order of the parts' weights stays the same after renormalising.
                    for a in parts { for b in parts where (weights[a] ?? 0) > (weights[b] ?? 0) {
                        XCTAssertGreaterThan(renormalised[a] ?? 0, renormalised[b] ?? 0)
                    } }
                }
            }
            var inputs = Self.person(goal: goal)
            let result = FS.compute(inputs)
            XCTAssertEqual(result.parts.reduce(0) { $0 + $1.weight }, 1, accuracy: 1e-9)
            inputs.includesBody = false
            XCTAssertEqual(FS.compute(inputs).parts.reduce(0) { $0 + $1.weight }, 1, accuracy: 1e-9)
        }
        // The goal changes what counts: strength leans on lifts, fitness on cardio.
        XCTAssertEqual(FS.weights(for: .strength)[.strength], 0.40)
        XCTAssertEqual(FS.weights(for: .fitness)[.cardio], 0.30)
        XCTAssertEqual(FS.parts(.georgeOnly), [.strength, .consistency])
        XCTAssertEqual(FS.weights(for: .fitness, parts: [.strength, .consistency])[.strength] ?? 0, 0.5, accuracy: 1e-9)
    }

    func testBandBoundaries() {
        let cases: [(Int, FS.Band)] = [(100, .excellent), (85, .excellent), (84, .strong), (70, .strong), (69, .solid),
                                        (55, .solid), (54, .building), (40, .building), (39, .gettingStarted), (0, .gettingStarted)]
        for (score, band) in cases {
            XCTAssertEqual(FS.Band(score: score), band, "\(score)")
            XCTAssertEqual(HeraFitnessBand(score: score).rawValue, band.rawValue, "\(score)")
        }
        for score in 0...100 {
            XCTAssertEqual(FS.Band(score: score).rawValue, HeraFitnessBand(score: score).rawValue)
            XCTAssertGreaterThanOrEqual(score, FS.Band(score: score).lowerBound)
        }
        XCTAssertEqual(FS.Band.allCases.map(\.title), ["Excellent", "Strong", "Solid", "Building", "Getting started"])
        XCTAssertEqual(FS.Band.allCases.map(\.rawValue), HeraFitnessBand.allCases.map(\.rawValue))
    }

    // MARK: Cardio

    func testBetterVO2MaxGivesHigherCardio() {
        for sex in [FS.Sex.female, .male, nil] {
            for age in [22, 35, 47, 58, 66, 79] {
                var last = -1.0
                for vo2 in stride(from: 15.0, through: 70, by: 2.5) {
                    var inputs = FS.Inputs(age: .george(age))
                    inputs.sex = sex.map { .health($0) }
                    inputs.vo2max = .health(FS.Reading(vo2))
                    let points = FS.compute(inputs).part(.cardio)?.points ?? -1
                    XCTAssertGreaterThanOrEqual(points, last, "\(String(describing: sex)) \(age) \(vo2)")
                    XCTAssertTrue((0...100).contains(points))
                    last = points
                }
                XCTAssertEqual(last, 100, "the top is 100")
            }
        }
        // Strictly higher in the middle of the range.
        func cardio(_ vo2: Double) -> Double {
            FS.compute(FS.Inputs(age: .george(30), sex: .health(.male), vo2max: .health(FS.Reading(vo2)))).part(.cardio)?.points ?? 0
        }
        XCTAssertLessThan(cardio(35), cardio(40))
        XCTAssertLessThan(cardio(40), cardio(45))
    }

    func testVO2PointsMatchTheFriendCheckPoints() {
        // Men 20–29 (FRIEND 2022): the median is 60 points, the 10th percentile about 19, the 90th about 91.
        XCTAssertEqual(FS.vo2Points(46.5, age: 25, sex: .male), 60, accuracy: 0.01)
        XCTAssertEqual(FS.vo2Points(28.6, age: 25, sex: .male), 19, accuracy: 1.5)
        XCTAssertEqual(FS.vo2Points(58.6, age: 25, sex: .male), 91, accuracy: 1.5)
        XCTAssertEqual(FS.vo2Points(36.6, age: 25, sex: .female), 60, accuracy: 0.01)
        // Older people need less for the same points; no jump at a birthday.
        XCTAssertGreaterThan(FS.vo2Points(35, age: 55, sex: .male), FS.vo2Points(35, age: 35, sex: .male))
        XCTAssertEqual(FS.vo2Points(40, age: 39, sex: .male), FS.vo2Points(40, age: 40, sex: .male), accuracy: 2)
        // Without a sex, the middle of the two.
        let middle = FS.vo2Points(40, age: 30, sex: nil)
        XCTAssertLessThan(middle, FS.vo2Points(40, age: 30, sex: .female))
        XCTAssertGreaterThan(middle, FS.vo2Points(40, age: 30, sex: .male))
    }

    func testLowerRestingHeartRateGivesHigherCardioAndMedicationLeavesItOut() {
        var last = 101.0
        for bpm in stride(from: 45.0, through: 95, by: 5) {
            let points = FS.compute(FS.Inputs(restingHeartRate: .health(FS.RestingHeartRate(recentBpm: bpm, baselineBpm: bpm, days: 30))))
                .part(.cardio)?.points ?? -1
            XCTAssertLessThanOrEqual(points, last)
            last = points
        }
        var inputs = Self.person()
        let with = FS.compute(inputs).part(.cardio)
        XCTAssertTrue(with?.components.contains { $0.measure == .restingHeartRate } == true)
        inputs.heartRateMedication = .health(true)
        let without = FS.compute(inputs)
        XCTAssertFalse(without.part(.cardio)?.components.contains { $0.measure == .restingHeartRate } ?? true)
        XCTAssertFalse(without.part(.recovery)?.components.contains { $0.measure == .restingHeartRateChange } ?? true)
        XCTAssertTrue(without.part(.cardio)?.inputs.contains(.heartRateMedication) == true)
        XCTAssertFalse(without.hints.contains { $0.id == "add_resting_hr" })
        // Resting heart rate alone gives a cardio part with low confidence.
        let alone = FS.compute(FS.Inputs(restingHeartRate: .health(FS.RestingHeartRate(recentBpm: 60, baselineBpm: 60, days: 30))))
        XCTAssertEqual(alone.part(.cardio)?.confidence ?? 0, 0.2, accuracy: 1e-9)
    }

    func testOldVO2MaxCountsLessAndTooOldNotAtAll() {
        func confidence(_ days: Int) -> Double {
            FS.compute(FS.Inputs(age: .george(40), sex: .health(.male), vo2max: .health(FS.Reading(40, daysAgo: days))))
                .part(.cardio)?.confidence ?? 0
        }
        XCTAssertEqual(confidence(10), 0.8, accuracy: 1e-9)
        XCTAssertEqual(confidence(60), 0.8 * 0.7, accuracy: 1e-9)
        XCTAssertEqual(confidence(150), 0.8 * 0.4, accuracy: 1e-9)
        XCTAssertEqual(confidence(200), 0)
        // No age: compared with 40-year-olds, trusted less.
        let noAge = FS.compute(FS.Inputs(sex: .health(.male), vo2max: .health(FS.Reading(40))))
        XCTAssertEqual(noAge.part(.cardio)?.confidence ?? 0, 0.8 * 0.7, accuracy: 1e-9)
        XCTAssertEqual(noAge.part(.cardio)?.points ?? 0, FS.vo2Points(40, age: 40, sex: .male), accuracy: 1e-9)
        XCTAssertTrue(noAge.hints.contains { $0.id == "add_age" })
    }

    // MARK: Strength

    func testStrongerLiftsGiveHigherStrengthAndHeavierBodyLower() {
        func strength(squat: Double, kg: Double = 80, sex: FS.Sex? = .male) -> Double {
            FS.compute(FS.Inputs(sex: sex.map { .health($0) }, bodyMass: FS.BodyMass(kg: kg, source: .typedInGeorge),
                                 lifts: [.squat: .george(FS.Lift(e1RMKg: squat))])).part(.strength)?.points ?? -1
        }
        var last = -1.0
        for squat in stride(from: 20.0, through: 260, by: 10) {
            let points = strength(squat: squat)
            XCTAssertGreaterThanOrEqual(points, last)
            last = points
        }
        XCTAssertEqual(last, 100)
        XCTAssertLessThan(strength(squat: 120, kg: 100), strength(squat: 120, kg: 70))
        // The ladder: 1.5 × body weight is intermediate (60) for men, 1.25 × for women.
        XCTAssertEqual(strength(squat: 120, kg: 80), 60, accuracy: 1e-9)
        XCTAssertEqual(strength(squat: 75, kg: 60, sex: .female), 60, accuracy: 1e-9)
    }

    func testBestThreeOfFourPatternsAndPatternConfidence() {
        let mass = FS.BodyMass(kg: 80, source: .typedInGeorge)
        // Intermediate squat (60), hinge (60), bench (60) and a weak row: the row doesn't count.
        let four = FS.Inputs(sex: .george(.male), bodyMass: mass, lifts: [
            .squat: .george(FS.Lift(e1RMKg: 120)), .hinge: .george(FS.Lift(e1RMKg: 160)),
            .push: .george(FS.Lift(e1RMKg: 80)), .pull: .george(FS.Lift(e1RMKg: 20)),
        ])
        let lifts = FS.compute(four).part(.strength)
        XCTAssertEqual(lifts?.points ?? 0, 60, accuracy: 1e-9)
        XCTAssertEqual(lifts?.inputs, [.sex, .bodyMass, .squat, .hinge, .push])
        XCTAssertEqual(lifts?.confidence ?? 0, 1, accuracy: 1e-9)
        func confidence(_ patterns: [FS.LiftPattern]) -> Double {
            let lifts = Dictionary(uniqueKeysWithValues: patterns.map { ($0, FS.Sourced.george(FS.Lift(e1RMKg: 100))) })
            return FS.compute(FS.Inputs(sex: .george(.male), bodyMass: mass, lifts: lifts)).part(.strength)?.confidence ?? 0
        }
        XCTAssertEqual(confidence([.squat]), 0.5, accuracy: 1e-9)
        XCTAssertEqual(confidence([.squat, .push]), 0.75, accuracy: 1e-9)
        XCTAssertEqual(confidence([.squat, .push, .pull]), 1, accuracy: 1e-9)
        let one = FS.compute(FS.Inputs(sex: .george(.male), bodyMass: mass, lifts: [.squat: .george(FS.Lift(e1RMKg: 100))]))
        XCTAssertEqual(one.hints.first { $0.id == "add_more_lifts" }?.text,
                       "Add a deadlift, bench press or barbell row to your training now and then for a fuller strength picture.")
        // Masters: lifts count 1 % more a year after 40.
        let older = FS.compute(FS.Inputs(age: .george(60), sex: .george(.male), bodyMass: mass,
                                         lifts: [.squat: .george(FS.Lift(e1RMKg: 100))])).part(.strength)?.points ?? 0
        let younger = FS.compute(FS.Inputs(age: .george(30), sex: .george(.male), bodyMass: mass,
                                           lifts: [.squat: .george(FS.Lift(e1RMKg: 100))])).part(.strength)?.points ?? 0
        XCTAssertGreaterThan(older, younger)
        XCTAssertEqual(FS.ageFactor(60), 1.2, accuracy: 1e-9)
        XCTAssertEqual(FS.ageFactor(90), 1.3, accuracy: 1e-9)
        XCTAssertEqual(FS.ageFactor(25), 1)
        // Old lifts count less, very old ones not at all.
        let stale = FS.compute(FS.Inputs(sex: .george(.male), bodyMass: mass, lifts: [
            .squat: .george(FS.Lift(e1RMKg: 100, daysAgo: 120)), .push: .george(FS.Lift(e1RMKg: 60, daysAgo: 300)),
        ])).part(.strength)
        XCTAssertEqual(stale?.inputs, [.sex, .bodyMass, .squat])
        XCTAssertEqual(stale?.confidence ?? 0, 0.5 * 0.5, accuracy: 1e-9)
    }

    func testPushUpsAreAnExtraAndCountMoreForMuscularEndurance() {
        let mass = FS.BodyMass(kg: 70, source: .typedInGeorge)
        let lifts: [FS.LiftPattern: FS.Sourced<FS.Lift>] = [.squat: .george(FS.Lift(e1RMKg: 105)), .hinge: .george(FS.Lift(e1RMKg: 140)),
                                                            .push: .george(FS.Lift(e1RMKg: 70))]
        let liftsOnly = FS.compute(FS.Inputs(goal: .muscle, sex: .george(.male), bodyMass: mass, lifts: lifts)).part(.strength)
        XCTAssertEqual(liftsOnly?.confidence ?? 0, 1, accuracy: 1e-9, "best lifts alone are trusted fully")
        let both = FS.compute(FS.Inputs(goal: .muscle, sex: .george(.male), bodyMass: mass, lifts: lifts, pushUps: .george(FS.Reading(40))))
            .part(.strength)
        XCTAssertGreaterThan(both?.points ?? 0, liftsOnly?.points ?? 0)
        let pushUpsOnly = FS.compute(FS.Inputs(goal: .muscle, sex: .george(.male), pushUps: .george(FS.Reading(20)))).part(.strength)
        XCTAssertEqual(pushUpsOnly?.points ?? 0, 55, accuracy: 1e-9)
        XCTAssertEqual(pushUpsOnly?.confidence ?? 0, 0.2, accuracy: 1e-9)
        let endurance = FS.compute(FS.Inputs(goal: .endurance, sex: .george(.male), pushUps: .george(FS.Reading(20)))).part(.strength)
        XCTAssertEqual(endurance?.confidence ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertTrue(FS.compute(FS.Inputs(goal: .endurance, sex: .george(.male), bodyMass: mass, lifts: lifts))
            .hints.contains { $0.id == "add_push_ups" })
        var last = -1.0
        for reps in stride(from: 0.0, through: 60, by: 5) {
            let points = FS.pushUpPoints(reps, sex: .female)
            XCTAssertGreaterThanOrEqual(points, last)
            last = points
        }
    }

    // MARK: Body weight

    func testGeorgesDefaultBodyWeightIsNeverUsed() {
        let lifts: [FS.LiftPattern: FS.Sourced<FS.Lift>] = [.squat: .george(FS.Lift(e1RMKg: 100)), .push: .george(FS.Lift(e1RMKg: 70))]
        // The settings value without a record of being typed: 75 kg is the placeholder.
        let placeholder = FS.BodyMass.fromSettings(kg: 75, typed: nil)
        XCTAssertEqual(placeholder.source, .georgeDefault)
        XCTAssertFalse(placeholder.isMeasured)
        XCTAssertEqual(FS.BodyMass.fromSettings(kg: 75, typed: false).source, .georgeDefault)
        XCTAssertEqual(FS.BodyMass.fromSettings(kg: 82, typed: false).source, .georgeDefault)
        XCTAssertEqual(FS.BodyMass.fromSettings(kg: 75, typed: true).source, .typedInGeorge)
        XCTAssertEqual(FS.BodyMass.fromSettings(kg: 82, typed: nil).source, .typedInGeorge)
        for variant in FS.Variant.allCases {
            let inputs = FS.Inputs(sex: .george(.male), bodyMass: placeholder, heightCm: .george(FS.Reading(180)), lifts: lifts)
            let result = FS.compute(inputs, variant: variant)
            XCTAssertNil(result.part(.strength)?.points, "\(variant): no lifts without a real weight")
            XCTAssertFalse(result.part(.strength)?.inputs.contains(.bodyMass) ?? false)
            XCTAssertNil(result.part(.body)?.points, "\(variant): no BMI from the placeholder")
            XCTAssertTrue(result.hints.contains { $0.id == "add_body_mass" })
            // The same weight typed is used.
            var typed = inputs
            typed.bodyMass = FS.BodyMass.fromSettings(kg: 75, typed: true)
            let scored = FS.compute(typed, variant: variant)
            XCTAssertNotNil(scored.part(.strength)?.points)
            XCTAssertTrue(scored.part(.strength)?.inputs.contains(.bodyMass) ?? false)
        }
        // Out of range is no weight either.
        XCTAssertFalse(FS.BodyMass(kg: 12, source: .typedInGeorge).isMeasured)
        XCTAssertFalse(FS.BodyMass(kg: .nan, source: .appleHealth).isMeasured)
        let georgeOnly = FS.compute(FS.Inputs(sex: .george(.male), bodyMass: placeholder, lifts: lifts), variant: .georgeOnly)
        XCTAssertEqual(georgeOnly.hints.first { $0.id == "add_body_mass" }?.text,
                       "Type your body weight in Settings → Your Training – the George-only score uses only what you enter in George.")
    }

    // MARK: Consistency

    func testConsistencyUsesTheLifesEssential8StepsAndThePlan() {
        XCTAssertEqual(FS.activityPoints(0), 0)
        XCTAssertEqual(FS.activityPoints(1), 20)
        XCTAssertEqual(FS.activityPoints(29.9), 20)
        XCTAssertEqual(FS.activityPoints(30), 40)
        XCTAssertEqual(FS.activityPoints(60), 60)
        XCTAssertEqual(FS.activityPoints(90), 80)
        XCTAssertEqual(FS.activityPoints(149), 90)
        XCTAssertEqual(FS.activityPoints(150), 100)
        XCTAssertEqual(FS.activityPoints(400), 100)
        XCTAssertEqual(FS.strengthDayPoints(1), 50)
        XCTAssertEqual(FS.strengthDayPoints(2), 90)
        XCTAssertEqual(FS.strengthDayPoints(5), 100)
        // George's and Health's minutes add up; the plan beats active weeks.
        let inputs = FS.Inputs(goal: .fitness, aerobicMinutesPerWeek: [.george(100), .health(60)], strengthDaysPerWeek: [.george(2)],
                               planAdherence: .george(0.5), activeWeeksShare: .george(1))
        let part = FS.compute(inputs).part(.consistency)
        XCTAssertEqual(part?.points ?? 0, 0.35 * 100 + 0.35 * 90 + 0.30 * 50, accuracy: 1e-9)
        XCTAssertEqual(part?.inputs, [.aerobicMinutes, .strengthDays, .planAdherence])
        XCTAssertTrue(part?.usesHealthData == true)
        // Strength goals weigh strength days more.
        var strength = inputs
        strength.goal = .strength
        XCTAssertEqual(FS.compute(strength).part(.consistency)?.points ?? 0, 0.25 * 100 + 0.45 * 90 + 0.30 * 50, accuracy: 1e-9)
        // Without a plan: active weeks.
        var noPlan = inputs
        noPlan.planAdherence = nil
        XCTAssertEqual(FS.compute(noPlan).part(.consistency)?.inputs.last, .activeWeeks)
        // A new user's weeks count by their share of four.
        var fresh = inputs
        fresh.trackedDays = .george(7)
        XCTAssertEqual(FS.compute(fresh).part(.consistency)?.confidence ?? 0, 0.25, accuracy: 1e-9)
        // Zero minutes is data (0 points), not missing.
        let lazy = FS.compute(FS.Inputs(aerobicMinutesPerWeek: [.george(0)])).part(.consistency)
        XCTAssertEqual(lazy?.points, 0)
        XCTAssertTrue(lazy?.hasData == true)
    }

    // MARK: Body and recovery

    func testBodyPrefersWaistToHeightThenBodyFatThenBMI() {
        let mass = FS.BodyMass(kg: 70, source: .appleHealth)
        var inputs = FS.Inputs(sex: .health(.male), bodyMass: mass, heightCm: .health(FS.Reading(180)),
                               waistCm: .health(FS.Reading(85)), bodyFatPercent: .health(FS.Reading(30)))
        XCTAssertEqual(FS.compute(inputs).part(.body)?.components.map(\.measure), [.waistToHeight])
        XCTAssertEqual(FS.compute(inputs).part(.body)?.points ?? 0, FS.waistToHeightPoints(85.0 / 180), accuracy: 1e-9)
        inputs.waistCm = .health(FS.Reading(85, daysAgo: 400))
        XCTAssertEqual(FS.compute(inputs).part(.body)?.components.map(\.measure), [.bodyFat], "a waist too old falls through")
        inputs.bodyFatPercent = nil
        let bmi = FS.compute(inputs).part(.body)
        XCTAssertEqual(bmi?.components.map(\.measure), [.bmi])
        XCTAssertEqual(bmi?.confidence ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertTrue(FS.compute(inputs).hints.contains { $0.id == "add_waist" })
        // A BMI of 25–30 with intermediate lifts is likely muscle: trusted less.
        inputs.bodyMass = FS.BodyMass(kg: 90, source: .appleHealth)
        inputs.lifts = [.squat: .health(FS.Lift(e1RMKg: 150)), .hinge: .george(FS.Lift(e1RMKg: 190)), .push: .george(FS.Lift(e1RMKg: 100))]
        XCTAssertEqual(FS.compute(inputs).part(.body)?.confidence ?? 0, 0.2, accuracy: 1e-9)
        // The tables.
        XCTAssertEqual(FS.waistToHeightPoints(0.45), 100)
        XCTAssertEqual(FS.waistToHeightPoints(0.38), 85)
        XCTAssertEqual(FS.waistToHeightPoints(0.60), 45)
        XCTAssertEqual(FS.bmiPoints(17), 70)
        XCTAssertEqual(FS.bmiPoints(22), 100)
        XCTAssertEqual(FS.bmiPoints(27), 70)
        XCTAssertEqual(FS.bodyFatPoints(4, sex: .male), 80)
        XCTAssertEqual(FS.bodyFatPoints(20, sex: .female), 100)
        // Switched off: no body part, no body hints.
        var off = Self.person()
        off.includesBody = false
        let result = FS.compute(off)
        XCTAssertNil(result.part(.body))
        XCTAssertFalse(result.hints.contains { $0.part == .body })
    }

    func testRecoveryFromSleepHRVAndHeraScores() {
        XCTAssertEqual(FS.sleepPoints(hours: 7.5), 100)
        XCTAssertEqual(FS.sleepPoints(hours: 6.5), 70)
        XCTAssertEqual(FS.sleepPoints(hours: 9.5), 90)
        XCTAssertEqual(FS.sleepPoints(hours: 3), 0)
        XCTAssertEqual(FS.sleepPoints(hours: 11), 40)
        XCTAssertEqual(FS.regularityPoints(sdMinutes: 20), 100)
        XCTAssertEqual(FS.regularityPoints(sdMinutes: 90), 50)
        XCTAssertEqual(FS.hrvPoints(z: 0.5), 100)
        XCTAssertEqual(FS.hrvPoints(z: -1), 80)
        XCTAssertLessThan(FS.hrvPoints(z: -2.5), FS.hrvPoints(z: -1.5))
        let own = FS.compute(Self.person()).part(.recovery)
        XCTAssertEqual(own?.components.map(\.measure), [.sleepDuration, .sleepRegularity, .hrv, .restingHeartRateChange])
        XCTAssertEqual(own?.confidence ?? 0, 1, accuracy: 1e-9)
        // Mid-sleep around midnight: 23:30 and 00:30 are an hour apart.
        let aroundMidnight = (0..<10).map { FS.SleepNight(asleepMinutes: 450, midSleepMinute: $0 % 2 == 0 ? 1410 : 30) }
        let regular = FS.compute(FS.Inputs(sleep: .health(aroundMidnight))).part(.recovery)?.components.first { $0.measure == .sleepRegularity }
        XCTAssertEqual(regular?.points ?? 0, FS.regularityPoints(sdMinutes: 30), accuracy: 1e-9)
        // Hera's scores stand in when shared.
        var withHera = Self.person()
        withHera.heraDays = .hera((1...10).map { FS.HeraDay(day: String(format: "2026-12-%02d", $0), recovery: 80, sleep: 70) })
        let hera = FS.compute(withHera).part(.recovery)
        XCTAssertEqual(hera?.components.map(\.measure), [.heraSleep, .heraRecovery])
        XCTAssertEqual(hera?.points ?? 0, 0.6 * 70 + 0.4 * 80, accuracy: 1e-9)
        XCTAssertEqual(hera?.inputs, [.heraScores])
        XCTAssertTrue(hera?.usesHealthData == true)
        // Too few Hera days: George's own reading.
        withHera.heraDays = .hera([FS.HeraDay(day: "2026-12-01", recovery: 80, sleep: 70)])
        XCTAssertEqual(FS.compute(withHera).part(.recovery)?.components.map(\.measure),
                       [.sleepDuration, .sleepRegularity, .hrv, .restingHeartRateChange])
    }

    // MARK: Combining

    func testWeightsAreRenormalisedOverThePartsWithData() {
        // Strength and consistency only, in the full score: the score is their weighted mean.
        let inputs = FS.Inputs(goal: .strength, sex: .george(.male), bodyMass: FS.BodyMass(kg: 80, source: .typedInGeorge),
                               lifts: [.squat: .george(FS.Lift(e1RMKg: 120)), .hinge: .george(FS.Lift(e1RMKg: 160)),
                                       .push: .george(FS.Lift(e1RMKg: 80))],
                               aerobicMinutesPerWeek: [.george(150)], strengthDaysPerWeek: [.george(3)], planAdherence: .george(1))
        let result = FS.compute(inputs)
        let strength = try? XCTUnwrap(result.part(.strength))
        let consistency = try? XCTUnwrap(result.part(.consistency))
        XCTAssertEqual(strength?.points ?? 0, 60, accuracy: 1e-9)
        XCTAssertEqual(consistency?.points ?? 0, 100, accuracy: 1e-9)
        // Best lifts alone are trusted fully (push-ups are an extra), so coverage is 0.40 + 0.20.
        XCTAssertEqual(result.coverage, 0.60, accuracy: 1e-9)
        let wS = 0.40 * (strength?.confidence ?? 0), wC = 0.20 * (consistency?.confidence ?? 0)
        XCTAssertEqual(result.exactScore ?? 0, (wS * 60 + wC * 100) / (wS + wC), accuracy: 1e-9)
        XCTAssertEqual(result.parts.reduce(0) { $0 + $1.share }, 1, accuracy: 1e-9)
        for part in [FS.Part.cardio, .body, .recovery] {
            XCTAssertNil(result.part(part)?.points, "\(part) without data is nil, never 0")
            XCTAssertEqual(result.part(part)?.share, 0)
        }
        // A missing part never pulls the score down: the same score with the part's data being as good as the rest.
        var more = inputs
        more.vo2max = .health(FS.Reading(60))
        more.age = .george(30)
        XCTAssertGreaterThan(FS.compute(more).exactScore ?? 0, result.exactScore ?? 0)
    }

    func testNoScoreBelowHalfCoverage() {
        // Consistency alone (fitness: 20 %) is far below half.
        let thin = FS.compute(FS.Inputs(aerobicMinutesPerWeek: [.george(200)], strengthDaysPerWeek: [.george(3)], planAdherence: .george(1)))
        XCTAssertEqual(thin.coverage, 0.20, accuracy: 1e-9)
        XCTAssertNil(thin.score)
        XCTAssertNil(thin.exactScore)
        XCTAssertNil(thin.band)
        XCTAssertFalse(thin.hasScore)
        XCTAssertFalse(thin.hints.isEmpty)
        XCTAssertEqual(thin.part(.consistency)?.rounded, 100, "the parts are still there")
        // Just under and just over the line.
        func coverage(cardioConfidenceDays: Int) -> FS.Result {
            FS.compute(FS.Inputs(age: .george(40), sex: .health(.male), vo2max: .health(FS.Reading(40, daysAgo: cardioConfidenceDays)),
                                 aerobicMinutesPerWeek: [.george(200)], strengthDaysPerWeek: [.george(3)], planAdherence: .george(1)))
        }
        // Cardio 0.30 × 0.8 (no RHR) + consistency 0.20 = 0.44: no score.
        XCTAssertEqual(coverage(cardioConfidenceDays: 5).coverage, 0.44, accuracy: 1e-9)
        XCTAssertNil(coverage(cardioConfidenceDays: 5).score)
        var over = FS.Inputs(age: .george(40), sex: .health(.male), vo2max: .health(FS.Reading(40)),
                             // No usual value: the resting heart rate counts for cardio only, not for recovery.
                             restingHeartRate: .health(FS.RestingHeartRate(recentBpm: 60, days: 30)),
                             aerobicMinutesPerWeek: [.george(200)], strengthDaysPerWeek: [.george(3)], planAdherence: .george(1))
        XCTAssertEqual(FS.compute(over).coverage, 0.50, accuracy: 1e-9)
        XCTAssertNotNil(FS.compute(over).score, "exactly half has a score")
        over.restingHeartRate = .health(FS.RestingHeartRate(recentBpm: 60, days: 13))
        XCTAssertLessThan(FS.compute(over).coverage, 0.5)
        XCTAssertNil(FS.compute(over).score)
        // Nothing at all.
        let empty = FS.compute(FS.Inputs())
        XCTAssertEqual(empty.coverage, 0)
        XCTAssertNil(empty.score)
        XCTAssertEqual(empty.parts.map(\.part), FS.Part.allCases)
        XCTAssertEqual(Set(empty.hints.map(\.id)), ["add_vo2max", "add_resting_hr", "add_lifts", "add_body_mass", "log_workouts",
                                                    "add_waist", "add_sleep", "add_hrv"])
    }

    func testAFullPersonHasAScoreBandAndSortedHints() throws {
        let result = FS.compute(Self.person())
        let score = try XCTUnwrap(result.score)
        XCTAssertTrue((0...100).contains(score))
        XCTAssertEqual(result.band, FS.Band(score: score))
        XCTAssertGreaterThan(result.coverage, 0.8)
        XCTAssertEqual(result.version, "gfs-1")
        XCTAssertEqual(result.variant, .full)
        XCTAssertTrue(result.usesHealthData)
        XCTAssertTrue(result.parts.allSatisfy { $0.hasData })
        XCTAssertEqual(result.hints.map(\.gain), result.hints.map(\.gain).sorted(by: >))
        // Garbage readings are ignored, not clamped.
        var odd = Self.person()
        odd.vo2max = .health(FS.Reading(400))
        XCTAssertFalse(FS.compute(odd).part(.cardio)?.inputs.contains(.vo2max) ?? true)
        odd.age = .george(4)
        XCTAssertFalse(FS.compute(odd).part(.strength)?.inputs.contains(.age) ?? true)
    }

    func testHintsAreKindAndNeverAboutLosingWeight() {
        let all = FS.Variant.allCases.flatMap { variant in
            [FS.Inputs(), Self.person(), FS.Inputs(goal: .endurance, bodyMass: FS.BodyMass(kg: 75, source: .georgeDefault),
                                                    waistCm: .health(FS.Reading(80)), lifts: [.push: .george(FS.Lift(e1RMKg: 50))])]
                .flatMap { FS.compute($0, variant: variant).hints }
        }
        XCTAssertFalse(all.isEmpty)
        for hint in all {
            let text = hint.text.lowercased()
            for word in ["lose", "weight loss", "fat", "poor", "bad", "fail", "should", "must", "risk", "mortality"] {
                XCTAssertFalse(text.contains(word), "\(hint.id): \(word)")
            }
            XCTAssertTrue(hint.text.hasSuffix("."), hint.id)
        }
        XCTAssertTrue(all.contains { $0.id == "add_height" })
    }

    /// The part rows join the input titles into a line: only the first is capitalised; names and
    /// abbreviations stay as written.
    func testInputTitlesInASentence() {
        XCTAssertEqual(FS.Measure.sentenceList([.vo2max, .restingHeartRate]), "VO₂ max, resting heart rate")
        XCTAssertEqual(FS.Measure.sentenceList([.restingHeartRate, .vo2max]), "Resting heart rate, VO₂ max")
        XCTAssertEqual(FS.Measure.sentenceList([.sleepDuration, .sleepRegularity, .hrv, .restingHeartRateChange]),
                       "Sleep duration, sleep regularity, heart rate variability, resting heart rate vs usual")
        XCTAssertEqual(FS.Measure.sentenceList([.lifts, .pushUps]), "Best lifts, push-ups")
        XCTAssertEqual(FS.Measure.sentenceList([.waistToHeight, .bmi, .heraSleep, .heraRecovery]),
                       "Waist to height, BMI, Hera sleep score, Hera recovery score")
        XCTAssertEqual(FS.Measure.sentenceList([]), "")
        XCTAssertEqual(FS.Measure.vo2max.inlineTitle, "VO₂ max")
        XCTAssertEqual(FS.Measure.planAdherence.inlineTitle, "plan done")
        // Every inline title is the title itself or its lowercase form.
        for measure in FS.Measure.allCases {
            XCTAssertTrue([measure.title, measure.title.lowercased()].contains(measure.inlineTitle), measure.rawValue)
        }
    }
}
