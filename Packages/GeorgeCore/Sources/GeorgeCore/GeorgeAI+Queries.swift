import Foundation
import BinisoftKitCore

// Reading the read tools' input: each tool's values as a struct, with defaults and limits applied and
// the problems a schema can't catch (an unreadable day, a range that is too long) in words the model
// can act on.

extension GeorgeAI {
    /// What is wrong with a tool's input, in words the model can act on.
    public struct InputProblems: Error, Equatable, Sendable {
        public var problems: [String]

        public init(_ problems: [String]) {
            self.problems = problems
        }

        public init(_ problem: String) {
            problems = [problem]
        }

        public var message: String { problems.joined(separator: "; ") }

        /// The `is_error` answer: `{"INVALID_INPUT": "…"}`, as the kit's own check writes it.
        public var result: AIToolResult { .invalidInput(problems) }
    }

    /// A text value: trimmed, nil when missing, null or empty.
    static func text(_ input: AIJSON, _ key: String) -> String? {
        guard let value = input[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    /// An exercise id from a tool input: one line; nil when missing, null or George's own name key
    /// ("name:goblet squat", an exercise without an id) – that one is no id the library knows.
    static func exerciseID(_ input: AIJSON, _ key: String = "exercise_id") -> String? {
        guard let id = text(input, key).map(cell), !id.isEmpty, !id.lowercased().hasPrefix(nameKeyPrefix) else { return nil }
        return id
    }

    /// An exercise key as tool answers write its exercise_id: null for a name key (`WorkoutItem.exerciseKey`).
    static func exerciseIDJSON(_ key: String) -> AIJSON {
        key.isEmpty || key.hasPrefix(nameKeyPrefix) ? .null : .string(key)
    }

    /// How `WorkoutItem.exerciseKey` starts for an exercise without an id.
    static let nameKeyPrefix = "name:"

    /// The texts of an array value, trimmed, empty ones left out.
    static func texts(_ input: AIJSON, _ key: String, limit: Int = 12) -> [String] {
        (input[key]?.arrayValue ?? []).compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.prefix(limit).map { $0 }
    }

    /// A whole number clamped to `range`; `fallback` when missing or null.
    static func whole(_ input: AIJSON, _ key: String, default fallback: Int, in range: ClosedRange<Int>) -> Int {
        let value = input[key]?.intValue ?? input[key]?.doubleValue.map { Int($0.rounded()) } ?? fallback
        return min(max(value, range.lowerBound), range.upperBound)
    }

    /// A day as the model writes it: "2026-12-24" (or "24.12.2026"), "today", "yesterday".
    public static func day(_ text: String, today: String) -> String? {
        switch text.trimmingCharacters(in: .whitespaces).lowercased() {
        case "today", "heute": return today
        case "yesterday", "gestern": return BinisoftExchange.day(today, adding: -1)
        default: return LooseParse.day(text)
        }
    }

    /// Days from `first` through `last` ("2026-12-01" … "2026-12-03" is 3); 0 when unreadable.
    static func dayCount(from first: String, to last: String) -> Int {
        guard let start = BinisoftExchange.civilDays(first), let end = BinisoftExchange.civilDays(last) else { return 0 }
        return end - start + 1
    }

    /// `get_workouts`: the days, whether sets come too, and one workout's sessions only.
    public struct WorkoutsQuery: Equatable, Sendable {
        public var from: String
        public var to: String
        public var includeSets: Bool
        public var workoutKey: String?

        public init(from: String, to: String, includeSets: Bool = false, workoutKey: String? = nil) {
            self.from = from
            self.to = to
            self.includeSets = includeSets
            self.workoutKey = workoutKey
        }

        public var dayCount: Int { GeorgeAI.dayCount(from: from, to: to) }

        /// Whether `day` ("yyyy-mm-dd") is in the range (such days sort as text).
        public func contains(day: String) -> Bool { day >= from && day <= to }

        public static func parse(from input: AIJSON, today: String) -> Result<WorkoutsQuery, InputProblems> {
            let fromText = GeorgeAI.text(input, "from") ?? ""
            guard let first = GeorgeAI.day(fromText, today: today) else {
                return .failure(InputProblems("from: \"\(fromText)\" is not a day – write yyyy-mm-dd."))
            }
            var last = first
            if let toText = GeorgeAI.text(input, "to") {
                guard let parsed = GeorgeAI.day(toText, today: today) else {
                    return .failure(InputProblems("to: \"\(toText)\" is not a day – write yyyy-mm-dd."))
                }
                last = parsed
            }
            let query = WorkoutsQuery(from: min(first, last), to: max(first, last),
                                      includeSets: input["include_sets"]?.boolValue ?? false,
                                      workoutKey: GeorgeAI.text(input, "workout_key"))
            guard query.dayCount <= maxDays else {
                return .failure(InputProblems("That is \(query.dayCount) days; ask for at most \(maxDays) days per call."))
            }
            return .success(query)
        }
    }

    /// `get_exercise_stats`: which exercise (an id or a name) and how many weeks back.
    public struct ExerciseStatsQuery: Equatable, Sendable {
        public var exercise: String
        public var weeks: Int

        public init(exercise: String, weeks: Int = GeorgeAI.defaultStatsWeeks) {
            self.exercise = exercise
            self.weeks = weeks
        }

        /// Looks like a library or custom id ("fedb:Barbell_Squat", "custom:…") rather than a name.
        public var isID: Bool { exercise.contains(":") && !exercise.contains(" ") }

        public static func parse(from input: AIJSON) -> Result<ExerciseStatsQuery, InputProblems> {
            guard let exercise = GeorgeAI.text(input, "exercise") else {
                return .failure(InputProblems("exercise: give the exercise_id or the name."))
            }
            return .success(ExerciseStatsQuery(exercise: exercise,
                                               weeks: GeorgeAI.whole(input, "weeks", default: defaultStatsWeeks, in: 1...maxWeeks)))
        }
    }

    /// `get_training_summary`: weeks back and the grouping.
    public struct TrainingSummaryQuery: Equatable, Sendable {
        public enum GroupBy: String, CaseIterable, Sendable {
            case week, muscle, workout
        }

        public var weeks: Int
        public var groupBy: GroupBy

        public init(weeks: Int = GeorgeAI.defaultSummaryWeeks, groupBy: GroupBy) {
            self.weeks = weeks
            self.groupBy = groupBy
        }

        public static func parse(from input: AIJSON) -> Result<TrainingSummaryQuery, InputProblems> {
            let raw = GeorgeAI.text(input, "group_by") ?? ""
            guard let groupBy = GroupBy(rawValue: raw.lowercased()) else {
                return .failure(InputProblems("group_by: write week, muscle or workout."))
            }
            return .success(TrainingSummaryQuery(weeks: GeorgeAI.whole(input, "weeks", default: defaultSummaryWeeks, in: 1...maxWeeks),
                                                 groupBy: groupBy))
        }
    }

    /// `get_fitness_score`, `get_recovery`, `get_nutrition`: days back, by the tool's own limits.
    public struct DaysQuery: Equatable, Sendable {
        public var days: Int

        public init(days: Int) {
            self.days = days
        }

        /// The default and the most days `tool` allows (nil for tools without days).
        public static func limits(for tool: Tool) -> (default: Int, max: Int)? {
            switch tool {
            case .getFitnessScore: return (defaultScoreDays, maxScoreDays)
            case .getRecovery: return (defaultRecoveryDays, maxRecoveryDays)
            case .getNutrition: return (defaultNutritionDays, maxNutritionDays)
            default: return nil
            }
        }

        public static func parse(from input: AIJSON, tool: Tool) -> Result<DaysQuery, InputProblems> {
            guard let limits = limits(for: tool) else { return .failure(InputProblems("\(tool.rawValue) takes no days.")) }
            return .success(DaysQuery(days: GeorgeAI.whole(input, "days", default: limits.default, in: 1...limits.max)))
        }

        /// The days asked for, oldest first, ending with `today`.
        public func days(endingOn today: String) -> [String] {
            (0..<days).reversed().compactMap { BinisoftExchange.day(today, adding: -$0) }
        }
    }

    /// `search_exercises`: the words and the filters.
    public struct ExerciseSearchQuery: Equatable, Sendable {
        public var query: String
        public var muscle: String?
        public var equipment: String?
        public var kind: WorkoutKind?
        public var limit: Int

        public init(query: String, muscle: String? = nil, equipment: String? = nil, kind: WorkoutKind? = nil,
                    limit: Int = GeorgeAI.defaultSearchResults) {
            self.query = query
            self.muscle = muscle
            self.equipment = equipment
            self.kind = kind
            self.limit = limit
        }

        public static func parse(from input: AIJSON) -> Result<ExerciseSearchQuery, InputProblems> {
            let query = GeorgeAI.text(input, "query") ?? ""
            let muscle = GeorgeAI.text(input, "muscle")?.lowercased()
            if let muscle, !muscleNames.contains(muscle) {
                return .failure(InputProblems("muscle: \"\(muscle)\" isn't one of George's muscles."))
            }
            let kind = GeorgeAI.text(input, "kind")?.lowercased()
            if let kind, !workoutKinds.contains(kind) {
                return .failure(InputProblems("kind: \"\(kind)\" isn't one of George's kinds."))
            }
            let equipment = GeorgeAI.text(input, "equipment")?.lowercased()
            guard !query.isEmpty || muscle != nil || equipment != nil || kind != nil else {
                return .failure(InputProblems("query: write an exercise's name, or give a muscle, equipment or kind."))
            }
            return .success(ExerciseSearchQuery(query: query, muscle: muscle, equipment: equipment, kind: kind.map(WorkoutKind.init),
                                                limit: GeorgeAI.whole(input, "limit", default: defaultSearchResults,
                                                                      in: 1...maxSearchResults)))
        }

        /// Runs the search in George's library (equipment as the library writes it, see `equipment(in:)`).
        public func run(in catalog: ExerciseCatalog) -> [LibraryExercise] {
            catalog.search(query, kind: kind, muscle: muscle, equipment: equipment.map { Self.equipment($0, in: catalog) },
                           limit: limit)
        }

        /// The library's word for the equipment the model wrote: "dumbbells" → "dumbbell",
        /// "kettlebell" → "kettlebells", "bodyweight" → "body only", "ez bar" → "e-z curl bar". The
        /// library filters by its exact word, so anything else would find nothing.
        static func equipment(_ raw: String, in catalog: ExerciseCatalog) -> String {
            func folded(_ text: String) -> String {
                text.lowercased().filter { $0.isLetter }
            }
            let wanted = folded(raw)
            let synonyms: [String: String] = ["bodyweight": "body only", "none": "body only", "noequipment": "body only",
                                              "band": "bands", "resistanceband": "bands", "resistancebands": "bands",
                                              "ezbar": "e-z curl bar", "ezcurlbar": "e-z curl bar", "cables": "cable",
                                              "machines": "machine", "foamroller": "foam roll", "swissball": "exercise ball",
                                              "stabilityball": "exercise ball"]
            let known = catalog.allEquipment
            if let exact = known.first(where: { folded($0) == wanted }) { return exact }
            if let synonym = synonyms[wanted], known.contains(synonym) { return synonym }
            // One more or one less "s" ("dumbbells", "kettlebell").
            if let plural = known.first(where: { folded($0) == wanted + "s" || folded($0) + "s" == wanted }) { return plural }
            return raw
        }
    }

    // MARK: What the chat shows while a tool runs

    /// The chip under an answer: "Looked at 14 days", "Checked Bench Press".
    public static func activity(name: String, input: AIJSON, today: String? = nil) -> String {
        switch Tool(rawValue: name) {
        case .getWorkouts:
            if let today, case .success(let query) = WorkoutsQuery.parse(from: input, today: today) {
                if query.dayCount == 1 { return query.from == today ? "Looked at today" : "Looked at \(query.from)" }
                return "Looked at \(query.dayCount) days"
            }
            return "Looked at your workouts"
        case .getExerciseStats:
            return text(input, "exercise").map { "Checked \($0)" } ?? "Checked an exercise"
        case .getTrainingSummary:
            let weeks = whole(input, "weeks", default: defaultSummaryWeeks, in: 1...maxWeeks)
            return weeks == 1 ? "Looked at this week" : "Looked at \(weeks) weeks"
        case .getFitnessScore: return "Read your fitness score"
        case .getRecovery: return "Read your recovery"
        case .getNutrition: return "Read your nutrition"
        case .getGoals: return "Read your goals"
        case .searchExercises:
            return text(input, "query").map { "Searched exercises: \($0)" } ?? "Searched exercises"
        case .getMemory: return "Read what George remembers"
        case .proposeWorkout: return "Prepared a workout"
        case .proposeProgramCSV: return "Prepared a program"
        case .proposeTutorial: return "Wrote a tutorial"
        case .proposeMemoryNote: return "Suggested a note"
        case .proposeCoachRules: return "Prepared coach rules"
        case .proposeSetChange: return "Suggested a change"
        case .publishReview: return "Wrote a review"
        case nil:
            // A tool added later: its name in words ("get_week_plan" → "Week plan").
            var words = name.split(separator: "_").map(String.init)
            if let first = words.first, ["get", "read", "find", "list"].contains(first) { words.removeFirst() }
            let text = words.joined(separator: " ")
            return text.isEmpty ? "Looked something up" : text.prefix(1).uppercased() + text.dropFirst()
        }
    }

    /// The SF Symbol of a tool's chip.
    public static func activitySymbol(name: String) -> String {
        switch Tool(rawValue: name) {
        case .getWorkouts: "calendar"
        case .getExerciseStats: "chart.line.uptrend.xyaxis"
        case .getTrainingSummary: "chart.bar"
        case .getFitnessScore: "gauge.with.dots.needle.67percent"
        case .getRecovery: "bed.double"
        case .getNutrition: "fork.knife"
        case .getGoals: "target"
        case .searchExercises: "magnifyingglass"
        case .getMemory: "brain"
        case .proposeWorkout, .proposeProgramCSV: "list.bullet.clipboard"
        case .proposeTutorial: "book"
        case .proposeMemoryNote: "brain.head.profile"
        case .proposeCoachRules: "slider.horizontal.3"
        case .proposeSetChange: "arrow.up.arrow.down"
        case .publishReview: "checkmark.seal"
        case nil: "sparkle.magnifyingglass"
        }
    }
}
