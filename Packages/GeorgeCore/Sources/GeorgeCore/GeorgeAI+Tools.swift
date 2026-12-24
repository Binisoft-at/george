import Foundation
import BinisoftKitCore

// George's tools as the API sees them: a description that says when to call the tool, and the JSON
// Schema of its input. Both are part of the cached prompt, so they never change with the data or the
// date. Schemas follow what the newest models accept: optional values are `"type": [..., "null"]`
// (never `nullable`), every object has `additionalProperties: false`, lists of pairs are arrays of
// objects (never dictionaries). The app runs the tools; the input checks here and the answers in
// `GeorgeAI+Results.swift` are pure and tested in GeorgeCore.

extension GeorgeAI {
    // MARK: Values the schemas offer

    /// The muscle names George's CSV, library filter and proposals use (docs/CSV_FORMAT.md).
    public static let muscleNames = [
        "abdominals", "abductors", "adductors", "biceps", "calves", "chest", "forearms", "glutes", "hamstrings",
        "hip flexors", "lats", "lower back", "middle back", "neck", "obliques", "quadriceps", "shoulders", "traps",
        "triceps",
    ]

    /// Workout kinds (`WorkoutKind.presets` as the CSV writes them).
    public static let workoutKinds = WorkoutKind.presets.map(\.rawValue)

    // MARK: Descriptions

