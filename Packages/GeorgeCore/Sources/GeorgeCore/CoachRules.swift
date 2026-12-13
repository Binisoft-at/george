import Foundation

// Smart Trainer rules: how each exercise should be pushed, written by the AI that wrote the program
// ("George coach CSV v1", docs/SMART_TRAINER.md). George applies them to the history, the day's
// energy and the muscular load (`SmartTrainer.recommend`).

/// How an exercise is used in the program: decides how hard and with which techniques it may be
/// pushed.
public enum ExerciseUseCase: String, CaseIterable, Sendable {
    /// The heavy compound a day is built around – never taken to failure.
    case mainLift = "main_lift"
    /// A secondary compound.
    case compound
    /// One joint, one muscle – the place for drop sets and myo-reps.
    case isolation
    /// Small or stability work.
    case accessory
    /// Joint care and rehab – never pushed.
    case prehab

    public var title: String {
        switch self {
        case .mainLift: "Main lift"
        case .compound: "Compound"
        case .isolation: "Isolation"
        case .accessory: "Accessory"
        case .prehab: "Prehab"
        }
    }

    /// Reps in reserve when the rule gives none.
    var defaultRIR: RIRRange {
        switch self {
        case .mainLift: RIRRange(low: 1, high: 3)
        case .compound: RIRRange(low: 1, high: 2)
        case .isolation: RIRRange(low: 0, high: 2)
        case .accessory: RIRRange(low: 1, high: 3)
        case .prehab: RIRRange(low: 2, high: 4)
        }
    }
}

/// How the load moves from session to session.
public enum ProgressionModel: String, CaseIterable, Sendable {
    /// Reps up to the top of the range at the target effort, then the next load step.
    case double
    /// The next load step whenever every set made its reps.
    case linear
    /// The load from the estimated max for the target reps and reps in reserve.
    case autoregulated = "rir"
    /// Keep the load (technique, prehab).
    case hold

    public var title: String {
        switch self {
        case .double: "Double progression"
        case .linear: "Linear"
        case .autoregulated: "By reps in reserve"
        case .hold: "Hold"
        }
    }
}

/// A technique for the last working set.
public enum Intensifier: String, CaseIterable, Sendable {
    case none
    /// Right after the last set, about 25 % lighter, close to failure.
    case dropSet = "drop_set"
    /// The last set to about 1 rep in reserve, 15 s rest, two more mini-sets.
    case restPause = "rest_pause"
    /// An activation set, then mini-sets of 3–5 reps with a few breaths between.
    case myoReps = "myo_reps"
    /// One more set about 15 % lighter for the top of the range.
    case backOff = "back_off"
    /// The last set to failure with clean form.
    case failure = "last_set_failure"

    public var title: String {
        switch self {
        case .none: "None"
        case .dropSet: "Drop set"
        case .restPause: "Rest-pause"
        case .myoReps: "Myo-reps"
        case .backOff: "Back-off set"
        case .failure: "Last set to failure"
        }
    }

    /// Taken close to failure – not for a main lift or prehab.
    var isToFailure: Bool { self == .dropSet || self == .restPause || self == .myoReps || self == .failure }
}

/// What happens when an exercise stops progressing.
public enum StallAction: String, CaseIterable, Sendable {
    /// Reset the load by `deloadPercent` and build back up.
    case deload
    /// One more working set (up to `maxSets`).
    case addSet = "add_set"
    /// Suggest a variation (ask the AI for a swap).
    case variation

    public var title: String {
        switch self {
        case .deload: "Reset lighter"
        case .addSet: "Add a set"
        case .variation: "Suggest a variation"
        }
    }
}

/// What a low-energy day or a high muscular load does to the exercise.
public enum DayAdjustment: String, CaseIterable, Sendable {
    /// No step up today, no intensifier.
    case hold
    /// One working set fewer (not below `minSets`).
    case reduceSets = "reduce_sets"
    /// One load step lighter.
    case reduceLoad = "reduce_load"
    /// Train as recommended anyway.
    case train

    public var title: String {
        switch self {
        case .hold: "Hold"
        case .reduceSets: "One set fewer"
        case .reduceLoad: "A step lighter"
        case .train: "Train as planned"
        }
    }
}

/// One exercise's rule.
public struct CoachRule: Hashable, Sendable, Identifiable {
    /// The exercise as named in the program (matched without case), or its `exercise_id`.
    public var exercise: String
    public var exerciseID: String?
    /// Only in this workout (`workout_key`); nil: wherever the exercise is.
    public var workoutKey: String?
    public var useCase: ExerciseUseCase?
    public var repRange: ClosedRange<Int>?
    public var rir: RIRRange?
    public var progression: ProgressionModel
    /// The load step as written, in `incrementUnit`; nil: the smallest step from Settings.
    public var increment: Double?
    public var incrementUnit: WeightUnit
    /// The load step in kg.
    public var incrementKg: Double? { increment.map { incrementUnit.toKilograms($0) } }
    public var minSets: Int?
    public var maxSets: Int?
    public var intensifier: Intensifier
    /// Sessions without progress before `stallAction`.
    public var stallSessions: Int
    public var stallAction: StallAction
    public var deloadPercent: Double
    public var lowEnergy: DayAdjustment
    public var highLoad: DayAdjustment
    /// A short cue shown with the recommendation.
    public var note: String?

