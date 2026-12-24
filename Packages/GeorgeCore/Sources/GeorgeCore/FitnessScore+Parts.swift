import Foundation

// The five parts. Each is a few components with fixed weights inside the part; the part's points are
// renormalised over the components with data, its confidence is the weight with data (times each
// component's own confidence) over the part's whole weight. Values outside plausible ranges are ignored,
// not clamped – a typo shouldn't score.

extension FitnessScore {
    /// The inputs a part used and whether any came from Apple Health or Hera.
    struct Used {
        var inputs: [InputID] = []
        var health = false

        mutating func add(_ id: InputID, _ origin: Origin) {
            inputs.append(id)
            health = health || origin.isHealthDerived
        }
    }

    static func validAge(_ inputs: Inputs) -> Sourced<Int>? {
        guard let age = inputs.age, (13...100).contains(age.value) else { return nil }
        return age
    }

    static func validHeight(_ inputs: Inputs) -> Sourced<Reading>? {
        guard let height = inputs.heightCm, (100...250).contains(height.value.value) else { return nil }
        return height
    }

    static func validBodyMass(_ inputs: Inputs) -> BodyMass? {
        guard let mass = inputs.bodyMass, mass.isMeasured else { return nil }
        return mass
    }

    /// A weight's own trust: a typed weight counts as current, a Health one by its age.
    static func massRecency(_ mass: BodyMass) -> Double {
        mass.source == .appleHealth ? bodyMassRecency(mass.daysAgo) : 1
    }

    // MARK: Cardio = 0.8 VO₂ max + 0.2 resting heart rate

    static func cardio(_ inputs: Inputs) -> PartResult {
        var used = Used()
        var components: [Component] = []
        let sex = inputs.sex
        if let vo2 = inputs.vo2max, (10...90).contains(vo2.value.value), vo2Recency(vo2.value.daysAgo) > 0 {
            let age = validAge(inputs)
            var confidence = vo2Recency(vo2.value.daysAgo)
            if age == nil { confidence *= noAgeConfidence }
            if sex == nil { confidence *= noSexConfidence }
            components.append(Component(measure: .vo2max, points: vo2Points(vo2.value.value, age: age?.value ?? ageWhenUnknown, sex: sex?.value),
                                        confidence: confidence, weight: 0.8))
            used.add(.vo2max, vo2.origin)
            if let age { used.add(.age, age.origin) }
            if let sex { used.add(.sex, sex.origin) }
        }
        if let medication = inputs.heartRateMedication, medication.value {
            used.add(.heartRateMedication, medication.origin)
        } else if let rhr = inputs.restingHeartRate, rhr.value.days >= 3 {
            let bpm = rhr.value.baselineBpm ?? rhr.value.recentBpm
            if (30...120).contains(bpm) {
                components.append(Component(measure: .restingHeartRate, points: restingHeartRatePoints(bpm),
                                            confidence: min(1, Double(rhr.value.days) / 14), weight: 0.2))
                used.add(.restingHeartRate, rhr.origin)
            }
        }
        return combine(.cardio, components, totalWeight: 1, inputs: used.inputs, usesHealthData: used.health)
    }

    // MARK: Strength = best lifts (best 3 of 4 patterns) + push-ups

    /// Inside strength: push-ups count 20 %, for muscular endurance 50 %.
    static func pushUpWeight(_ goal: TrainingGoal) -> Double { goal == .endurance ? 0.5 : 0.2 }

    /// The lifts component alone (also tells Body whether a BMI may be muscle).
    static func liftsComponent(_ inputs: Inputs, used: inout Used) -> Component? {
        guard let mass = validBodyMass(inputs), massRecency(mass) > 0 else { return nil }
        let sex = inputs.sex
        let age = validAge(inputs)
        var scored: [(pattern: LiftPattern, points: Double, recency: Double, origin: Origin)] = []
        for pattern in LiftPattern.allCases {
            guard let lift = inputs.lifts[pattern], (1...600).contains(lift.value.e1RMKg) else { continue }
            let recency = liftRecency(lift.value.daysAgo)
            guard recency > 0 else { continue }
            let ratio = lift.value.e1RMKg / mass.kg * ageFactor(age?.value)
            scored.append((pattern, liftPoints(pattern, ratio: ratio, sex: sex?.value), recency, lift.origin))
        }
        guard !scored.isEmpty else { return nil }
        // The best three of four: one weak pattern (often the one not trained) doesn't pull the part down.
        let best = scored.sorted { ($0.points, $1.pattern.rawValue) > ($1.points, $0.pattern.rawValue) }.prefix(3)
        let points = best.reduce(0) { $0 + $1.points } / Double(best.count)
        let countConfidence: Double = best.count == 1 ? 0.5 : best.count == 2 ? 0.75 : 1
        let recency = best.reduce(0) { $0 + $1.recency } / Double(best.count)
        var confidence = countConfidence * recency * massRecency(mass)
        if sex == nil { confidence *= noSexConfidence }
        for entry in best.sorted(by: { $0.pattern.rawValue < $1.pattern.rawValue }) { used.add(InputID(entry.pattern), entry.origin) }
        used.add(.bodyMass, mass.origin)
        if let age { used.add(.age, age.origin) }
        if let sex { used.add(.sex, sex.origin) }
        return Component(measure: .lifts, points: points, confidence: confidence, weight: 1 - pushUpWeight(inputs.goal))
    }

