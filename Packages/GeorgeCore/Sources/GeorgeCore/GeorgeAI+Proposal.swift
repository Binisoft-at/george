import Foundation
import BinisoftKitCore

// Proposals: what the propose_* tools hand to the app. Each tool checks its input, builds a card
// and returns at once – `{"status":"proposed","proposal_id":"p-3","summary":…,"warnings":[…]}` – or an
// `is_error` answer with the problems, so the model fixes them in the same turn. Nothing is saved
// here: the person taps Add on the card, and the app reports what happened in the next message
// ("p-3: added as template 'Upper A'."); earlier tool results are never edited.
//
// A workout goes through George's one importer: the JSON becomes George program CSV v2 rows,
// `ProgramCSV.parse` reads them and `ImportPlanner.plan` works out the preview – the same path as a
// file import, so there is one validator and one preview.

extension GeorgeAI {
    /// One card in a chat.
    public struct Proposal: Codable, Equatable, Sendable, Identifiable {
        public enum State: String, Codable, Sendable {
            case pending, added, discarded, undone
        }

        public enum Payload: Codable, Equatable, Sendable {
            case workout(WorkoutCard)
            case program(ProgramCard)
            case tutorial(Tutorial)
            case memoryNote(MemoryNote)
            case coachRules(CoachRulesCard)
            case setChange(SetChange)
        }

        /// "p-3" – what the model and the decision notes call it.
        public var id: String
        /// The `tool_use` id of the call that proposed it (the card's place in the chat).
        public var toolUseID: String
        public var title: String
        /// One line: "Upper A · 6 exercises · 18 sets · about 50 min".
        public var summary: String
        public var warnings: [String]
        public var payload: Payload
        public var state: State

        public init(id: String, toolUseID: String, title: String, summary: String, warnings: [String] = [], payload: Payload,
                    state: State = .pending) {
            self.id = id
            self.toolUseID = toolUseID
            self.title = title
            self.summary = summary
            self.warnings = warnings
            self.payload = payload
            self.state = state
        }

        public var tool: Tool {
            switch payload {
            case .workout: .proposeWorkout
            case .program: .proposeProgramCSV
            case .tutorial: .proposeTutorial
            case .memoryNote: .proposeMemoryNote
            case .coachRules: .proposeCoachRules
            case .setChange: .proposeSetChange
            }
        }
    }

    /// A proposed workout: the CSV George's importer reads, and where it goes.
    public struct WorkoutCard: Codable, Equatable, Sendable {
        public var title: String
        public var saveAs: WorkoutDraft.SaveAs
        public var replacesWorkoutKey: String?
        /// The program (folder) the CSV names.
        public var program: String
        /// George program CSV v2 – `ProgramCSV.parse(csv, defaultProgramName: program)` gives the preview.
        public var csv: String
        public var exerciseCount: Int
        public var minutes: Int?
        /// The weekdays the template is planned on (1 Sunday … 7 Saturday), nil for none. Optional, so
        /// chats saved before it still read.
        public var scheduleDays: [Int]?

        public init(title: String, saveAs: WorkoutDraft.SaveAs, replacesWorkoutKey: String?, program: String, csv: String,
                    exerciseCount: Int, minutes: Int?, scheduleDays: [Int]? = nil) {
            self.title = title
            self.saveAs = saveAs
            self.replacesWorkoutKey = replacesWorkoutKey
            self.program = program
            self.csv = csv
            self.exerciseCount = exerciseCount
            self.minutes = minutes
            self.scheduleDays = scheduleDays
        }

        /// "Mon · Thu" for the card's chip, nil without planned weekdays or for a today-only workout.
        public var scheduleText: String? {
            guard saveAs != .todayOnly else { return nil }
            let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            // Monday first, as the week strip and the plans read.
            let days = (scheduleDays ?? []).filter { (1...7).contains($0) }.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }
            return days.isEmpty ? nil : days.map { names[$0 - 1] }.joined(separator: " · ")
        }

