import Foundation

// The reference tables behind the parts (score.md §1 and §3). Published tables are used as published
// (Life's Essential 8 points are steps, not curves); the curves between published points are George's
// heuristics and say so. Without a sex the tables use the middle of the men's and women's values.

extension FitnessScore {
    /// Piecewise linear through `points` (ascending x), clamped at both ends.
    static func interp(_ x: Double, _ points: [(Double, Double)]) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        if x <= first.0 { return first.1 }
        if x >= last.0 { return last.1 }
        for index in 1..<points.count where x <= points[index].0 {
            let (x0, y0) = points[index - 1], (x1, y1) = points[index]
            guard x1 > x0 else { return y1 }
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
        }
        return last.1
    }

    /// The middle of a men's and a women's table of the same shape.
    static func middle(_ men: [(Double, Double)], _ women: [(Double, Double)]) -> [(Double, Double)] {
        zip(men, women).map { (($0.0 + $1.0) / 2, ($0.1 + $1.1) / 2) }
    }

    /// The tables' trust without a sex: they fit less well.
    static let noSexConfidence = 0.8
    /// VO₂ max without an age is compared with 40-year-olds, trusted less.
    static let noAgeConfidence = 0.7
    static let ageWhenUnknown = 40

    // MARK: Recency

    /// VO₂ max: Apple Watch estimates it on outdoor walks, runs and hikes, so it can be weeks old.
    static func vo2Recency(_ daysAgo: Int?) -> Double {
        let days = daysAgo ?? 0
        switch days {
        case ...30: return 1
        case ...90: return 0.7
        case ...180: return 0.4
        default: return 0
        }
    }

    /// Waist and body fat: a measurement of the last two months counts fully.
    static func measurementRecency(_ daysAgo: Int?) -> Double {
        let days = daysAgo ?? 0
        switch days {
        case ...60: return 1
        case ...180: return 0.7
        case ...365: return 0.4
        default: return 0
        }
    }

    /// A Health weight; a typed one has no date and counts as current.
    static func bodyMassRecency(_ daysAgo: Int?) -> Double {
        let days = daysAgo ?? 0
        switch days {
        case ...30: return 1
        case ...90: return 0.8
        case ...365: return 0.5
        default: return 0
        }
    }

    /// Best lifts and push-ups: the last 12 weeks count fully, up to half a year half.
    static func liftRecency(_ daysAgo: Int?) -> Double {
        let days = daysAgo ?? 0
        switch days {
        case ...84: return 1
        case ...182: return 0.5
        default: return 0
        }
    }

    // MARK: Cardio

    /// FRIEND 2022 treadmill VO₂ max medians (ml/kg/min) at the middle of each decade (25 = 20–29 …).
    /// From secondary tables that agree with each other (score.md); 60–69 men and the 70s are estimated
    /// from the neighbouring values – check against the paper's table (Kaminsky et al. 2022).
    static let vo2MedianMen: [(Double, Double)] = [(25, 46.5), (35, 39.7), (45, 35.3), (55, 29.2), (65, 24.7), (75, 21.0)]
    static let vo2MedianWomen: [(Double, Double)] = [(25, 36.6), (35, 28.3), (45, 25.7), (55, 22.9), (65, 19.6), (75, 17.5)]

    /// The median at `age`, between decade middles so a birthday never makes a jump.
    static func vo2Median(age: Int, sex: Sex?) -> Double {
        let x = Double(min(80, max(20, age)))
        switch sex {
        case .male: return interp(x, vo2MedianMen)
        case .female: return interp(x, vo2MedianWomen)
        case nil: return (interp(x, vo2MedianMen) + interp(x, vo2MedianWomen)) / 2
        }
    }

    /// Points from VO₂ max against the median of the age and sex: 1.0 × median = 60 points (the 50th
    /// percentile). Checked on men 20–29: the 10th percentile (28.6) gives about 19, the 90th (58.6)
    /// about 91 – slightly generous at the top for women and older men (score.md).
    static func vo2Points(_ vo2: Double, age: Int, sex: Sex?) -> Double {
        let ratio = vo2 / vo2Median(age: age, sex: sex)
        return interp(ratio, [(0.55, 5), (0.62, 20), (0.80, 40), (1.0, 60), (1.15, 80), (1.27, 92), (1.40, 100)])
    }

    /// Resting heart rate, bpm (Zhang 2016: lower is better, roughly linear).
    static func restingHeartRatePoints(_ bpm: Double) -> Double {
        interp(bpm, [(50, 100), (60, 90), (70, 70), (80, 45), (90, 20)])
    }

    // MARK: Strength

    /// Body-weight multiples for beginner, novice, intermediate, advanced and elite (20, 40, 60, 80, 100
    /// points). Practitioner tables (StrengthLevel and others), approximate – not research norms. The row
    /// ladder is George's own, a little below the bench press.
    static func strengthLadder(_ pattern: LiftPattern, sex: Sex?) -> [Double] {
        let men: [Double], women: [Double]
        switch pattern {
        case .squat: (men, women) = ([0.75, 1.25, 1.50, 2.00, 2.50], [0.50, 0.75, 1.25, 1.75, 2.25])
        case .hinge: (men, women) = ([1.00, 1.50, 2.00, 2.50, 3.00], [0.50, 1.00, 1.25, 1.75, 2.50])
        case .push: (men, women) = ([0.50, 0.75, 1.00, 1.50, 2.00], [0.25, 0.50, 0.75, 1.00, 1.50])
        case .pull: (men, women) = ([0.40, 0.65, 0.90, 1.20, 1.50], [0.20, 0.35, 0.55, 0.80, 1.05])
        }
        switch sex {
        case .male: return men
        case .female: return women
        case nil: return zip(men, women).map { ($0 + $1) / 2 }
        }
    }

    /// Points from e1RM ÷ body weight; below beginner a straight line down to 0.
    static func liftPoints(_ pattern: LiftPattern, ratio: Double, sex: Sex?) -> Double {
        let ladder = strengthLadder(pattern, sex: sex)
        var points: [(Double, Double)] = [(0, 0)]
        for (index, multiple) in ladder.enumerated() { points.append((multiple, Double(index + 1) * 20)) }
        return interp(ratio, points)
    }

    /// Masters adjustment (heuristic, like the masters multipliers): +1 % a year after 40, at most +30 %.
    static func ageFactor(_ age: Int?) -> Double {
        guard let age else { return 1 }
        return min(1.3, 1 + 0.01 * Double(max(0, age - 40)))
    }

    /// Most push-ups in one set (heuristic ladders).
    static let pushUpsMen: [(Double, Double)] = [(0, 0), (10, 30), (20, 55), (30, 75), (40, 100)]
    static let pushUpsWomen: [(Double, Double)] = [(0, 0), (5, 30), (12, 55), (20, 75), (30, 100)]

    static func pushUpPoints(_ reps: Double, sex: Sex?) -> Double {
        switch sex {
        case .male: return interp(reps, pushUpsMen)
        case .female: return interp(reps, pushUpsWomen)
        case nil: return interp(reps, middle(pushUpsMen, pushUpsWomen))
        }
    }

    // MARK: Consistency

    /// Life's Essential 8 activity points from minutes a week (moderate + 2 × vigorous), as published.
    static func activityPoints(_ minutes: Double) -> Double {
        switch minutes {
        case 150...: return 100
        case 120..<150: return 90
        case 90..<120: return 80
        case 60..<90: return 60
        case 30..<60: return 40
        case let m where m > 0: return 20
        default: return 0
        }
    }

    /// Strength days a week (WHO: 2 or more); no penalty above 3.
    static func strengthDayPoints(_ days: Double) -> Double {
        interp(days, [(0, 0), (1, 50), (2, 90), (3, 100)])
    }

    // MARK: Body

    /// Waist to height (NICE NG246: under 0.5 healthy). Under 0.40 is 85, with no "lower is better".
    static func waistToHeightPoints(_ ratio: Double) -> Double {
        if ratio < 0.40 { return 85 }
        return interp(ratio, [(0.40, 100), (0.49, 100), (0.55, 70), (0.60, 45), (0.65, 25), (0.70, 10)])
    }

    /// Body fat % (ACE ranges); under the athletes' floor is 80.
    static let bodyFatMen: [(Double, Double)] = [(6, 100), (17, 100), (24, 75), (30, 45), (35, 25)]
    static let bodyFatWomen: [(Double, Double)] = [(14, 100), (24, 100), (31, 75), (37, 45), (42, 25)]

    static func bodyFatPoints(_ percent: Double, sex: Sex?) -> Double {
        let table: [(Double, Double)]
        switch sex {
        case .male: table = bodyFatMen
        case .female: table = bodyFatWomen
        case nil: table = middle(bodyFatMen, bodyFatWomen)
        }
        if let floor = table.first?.0, percent < floor { return 80 }
        return interp(percent, table)
    }

    /// BMI, Life's Essential 8 points; under 18.5 is 70 (and George never suggests losing weight).
    static func bmiPoints(_ bmi: Double) -> Double {
        switch bmi {
        case ..<18.5: return 70
        case 18.5..<25: return 100
        case 25..<30: return 70
        case 30..<35: return 30
        case 35..<40: return 15
        default: return 0
        }
    }

    // MARK: Recovery

    /// Life's Essential 8 sleep points from the average hours a night, as published.
    static func sleepPoints(hours: Double) -> Double {
        switch hours {
        case ..<4: return 0
        case 4..<5: return 20
        case 5..<6: return 40
        case 6..<7: return 70
        case 7..<9: return 100
        case 9..<10: return 90
        default: return 40
        }
    }

    /// Standard deviation of mid-sleep, minutes (regular sleep timing; Windred 2024).
    static func regularityPoints(sdMinutes: Double) -> Double {
        interp(sdMinutes, [(30, 100), (60, 75), (90, 50), (120, 25)])
    }

    /// HRV: how far the last week sits below the person's own usual, in standard deviations of ln(SDNN).
    /// Within half a standard deviation (the smallest worthwhile change) or above is 100.
    static func hrvPoints(z: Double) -> Double {
        interp(z, [(-3, 10), (-2, 35), (-1.5, 55), (-1, 80), (-0.5, 100)])
    }

    /// Resting heart rate of the last week above the usual, bpm.
    static func restingHeartRateChangePoints(_ delta: Double) -> Double {
        interp(delta, [(2, 100), (5, 70), (8, 40)])
    }
}