    public var id: String { [exercise.lowercased(), exerciseID ?? "", workoutKey ?? ""].joined(separator: "|") }

    public init(exercise: String, exerciseID: String? = nil, workoutKey: String? = nil, useCase: ExerciseUseCase? = nil,
                repRange: ClosedRange<Int>? = nil, rir: RIRRange? = nil, progression: ProgressionModel = .double,
                increment: Double? = nil, incrementUnit: WeightUnit = .kg, minSets: Int? = nil, maxSets: Int? = nil, intensifier: Intensifier = .none,
                stallSessions: Int = 3, stallAction: StallAction = .deload, deloadPercent: Double = 10,
                lowEnergy: DayAdjustment = .hold, highLoad: DayAdjustment = .reduceSets, note: String? = nil) {
        self.exercise = exercise
        self.exerciseID = exerciseID
        self.workoutKey = workoutKey
        self.useCase = useCase
        self.repRange = repRange
        self.rir = rir
        self.progression = progression
        self.increment = increment
        self.incrementUnit = incrementUnit
        self.minSets = minSets
        self.maxSets = maxSets
        self.intensifier = intensifier
        self.stallSessions = stallSessions
        self.stallAction = stallAction
        self.deloadPercent = deloadPercent
        self.lowEnergy = lowEnergy
        self.highLoad = highLoad
        self.note = note
    }

    /// Whether the rule is for `item` in the workout with `workoutKey`: same `exercise_id`, or the
    /// same name (without case and outer spaces); a rule with a workout key only in that workout.
    public func matches(_ item: WorkoutItem, workoutKey key: String?) -> Bool {
        if let workoutKey, workoutKey.caseInsensitiveCompare(key ?? "") != .orderedSame { return false }
        if let exerciseID, let id = item.exerciseID, !exerciseID.isEmpty {
            return exerciseID == id
        }
        return CoachRule.normalized(exercise) == CoachRule.normalized(item.name)
    }

    static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// A set of rules as imported.
public struct CoachRules: Hashable, Sendable {
    public var rules: [CoachRule]

    public init(_ rules: [CoachRule] = []) {
        self.rules = rules
    }

    public var isEmpty: Bool { rules.isEmpty }

    /// The rule for `item`: one for its workout first, else one for everywhere.
    public func rule(for item: WorkoutItem, workoutKey: String?) -> CoachRule? {
        rules.first { $0.workoutKey != nil && $0.matches(item, workoutKey: workoutKey) }
            ?? rules.first { $0.workoutKey == nil && $0.matches(item, workoutKey: workoutKey) }
    }
}

/// A problem in a coach CSV line.
public struct CoachRulesWarning: Hashable, Sendable {
    public var line: Int
    public var message: String
}

/// "George coach CSV v1": one row per exercise. Only `exercise` is required; blank cells take the
/// defaults. Unknown columns are ignored, so a newer file still reads.
public enum CoachRulesCSV {
    public static let marker = "# George coach CSV v1"

    public static let header = [
        "exercise", "exercise_id", "workout_key", "use_case", "rep_min", "rep_max", "rir", "progression",
        "increment", "unit", "min_sets", "max_sets", "intensifier", "stall_sessions", "stall_action",
        "deload_percent", "low_energy", "high_load", "notes",
    ]

    public enum ParseError: Error, Equatable, Sendable {
        /// No header row with an `exercise` column.
        case noHeader
        /// A header but no rule.
        case empty
    }

    public struct Result: Sendable {
        public var rules: CoachRules
        public var warnings: [CoachRulesWarning]
    }

    /// Reads a coach CSV (a ```csv block pasted with its fence works too). Rows that can't be read
    /// are skipped with a warning; a cell that can't be read keeps its default with a warning.
    public static func parse(_ input: String) throws -> Result {
        let text = stripFence(input)
        let rows = CSVReader.parse(text).filter { row in
            let first = row.fields.first?.trimmingCharacters(in: .whitespaces) ?? ""
            return !(row.fields.count == 1 && first.isEmpty) && !first.hasPrefix("#")
        }
        guard let headerRow = rows.first else { throw ParseError.noHeader }
        let names = headerRow.fields.map { $0.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: " ", with: "_") }
        guard let exerciseColumn = names.firstIndex(of: "exercise") else { throw ParseError.noHeader }
        func column(_ name: String) -> Int? { names.firstIndex(of: name) }