    public static func description(of tool: Tool) -> String {
        switch tool {
        case .getWorkouts:
            """
            Call this when you need what was trained on given days (at most 62 days and 40 sessions per \
            call, newest first): per session the day, title, kind, minutes, working sets, volume in kg \
            and the average RIR logged; with include_sets also every exercise with its exercise_id, its \
            notes and its done sets (weight × reps, time or distance, set type, RIR where logged). Use it \
            before answering about specific workouts and for post-workout reviews.
            """
        case .getExerciseStats:
            """
            Call this when a question is about one exercise: its best weight for 1, 3, 5, 8, 10 and 12 \
            reps (confirmed records), the e1RM and top-set trend over the weeks asked for, the last \
            sessions with their sets, the Smart Trainer's coach rule for it and today's recommendation. \
            Give its exercise_id or its name.
            """
        case .getTrainingSummary:
            """
            Call this when you need trends over weeks (1–26, default 8), grouped by week (sessions, \
            workout days against the week goal, minutes, working sets, volume, cardio minutes), by muscle \
            (hard sets in the last 7 days against the usual week, and the load status) or by workout \
            (sessions, last day, average minutes and sets). Use get_workouts for single sessions.
            """
        case .getFitnessScore:
            """
            Call this when they ask about their fitness score or overall progress: George's score \
            (0–100), its parts (cardio, strength, consistency, body, recovery), the band, the coverage, \
            the trend over the days asked for (default 28) and the inputs that are missing. George \
            computes it; you explain it. Without shared Apple Health values it is the George-only score \
            (strength and consistency).
            """
        case .getRecovery:
            """
            Call this when recovery, readiness, energy, sleep or stress matter (days 1–14, default 7): \
            energy check-ins from George and, only when they share Apple Health values, today's body \
            signals (HRV, resting heart rate, sleep) and Hera's day scores and mood, each day's strain \
            target range and whether Hera marks today as a rest, sick or travel day. Missing parts say \
            available false with the reason.
            """
        case .getNutrition:
            """
            Call this when nutrition matters for their training (days 1–28, default 7): kcal, protein, \
            carbs, fat, water and body weight per day from Nina, only when they share Nina data; otherwise \
            available false with the reason.
            """
        case .getGoals:
            """
            Call this when goals matter: George's training goal and experience, this week's workout-day \
            goal and how far it is, and – only when they share Thalia goals – the Thalia goals linked to \
            George with their progress.
            """
        case .searchExercises:
            """
            Call this when you need exercises from George's library – before proposing a workout, a \
            program, coach rules or a tutorial, so you use real exercise_id values. Returns up to 15 \
            matches with exercise_id, name, kind, equipment, primary and secondary muscles, how it is \
            measured (reps, time or distance), whether it is per side, and the level. Search by the plain \
            English name ("romanian deadlift"), or filter by muscle, equipment or kind.
            """
        case .getMemory:
            """
            Call this when you want to see what George remembers about the person in full (injuries to \
            work around, equipment, schedule, preferences, goals), with ids and when each was added. The \
            context lists the notes too.
            """
        case .proposeWorkout:
            """
            Call this when you have one workout to suggest – for today only, as a new template, or to \
            replace a template (by its workout_key). Nothing is saved yet: George turns it into a George \
            program CSV v2 workout, checks it with its importer and shows the person a card with Add; \
            this tool returns at once with a proposal id, a summary and warnings, or with problems to \
            fix. Use exercise_id values from search_exercises; leave weight_kg null unless they gave you \
            a confirmed load.
            """
        case .proposeProgramCSV:
            """
            Call this when you have a multi-week program (weeks, deload or test weeks, alternatives, \
            cardio phases) as George program CSV v2 – one call per workout when the plan is long, each \
            with the same head. Nothing is saved yet: George checks it with its importer and shows a card \
            with the import preview; this tool returns at once with a proposal id and summary, or with \
            problems by line number to fix.
            """
        case .proposeTutorial:
            """
            Call this when the person wants to learn an exercise: a tutorial with setup, steps, cues, \
            common mistakes, breathing, easier and harder versions, safety notes, the muscles and a video \
            search. Nothing is saved yet: George shows it on a card, and Add keeps it in the exercise's \
            instructions.
            """
        case .proposeMemoryNote:
            """
            Call this when the person tells you something lasting that helps coaching – an injury or pain \
            to work around, their equipment, schedule, a preference or a goal – to suggest it for "What \
            George remembers". Nothing is kept until they tap Add; they can edit or delete it in Settings. \
            Never for other people or passing moods. Never put Apple Health or Hera values in a note (heart \
            rate, HRV, sleep, VO2max, weight, body fat, measurements) – notes sync through iCloud.
            """
        case .proposeCoachRules:
            """
            Call this when you have Smart Trainer coach rules for their program as George coach CSV v1 (one \
            row per exercise). Nothing is saved yet: George checks the CSV and shows a card; Add replaces \
            the current rules. Returns a proposal id and summary, or problems by line number to fix.
            """
        case .proposeSetChange:
            """
            Call this when the next sets of one exercise should change during a live workout – weight, \
            reps or rest, one step at a time. George shows it as a one-tap chip and never applies it on \
            its own. Only in live mode.
            """
        case .publishReview:
            """
            Call this when you review a finished workout or a week (post_workout and weekly_review modes): \
            a headline, what went well, what to watch, what to do next time per exercise and a recovery \
            note. George shows it as a review card; add at most two sentences after it.
            """
        }
    }

    // MARK: Schemas

