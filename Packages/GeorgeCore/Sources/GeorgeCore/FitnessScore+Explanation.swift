import Foundation

// "How it's calculated" (App Review 1.4.1: disclose the method, link the sources): every part with what it
// uses, its weight for each goal and its sources, then how the parts combine, missing data, smoothing,
// the bands and where the data stays. Training guidance and motivation only – no medical claims.

extension FitnessScore {
    /// The text of the "How it's calculated" screen.
    public struct Explanation: Equatable, Sendable {
        /// A part's weight for one goal.
        public struct GoalWeight: Equatable, Sendable {
            public var goal: TrainingGoal
            /// Whole percent.
            public var percent: Int
            /// The person's own goal.
            public var isCurrent: Bool
        }

        public struct Section: Equatable, Sendable, Identifiable {
            /// The part's raw value, or "combine", "missing", "smoothing", "bands", "data".
            public var id: String
            public var part: Part?
            public var title: String
            public var summary: String
            /// What it uses, one line each.
            public var uses: [String]
            /// For a part: its weight per goal, in `TrainingGoal` order.
            public var weights: [GoalWeight]
            /// Citations, plain text.
            public var sources: [String]
            /// For a part: which of its tables are George's own estimates (shown always, not behind Sources).
            public var estimate: String? = nil
        }

        public var version: String
        public var intro: String
        public var sections: [Section]
        public var disclaimer: String

        public func section(_ part: Part) -> Section? { sections.first { $0.part == part } }
    }

    public static let disclaimer = "For training guidance and motivation, not a medical assessment."

