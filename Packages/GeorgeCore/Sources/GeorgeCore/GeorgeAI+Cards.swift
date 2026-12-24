import Foundation
import BinisoftKitCore

// The inputs of the propose tools as plain values: a workout (rendered as George program CSV v2 for
// the importer), a tutorial (rendered as the exercise's instructions), a live set change (a one-tap
// chip) and a review (a card). Each `parse(from:)` reads what the schema already checked and adds
// the checks a schema can't make, in words the model can act on.

extension GeorgeAI {
    // MARK: Workout

    /// `propose_workout`'s input.
    public struct WorkoutDraft: Equatable, Sendable {
        public enum SaveAs: String, CaseIterable, Codable, Sendable {
            case todayOnly = "today_only"
            case newTemplate = "new_template"
            case replaceTemplate = "replace_template"
        }

        /// Several exercises done in rounds (cardio intervals go through propose_program_csv's phases).
        public enum GroupStyle: String, CaseIterable, Codable, Sendable {
            case superset, circuit, emom, amrap
        }

        public enum SetType: String, CaseIterable, Codable, Sendable {
            case warmup, working, drop, failure
        }

        public struct Exercise: Equatable, Sendable {
            public var exerciseID: String?
            public var name: String
            public var sets: Int
            /// "8", "8-10", "12/10/8" or "AMRAP" as the CSV writes it.
            public var reps: String?
            public var weightKg: Double?
            public var durationSeconds: Int?
            public var restSeconds: Int?
            /// "2" or "1-3".
            public var rir: String?
            public var perSide: Bool
            public var setType: SetType
            public var muscles: [String]
            public var notes: String?

            public init(exerciseID: String? = nil, name: String, sets: Int, reps: String? = nil, weightKg: Double? = nil,
                        durationSeconds: Int? = nil, restSeconds: Int? = nil, rir: String? = nil, perSide: Bool = false,
                        setType: SetType = .working, muscles: [String] = [], notes: String? = nil) {
                self.exerciseID = exerciseID
                self.name = name
                self.sets = sets
                self.reps = reps
                self.weightKg = weightKg
                self.durationSeconds = durationSeconds
                self.restSeconds = restSeconds
                self.rir = rir
                self.perSide = perSide
                self.setType = setType
                self.muscles = muscles
                self.notes = notes
            }
        }

        public struct Block: Equatable, Sendable {
            public var section: String?
            public var groupStyle: GroupStyle?
            public var rounds: Int?
            public var restAfterRoundSeconds: Int?
            public var exercises: [Exercise]

            public init(section: String? = nil, groupStyle: GroupStyle? = nil, rounds: Int? = nil, restAfterRoundSeconds: Int? = nil,
                        exercises: [Exercise]) {
                self.section = section
                self.groupStyle = groupStyle
                self.rounds = rounds
                self.restAfterRoundSeconds = restAfterRoundSeconds
                self.exercises = exercises
            }
        }

        public var title: String
        public var purpose: String?
        public var kind: WorkoutKind
        public var saveAs: SaveAs
        public var replacesWorkoutKey: String?
        public var program: String?
        public var schedule: String?
        public var notes: String?
        public var blocks: [Block]

        public init(title: String, purpose: String? = nil, kind: WorkoutKind = .gym, saveAs: SaveAs = .newTemplate,
                    replacesWorkoutKey: String? = nil, program: String? = nil, schedule: String? = nil, notes: String? = nil,
                    blocks: [Block]) {
            self.title = title
            self.purpose = purpose
            self.kind = kind
            self.saveAs = saveAs
            self.replacesWorkoutKey = replacesWorkoutKey
            self.program = program
            self.schedule = schedule
            self.notes = notes
            self.blocks = blocks
        }

        /// Every exercise with its place in the input ("blocks[1].exercises[0]").
        public var entries: [(path: String, exercise: Exercise)] {
            blocks.enumerated().flatMap { b, block in
                block.exercises.enumerated().map { (path: "blocks[\(b)].exercises[\($0.offset)]", exercise: $0.element) }
            }
        }