    public static func schema(of tool: Tool) -> AIJSON {
        switch tool {
        case .getWorkouts:
            objectSchema([
                ("from", stringSchema("First day: yyyy-mm-dd, or today or yesterday.", minLength: 1, maxLength: 10)),
                ("to", nullableString("Last day, yyyy-mm-dd; null: the same as from. At most 62 days in all.", maxLength: 10)),
                ("include_sets", nullableBoolean("True: every exercise with its sets. False or null: one row per session.")),
                ("workout_key", nullableString("Only sessions of this workout (its workout_key or title); null: all.", maxLength: 64)),
            ], required: ["from"])
        case .getExerciseStats:
            objectSchema([
                ("exercise", stringSchema("The exercise_id (from search_exercises or get_workouts) or the exercise's name.",
                                          minLength: 1, maxLength: 80)),
                ("weeks", nullableInteger("How many weeks back (default 12).", minimum: 1, maximum: maxWeeks)),
            ], required: ["exercise"])
        case .getTrainingSummary:
            objectSchema([
                ("weeks", nullableInteger("How many weeks back, this week included (default 8).", minimum: 1, maximum: maxWeeks)),
                ("group_by", enumSchema("week, muscle or workout.", TrainingSummaryQuery.GroupBy.allCases.map(\.rawValue))),
            ], required: ["group_by"])
        case .getFitnessScore:
            objectSchema([
                ("days", nullableInteger("Days of trend (default 28).", minimum: 1, maximum: maxScoreDays)),
            ], required: [])
        case .getRecovery:
            objectSchema([
                ("days", nullableInteger("Days back, today included (default 7).", minimum: 1, maximum: maxRecoveryDays)),
            ], required: [])
        case .getNutrition:
            objectSchema([
                ("days", nullableInteger("Days back, today included (default 7).", minimum: 1, maximum: maxNutritionDays)),
            ], required: [])
        case .getGoals, .getMemory:
            objectSchema([], required: [])
        case .searchExercises:
            objectSchema([
                ("query", stringSchema("Words of the exercise's English name, e.g. \"romanian deadlift\"; empty to filter only.",
                                       maxLength: 80)),
                ("muscle", nullableEnum("Only exercises that train this muscle.", muscleNames)),
                ("equipment", nullableString("Only this equipment, e.g. \"dumbbell\", \"barbell\", \"cable\", \"bands\", \"body only\".",
                                             maxLength: 40)),
                ("kind", nullableEnum("Only this kind.", workoutKinds)),
                ("limit", nullableInteger("How many matches (default 8).", minimum: 1, maximum: maxSearchResults)),
            ], required: ["query"])
        case .proposeWorkout:
            workoutSchema
        case .proposeProgramCSV:
            objectSchema([
                ("title", stringSchema("The program's name, for the card.", minLength: 1, maxLength: 80)),
                ("csv", stringSchema("The George program CSV v2 text, starting with # George program CSV v2.", minLength: 1,
                                     maxLength: 60_000)),
                ("replaces_program_key", nullableString("The program_key of the program this updates; null for a new one.",
                                                        maxLength: 64)),
            ], required: ["title", "csv", "replaces_program_key"])
        case .proposeTutorial:
            tutorialSchema
        case .proposeMemoryNote:
            objectSchema([
                ("note", stringSchema("One short sentence in the person's words, e.g. \"Left knee: no deep lunges.\"",
                                      minLength: 1, maxLength: MemoryNote.maxLength)),
                ("category", enumSchema(nil, MemoryNote.Category.allCases.map(\.rawValue))),
                ("expires_days", nullableInteger("Days until it no longer applies (e.g. a short trip); null: until deleted.",
                                                 minimum: 1, maximum: 365)),
            ], required: ["note", "category", "expires_days"])
        case .proposeCoachRules:
            objectSchema([
                ("csv", stringSchema("The George coach CSV v1 text, starting with # George coach CSV v1.", minLength: 1,
                                     maxLength: 30_000)),
                ("summary", nullableString("What changed against the current rules and why, at most eight short lines.",
                                           maxLength: 800)),
            ], required: ["csv", "summary"])
        case .proposeSetChange:
            objectSchema([
                ("exercise_id", nullableString("The exercise's id from the workout, if it has one.", maxLength: 80)),
                ("exercise", stringSchema("The exercise's name as the workout has it.", minLength: 1, maxLength: 80)),
                ("set_numbers", arraySchema(integerSchema(nil, minimum: 1, maximum: 30), description: "The sets to change, 1 = the first set.",
                                            minItems: 1, maxItems: 10)),
                ("weight_kg", nullableNumber("New weight; null keeps it.", minimum: 0, maximum: 1000)),
                ("reps", nullableInteger("New reps; null keeps them.", minimum: 1, maximum: 100)),
                ("rest_s", nullableInteger("New rest after each of these sets; null keeps it.", minimum: 0, maximum: 900)),
                ("reason", stringSchema("Why, in a few words, for the chip.", minLength: 1, maxLength: SetChange.maxReasonLength)),
            ], required: ["exercise_id", "exercise", "set_numbers", "weight_kg", "reps", "rest_s", "reason"])
        case .publishReview:
            reviewSchema
        }
    }