        /// The import as George reads it (for the preview, and for a today-only start).
        public func importResult() throws -> CSVImportResult {
            try ProgramCSV.parse(csv, defaultProgramName: program)
        }
    }

    /// A proposed program (George program CSV v2 as the model wrote it).
    public struct ProgramCard: Codable, Equatable, Sendable {
        public var title: String
        public var csv: String
        public var replacesProgramKey: String?
        public var workoutCount: Int
        public var weeks: Int?

        public init(title: String, csv: String, replacesProgramKey: String?, workoutCount: Int, weeks: Int?) {
            self.title = title
            self.csv = csv
            self.replacesProgramKey = replacesProgramKey
            self.workoutCount = workoutCount
            self.weeks = weeks
        }

        public func importResult() throws -> CSVImportResult {
            try ProgramCSV.parse(csv, defaultProgramName: title)
        }
    }

    /// Proposed Smart Trainer rules (George coach CSV v1).
    public struct CoachRulesCard: Codable, Equatable, Sendable {
        public var csv: String
        /// The model's note on what changed.
        public var summary: String?
        public var ruleCount: Int

        public init(csv: String, summary: String?, ruleCount: Int) {
            self.csv = csv
            self.summary = summary
            self.ruleCount = ruleCount
        }

        /// The rules to store on Add (`SettingsExtras.coachRules`).
        public func rules() throws -> CoachRules {
            try CoachRulesCSV.parse(csv).rules
        }
    }

    /// What a propose tool did: the card (nil when the input had problems) and the answer for the model.
    public struct ProposalOutcome: Sendable {
        public var proposal: Proposal?
        public var problems: [String]
        public var result: AIToolResult
        /// Workouts and programs: what the importer read and the preview's plan (when the programs
        /// that exist were given).
        public var importResult: CSVImportResult?
        public var importPlan: ImportPlan?

        public init(proposal: Proposal?, problems: [String], result: AIToolResult, importResult: CSVImportResult? = nil,
                    importPlan: ImportPlan? = nil) {
            self.proposal = proposal
            self.problems = problems
            self.result = result
            self.importResult = importResult
            self.importPlan = importPlan
        }

        static func failed(_ problems: [String]) -> ProposalOutcome {
            ProposalOutcome(proposal: nil, problems: problems, result: GeorgeAI.problemsResult(problems))
        }
    }

    // MARK: Answers for the model

    /// `{"status":"proposed","proposal_id":"p-3","summary":…,"warnings":[…]}`.
    public static func proposedResult(_ proposal: Proposal) -> AIToolResult {
        .json(.object([
            AIJSON.Member("status", "proposed"),
            AIJSON.Member("proposal_id", .string(proposal.id)),
            AIJSON.Member("summary", .string(proposal.summary)),
            AIJSON.Member("warnings", .array(proposal.warnings.map { .string($0) })),
        ]))
    }

    /// The problems to fix, as an `is_error` answer: `{"status":"not_proposed","problems":[…]}`.
    public static func problemsResult(_ problems: [String]) -> AIToolResult {
        AIToolResult(content: .text(AIJSON.object([
            AIJSON.Member("status", "not_proposed"),
            AIJSON.Member("problems", .array(problems.map { .string($0) })),
        ]).jsonString), isError: true)
    }

    /// The next proposal id in a chat: "p-1", "p-2" …
    public static func nextProposalID(after proposals: [Proposal]) -> String {
        let highest = proposals.compactMap { Int($0.id.dropFirst(2)) }.max() ?? 0
        return "p-\(highest + 1)"
    }

    // MARK: propose_workout

    /// The program a proposed template goes into when the model names none.
    public static let defaultProgramName = "George AI"

    /// `propose_workout`: checks the JSON, renders it as George program CSV v2 and runs it through
    /// `ProgramCSV.parse` – and, with the programs that exist, `ImportPlanner.plan` – so the card shows
    /// the importer's own preview (not for today_only: that one is started, not imported). `catalog`
    /// checks exercise ids and names; pass `existing` so a new template gets a free name and a
    /// replaced one is found in the right program.
    public static func proposeWorkout(_ input: AIJSON, id: String, toolUseID: String, catalog: ExerciseCatalog? = nil,
                                      existing: [ExistingProgram]? = nil,
                                      sessions: [ExistingPlannedSession] = []) -> ProposalOutcome {
        var draft: WorkoutDraft
        switch WorkoutDraft.parse(from: input) {
        case .success(let parsed): draft = parsed
        case .failure(let problems): return .failed(problems.problems)
        }
        var problems: [String] = []
        var warnings: [String] = []
        if let catalog {
            for (path, exercise) in draft.entries {
                if let exerciseID = exercise.exerciseID {
                    if catalog.exercise(id: exerciseID) == nil {
                        problems.append("\(path).exercise_id: \"\(exerciseID)\" isn't in George's library – call search_exercises or set it to null.")
                    }
                } else if catalog.exercise(named: exercise.name) == nil, catalog.fuzzyMatch(exercise.name) == nil {
                    warnings.append("\(exercise.name) isn't in George's library – it becomes a new exercise.")
                }
            }
        }

        // Where it goes: a replaced template's program, else the program named, else George's own.
        if let existing {
            switch draft.saveAs {
            case .replaceTemplate:
                let key = draft.replacesWorkoutKey ?? ""
                switch templateMatching(key: key, program: draft.program, in: existing) {
                case .found(let program, let template):
                    // The importer finds the program by name: always the replaced template's own.
                    draft.program = program.name
                    if template.content?.plan != nil {
                        warnings.append("“\(template.name)” has week versions – Add replaces them with this one workout.")
                    }
                case .none:
                    let place = draft.program.map { " in “\($0)”" } ?? ""
                    problems.append("replaces_workout_key: \"\(key)\" matches no template\(place) – check the key, or use new_template.")
                case .several(let programs):
                    problems.append("replaces_workout_key: \"\(key)\" is in several programs (\(programs.joined(separator: ", "))) – "
                                    + "set program to the one you mean.")
                }
            case .newTemplate:
                let programName = draft.program ?? defaultProgramName
                let taken = existing.filter { $0.name.caseInsensitiveCompare(programName) == .orderedSame }
                    .flatMap(\.templates).map(\.name)
                let unique = ImportNaming.uniqueName(draft.title, taken: taken)
                if unique != draft.title {
                    warnings.append("A workout named “\(draft.title)” exists – this one is added as “\(unique)”.")
                    draft.title = unique
                }
            case .todayOnly:
                break
            }
        }
        guard problems.isEmpty else { return .failed(problems) }

        let rendered = draft.csv()
        let result: CSVImportResult
        do {
            result = try ProgramCSV.parse(rendered.text, defaultProgramName: draft.program ?? defaultProgramName)
        } catch {
            return .failed(["George couldn't read the workout: \((error as? LocalizedError)?.errorDescription ?? "\(error)")"])
        }
        let path: (CSVWarning) -> String = { warning in
            let place = rendered.paths[warning.line].map { "\($0): " } ?? ""
            return place + warning.message
        }
        problems += result.errors.map(path)
        warnings += result.warnings.map(path)
        // A today-only workout is started, not imported: no template plan to preview.
        var plan: ImportPlan?
        if let existing, draft.saveAs != .todayOnly {
            let made = ImportPlanner.plan(result, existing: existing, sessions: sessions)
            let known = Set(result.errors + result.warnings)
            problems += made.errors.filter { !known.contains($0) }.map(path)
            warnings += made.warnings.filter { !known.contains($0) }.map(path)
            plan = made
        }
        guard problems.isEmpty, let workout = result.programs.first?.workouts.first else {
            return .failed(problems.isEmpty ? ["The workout has no exercises."] : problems)
        }
        let minutes = workout.content.estimatedSeconds() > 0 ? Int((Double(workout.content.estimatedSeconds()) / 60).rounded()) : nil
        let card = WorkoutCard(title: draft.title, saveAs: draft.saveAs, replacesWorkoutKey: draft.replacesWorkoutKey,
                               program: draft.program ?? defaultProgramName, csv: rendered.text,
                               exerciseCount: workout.content.exerciseCount, minutes: minutes,
                               scheduleDays: workout.scheduleDays.isEmpty ? nil : workout.scheduleDays)
        var parts = [draft.title, count(workout.content.exerciseCount, "exercise"), count(workout.content.workingSetCount, "set")]
        if let minutes { parts.append("about \(minutes) min") }
        switch draft.saveAs {
        case .todayOnly: parts.append("for today")
        case .newTemplate: parts.append("new template")
        case .replaceTemplate: parts.append("replaces \(draft.replacesWorkoutKey ?? "a template")")
        }
        let proposal = Proposal(id: id, toolUseID: toolUseID, title: draft.title, summary: parts.joined(separator: " · "),
                                warnings: deduplicated(warnings), payload: .workout(card))
        return ProposalOutcome(proposal: proposal, problems: [], result: proposedResult(proposal), importResult: result,
                               importPlan: plan)
    }

    /// What a workout key names among the programs.
    enum TemplateMatch {
        case found(ExistingProgram, ExistingTemplate)
        case none
        /// Keys are unique only inside a program ("A", "B" in every plan): the programs that have it.
        case several([String])
    }

    /// The template a workout key names – the program plan's key, or a template id – in `program`
    /// when the model named one; else in the one program that has it (an active one before archived
    /// ones), never a guess between several.
    static func templateMatching(key: String, program name: String? = nil, in programs: [ExistingProgram]) -> TemplateMatch {
        let trimmed = key.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return .none }
        let id = UUID(uuidString: trimmed)
        var matches: [(ExistingProgram, ExistingTemplate)] = []
        for program in programs {
            if let name, program.name.caseInsensitiveCompare(name) != .orderedSame { continue }
            let templateID = program.plan?.templateKeys[trimmed] ?? id
            if let templateID, let template = program.templates.first(where: { $0.id == templateID }) {
                matches.append((program, template))
            }
        }
        if matches.count > 1 {
            let active = matches.filter { !$0.0.isArchived }
            if !active.isEmpty { matches = active }
        }
        switch matches.count {
        case 0: return .none
        case 1: return .found(matches[0].0, matches[0].1)
        default: return .several(matches.map(\.0.name))
        }
    }

    static func count(_ value: Int, _ noun: String) -> String {
        "\(value) \(noun)\(value == 1 ? "" : "s")"
    }

    static func deduplicated(_ lines: [String]) -> [String] {
        var seen = Set<String>()
        return lines.filter { seen.insert($0).inserted }
    }

    // MARK: propose_program_csv

    /// `propose_program_csv`: the model's CSV, read by George's importer (problems by line number).
    public static func proposeProgramCSV(_ input: AIJSON, id: String, toolUseID: String, existing: [ExistingProgram]? = nil,
                                         sessions: [ExistingPlannedSession] = []) -> ProposalOutcome {
        guard let title = text(input, "title") else { return .failed(["title: give the program a name."]) }
        let csv = CoachRulesCSV.stripFence(input["csv"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !csv.isEmpty else { return .failed(["csv: write the program as George program CSV v2."]) }
        let result: CSVImportResult
        do {
            result = try ProgramCSV.parse(csv, defaultProgramName: title)
        } catch {
            return .failed(["George couldn't read the CSV: \((error as? LocalizedError)?.errorDescription ?? "\(error)")"])
        }
        var problems = result.errors.map(\.text)
        var warnings = result.warnings.map(\.text)
        if !result.isV2 { problems.append("Line 1: start the file with \(ProgramCSV.v2Marker).") }
        // The importer finds the program to update by the CSV's program_key, never by this field:
        // the two must agree, or Add would make a second program.
        let replacesKey = text(input, "replaces_program_key")
        if let replacesKey, let program = result.programs.first {
            if program.key != replacesKey {
                problems.append("replaces_program_key is \"\(replacesKey)\", but the CSV's program_key is \"\(program.key ?? "")\" – "
                                + "George finds the program by program_key: write the same key in the program row.")
            } else if let existing, !existing.contains(where: { $0.plan?.key == replacesKey || $0.id.uuidString == replacesKey }) {
                problems.append("replaces_program_key: \"\(replacesKey)\" matches no program – use null for a new program.")
            }
        }
        var plan: ImportPlan?
        if let existing {
            let made = ImportPlanner.plan(result, existing: existing, sessions: sessions)
            let known = Set(result.errors + result.warnings)
            problems += made.errors.filter { !known.contains($0) }.map(\.text)
            warnings += made.warnings.filter { !known.contains($0) }.map(\.text)
            plan = made
        }
        guard problems.isEmpty else { return .failed(problems) }
        guard let program = result.programs.first, !program.workouts.isEmpty else {
            return .failed(["The CSV has no workouts with exercises."])
        }
        if result.programs.count > 1 { warnings.append("The CSV names \(result.programs.count) programs – one per call works best.") }
        let card = ProgramCard(title: title, csv: csv, replacesProgramKey: replacesKey,
                               workoutCount: program.workouts.count, weeks: program.plan?.weekCount)
        var parts = [program.name, count(program.workouts.count, "workout")]
        if let weeks = program.plan?.weekCount { parts.append(count(weeks, "week")) }
        if let action = plan?.programs.first {
            parts.append(action.target.updatedID == nil ? "new program" : "updates “\(action.existingName ?? program.name)”")
        }
        let proposal = Proposal(id: id, toolUseID: toolUseID, title: program.name, summary: parts.joined(separator: " · "),
                                warnings: deduplicated(warnings), payload: .program(card))
        return ProposalOutcome(proposal: proposal, problems: [], result: proposedResult(proposal), importResult: result,
                               importPlan: plan)
    }

    // MARK: propose_tutorial, propose_memory_note, propose_coach_rules, propose_set_change

    /// `propose_tutorial`: the tutorial for the card (Add keeps `Tutorial.instructionsText`).
    public static func proposeTutorial(_ input: AIJSON, id: String, toolUseID: String,
                                       catalog: ExerciseCatalog? = nil) -> ProposalOutcome {
        switch Tutorial.parse(from: input) {
        case .failure(let problems):
            return .failed(problems.problems)
        case .success(let tutorial):
            var warnings: [String] = []
            if let catalog, let exerciseID = tutorial.exerciseID, catalog.exercise(id: exerciseID) == nil {
                return .failed(["exercise_id: \"\(exerciseID)\" isn't in George's library – call search_exercises or set it to null."])
            }
            if tutorial.safety.isEmpty { warnings.append("No safety notes – add when to stop or ease off.") }
            let summary = "\(tutorial.name) · \(count(tutorial.steps.count, "step")) · \(count(tutorial.cues.count, "cue"))"
            let proposal = Proposal(id: id, toolUseID: toolUseID, title: tutorial.name, summary: summary, warnings: warnings,
                                    payload: .tutorial(tutorial))
            return ProposalOutcome(proposal: proposal, problems: [], result: proposedResult(proposal))
        }
    }

    /// `propose_memory_note`: a note for "What George remembers" (one that is already there is a problem).
    public static func proposeMemoryNote(_ input: AIJSON, id: String, toolUseID: String, now: Date = Date(),
                                         remembered: [MemoryNote] = [], timeZone: TimeZone = .current) -> ProposalOutcome {
        switch MemoryNote.parse(from: input, now: now, timeZone: timeZone) {
        case .failure(let problems):
            return .failed(problems.problems)
        case .success(let note):
            if remembered.contains(where: { $0.isActive(at: now) && $0.sameText(as: note) }) {
                return .failed(["George already remembers this – no need to propose it again."])
            }
            var summary = "\(note.category.title): \(note.note)"
            if let expires = note.expiresAt { summary += " (until \(ExchangeDate.day(expires, timeZone: timeZone)))" }
            let proposal = Proposal(id: id, toolUseID: toolUseID, title: note.category.title, summary: summary,
                                    payload: .memoryNote(note))
            return ProposalOutcome(proposal: proposal, problems: [], result: proposedResult(proposal))
        }
    }

    /// `propose_coach_rules`: the coach CSV, read by `CoachRulesCSV.parse` (problems by line number).
    public static func proposeCoachRules(_ input: AIJSON, id: String, toolUseID: String) -> ProposalOutcome {
        let csv = CoachRulesCSV.stripFence(input["csv"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !csv.isEmpty else { return .failed(["csv: write the rules as George coach CSV v1."]) }
        let parsed: CoachRulesCSV.Result
        do {
            parsed = try CoachRulesCSV.parse(csv)
        } catch CoachRulesCSV.ParseError.noHeader {
            return .failed(["Line 1: start with \(CoachRulesCSV.marker), then the header with an exercise column."])
        } catch {
            return .failed(["The CSV has a header but no rule – write one row per exercise."])
        }
        let count = parsed.rules.rules.count
        let card = CoachRulesCard(csv: csv, summary: text(input, "summary"), ruleCount: count)
        let warnings = parsed.warnings.map { $0.line > 0 ? "Line \($0.line): \($0.message)" : $0.message }
        let proposal = Proposal(id: id, toolUseID: toolUseID, title: "Coach rules",
                                summary: "Rules for \(GeorgeAI.count(count, "exercise"))", warnings: warnings,
                                payload: .coachRules(card))
        return ProposalOutcome(proposal: proposal, problems: [], result: proposedResult(proposal))
    }

    /// `propose_set_change`: a one-tap chip during a live workout (`isLive` false: not available).
    public static func proposeSetChange(_ input: AIJSON, id: String, toolUseID: String, isLive: Bool) -> ProposalOutcome {
        guard isLive else {
            return ProposalOutcome(proposal: nil, problems: [], result: notAvailable("Set changes are only for a live workout."))
        }
        switch SetChange.parse(from: input) {
        case .failure(let problems):
            return .failed(problems.problems)
        case .success(let change):
            let proposal = Proposal(id: id, toolUseID: toolUseID, title: change.exercise, summary: change.chipText(),
                                    payload: .setChange(change))
            return ProposalOutcome(proposal: proposal, problems: [], result: proposedResult(proposal))
        }
    }

    // MARK: What the person did – the note for the next message

    public enum Decision: Equatable, Sendable {
        /// A workout or program was added as a new template or program.
        case addedAsTemplate(String)
        case replacedTemplate(String)
        case startedToday(String)
        case addedProgram(String)
        case savedTutorial(String)
        case remembered
        case appliedCoachRules(Int)
        case appliedSetChange
        /// Added after the person changed it ("3 sets instead of 4").
        case edited(String)
        case discarded
        case undone
    }

    /// "p-3: added as template 'Upper A'." – goes into the next message as an `<app_note>`.
    public static func decisionNote(_ id: String, _ decision: Decision) -> String {
        let what: String
        switch decision {
        case .addedAsTemplate(let name): what = "added as template '\(name)'"
        case .replacedTemplate(let name): what = "replaced template '\(name)'"
        case .startedToday(let name): what = "started for today as '\(name)'"
        case .addedProgram(let name): what = "added as program '\(name)'"
        case .savedTutorial(let name): what = "saved in the instructions of '\(name)'"
        case .remembered: what = "added to What George remembers"
        case .appliedCoachRules(let count): what = "coach rules added for \(GeorgeAI.count(count, "exercise"))"
        case .appliedSetChange: what = "applied to the sets"
        case .edited(let change): what = "added after the person changed it: \(change)"
        case .discarded: what = "discarded"
        case .undone: what = "added, then undone"
        }
        return "\(id): \(what)."
    }

    /// The state a decision leaves the card in.
    public static func state(after decision: Decision) -> Proposal.State {
        switch decision {
        case .discarded: .discarded
        case .undone: .undone
        default: .added
        }
    }

    // MARK: Tools that don't apply

    /// `{"available":false,"reason":…}` – for a tool that doesn't apply in this mode or has no data.
    public static func notAvailable(_ reason: String) -> AIToolResult {
        .json(unavailable(reason))
    }

    static func unavailable(_ reason: String) -> AIJSON {
        .object([AIJSON.Member("available", false), AIJSON.Member("reason", .string(reason))])
    }
}

extension WorkoutContent {
    /// Working sets planned (warm-ups left out) – the card's count.
    var workingSetCount: Int {
        exerciseItems.reduce(0) { $0 + $1.sets.filter { $0.kind != .warmup }.count }
    }
}