    /// The explanation, with `goal` marked in the weights. Only the parts the score is made of are listed
    /// (the George-only score: strength and consistency; without the body part when it is switched off),
    /// with the weights as that score uses them – whole percents that add up to 100 for every goal.
    public static func explanation(goal: TrainingGoal = .fitness, variant: Variant = .full,
                                   includesBody: Bool = true) -> Explanation {
        let included = parts(variant, includesBody: includesBody)
        let percents = Dictionary(uniqueKeysWithValues: TrainingGoal.allCases.map { g in
            (g, wholePercents(FitnessScore.weights(for: g, parts: included), order: included))
        })
        func weights(_ part: Part) -> [Explanation.GoalWeight] {
            TrainingGoal.allCases.map { g in
                Explanation.GoalWeight(goal: g, percent: percents[g]?[part] ?? 0, isCurrent: g == goal)
            }
        }
        let georgeOnly = variant == .georgeOnly
        let titles = included.map { $0.title.lowercased() }
        let names = titles.count > 1 ? titles.dropLast().joined(separator: ", ") + " and " + (titles.last ?? "") : titles.joined()
        let count = ["no", "one", "two", "three", "four", "five"][min(5, included.count)]
        let all: [Explanation.Section] = [
            Explanation.Section(
                id: Part.cardio.rawValue, part: .cardio, title: Part.cardio.title,
                summary: "How fit your heart and lungs are, compared with people of your age and sex.",
                uses: [
                    "VO₂ max from Apple Watch (80 %): the median of the last 30 days against the FRIEND 2022 median for your age and sex. At the median you get 60 points, at about the 90th percentile around 90.",
                    "Resting heart rate (20 %): your typical value over the last 60 days – 50 bpm gives 100 points, 70 bpm gives 70, 90 bpm gives 20.",
                    "A VO₂ max reading older than a month counts less; one older than half a year doesn't count.",
                    // George can't read medicines from Apple Health, so `heartRateMedication` is never set in the app.
                    "Resting heart rate always counts – George can't see heart-rate-lowering medicines in Health.",
                ],
                weights: weights(.cardio),
                sources: [
                    "Kaminsky LA et al. FRIEND registry reference standards for cardiorespiratory fitness. Mayo Clinic Proceedings 2022;97:285.",
                    "Zhang D et al. Resting heart rate, a meta-analysis of 46 studies. CMAJ 2016;188:E53.",
                    "Apple: About Cardio Fitness levels on Apple Watch (support.apple.com/HT211856).",
                ],
                estimate: "George's own estimates: the medians for men in their 60s and everyone in their 70s, and the points between percentiles."),
            Explanation.Section(
                id: Part.strength.rawValue, part: .strength, title: Part.strength.title,
                summary: "Your best lifts against your body weight, plus push-ups.",
                uses: [
                    "Best estimated one-rep max (Epley formula, sets of 1–10 reps only) of the last 12 weeks for squat, deadlift, bench press and barbell row. A front squat counts × 1.15 and an overhead press × 1.33.",
                    "Each lift divided by your body weight and compared with strength standards: beginner 20, novice 40, intermediate 60, advanced 80, elite 100 points. The best three of the four count.",
                    "From 40 on, lifts count 1 % more for every year, at most 30 % more.",
                    "Most push-ups in one set: 20 % of the part, 50 % with the goal Muscular endurance.",
                    georgeOnly ? "Body weight typed in George – never George's 75 kg placeholder, never one from Apple Health."
                        : "Body weight from Apple Health or typed in George – never George's 75 kg placeholder.",
                ],
                weights: weights(.strength),
                sources: [
                    "Epley B. Poundage chart. Boyd Epley Workout, 1985 (estimated one-rep max).",
                    "Strength standards: practitioner tables such as StrengthLevel (approximate, not research norms; the row ladder is George's own).",
                    "Yang J et al. Push-up capacity in active adult men. JAMA Network Open 2019;2:e188341.",
                ],
                estimate: "George's own estimates: the barbell row standards, the push-up ladders and the extra 1 % a year from 40."),
            Explanation.Section(
                id: Part.consistency.rawValue, part: .consistency, title: Part.consistency.title,
                summary: "How regularly you trained over the last four weeks.",
                uses: [
                    georgeOnly ? "Active minutes a week of your cardio in George (vigorous minutes count twice), with the Life's Essential 8 points: 150 minutes or more give 100."
                        : "Active minutes a week (vigorous minutes count twice), with the Life's Essential 8 points: 150 minutes or more give 100.",
                    "Strength days a week: 1 gives 50 points, 2 gives 90, 3 or more 100.",
                    "How much of your plan you did; without a plan, the weeks with a workout among the last eight.",
                    "For the goals Get stronger and Build muscle strength days count more (45 %), active minutes less (25 %).",
                ],
                weights: weights(.consistency),
                sources: [
                    "WHO guidelines on physical activity and sedentary behaviour, 2020.",
                    "Lloyd-Jones DM et al. Life's Essential 8. Circulation 2022;146:e18.",
                ]),
            Explanation.Section(
                id: Part.body.rawValue, part: .body, title: Part.body.title,
                summary: "One body measure: waist to height first, then body fat, then BMI.",
                uses: [
                    "Waist to height: 0.40–0.49 gives 100 points, 0.55 gives 70, 0.60 gives 45.",
                    "Body fat %, by the American Council on Exercise ranges for your sex.",
                    "BMI only when nothing else is there, and trusted less – it misjudges people who lift.",
                    "You can leave the body part out in Settings.",
                ],
                weights: weights(.body),
                sources: [
                    "NICE guideline NG246: Overweight and obesity management (waist-to-height ratio).",
                    "American Council on Exercise: body fat percentage ranges.",
                    "Lloyd-Jones DM et al. Life's Essential 8 (BMI points). Circulation 2022;146:e18.",
                ]),
            Explanation.Section(
                id: Part.recovery.rawValue, part: .recovery, title: Part.recovery.title,
                summary: "Your recovery habits over the last two weeks – not how ready you are today.",
                uses: [
                    "Sleep duration (40 %): 7–9 hours a night give 100 points, by Life's Essential 8.",
                    "Sleep regularity (20 %): how much the middle of your sleep moves from night to night.",
                    "Heart rate variability (25 %): your last week against your own usual of 60 days – never against other people.",
                    "Resting heart rate (15 %): your last week against your own usual.",
                    "When Hera shares its scores (and has enough days), its sleep score stands in for sleep and its recovery score for heart rate variability and resting heart rate.",
                ],
                weights: weights(.recovery),
                sources: [
                    "Lloyd-Jones DM et al. Life's Essential 8 (sleep points). Circulation 2022;146:e18.",
                    "Windred DP et al. Sleep regularity compared with sleep duration (UK Biobank). Sleep 2024;47:zsad253.",
                    "Australian Institute of Sport: heart rate variability best-practice guide.",
                ]),
        ]
        var general: [Explanation.Section] = [
            Explanation.Section(
                id: "combine", part: nil, title: "How the parts combine",
                summary: "Each part is 0–100. Your training goal decides how much each part counts.",
                uses: ["A part with little data counts less (its confidence), one without data not at all – it is never a zero."],
                weights: [], sources: []),
            Explanation.Section(
                id: "missing", part: nil, title: "Missing data",
                summary: "Coverage is the share of the score with data behind it.",
                uses: ["Under 50 % coverage there is no score yet – George tells you what to add instead."],
                weights: [], sources: []),
            Explanation.Section(
                id: "smoothing", part: nil, title: "Why it moves slowly",
                summary: "The score you see follows the day's score by about 13 % a day, so one odd day hardly moves it.",
                uses: [
                    "New data (a first VO₂ max, a first barbell lift) can move it at once: George then says \"Updated with new data\".",
                    "Your baseline is the average of your first 28 days with a score; George shows your progress against it.",
                ],
                weights: [], sources: []),
            Explanation.Section(
                id: "bands", part: nil, title: "Bands",
                summary: Band.allCases.map { "\($0.title) \($0 == .gettingStarted ? "under 40" : $0 == .excellent ? "85+" : "\($0.lowerBound)+")" }
                    .joined(separator: " · "),
                uses: [], weights: [], sources: []),
            Explanation.Section(
                id: "data", part: nil, title: "Your data",
                summary: "The full score uses Apple Health and stays on this device.",
                uses: [
                    "The George-only score uses only what you record in George: strength (with a body weight typed in George) and consistency.",
                    "Only the George-only score can go to iCloud, Thalia, Hera's exchange or your partners.",
                ],
                weights: [], sources: []),
        ]
        if variant == .georgeOnly {
            general[general.count - 1].summary = "This is the George-only score: strength and consistency from George's own records."
        }
        return Explanation(
            version: version,
            intro: "Your \(georgeOnly ? "George-only " : "")fitness score combines \(count) parts – \(names) – into one number from 0 to 100. It changes over weeks, not days.",
            sections: all.filter { $0.part.map(included.contains) ?? true } + general, disclaimer: disclaimer)
    }

    /// Whole percents of `weights` that add up to 100: rounded down, the rest to the largest remainders
    /// (in `order` on a tie) – so a renormalised 35.3 / 23.5 / 23.5 / 17.6 shows as 35 / 24 / 23 / 18.
    static func wholePercents(_ weights: [Part: Double], order: [Part]) -> [Part: Int] {
        let exact = order.map { ($0, (weights[$0] ?? 0) * 100) }
        var result = Dictionary(uniqueKeysWithValues: exact.map { ($0.0, Int(($0.1 + 1e-9).rounded(.down))) })
        let total = Int(exact.reduce(0) { $0 + $1.1 }.rounded())
        var rest = total - result.values.reduce(0, +)
        let byRemainder = exact.enumerated().sorted { a, b in
            let ra = a.element.1 - Double(result[a.element.0] ?? 0), rb = b.element.1 - Double(result[b.element.0] ?? 0)
            return abs(ra - rb) > 1e-9 ? ra > rb : a.offset < b.offset
        }
        for entry in byRemainder where rest > 0 {
            result[entry.element.0, default: 0] += 1
            rest -= 1
        }
        return result
    }
}