    static var workoutSchema: AIJSON {
        let exercise = objectSchema([
            ("exercise_id", nullableString("From search_exercises; null for an exercise the library doesn't have.", maxLength: 80)),
            ("name", stringSchema("The library's English name.", minLength: 1, maxLength: 80)),
            ("sets", integerSchema(nil, minimum: 1, maximum: 20)),
            ("reps", nullableString("\"8\", \"8-10\", \"12/10/8\" or \"AMRAP\"; null for timed or distance work.", maxLength: 20)),
            ("weight_kg", nullableNumber("Only a confirmed load; null lets them fill it in.", minimum: 0, maximum: 1000)),
            ("duration_s", nullableInteger("Time per set for holds and cardio.", minimum: 1, maximum: 36_000)),
            ("rest_s", nullableInteger("Rest after each set.", minimum: 0, maximum: 900)),
            ("rir", nullableString("Reps in reserve: \"2\" or \"1-3\".", maxLength: 5)),
            ("per_side", booleanSchema("True for one-arm or one-leg work.")),
            ("set_type", enumSchema("warmup sets come as their own entry right before the working sets.",
                                    WorkoutDraft.SetType.allCases.map(\.rawValue))),
            ("muscles", arraySchema(enumSchema(nil, muscleNames), description: "Primary muscles; empty to use the library's.",
                                    maxItems: 6)),
            ("notes", nullableString("One short cue.", maxLength: 120)),
        ], required: ["exercise_id", "name", "sets", "reps", "weight_kg", "duration_s", "rest_s", "rir", "per_side", "set_type",
                      "muscles", "notes"])
        let block = objectSchema([
            ("section", nullableString("A heading such as WARM-UP or STRENGTH.", maxLength: 40)),
            ("group_style", nullableEnum("Several exercises done in rounds; null for straight sets.",
                                         WorkoutDraft.GroupStyle.allCases.map(\.rawValue))),
            ("rounds", nullableInteger("Rounds of a group.", minimum: 1, maximum: 20)),
            ("rest_after_round_s", nullableInteger("Rest after each round of a group.", minimum: 0, maximum: 900)),
            ("exercises", arraySchema(exercise, description: nil, minItems: 1, maxItems: 12)),
        ], required: ["section", "group_style", "rounds", "rest_after_round_s", "exercises"])
        return objectSchema([
            ("title", stringSchema("The workout's name, e.g. \"Upper A\".", minLength: 1, maxLength: 60)),
            ("purpose", nullableString("The focus line under the title.", maxLength: 120)),
            ("workout_type", enumSchema(nil, workoutKinds)),
            ("save_as", enumSchema("today_only: a one-off workout; new_template; replace_template: update the template with "
                                   + "replaces_workout_key.", WorkoutDraft.SaveAs.allCases.map(\.rawValue))),
            ("replaces_workout_key", nullableString("With replace_template: the template's workout_key.", maxLength: 64)),
            ("program", nullableString("The program to keep the template in; null: George's own folder.", maxLength: 60)),
            ("schedule", nullableString("Usual weekdays, e.g. \"Mon;Thu\".", maxLength: 40)),
            ("notes", nullableString("Notes for the whole workout.", maxLength: 300)),
            ("blocks", arraySchema(block, description: "In order: warm-up, main work, cool-down.", minItems: 1, maxItems: 12)),
        ], required: ["title", "purpose", "workout_type", "save_as", "replaces_workout_key", "program", "schedule", "notes", "blocks"])
    }