    static func strength(_ inputs: Inputs) -> PartResult {
        var used = Used()
        var components: [Component] = []
        if let lifts = liftsComponent(inputs, used: &used) { components.append(lifts) }
        if let pushUps = inputs.pushUps, (0...200).contains(pushUps.value.value), liftRecency(pushUps.value.daysAgo) > 0 {
            let age = validAge(inputs)
            var confidence = liftRecency(pushUps.value.daysAgo)
            if inputs.sex == nil { confidence *= noSexConfidence }
            let reps = pushUps.value.value * ageFactor(age?.value)
            components.append(Component(measure: .pushUps, points: pushUpPoints(reps, sex: inputs.sex?.value),
                                        confidence: confidence, weight: pushUpWeight(inputs.goal)))
            used.add(.pushUps, pushUps.origin)
            if let age { used.add(.age, age.origin) }
            if let sex = inputs.sex { used.add(.sex, sex.origin) }
        }
        // Push-ups are an extra: best lifts alone are trusted fully, push-ups alone only for their share.
        let total = (1 - pushUpWeight(inputs.goal)) + (components.contains { $0.measure == .pushUps } ? pushUpWeight(inputs.goal) : 0)
        return combine(.strength, components, totalWeight: total, inputs: used.inputs, usesHealthData: used.health)
    }

    // MARK: Consistency (4 weeks) = aerobic minutes + strength days + plan done

    static func consistencyWeights(_ goal: TrainingGoal) -> (aerobic: Double, strength: Double, plan: Double) {
        goal == .strength || goal == .muscle ? (0.25, 0.45, 0.30) : (0.35, 0.35, 0.30)
    }

    static func consistency(_ inputs: Inputs) -> PartResult {
        var used = Used()
        var components: [Component] = []
        let weights = consistencyWeights(inputs.goal)
        // Four weeks of history are trusted fully; a newer user's weeks count by their share.
        var tracking = 1.0
        if let tracked = inputs.trackedDays {
            tracking = min(1, Double(max(1, tracked.value)) / 28)
            used.add(.trackedDays, tracked.origin)
        }
        let aerobic = inputs.aerobicMinutesPerWeek.filter { $0.value.isFinite && $0.value >= 0 }
        if !aerobic.isEmpty {
            let minutes = aerobic.reduce(0) { $0 + $1.value }
            components.append(Component(measure: .aerobicMinutes, points: activityPoints(minutes), confidence: tracking,
                                        weight: weights.aerobic))
            aerobic.forEach { used.add(.aerobicMinutes, $0.origin) }
        }
        let strengthDays = inputs.strengthDaysPerWeek.filter { $0.value.isFinite && $0.value >= 0 }
        if !strengthDays.isEmpty {
            let days = min(7, strengthDays.reduce(0) { $0 + $1.value })
            components.append(Component(measure: .strengthDays, points: strengthDayPoints(days), confidence: tracking,
                                        weight: weights.strength))
            strengthDays.forEach { used.add(.strengthDays, $0.origin) }
        }
        if let plan = inputs.planAdherence, plan.value.isFinite, plan.value >= 0 {
            components.append(Component(measure: .planAdherence, points: min(1, plan.value) * 100, confidence: tracking,
                                        weight: weights.plan))
            used.add(.planAdherence, plan.origin)
        } else if let weeks = inputs.activeWeeksShare, weeks.value.isFinite, weeks.value >= 0 {
            components.append(Component(measure: .planAdherence, points: min(1, weeks.value) * 100, confidence: tracking,
                                        weight: weights.plan))
            used.add(.activeWeeks, weeks.origin)
        }
        if components.isEmpty { return PartResult(part: .consistency) }
        return combine(.consistency, components, totalWeight: 1, inputs: used.inputs, usesHealthData: used.health)
    }

    // MARK: Body = waist to height, else body fat, else BMI

