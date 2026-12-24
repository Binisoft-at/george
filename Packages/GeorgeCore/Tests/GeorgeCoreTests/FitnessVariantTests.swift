import XCTest
@testable import GeorgeCore

/// The Health rule (guideline 5.1.3(ii)): the George-only score sees nothing from Apple Health or Hera –
/// checked over many random inputs, not only the ones we thought of.
final class FitnessVariantTests: XCTestCase {
    typealias FS = FitnessScore

    /// SplitMix64: the same numbers on every platform and run.
    struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    static func origin(_ r: inout Random) -> FS.Origin { FS.Origin.allCases.randomElement(using: &r) ?? .george }
    static func maybe(_ r: inout Random) -> Bool { Bool.random(using: &r) }
    static func double(_ range: ClosedRange<Double>, _ r: inout Random) -> Double { Double.random(in: range, using: &r) }
    static func days(_ r: inout Random) -> Int? { maybe(&r) ? nil : Int.random(in: 0...400, using: &r) }
    static func reading(_ range: ClosedRange<Double>, _ r: inout Random) -> FS.Reading { FS.Reading(double(range, &r), daysAgo: days(&r)) }
    static func sourced<T>(_ r: inout Random, _ make: (inout Random) -> T) -> FS.Sourced<T>? {
        guard maybe(&r) else { return nil }
        let o = origin(&r)
        return FS.Sourced(make(&r), origin: o)
    }

    /// Random inputs, each value from a random origin, some of them garbage.
    static func inputs(_ r: inout Random) -> FS.Inputs {
        var i = FS.Inputs(goal: TrainingGoal.allCases.randomElement(using: &r) ?? .fitness, includesBody: maybe(&r))
        i.age = sourced(&r) { Int.random(in: 5...95, using: &$0) }
        i.sex = sourced(&r) { FS.Sex.allCases.randomElement(using: &$0) ?? .female }
        if maybe(&r) {
            let source = [FS.BodyMass.Source.typedInGeorge, .appleHealth, .georgeDefault].randomElement(using: &r) ?? .typedInGeorge
            i.bodyMass = FS.BodyMass(kg: double(20...160, &r), source: source, daysAgo: days(&r))
        }
        i.heightCm = sourced(&r) { reading(140...205, &$0) }
        i.waistCm = sourced(&r) { reading(55...130, &$0) }
        i.bodyFatPercent = sourced(&r) { reading(5...45, &$0) }
        i.vo2max = sourced(&r) { reading(12...75, &$0) }
        i.restingHeartRate = sourced(&r) { r in
            FS.RestingHeartRate(recentBpm: double(40...100, &r), baselineBpm: maybe(&r) ? double(40...100, &r) : nil, days: Int.random(in: 0...60, using: &r))
        }
        i.hrv = sourced(&r) { r in
            FS.HRVTrend(recentMs: double(10...140, &r), baselineMs: double(10...140, &r), baselineLogSD: maybe(&r) ? double(0.05...0.5, &r) : nil,
                        days: Int.random(in: 0...60, using: &r))
        }
        i.sleep = sourced(&r) { r in
            (0..<Int.random(in: 0...14, using: &r)).map { _ in
                FS.SleepNight(asleepMinutes: double(180...660, &r), midSleepMinute: maybe(&r) ? double(0...1439, &r) : nil)
            }
        }
        i.heraDays = sourced(&r) { r in
            (0..<Int.random(in: 0...14, using: &r)).map { n in
                FS.HeraDay(day: String(format: "2026-12-%02d", n + 1), recovery: maybe(&r) ? Int.random(in: 0...100, using: &r) : nil,
                           sleep: maybe(&r) ? Int.random(in: 0...100, using: &r) : nil)
            }
        }
        i.heartRateMedication = sourced(&r) { maybe(&$0) }
        for pattern in FS.LiftPattern.allCases where maybe(&r) {
            let o = origin(&r)
            i.lifts[pattern] = FS.Sourced(FS.Lift(e1RMKg: double(20...260, &r), daysAgo: days(&r)), origin: o)
        }
        i.pushUps = sourced(&r) { reading(0...70, &$0) }
        i.aerobicMinutesPerWeek = (0..<Int.random(in: 0...3, using: &r)).map { _ in
            let o = origin(&r)
            return FS.Sourced(double(0...300, &r), origin: o)
        }
        i.strengthDaysPerWeek = (0..<Int.random(in: 0...3, using: &r)).map { _ in
            let o = origin(&r)
            return FS.Sourced(double(0...5, &r), origin: o)
        }
        i.planAdherence = sourced(&r) { double(0...1.2, &$0) }
        i.activeWeeksShare = sourced(&r) { double(0...1, &$0) }
        i.trackedDays = sourced(&r) { Int.random(in: 0...400, using: &$0) }
        return i
    }