    static var tutorialSchema: AIJSON {
        func lines(_ description: String, minItems: Int? = nil, maxItems: Int = 8) -> AIJSON {
            arraySchema(stringSchema(nil, minLength: 1, maxLength: 200), description: description, minItems: minItems, maxItems: maxItems)
        }
        return objectSchema([
            ("exercise_id", nullableString("From search_exercises; null for an exercise the library doesn't have.", maxLength: 80)),
            ("name", stringSchema("The library's English name.", minLength: 1, maxLength: 80)),
            ("setup", lines("Getting into position, equipment and settings.")),
            ("steps", lines("One movement per step, in order.", minItems: 1, maxItems: 12)),
            ("cues", lines("Short cues to think of during the set.")),
            ("mistakes", lines("Common mistakes and how to fix them.")),
            ("breathing", nullableString(nil, maxLength: 200)),
            ("regressions", lines("Easier versions.", maxItems: 5)),
            ("progressions", lines("Harder versions.", maxItems: 5)),
            ("safety", lines("When to stop or ease off.", maxItems: 5)),
            ("muscles", arraySchema(enumSchema(nil, muscleNames), description: "Primary muscles.", maxItems: 6)),
            ("video_search_query", nullableString("Words for a video search, e.g. \"romanian deadlift form\".", maxLength: 80)),
        ], required: ["exercise_id", "name", "setup", "steps", "cues", "mistakes", "breathing", "regressions", "progressions",
                      "safety", "muscles", "video_search_query"])
    }

    static var reviewSchema: AIJSON {
        let short = stringSchema(nil, minLength: 1, maxLength: 160)
        let next = objectSchema([
            ("exercise", stringSchema("The exercise's name.", minLength: 1, maxLength: 80)),
            ("exercise_id", nullableString(nil, maxLength: 80)),
            ("change", stringSchema("What to do next time, e.g. \"82.5 kg × 8\".", minLength: 1, maxLength: 120)),
        ], required: ["exercise", "exercise_id", "change"])
        return objectSchema([
            ("headline", stringSchema("One line, e.g. \"A strong upper day\".", minLength: 1, maxLength: Review.maxHeadlineLength)),
            ("wins", arraySchema(short, description: "What went well, with numbers.", maxItems: 5)),
            ("watch_outs", arraySchema(short, description: "What to keep an eye on.", maxItems: 5)),
            ("next_time", arraySchema(next, description: nil, maxItems: 6)),
            ("recovery_note", nullableString(nil, maxLength: 200)),
        ], required: ["headline", "wins", "watch_outs", "next_time", "recovery_note"])
    }

    // MARK: The tools as the kit takes them

    /// One tool's name, description and schema.
    public static func spec(of tool: Tool) -> AIToolSpec {
        AIToolSpec(name: tool.rawValue, description: description(of: tool), inputSchema: schema(of: tool))
    }

    /// Every tool in the fixed order (what the API sees and the fingerprint covers).
    public static let toolSpecs: [AIToolSpec] = Tool.allCases.map(spec(of:))

    /// A kit tool for `tool` with George's name, description, schema and concurrency.
    public static func makeTool(_ tool: Tool, run: @escaping @Sendable (AIToolCall) async -> AIToolResult) -> AIFunctionTool {
        AIFunctionTool(name: tool.rawValue, description: description(of: tool), inputSchema: schema(of: tool),
                       runsConcurrently: tool.runsConcurrently, run: run)
    }

    /// Every tool in the fixed order, each answered by `run`.
    public static func toolbox(_ run: @escaping @Sendable (Tool, AIToolCall) async -> AIToolResult) -> AIToolList {
        AIToolList(Tool.allCases.map { tool in makeTool(tool) { call in await run(tool, call) } })
    }

    /// Strict tool use (once the kit sends it) supports no length or range keywords: the schema the
    /// API would get. The full schema stays for the kit's own check.
    public static func strictSchema(_ schema: AIJSON) -> AIJSON {
        guard case .object(let members) = schema else { return schema }
        let dropped: Set<String> = ["minimum", "maximum", "minLength", "maxLength", "minItems", "maxItems"]
        return .object(members.filter { !dropped.contains($0.key) }.map { member in
            switch member.key {
            case "properties":
                // Property names are names, not keywords: only their schemas lose the limits.
                let properties = (member.value.members ?? []).map { AIJSON.Member($0.key, strictSchema($0.value)) }
                return AIJSON.Member(member.key, .object(properties))
            case "items", "additionalProperties":
                return AIJSON.Member(member.key, strictSchema(member.value))
            default:
                return member
            }
        })
    }