    static func body(_ inputs: Inputs) -> PartResult {
        var used = Used()
        let height = validHeight(inputs)
        if let waist = inputs.waistCm, (40...200).contains(waist.value.value), let height,
           measurementRecency(waist.value.daysAgo) > 0 {
            used.add(.waist, waist.origin)
            used.add(.height, height.origin)
            let component = Component(measure: .waistToHeight, points: waistToHeightPoints(waist.value.value / height.value.value),
                                      confidence: measurementRecency(waist.value.daysAgo), weight: 1)
            return combine(.body, [component], totalWeight: 1, inputs: used.inputs, usesHealthData: used.health)
        }
        if let fat = inputs.bodyFatPercent, (3...70).contains(fat.value.value), measurementRecency(fat.value.daysAgo) > 0 {
            used.add(.bodyFat, fat.origin)
            var confidence = measurementRecency(fat.value.daysAgo)
            if let sex = inputs.sex { used.add(.sex, sex.origin) } else { confidence *= noSexConfidence }
            let component = Component(measure: .bodyFat, points: bodyFatPoints(fat.value.value, sex: inputs.sex?.value),
                                      confidence: confidence, weight: 1)
            return combine(.body, [component], totalWeight: 1, inputs: used.inputs, usesHealthData: used.health)
        }
        if let mass = validBodyMass(inputs), let height, massRecency(mass) > 0 {
            used.add(.bodyMass, mass.origin)
            used.add(.height, height.origin)
            let meters = height.value.value / 100
            let bmi = mass.kg / (meters * meters)
            // BMI misjudges lifters: 25–30 with intermediate lifts or better is likely muscle, trusted less.
            var scratch = Used()
            let strong = (liftsComponent(inputs, used: &scratch)?.points ?? 0) >= 60
            let confidence = (bmi >= 25 && bmi < 30 && strong ? 0.2 : 0.5) * massRecency(mass)
            let component = Component(measure: .bmi, points: bmiPoints(bmi), confidence: confidence, weight: 1)
            return combine(.body, [component], totalWeight: 1, inputs: used.inputs, usesHealthData: used.health)
        }
        return PartResult(part: .body)
    }

    // MARK: Recovery (2 weeks) = 0.4 sleep duration + 0.2 regularity + 0.25 HRV + 0.15 resting HR

    /// Hera's sleep score stands in for duration and regularity, its recovery score for HRV and resting
    /// heart rate, when Hera shares at least this many days of the last 14.
    static let heraMinimumDays = 3

    static func recovery(_ inputs: Inputs) -> PartResult {
        var used = Used()
        var components: [Component] = []
        let hera = inputs.heraDays
        let heraSleep = (hera?.value ?? []).compactMap(\.sleep).filter { (0...100).contains($0) }
        let heraRecovery = (hera?.value ?? []).compactMap(\.recovery).filter { (0...100).contains($0) }
        if let hera, heraSleep.count >= heraMinimumDays {
            components.append(Component(measure: .heraSleep, points: mean(heraSleep.map(Double.init)),
                                        confidence: min(1, Double(heraSleep.count) / 10), weight: 0.6))
            used.add(.heraScores, hera.origin)
        } else if let sleep = inputs.sleep {
            let nights = sleep.value.filter { $0.asleepMinutes.isFinite && (0...1200).contains($0.asleepMinutes) }
            if nights.count >= 3 {
                let hours = mean(nights.map(\.asleepMinutes)) / 60
                components.append(Component(measure: .sleepDuration, points: sleepPoints(hours: hours),
                                            confidence: min(1, Double(nights.count) / 10), weight: 0.4))
                used.add(.sleep, sleep.origin)
            }
            // Mid-sleep counted from noon, so 23:30 and 00:30 are an hour apart, not 23.
            let mids = nights.compactMap(\.midSleepMinute).filter { $0.isFinite && (0..<1440).contains($0) }
                .map { ($0 + 720).truncatingRemainder(dividingBy: 1440) }
            if mids.count >= 5 {
                components.append(Component(measure: .sleepRegularity, points: regularityPoints(sdMinutes: standardDeviation(mids)),
                                            confidence: min(1, Double(mids.count) / 10), weight: 0.2))
                used.add(.sleepTiming, sleep.origin)
            }
        }
        let medication = inputs.heartRateMedication?.value == true
        if let hera, heraRecovery.count >= heraMinimumDays {
            components.append(Component(measure: .heraRecovery, points: mean(heraRecovery.map(Double.init)),
                                        confidence: min(1, Double(heraRecovery.count) / 10), weight: 0.4))
            used.add(.heraScores, hera.origin)
        } else {
            if let hrv = inputs.hrv, hrv.value.days >= 7, hrv.value.recentMs > 0, hrv.value.baselineMs > 0,
               (5...300).contains(hrv.value.recentMs), (5...300).contains(hrv.value.baselineMs) {
                let spread = max(0.03, hrv.value.baselineLogSD ?? 0.1)
                let z = (log(hrv.value.recentMs) - log(hrv.value.baselineMs)) / spread
                components.append(Component(measure: .hrv, points: hrvPoints(z: z), confidence: min(1, Double(hrv.value.days) / 21),
                                            weight: 0.25))
                used.add(.hrv, hrv.origin)
            }
            if medication, let flag = inputs.heartRateMedication {
                used.add(.heartRateMedication, flag.origin)
            } else if let rhr = inputs.restingHeartRate, let baseline = rhr.value.baselineBpm, rhr.value.days >= 7,
                      (30...120).contains(rhr.value.recentBpm), (30...120).contains(baseline) {
                components.append(Component(measure: .restingHeartRateChange,
                                            points: restingHeartRateChangePoints(rhr.value.recentBpm - baseline),
                                            confidence: min(1, Double(rhr.value.days) / 14), weight: 0.15))
                used.add(.restingHeartRate, rhr.origin)
            }
        }
        return combine(.recovery, components, totalWeight: 1, inputs: used.inputs, usesHealthData: used.health)
    }

    static func mean(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    /// Population standard deviation.
    static func standardDeviation(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0 }
        let m = mean(values)
        return (values.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(values.count)).squareRoot()
    }
}