    /// The same inputs with every Health-derived value changed (and some added) – George's own kept.
    static func scrambleHealth(_ base: FS.Inputs, _ r: inout Random) -> FS.Inputs {
        var other = inputs(&r)
        func pick<T>(_ mine: FS.Sourced<T>?, _ theirs: FS.Sourced<T>?) -> FS.Sourced<T>? {
            if let mine, !mine.isHealthDerived { return mine }
            // A Health value is replaced by another Health value (or dropped).
            guard let theirs else { return nil }
            return FS.Sourced(theirs.value, origin: theirs.isHealthDerived ? theirs.origin : .health)
        }
        var i = base
        i.age = pick(base.age, other.age)
        i.sex = pick(base.sex, other.sex)
        if base.bodyMass?.isHealthDerived ?? true {
            other.bodyMass?.source = .appleHealth
            i.bodyMass = base.bodyMass == nil && maybe(&r) ? nil : other.bodyMass
        }
        i.heightCm = pick(base.heightCm, other.heightCm)
        i.waistCm = pick(base.waistCm, other.waistCm)
        i.bodyFatPercent = pick(base.bodyFatPercent, other.bodyFatPercent)
        i.vo2max = pick(base.vo2max, other.vo2max)
        i.restingHeartRate = pick(base.restingHeartRate, other.restingHeartRate)
        i.hrv = pick(base.hrv, other.hrv)
        i.sleep = pick(base.sleep, other.sleep)
        i.heraDays = pick(base.heraDays, other.heraDays)
        i.heartRateMedication = pick(base.heartRateMedication, other.heartRateMedication)
        for pattern in FS.LiftPattern.allCases {
            i.lifts[pattern] = pick(base.lifts[pattern], other.lifts[pattern])
        }
        i.pushUps = pick(base.pushUps, other.pushUps)
        i.aerobicMinutesPerWeek = base.aerobicMinutesPerWeek.filter { !$0.isHealthDerived } + other.aerobicMinutesPerWeek.map { .health($0.value) }
        i.strengthDaysPerWeek = other.strengthDaysPerWeek.map { .hera($0.value) } + base.strengthDaysPerWeek.filter { !$0.isHealthDerived }
        i.planAdherence = pick(base.planAdherence, other.planAdherence)
        i.activeWeeksShare = pick(base.activeWeeksShare, other.activeWeeksShare)
        i.trackedDays = pick(base.trackedDays, other.trackedDays)
        return i
    }

    func testGeorgeOnlyIgnoresEveryHealthDerivedInput() {
        var r = Random(state: 20_261_224)
        var fullChanged = 0
        var scored = 0
        for round in 0..<600 {
            let a = Self.inputs(&r)
            let b = Self.scrambleHealth(a, &r)
            let ownA = FS.compute(a, variant: .georgeOnly)
            XCTAssertEqual(ownA, FS.compute(b, variant: .georgeOnly), "round \(round)")
            XCTAssertEqual(ownA, FS.compute(a.withoutHealthData(), variant: .georgeOnly), "round \(round)")
            XCTAssertFalse(ownA.usesHealthData, "round \(round)")
            XCTAssertTrue(ownA.mayLeaveDevice, "round \(round)")
            XCTAssertFalse(FS.compute(a).mayLeaveDevice, "round \(round): the full score never leaves the device")
            XCTAssertEqual(ownA.parts.map(\.part), [.strength, .consistency])
            XCTAssertFalse(a.withoutHealthData().hasHealthData)
            for part in ownA.parts {
                XCTAssertFalse(part.inputs.contains { [.vo2max, .restingHeartRate, .hrv, .sleep, .sleepTiming, .heraScores, .waist, .height,
                                                       .bodyFat, .heartRateMedication].contains($0) })
            }
            // George-only hints never send anyone to the Health app.
            XCTAssertFalse(ownA.hints.contains { $0.text.contains("Health") || $0.text.contains("Apple Watch") || $0.text.contains("Hera") })
            if ownA.hasScore { scored += 1 }
            if FS.compute(a) != FS.compute(b) { fullChanged += 1 }
            // The full score is the George-only score's superset: it never has fewer parts with data.
            XCTAssertGreaterThanOrEqual(FS.compute(a).parts.filter(\.hasData).count, ownA.parts.filter(\.hasData).count)
        }
        // The random inputs really exercise both: scored George-only days, and full scores that do react to Health.
        XCTAssertGreaterThan(scored, 20)
        XCTAssertGreaterThan(fullChanged, 300)
    }