        public static func parse(from input: AIJSON) -> Result<WorkoutDraft, InputProblems> {
            var problems: [String] = []
            let title = GeorgeAI.cell(GeorgeAI.text(input, "title") ?? "")
            if title.isEmpty { problems.append("title: give the workout a name.") }
            let kindText = GeorgeAI.text(input, "workout_type")?.lowercased() ?? "gym"
            if !workoutKinds.contains(kindText) { problems.append("workout_type: \"\(kindText)\" isn't one of George's kinds.") }
            let saveAs = SaveAs(rawValue: GeorgeAI.text(input, "save_as") ?? "")
            if saveAs == nil { problems.append("save_as: write today_only, new_template or replace_template.") }
            let replaces = GeorgeAI.text(input, "replaces_workout_key").map(GeorgeAI.cell)
            if saveAs == .replaceTemplate, replaces == nil {
                problems.append("replaces_workout_key: replace_template needs the template's workout_key.")
            }
            let schedule = GeorgeAI.text(input, "schedule").map(GeorgeAI.cell)
            if let schedule, ProgramCSV.weekdays(from: schedule).isEmpty {
                problems.append("schedule: write weekdays like \"Mon;Thu\".")
            }
            var blocks: [Block] = []
            for (b, blockJSON) in (input["blocks"]?.arrayValue ?? []).enumerated() {
                let style = GeorgeAI.text(blockJSON, "group_style").map { GroupStyle(rawValue: $0.lowercased()) }
                if case .some(.none) = style {
                    problems.append("blocks[\(b)].group_style: write superset, circuit, emom, amrap or null.")
                }
                var exercises: [Exercise] = []
                for (e, json) in (blockJSON["exercises"]?.arrayValue ?? []).enumerated() {
                    let path = "blocks[\(b)].exercises[\(e)]"
                    let name = GeorgeAI.cell(GeorgeAI.text(json, "name") ?? "")
                    if name.isEmpty { problems.append("\(path).name: missing.") }
                    let sets = json["sets"]?.intValue ?? 0
                    if !(1...20).contains(sets) { problems.append("\(path).sets: a whole number from 1 to 20.") }
                    var reps = GeorgeAI.text(json, "reps")
                    if let raw = reps {
                        if let normalized = GeorgeAI.repsCell(raw) { reps = normalized } else {
                            problems.append("\(path).reps: \"\(raw)\" – write 8, 8-10, 12/10/8 or AMRAP.")
                        }
                    }
                    var rir = GeorgeAI.text(json, "rir")
                    if let raw = rir {
                        if let range = RIRRange(raw) { rir = range.normalized } else {
                            problems.append("\(path).rir: \"\(raw)\" – write a number 0–10 or a range like 1-3.")
                        }
                    }
                    let setType = SetType(rawValue: GeorgeAI.text(json, "set_type")?.lowercased() ?? "working")
                    if setType == nil { problems.append("\(path).set_type: write warmup, working, drop or failure.") }
                    let muscles = GeorgeAI.texts(json, "muscles").map { $0.lowercased() }
                    for muscle in muscles where !muscleNames.contains(muscle) {
                        problems.append("\(path).muscles: \"\(muscle)\" isn't one of George's muscles.")
                    }
                    let weight = json["weight_kg"]?.doubleValue
                    if let weight, !(0...ProgramCSV.maxWeightKg).contains(weight) {
                        problems.append("\(path).weight_kg: 0 to 1000 kg.")
                    }
                    exercises.append(Exercise(
                        exerciseID: GeorgeAI.exerciseID(json), name: name, sets: sets, reps: reps,
                        weightKg: weight.flatMap { $0 > 0 ? $0 : nil }, durationSeconds: json["duration_s"]?.intValue,
                        restSeconds: json["rest_s"]?.intValue, rir: rir, perSide: json["per_side"]?.boolValue ?? false,
                        setType: setType ?? .working, muscles: muscles.filter(muscleNames.contains),
                        notes: GeorgeAI.text(json, "notes").map(GeorgeAI.cell)
                    ))
                }
                if exercises.isEmpty { problems.append("blocks[\(b)].exercises: add at least one exercise.") }
                blocks.append(Block(section: GeorgeAI.text(blockJSON, "section").map(GeorgeAI.cell), groupStyle: style ?? nil,
                                    rounds: blockJSON["rounds"]?.intValue, restAfterRoundSeconds: blockJSON["rest_after_round_s"]?.intValue,
                                    exercises: exercises))
            }
            if blocks.isEmpty { problems.append("blocks: add at least one block with exercises.") }
            guard problems.isEmpty, let saveAs else { return .failure(InputProblems(problems)) }
            return .success(WorkoutDraft(
                title: title, purpose: GeorgeAI.text(input, "purpose").map(GeorgeAI.cell), kind: WorkoutKind(kindText), saveAs: saveAs,
                replacesWorkoutKey: saveAs == .replaceTemplate ? replaces : nil, program: programName(GeorgeAI.text(input, "program")),
                schedule: schedule, notes: GeorgeAI.text(input, "notes").map(GeorgeAI.cell), blocks: blocks
            ))
        }