    // MARK: Schema builders (members in a fixed order: the schema is part of the cached prompt)

    static func objectSchema(_ properties: [(String, AIJSON)], required: [String]) -> AIJSON {
        var members: [AIJSON.Member] = [
            AIJSON.Member("type", "object"),
            AIJSON.Member("properties", .object(properties.map { AIJSON.Member($0.0, $0.1) })),
        ]
        if !required.isEmpty { members.append(AIJSON.Member("required", .array(required.map { .string($0) }))) }
        members.append(AIJSON.Member("additionalProperties", .bool(false)))
        return .object(members)
    }

    static func typed(_ type: String, nullable: Bool, _ description: String?) -> [AIJSON.Member] {
        var members = [AIJSON.Member("type", nullable ? .array([.string(type), "null"]) : .string(type))]
        if let description { members.append(AIJSON.Member("description", .string(description))) }
        return members
    }

    static func stringSchema(_ description: String?, minLength: Int? = nil, maxLength: Int? = nil, nullable: Bool = false) -> AIJSON {
        var members = typed("string", nullable: nullable, description)
        if let minLength { members.append(AIJSON.Member("minLength", .number(Double(minLength)))) }
        if let maxLength { members.append(AIJSON.Member("maxLength", .number(Double(maxLength)))) }
        return .object(members)
    }

    static func nullableString(_ description: String?, maxLength: Int) -> AIJSON {
        stringSchema(description, maxLength: maxLength, nullable: true)
    }

    static func enumSchema(_ description: String?, _ values: [String], nullable: Bool = false) -> AIJSON {
        var members = typed("string", nullable: nullable, description)
        members.append(AIJSON.Member("enum", .array(values.map { .string($0) } + (nullable ? [.null] : []))))
        return .object(members)
    }

    static func nullableEnum(_ description: String?, _ values: [String]) -> AIJSON {
        enumSchema(description, values, nullable: true)
    }

    static func numberSchema(_ description: String?, minimum: Double? = nil, maximum: Double? = nil, nullable: Bool = false) -> AIJSON {
        var members = typed("number", nullable: nullable, description)
        if let minimum { members.append(AIJSON.Member("minimum", .number(minimum))) }
        if let maximum { members.append(AIJSON.Member("maximum", .number(maximum))) }
        return .object(members)
    }

    static func nullableNumber(_ description: String?, minimum: Double, maximum: Double) -> AIJSON {
        numberSchema(description, minimum: minimum, maximum: maximum, nullable: true)
    }

    static func integerSchema(_ description: String?, minimum: Int, maximum: Int, nullable: Bool = false) -> AIJSON {
        var members = typed("integer", nullable: nullable, description)
        members.append(AIJSON.Member("minimum", .number(Double(minimum))))
        members.append(AIJSON.Member("maximum", .number(Double(maximum))))
        return .object(members)
    }

    static func nullableInteger(_ description: String?, minimum: Int, maximum: Int) -> AIJSON {
        integerSchema(description, minimum: minimum, maximum: maximum, nullable: true)
    }

    static func booleanSchema(_ description: String?, nullable: Bool = false) -> AIJSON {
        .object(typed("boolean", nullable: nullable, description))
    }

    static func nullableBoolean(_ description: String?) -> AIJSON {
        booleanSchema(description, nullable: true)
    }

    static func arraySchema(_ items: AIJSON, description: String?, minItems: Int? = nil, maxItems: Int) -> AIJSON {
        var members: [AIJSON.Member] = [AIJSON.Member("type", "array")]
        if let description { members.append(AIJSON.Member("description", .string(description))) }
        members.append(AIJSON.Member("items", items))
        if let minItems { members.append(AIJSON.Member("minItems", .number(Double(minItems)))) }
        members.append(AIJSON.Member("maxItems", .number(Double(maxItems))))
        return .object(members)
    }
}