    func testHealthBodyWeightAndAgeCountOnlyInTheFullScore() {
        let lifts: [FS.LiftPattern: FS.Sourced<FS.Lift>] = [.squat: .george(FS.Lift(e1RMKg: 120)), .hinge: .george(FS.Lift(e1RMKg: 150)),
                                                            .push: .george(FS.Lift(e1RMKg: 85))]
        let inputs = FS.Inputs(goal: .strength, age: .health(55), sex: .health(.male), bodyMass: FS.BodyMass(kg: 80, source: .appleHealth),
                               lifts: lifts, aerobicMinutesPerWeek: [.george(60)], strengthDaysPerWeek: [.george(3)],
                               planAdherence: .george(1))
        let full = FS.compute(inputs)
        XCTAssertEqual(full.part(.strength)?.inputs, [.age, .sex, .bodyMass, .squat, .hinge, .push])
        XCTAssertTrue(full.part(.strength)?.usesHealthData == true)
        let own = FS.compute(inputs, variant: .georgeOnly)
        XCTAssertNil(own.part(.strength)?.points, "no George-typed weight: no lifts")
        XCTAssertTrue(own.hints.contains { $0.id == "add_body_mass" })
        // With a weight and a sex typed in George, George-only scores strength – sex-neutral tables trusted less without one.
        var typed = inputs
        typed.bodyMass = FS.BodyMass(kg: 80, source: .typedInGeorge)
        let ownTyped = FS.compute(typed, variant: .georgeOnly)
        XCTAssertEqual(ownTyped.part(.strength)?.inputs, [.bodyMass, .squat, .hinge, .push])
        XCTAssertEqual(ownTyped.part(.strength)?.confidence ?? 0, 0.8, accuracy: 1e-9)
        XCTAssertNotNil(ownTyped.score)
        XCTAssertFalse(ownTyped.usesHealthData)
        XCTAssertEqual(ownTyped.variant, .georgeOnly)
        XCTAssertEqual(ownTyped.coverage, FS.weights(for: .strength, parts: [.strength, .consistency])[.strength]! * 0.8
                       + FS.weights(for: .strength, parts: [.strength, .consistency])[.consistency]!, accuracy: 1e-9)
        // Only Health data: no George-only score at all.
        let healthOnly = FS.Inputs(age: .health(40), sex: .health(.female), vo2max: .health(FS.Reading(40)),
                                   aerobicMinutesPerWeek: [.health(200)], strengthDaysPerWeek: [.hera(3)])
        XCTAssertNil(FS.compute(healthOnly, variant: .georgeOnly).score)
        XCTAssertEqual(FS.compute(healthOnly, variant: .georgeOnly).coverage, 0)
        XCTAssertTrue(healthOnly.hasHealthData)
        XCTAssertEqual(healthOnly.withoutHealthData(), FS.Inputs())
    }

    func testOnlyAGeorgeOnlyResultWithoutHealthDataMayLeaveTheDevice() {
        let part = FS.PartResult(part: .strength, points: 60, confidence: 1, weight: 1, share: 1, inputs: [.bodyMass], usesHealthData: true)
        // Put together by hand with a Health value inside: still refused.
        XCTAssertFalse(FS.Result(variant: .georgeOnly, goal: .fitness, score: 60, exactScore: 60, coverage: 1, parts: [part]).mayLeaveDevice)
        var own = part
        own.usesHealthData = false
        XCTAssertTrue(FS.Result(variant: .georgeOnly, goal: .fitness, score: 60, exactScore: 60, coverage: 1, parts: [own]).mayLeaveDevice)
        XCTAssertFalse(FS.Result(variant: .full, goal: .fitness, score: 60, exactScore: 60, coverage: 1, parts: [own]).mayLeaveDevice)
    }

    func testOriginsSayWhatIsHealthDerived() {
        XCTAssertFalse(FS.Origin.george.isHealthDerived)
        XCTAssertTrue(FS.Origin.health.isHealthDerived)
        XCTAssertTrue(FS.Origin.hera.isHealthDerived, "Hera's scores come from Apple Health")
        XCTAssertTrue(FS.BodyMass(kg: 70, source: .appleHealth).isHealthDerived)
        XCTAssertFalse(FS.BodyMass(kg: 70, source: .typedInGeorge).isHealthDerived)
        XCTAssertFalse(FS.BodyMass(kg: 75, source: .georgeDefault).isHealthDerived)
        XCTAssertTrue(FS.Sourced.hera(3).isHealthDerived)
        XCTAssertFalse(FS.Sourced.george(3).isHealthDerived)
    }
}