        var rules: [CoachRule] = []
        var warnings: [CoachRulesWarning] = []
        var seen = Set<String>()
        for row in rows.dropFirst() {
            func cell(_ name: String) -> String {
                guard let index = column(name), index < row.fields.count else { return "" }
                return row.fields[index].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            func warn(_ message: String) { warnings.append(CoachRulesWarning(line: row.line, message: message)) }
            let exercise = exerciseColumn < row.fields.count ? row.fields[exerciseColumn].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            guard !exercise.isEmpty else {
                if row.fields.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { warn("No exercise – row skipped") }
                continue
            }
            var rule = CoachRule(exercise: exercise)
            rule.exerciseID = cell("exercise_id").nilIfEmpty
            rule.workoutKey = cell("workout_key").nilIfEmpty
            func choice<T: RawRepresentable>(_ name: String, _ type: T.Type) -> T? where T.RawValue == String {
                let raw = cell(name).lowercased().replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "-", with: "_")
                guard !raw.isEmpty else { return nil }
                guard let value = T(rawValue: raw) else {
                    warn("\(name) “\(cell(name))” isn't known – default used")
                    return nil
                }
                return value
            }
            func number(_ name: String) -> Double? {
                let raw = cell(name).replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "%", with: "")
                    .trimmingCharacters(in: .whitespaces)
                guard !raw.isEmpty else { return nil }
                guard let value = Double(raw), value.isFinite, value >= 0 else {
                    warn("\(name) “\(cell(name))” isn't a number – default used")
                    return nil
                }
                return value
            }
            func whole(_ name: String) -> Int? { number(name).map { Int($0.rounded()) } }

            rule.useCase = choice("use_case", ExerciseUseCase.self)
            if let progression = choice("progression", ProgressionModel.self) { rule.progression = progression }
            else if rule.useCase == .prehab { rule.progression = .hold }
            if let low = whole("rep_min") {
                let high = whole("rep_max") ?? low
                if low > 0, high >= low { rule.repRange = low...high } else { warn("rep_min/rep_max don't form a range – plan's reps used") }
            } else if let high = whole("rep_max"), high > 0 {
                rule.repRange = high...high
            }
            let rirText = cell("rir")
            if !rirText.isEmpty {
                if let rir = RIRRange(rirText) { rule.rir = rir } else { warn("rir “\(rirText)” isn't 0–10 or a range like 1-2 – default used") }
            }
            if let increment = number("increment"), increment > 0 {
                rule.increment = increment
                rule.incrementUnit = WeightUnit(rawValue: cell("unit").lowercased()) ?? .kg
            }
            rule.minSets = whole("min_sets").flatMap { $0 > 0 ? $0 : nil }
            rule.maxSets = whole("max_sets").flatMap { $0 > 0 ? $0 : nil }
            if let min = rule.minSets, let max = rule.maxSets, max < min {
                warn("max_sets is below min_sets – max_sets ignored")
                rule.maxSets = nil
            }
            if let intensifier = choice("intensifier", Intensifier.self) { rule.intensifier = intensifier }
            if let sessions = whole("stall_sessions"), sessions > 0 { rule.stallSessions = min(sessions, 12) }
            if let action = choice("stall_action", StallAction.self) { rule.stallAction = action }
            if let percent = number("deload_percent") {
                if percent > 0, percent <= 40 { rule.deloadPercent = percent } else { warn("deload_percent must be 1–40 – 10 used") }
            }
            if let adjustment = choice("low_energy", DayAdjustment.self) { rule.lowEnergy = adjustment }
            if let adjustment = choice("high_load", DayAdjustment.self) { rule.highLoad = adjustment }
            rule.note = cell("notes").nilIfEmpty
            guard seen.insert(rule.id).inserted else {
                warn("A second rule for \(exercise) – the first one is kept")
                continue
            }
            rules.append(rule)
        }
        guard !rules.isEmpty else { throw ParseError.empty }
        return Result(rules: CoachRules(rules), warnings: warnings)
    }

    /// The rules as a coach CSV (what George stores and sends back to the AI): every column, blank
    /// where the rule keeps the default.
    public static func write(_ rules: CoachRules) -> String {
        var rows: [[String]] = [header]
        for rule in rules.rules {
            rows.append([
                rule.exercise,
                rule.exerciseID ?? "",
                rule.workoutKey ?? "",
                rule.useCase?.rawValue ?? "",
                rule.repRange.map { String($0.lowerBound) } ?? "",
                rule.repRange.map { String($0.upperBound) } ?? "",
                rule.rir?.normalized ?? "",
                rule.progression.rawValue,
                rule.increment.map(Format.number) ?? "",
                rule.increment == nil ? "" : rule.incrementUnit.rawValue,
                rule.minSets.map(String.init) ?? "",
                rule.maxSets.map(String.init) ?? "",
                rule.intensifier.rawValue,
                String(rule.stallSessions),
                rule.stallAction.rawValue,
                Format.number(rule.deloadPercent),
                rule.lowEnergy.rawValue,
                rule.highLoad.rawValue,
                rule.note ?? "",
            ])
        }
        return marker + "\n" + CSVReader.write(rows: rows)
    }

    /// The text inside a ```csv … ``` fence, or the input itself.
    static func stripFence(_ input: String) -> String {
        guard let open = input.range(of: "```") else { return input }
        let afterOpen = input[open.upperBound...]
        let body = afterOpen.drop { $0 != "\n" }.dropFirst()
        guard let close = body.range(of: "```") else { return String(body) }
        return String(body[..<close.lowerBound])
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
