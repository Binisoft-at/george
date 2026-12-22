import Foundation

/// The one coach sentence on Today's hero: why this workout, or what to mind today – never a card
/// of its own. At most one line of `maxLength` characters, or none.
public enum TodayCoachLine {
    public static let maxLength = 60

    public struct Input: Sendable {
        /// Muscles the suggested workout trains that are still recovering ("Legs"), most tired first.
        public var fatiguedMuscles: [String]
        /// How ready those muscles are, 0…1; nil while the history isn't in yet.
        public var readinessScore: Double?
        /// Another workout of the program that is fresher today.
        public var fresherTemplate: (id: UUID, title: String)?
        /// Today's energy check-in (or the forecast) is low.
        public var lowEnergyToday: Bool
        /// Training days the weekly goal still needs; nil without a goal.
        public var daysLeftForGoal: Int?
        /// Days of the week that could still be skipped and meet the goal.
        public var slackDays: Int?
        /// When the workout was done last ("Mon"); nil if never.
        public var lastDoneText: String?

        public init(fatiguedMuscles: [String] = [], readinessScore: Double? = nil, fresherTemplate: (id: UUID, title: String)? = nil,
                    lowEnergyToday: Bool = false, daysLeftForGoal: Int? = nil, slackDays: Int? = nil, lastDoneText: String? = nil) {
            self.fatiguedMuscles = fatiguedMuscles
            self.readinessScore = readinessScore
            self.fresherTemplate = fresherTemplate
            self.lowEnergyToday = lowEnergyToday
            self.daysLeftForGoal = daysLeftForGoal
            self.slackDays = slackDays
            self.lastDoneText = lastDoneText
        }
    }

    public enum Tone: Equatable, Sendable {
        case caution, calm, good
    }

    public enum Action: Equatable, Sendable {
        /// Start the fresher workout instead.
        case startFresher(UUID)
    }

    public struct Line: Equatable, Sendable {
        public var text: String
        public var tone: Tone
        public var action: Action?

        public init(text: String, tone: Tone, action: Action? = nil) {
            self.text = text
            self.tone = tone
            self.action = action
        }
    }

    /// Readiness below this says "go by feel".
    public static let lowReadiness = 0.85

    /// The first rule that applies, in order: a fresher workout for tired muscles, tired muscles,
    /// low energy, a goal with no day to spare, all recovered since last time. Nil when none applies
    /// (or its sentence would be too long).
    public static func pick(_ input: Input) -> Line? {
        let muscles = input.fatiguedMuscles.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let readiness = input.readinessScore

        if !muscles.isEmpty, let fresher = input.fresherTemplate {
            let text = fitting([
                "\(muscleText(muscles, count: 2)) still recovering – \(fresher.title) is fresher.",
                "\(muscleText(muscles, count: 1)) still recovering – \(fresher.title) is fresher.",
                "Still recovering – \(fresher.title) is fresher.",
                "Still recovering – a fresher workout is ready.",
            ])
            if let text { return Line(text: text, tone: .caution, action: .startFresher(fresher.id)) }
        }
        if !muscles.isEmpty, let readiness, readiness < lowReadiness {
            let percent = Int((max(0, readiness) * 100).rounded())
            let text = fitting([
                "\(muscleText(muscles, count: 2)) \(percent) % ready – go by feel today.",
                "\(muscleText(muscles, count: 1)) \(percent) % ready – go by feel today.",
            ])
            if let text { return Line(text: text, tone: .caution) }
        }
        if input.lowEnergyToday {
            return Line(text: "Low energy today – hold last time's numbers.", tone: .calm)
        }
        if input.slackDays == 0, let days = input.daysLeftForGoal, days > 0 {
            let text = "\(days) day\(days == 1 ? "" : "s") left for your goal – today keeps the streak."
            if text.count <= maxLength { return Line(text: text, tone: .caution) }
        }
        if muscles.isEmpty, readiness.map({ $0 >= lowReadiness }) ?? true,
           let last = input.lastDoneText?.trimmingCharacters(in: .whitespaces), !last.isEmpty {
            let text = "Last done \(last) – everything's recovered."
            if text.count <= maxLength { return Line(text: text, tone: .good) }
        }
        return nil
    }

    /// "Legs", "Chest & triceps": the first `count` muscles, the first one capitalised.
    private static func muscleText(_ muscles: [String], count: Int) -> String {
        let names = muscles.prefix(count).enumerated().map { index, name in
            index == 0 ? name.prefix(1).uppercased() + name.dropFirst() : name.lowercased()
        }
        return names.joined(separator: " & ")
    }

    private static func fitting(_ candidates: [String]) -> String? {
        candidates.first { $0.count <= maxLength }
    }
}