        /// The program cell: one line, and never starting with "#" – the importer skips such a row as a comment.
        static func programName(_ raw: String?) -> String? {
            guard let raw else { return nil }
            let name = String(GeorgeAI.cell(raw).drop { $0 == "#" }).trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : name
        }

        /// The columns the rendered CSV uses (a subset of George program CSV v2).
        static let header = [
            "program", "workout", "workout_subtitle", "workout_type", "workout_key", "schedule", "workout_notes", "section", "group",
            "group_style", "rounds", "rest_after_round", "exercise", "exercise_id", "set_type", "sets", "reps", "weight", "duration",
            "rest", "rir", "per_side", "muscles", "notes",
        ]

        /// The workout as George program CSV v2, and which input entry each CSV line came from
        /// (line numbers as the importer counts them: the marker is line 1, the header line 2).
        public func csv() -> (text: String, paths: [Int: String]) {
            var rows: [[String]] = [Self.header]
            var paths: [Int: String] = [:]
            let groups = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)
            var groupIndex = 0
            for (b, block) in blocks.enumerated() {
                var letter = ""
                if block.groupStyle != nil {
                    letter = groups[min(groupIndex, groups.count - 1)]
                    groupIndex += 1
                }
                for (e, exercise) in block.exercises.enumerated() {
                    let first = rows.count == 1
                    let groupHead = e == 0 && !letter.isEmpty
                    var cells: [String: String] = [
                        "section": GeorgeAI.cell(block.section ?? ""),
                        "group": letter,
                        "exercise": GeorgeAI.cell(exercise.name),
                        "exercise_id": GeorgeAI.cell(exercise.exerciseID ?? ""),
                        "set_type": exercise.setType == .working ? "" : exercise.setType.rawValue,
                        "sets": String(exercise.sets),
                        "reps": exercise.reps ?? "",
                        "weight": exercise.weightKg.map(GeorgeAI.kg) ?? "",
                        "duration": exercise.durationSeconds.map(GeorgeAI.timeCell) ?? "",
                        "rest": exercise.restSeconds.map(GeorgeAI.timeCell) ?? "",
                        "rir": exercise.rir ?? "",
                        "per_side": exercise.perSide ? "yes" : "",
                        "muscles": exercise.muscles.joined(separator: ";"),
                        "notes": GeorgeAI.cell(exercise.notes ?? ""),
                    ]
                    if groupHead {
                        cells["group_style"] = block.groupStyle?.rawValue ?? ""
                        cells["rounds"] = block.rounds.map(String.init) ?? ""
                        cells["rest_after_round"] = block.restAfterRoundSeconds.map(GeorgeAI.timeCell) ?? ""
                    }
                    if first {
                        cells["program"] = Self.programName(program) ?? defaultProgramName
                        cells["workout"] = GeorgeAI.cell(title)
                        cells["workout_subtitle"] = GeorgeAI.cell(purpose ?? "")
                        cells["workout_type"] = kind.rawValue
                        cells["workout_key"] = GeorgeAI.cell(replacesWorkoutKey ?? "")
                        cells["schedule"] = GeorgeAI.cell(schedule ?? "")
                        cells["workout_notes"] = GeorgeAI.cell(notes ?? "")
                    }
                    rows.append(Self.header.map { cells[$0] ?? "" })
                    // Line 1 is the marker, line 2 the header, so row n of `rows` (header = 0) is line n + 2.
                    paths[rows.count + 1] = "blocks[\(b)].exercises[\(e)]"
                }
            }
            return (ProgramCSV.v2Marker + "\n" + CSVReader.write(rows: rows), paths)
        }
    }

    /// A text for one CSV cell: one line, trimmed.
    static func cell(_ text: String) -> String {
        text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Seconds as the CSV writes times: "3 min", "90 s".
    static func timeCell(_ seconds: Int) -> String {
        seconds > 0 && seconds % 60 == 0 ? "\(seconds / 60) min" : "\(max(0, seconds)) s"
    }

    /// Reps as the CSV reads them: "8", "8-10", a per-set list "12/10/8" or "AMRAP"; nil for anything else.
    static func repsCell(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-").replacingOccurrences(of: " ", with: "")
        if ["amrap", "max"].contains(text.lowercased()) { return "AMRAP" }
        let parts = text.split(whereSeparator: { $0 == "/" || $0 == "," }).map(String.init)
        guard !parts.isEmpty, parts.count <= 20 else { return nil }
        for part in parts {
            let bounds = part.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
            guard (1...2).contains(bounds.count), let low = bounds[0], let high = bounds[bounds.count - 1],
                  (1...100).contains(low), (low...100).contains(high) else { return nil }
            if parts.count > 1 && bounds.count > 1 { return nil }
        }
        return parts.joined(separator: "/")
    }

    // MARK: Tutorial

    /// `propose_tutorial`'s input: how to do one exercise.
    public struct Tutorial: Codable, Equatable, Sendable {
        public var exerciseID: String?
        public var name: String
        public var setup: [String]
        public var steps: [String]
        public var cues: [String]
        public var mistakes: [String]
        public var breathing: String?
        public var regressions: [String]
        public var progressions: [String]
        public var safety: [String]
        public var muscles: [String]
        public var videoSearchQuery: String?

        public init(exerciseID: String? = nil, name: String, setup: [String] = [], steps: [String], cues: [String] = [],
                    mistakes: [String] = [], breathing: String? = nil, regressions: [String] = [], progressions: [String] = [],
                    safety: [String] = [], muscles: [String] = [], videoSearchQuery: String? = nil) {
            self.exerciseID = exerciseID
            self.name = name
            self.setup = setup
            self.steps = steps
            self.cues = cues
            self.mistakes = mistakes
            self.breathing = breathing
            self.regressions = regressions
            self.progressions = progressions
            self.safety = safety
            self.muscles = muscles
            self.videoSearchQuery = videoSearchQuery
        }

        public static func parse(from input: AIJSON) -> Result<Tutorial, InputProblems> {
            guard let name = GeorgeAI.text(input, "name").map(GeorgeAI.cell) else {
                return .failure(InputProblems("name: the exercise's name."))
            }
            let steps = GeorgeAI.texts(input, "steps").map(GeorgeAI.cell)
            guard !steps.isEmpty else { return .failure(InputProblems("steps: at least one step.")) }
            let muscles = GeorgeAI.texts(input, "muscles").map { $0.lowercased() }
            if let unknown = muscles.first(where: { !muscleNames.contains($0) }) {
                return .failure(InputProblems("muscles: \"\(unknown)\" isn't one of George's muscles."))
            }
            func lines(_ key: String) -> [String] { GeorgeAI.texts(input, key).map(GeorgeAI.cell) }
            return .success(Tutorial(
                exerciseID: GeorgeAI.exerciseID(input), name: name, setup: lines("setup"), steps: steps, cues: lines("cues"),
                mistakes: lines("mistakes"), breathing: GeorgeAI.text(input, "breathing").map(GeorgeAI.cell),
                regressions: lines("regressions"), progressions: lines("progressions"), safety: lines("safety"), muscles: muscles,
                videoSearchQuery: GeorgeAI.text(input, "video_search_query").map(GeorgeAI.cell)
            ))
        }

        /// The tutorial as plain text for the exercise's instructions (`UserExercise.instructions`):
        /// a heading per part, numbered steps, dashes for the rest; empty parts left out.
        public var instructionsText: String {
            var parts: [String] = []
            func list(_ title: String, _ lines: [String], numbered: Bool = false) {
                guard !lines.isEmpty else { return }
                let body = lines.enumerated().map { numbered ? "\($0.offset + 1). \($0.element)" : "- \($0.element)" }
                parts.append(([title] + body).joined(separator: "\n"))
            }
            list("Setup", setup)
            list("Steps", steps, numbered: true)
            list("Cues", cues)
            list("Common mistakes", mistakes)
            if let breathing { parts.append("Breathing\n" + breathing) }
            list("Easier", regressions)
            list("Harder", progressions)
            list("Safety", safety)
            if !muscles.isEmpty { parts.append("Muscles: " + muscles.joined(separator: ", ")) }
            return parts.joined(separator: "\n\n")
        }

        /// A video search for the tutorial: the model's words, or George's usual search for the name.
        public func videoSearchURL(kind: WorkoutKind? = nil) -> URL? {
            guard let query = videoSearchQuery else { return TutorialLinks.youtubeSearch(for: name, kind: kind) }
            var components = URLComponents(string: "https://www.youtube.com/results")
            components?.queryItems = [URLQueryItem(name: "search_query", value: query)]
            return components?.url
        }
    }

    // MARK: Live set change

    /// `propose_set_change`: the next sets of one exercise, a one-tap chip. Never applied on its own.
    public struct SetChange: Codable, Equatable, Sendable {
        public static let maxReasonLength = 100

        public var exerciseID: String?
        public var exercise: String
        /// 1 = the exercise's first set; sorted, no repeats.
        public var setNumbers: [Int]
        public var weightKg: Double?
        public var reps: Int?
        public var restSeconds: Int?
        public var reason: String

        public init(exerciseID: String? = nil, exercise: String, setNumbers: [Int], weightKg: Double? = nil, reps: Int? = nil,
                    restSeconds: Int? = nil, reason: String) {
            self.exerciseID = exerciseID
            self.exercise = exercise
            self.setNumbers = Array(Set(setNumbers)).sorted()
            self.weightKg = weightKg
            self.reps = reps
            self.restSeconds = restSeconds
            self.reason = reason
        }

        public static func parse(from input: AIJSON) -> Result<SetChange, InputProblems> {
            guard let exercise = GeorgeAI.text(input, "exercise").map(GeorgeAI.cell) else {
                return .failure(InputProblems("exercise: the exercise's name as the workout has it."))
            }
            let numbers = (input["set_numbers"]?.arrayValue ?? []).compactMap(\.intValue).filter { (1...30).contains($0) }
            guard !numbers.isEmpty else { return .failure(InputProblems("set_numbers: which sets, 1 = the first.")) }
            let weight = input["weight_kg"]?.doubleValue, reps = input["reps"]?.intValue, rest = input["rest_s"]?.intValue
            guard weight != nil || reps != nil || rest != nil else {
                return .failure(InputProblems("Change at least one of weight_kg, reps or rest_s."))
            }
            let reason = String(GeorgeAI.cell(GeorgeAI.text(input, "reason") ?? "").prefix(maxReasonLength))
            return .success(SetChange(exerciseID: GeorgeAI.exerciseID(input), exercise: exercise, setNumbers: numbers,
                                      weightKg: weight, reps: reps, restSeconds: rest, reason: reason))
        }

        /// "Sets 3–4: 77.5 kg × 8 · rest 2 min", "Set 4: 10 reps", "Set 2: rest 90 s".
        public func chipText(unit: WeightUnit = .kg) -> String {
            var numbers = setNumbers.map(String.init).joined(separator: ", ")
            if setNumbers.count > 2, let first = setNumbers.first, let last = setNumbers.last, last - first == setNumbers.count - 1 {
                numbers = "\(first)–\(last)"
            } else if setNumbers.count == 2, setNumbers[1] == setNumbers[0] + 1 {
                numbers = "\(setNumbers[0])–\(setNumbers[1])"
            }
            var load: [String] = []
            if let weightKg { load.append(Format.weight(weightKg, unit: unit)) }
            if let reps { load.append(weightKg == nil ? "\(reps) \(reps == 1 ? "rep" : "reps")" : "\(reps)") }
            var parts = [load.joined(separator: " × ")].filter { !$0.isEmpty }
            if let restSeconds { parts.append("rest \(GeorgeAI.timeCell(restSeconds))") }
            return "\(setNumbers.count == 1 ? "Set" : "Sets") \(numbers): " + parts.joined(separator: " · ")
        }

        /// Applies the change to the exercise's open sets with these numbers (done or skipped sets
        /// never change); the rest is the exercise's.
        public func applied(to item: WorkoutItem) -> WorkoutItem {
            var item = item
            for number in setNumbers where number <= item.sets.count {
                let index = number - 1
                guard !item.sets[index].isClosed else { continue }
                if let weightKg { item.sets[index].setValue(.weight, weightKg, inSession: true) }
                if let reps { item.sets[index].setValue(.reps, Double(reps), inSession: true) }
            }
            if let restSeconds { item.restSeconds = restSeconds }
            return item
        }
    }

    // MARK: Review

    /// `publish_review`: a finished workout's or week's review card (display only – nothing to add).
    public struct Review: Codable, Equatable, Sendable {
        public static let maxHeadlineLength = 80

        public struct NextTime: Codable, Equatable, Sendable {
            public var exercise: String
            public var exerciseID: String?
            public var change: String

            public init(exercise: String, exerciseID: String? = nil, change: String) {
                self.exercise = exercise
                self.exerciseID = exerciseID
                self.change = change
            }
        }

        public var headline: String
        public var wins: [String]
        public var watchOuts: [String]
        public var nextTime: [NextTime]
        public var recoveryNote: String?

        public init(headline: String, wins: [String] = [], watchOuts: [String] = [], nextTime: [NextTime] = [],
                    recoveryNote: String? = nil) {
            self.headline = headline
            self.wins = wins
            self.watchOuts = watchOuts
            self.nextTime = nextTime
            self.recoveryNote = recoveryNote
        }

        public static func parse(from input: AIJSON) -> Result<Review, InputProblems> {
            guard let headline = GeorgeAI.text(input, "headline").map(GeorgeAI.cell) else {
                return .failure(InputProblems("headline: one line."))
            }
            let next = (input["next_time"]?.arrayValue ?? []).compactMap { json -> NextTime? in
                guard let exercise = GeorgeAI.text(json, "exercise"), let change = GeorgeAI.text(json, "change") else { return nil }
                return NextTime(exercise: GeorgeAI.cell(exercise), exerciseID: GeorgeAI.exerciseID(json), change: GeorgeAI.cell(change))
            }
            return .success(Review(headline: String(headline.prefix(maxHeadlineLength)),
                                   wins: GeorgeAI.texts(input, "wins", limit: 5).map(GeorgeAI.cell),
                                   watchOuts: GeorgeAI.texts(input, "watch_outs", limit: 5).map(GeorgeAI.cell),
                                   nextTime: Array(next.prefix(6)), recoveryNote: GeorgeAI.text(input, "recovery_note").map(GeorgeAI.cell)))
        }

        /// The review as plain text (share, and the fallback when no card can show).
        public var plainText: String {
            var parts = [headline]
            if !wins.isEmpty { parts.append("Went well\n" + wins.map { "- \($0)" }.joined(separator: "\n")) }
            if !watchOuts.isEmpty { parts.append("Watch\n" + watchOuts.map { "- \($0)" }.joined(separator: "\n")) }
            if !nextTime.isEmpty { parts.append("Next time\n" + nextTime.map { "- \($0.exercise): \($0.change)" }.joined(separator: "\n")) }
            if let recoveryNote { parts.append("Recovery\n" + recoveryNote) }
            return parts.joined(separator: "\n\n")
        }
    }

    /// `publish_review`: the review and the answer for the model (`{"status":"shown"}`).
    public static func publishReview(_ input: AIJSON) -> (review: Review?, result: AIToolResult) {
        switch Review.parse(from: input) {
        case .failure(let problems): return (nil, problemsResult(problems.problems))
        case .success(let review): return (review, .json(.object([AIJSON.Member("status", "shown")])))
        }
    }
}
