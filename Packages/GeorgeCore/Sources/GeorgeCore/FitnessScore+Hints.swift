import Foundation

// "What to add": the missing inputs that would make the score fuller, most useful first, in plain and
// kind words. Never a weight-loss tip, never a judgement. The George-only score only ever asks for what
// can be entered in George itself.

extension FitnessScore {
    static func hints(for inputs: Inputs, variant: Variant, parts: [PartResult]) -> [Hint] {
        let georgeOnly = variant == .georgeOnly
        func weight(_ part: Part) -> Double { parts.first { $0.part == part }?.weight ?? 0 }
        func component(_ part: Part, _ measure: Measure) -> Component? {
            parts.first { $0.part == part }?.components.first { $0.measure == measure }
        }
        var hints: [Hint] = []
        func add(_ id: String, _ part: Part, _ gain: Double, _ text: String) {
            guard gain > 0.0001, parts.contains(where: { $0.part == part }) else { return }
            hints.append(Hint(id: id, part: part, text: text, gain: gain))
        }

        // Cardio (VO₂ max is all of it with a heart-rate-lowering medicine)
        let cardio = weight(.cardio)
        let medication = inputs.heartRateMedication?.value == true
        let vo2Share = medication ? 1 : 0.8
        if component(.cardio, .vo2max) == nil {
            add("add_vo2max", .cardio, cardio * vo2Share,
                "Take your Apple Watch on an outdoor walk, run or hike now and then – it estimates your cardio fitness (VO₂ max), the main piece of the cardio part.")
        } else if validAge(inputs) == nil {
            add("add_age", .cardio, cardio * vo2Share * (1 - noAgeConfidence),
                "Add your birth year in Settings → Your Training, so George compares your cardio fitness with people your age.")
        }
        let heraRecovery = component(.recovery, .heraRecovery) != nil
        if !medication, component(.cardio, .restingHeartRate) == nil {
            add("add_resting_hr", .cardio, cardio * 0.2 + (heraRecovery ? 0 : weight(.recovery) * 0.15),
                "Wear your Apple Watch through the day and at night – your resting heart rate counts in cardio and recovery.")
        }

        // Strength
        let strength = weight(.strength)
        let liftWeight = 1 - pushUpWeight(inputs.goal)
        if let lifts = component(.strength, .lifts) {
            // The patterns that scored (a lift too old to count is as good as missing).
            let scored = Set(parts.first { $0.part == .strength }?.inputs ?? [])
            let missing = LiftPattern.allCases.filter { !scored.contains(InputID($0)) }
            if LiftPattern.allCases.count - missing.count < 3, !missing.isEmpty {
                let names = missing.map { $0.title.lowercased() }
                let list = names.count > 1 ? names.dropLast().joined(separator: ", ") + " or " + (names.last ?? "") : names[0]
                add("add_more_lifts", .strength, strength * liftWeight * (1 - lifts.confidence),
                    "Add a \(list) to your training now and then for a fuller strength picture.")
            }
        } else if !inputs.lifts.isEmpty, scoredBodyMass(inputs) == nil {
            add("add_body_mass", .strength, strength * liftWeight, georgeOnly
                ? "Type your body weight in Settings → Your Training – the George-only score uses only what you enter in George."
                : "Add your body weight in Settings → Your Training or in the Health app – your lifts are measured against it.")
        } else {
            add("add_lifts", .strength, strength * liftWeight,
                "Log a squat, deadlift, bench press or barbell row with 1–10 reps – your best sets of the last 12 weeks make up the strength part. No barbell? One set of as many push-ups as you can counts too.")
            if inputs.lifts.isEmpty, scoredBodyMass(inputs) == nil {
                add("add_body_mass", .strength, strength * liftWeight * 0.5, georgeOnly
                    ? "Type your body weight in Settings → Your Training – the George-only score uses only what you enter in George."
                    : "Add your body weight in Settings → Your Training or in the Health app – your lifts are measured against it.")
            }
        }
        if inputs.goal == .endurance, component(.strength, .pushUps) == nil {
            add("add_push_ups", .strength, strength * pushUpWeight(inputs.goal),
                "Do one set of as many push-ups as you can now and then – for muscular endurance they count as much as your lifts.")
        }

        // Consistency
        if parts.first(where: { $0.part == .consistency })?.hasData != true {
            add("log_workouts", .consistency, weight(.consistency),
                "Log your workouts in George – consistency looks at your last four weeks.")
        }

        guard !georgeOnly else { return sorted(hints) }

        // Body
        let body = weight(.body)
        if let bmi = component(.body, .bmi) {
            add("add_waist", .body, body * (1 - bmi.confidence),
                "Add your waist in the Health app – waist to height says more than BMI, especially when you lift.")
        } else if component(.body, .waistToHeight) == nil, component(.body, .bodyFat) == nil {
            if inputs.waistCm != nil, validHeight(inputs) == nil {
                add("add_height", .body, body,
                    "Add your height in the Health app – with your waist it gives waist to height, the body measure George uses first.")
            } else {
                add("add_waist", .body, body,
                    "Add your waist and height in the Health app – waist to height is the body measure George uses first.")
            }
        }

        // Recovery
        let recovery = weight(.recovery)
        let sleep = component(.recovery, .heraSleep) ?? component(.recovery, .sleepDuration)
        if sleep == nil {
            add("add_sleep", .recovery, recovery * 0.6,
                "Wear your Apple Watch to bed, or let Hera share its scores – sleep is most of the recovery part.")
        }
        if !heraRecovery, component(.recovery, .hrv) == nil {
            add("add_hrv", .recovery, recovery * 0.25,
                "Wear your Apple Watch at night for about three weeks – George then compares your heart rate variability with your own usual.")
        }

        // Sex: the tables fit better (only when something sex-dependent is scored).
        if inputs.sex == nil {
            let dependent: [(Part, Measure)] = [(.cardio, .vo2max), (.strength, .lifts), (.strength, .pushUps), (.body, .bodyFat)]
            let gain = dependent.reduce(0.0) { total, entry in
                guard let c = component(entry.0, entry.1) else { return total }
                return total + weight(entry.0) * c.weight * (1 - noSexConfidence)
            }
            add("add_sex", .cardio, gain,
                "Add your sex under Fitness Score → Your Body, or in the Health app, so the tables fit you. Until then George uses values between the men's and women's tables.")
        }
        return sorted(hints)
    }

    static func sorted(_ hints: [Hint]) -> [Hint] {
        hints.sorted { ($0.gain, $1.id) > ($1.gain, $0.id) }
    }
}
