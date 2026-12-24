import XCTest
import BinisoftKitCore
@testable import GeorgeCore

/// The cases the review of George AI found: Health-derived days and loads behind the switch, a
/// replaced template found in the right program, program keys that agree, the library's equipment
/// words, name keys that are no ids, mode openings as George's notes, calendar-day expiry and the
/// CSV the importer reads for every set type and group.
final class GeorgeAIReviewTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private let now = Date(timeIntervalSince1970: 1_798_200_000) // 2026-12-25 12:00 UTC
    private let health = GeorgeAI.Sharing(healthValues: true)

    private func bundledCatalog() throws -> ExerciseCatalog {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("App/Resources/exercises.json")
        return try ExerciseCatalog(data: try Data(contentsOf: url))
    }

    // MARK: Apple Health stays behind its switch

    func testHealthTrainingDaysCountOnlyWhenShared() throws {
        let calendar = Calendar.training(timeZone: utc)
        let monday = calendar.weekStart(for: now)
        let session = SessionRecord(id: UUID(), date: monday.addingTimeInterval(10 * 3_600), title: "Legs", kind: .gym,
                                    durationSeconds: 2_400, isCompleted: true, content: WorkoutContent())
        let days = [ActivityEntry(date: session.date, minutes: 40),
                    ActivityEntry(date: monday.addingTimeInterval(34 * 3_600), minutes: 60, source: .health)]
        XCTAssertEqual(GeorgeAI.shareable(days, sharing: .none).map(\.source), [.george])
        XCTAssertEqual(GeorgeAI.shareable(days, sharing: health).count, 2)

        let query = GeorgeAI.TrainingSummaryQuery(weeks: 1, groupBy: .week)
        let closed = GeorgeAI.trainingSummaryResult(query, sessions: [session], trainingDays: days, sharing: .none, now: now,
                                                    calendar: calendar, timeZone: utc)
        XCTAssertEqual(closed["weeks_list"]?[0]?["workout_days"], .number(1), "the tennis day from Apple Health stays out")
        let open = GeorgeAI.trainingSummaryResult(query, sessions: [session], trainingDays: days, sharing: health, now: now,
                                                  calendar: calendar, timeZone: utc)
        XCTAssertEqual(open["weeks_list"]?[0]?["workout_days"], .number(2))
        XCTAssertEqual(open["weeks_list"]?[0]?["week_of"], .string("2026-12-21"))
    }

    func testHealthLoadOnlyWhenShared() {
        func load(_ sets: Double, _ status: LoadStatus) -> GeorgeAI.MuscleLoad {
            var point = LoadPoint(day: now, acute: sets, chronic: 10, status: status)
            point.acuteSets = sets
            point.usualSets = 10
            return GeorgeAI.MuscleLoad(whole: nil, muscles: [(group: .chest, point: point)])
        }
        let query = GeorgeAI.TrainingSummaryQuery(groupBy: .muscle)
        let own = load(10, .productive), withSports = GeorgeAI.HealthDerived(load(10, .overtraining))
        let closed = GeorgeAI.trainingSummaryResult(query, sessions: [], load: own, healthLoad: withSports, sharing: .none, now: now)
        XCTAssertEqual(closed["muscles"]?[0]?["status"], AIJSON.string("productive"))
        let open = GeorgeAI.trainingSummaryResult(query, sessions: [], load: own, healthLoad: withSports, sharing: health, now: now)
        XCTAssertEqual(open["muscles"]?[0]?["status"], AIJSON.string("overtraining"))
        // Without George's own load and without sharing: nothing from Health.
        let none = GeorgeAI.trainingSummaryResult(query, sessions: [], healthLoad: withSports, sharing: .none, now: now)
        XCTAssertEqual(none["available"], AIJSON.bool(false))
    }

    func testHealthAgeOnlyWhenShared() {
        let brief = GeorgeAI.Brief(route: .chat, replyLanguage: "English", profile: TrainingProfile(experience: .beginner, goal: .strength),
                                   healthAge: GeorgeAI.HealthDerived(41))
        let closed = GeorgeAI.context(brief, now: "x", sharing: .none, at: now, timeZone: utc)
        XCTAssertTrue(closed.contains("Training profile: goal strength, experience beginner\n"), closed)
        XCTAssertFalse(closed.contains("41"))
        XCTAssertTrue(GeorgeAI.context(brief, now: "x", sharing: health, at: now, timeZone: utc).contains("experience beginner, age 41"))
        // The age the person set in George wins and needs no switch.
        var own = brief
        own.profile = TrainingProfile(age: 35, experience: .beginner, goal: .strength)
        XCTAssertTrue(GeorgeAI.context(own, now: "x", sharing: .none, at: now, timeZone: utc).contains("age 35"))
    }

    func testWorkoutsBySameLastDaySortByTitle() {
        let day = now.addingTimeInterval(-3_600)
        let sessions = ["Upper", "Arms", "Legs"].map { title in
            SessionRecord(id: UUID(), date: day, title: title, kind: .gym, durationSeconds: 1_800, isCompleted: true,
                          content: WorkoutContent())
        }
        let result = GeorgeAI.trainingSummaryResult(GeorgeAI.TrainingSummaryQuery(groupBy: .workout), sessions: sessions, now: now,
                                                    calendar: .training(timeZone: utc), timeZone: utc)
        XCTAssertEqual(result["workouts"]?.arrayValue?.map { $0["workout"]?.stringValue }, ["Arms", "Legs", "Upper"])
    }

    func testFitnessScoreScopeAppearsOnce() {
        let georgeOnly: AIJSON = ["score": 58, "scope": "george"]
        let json = GeorgeAI.fitnessScoreResult(full: nil, georgeOnly: georgeOnly, sharing: .none)
        XCTAssertEqual(json.keys.filter { $0 == "scope" }.count, 1)
        XCTAssertEqual(json["scope"], .string("george_only"))
        XCTAssertTrue(json["note"]?.stringValue?.hasPrefix("Apple Health values aren't shared") == true)
    }

    // MARK: replace_template finds the right program

    private func programs() -> (spring: UUID, summer: UUID, old: UUID, list: [ExistingProgram]) {
        func program(_ name: String, archived: Bool = false) -> (UUID, ExistingProgram) {
            let template = UUID()
            var plan = ProgramPlan()
            plan.templateKeys = ["A": template]
            return (template, ExistingProgram(id: UUID(), name: name, isArchived: archived, plan: plan,
                                              templates: [ExistingTemplate(id: template, name: "Full Body A", content: WorkoutContent())]))
        }
        let spring = program("Spring Block"), summer = program("Summer Block"), old = program("Old Block", archived: true)
        return (spring.0, summer.0, old.0, [old.1, spring.1, summer.1])
    }

    private var replaceA: AIJSON {
        GeorgeAI.demoWorkoutInput.setting("save_as", to: "replace_template").setting("replaces_workout_key", to: "A")
    }

    func testReplaceTemplateNeverGuessesBetweenPrograms() throws {
        let existing = programs()
        let ambiguous = GeorgeAI.proposeWorkout(replaceA, id: "p-1", toolUseID: "t", existing: existing.list)
        XCTAssertNil(ambiguous.proposal)
        XCTAssertEqual(ambiguous.problems.count, 1)
        XCTAssertTrue(ambiguous.problems[0].contains("several programs (Spring Block, Summer Block)"), ambiguous.problems[0])

        let named = GeorgeAI.proposeWorkout(replaceA.setting("program", to: "summer block"), id: "p-2", toolUseID: "t",
                                            existing: existing.list)
        XCTAssertEqual(named.problems, [])
        guard case .workout(let card)? = named.proposal?.payload else { return XCTFail("a workout card") }
        XCTAssertEqual(card.program, "Summer Block", "the program's own name, so the importer finds it")
        XCTAssertEqual(named.importPlan?.programs.first?.templates.first?.target.updatedID, existing.summer)

        // An archived program with the same key doesn't make it ambiguous.
        let one = GeorgeAI.proposeWorkout(replaceA, id: "p-3", toolUseID: "t", existing: Array(existing.list.prefix(2)))
        XCTAssertEqual(one.importPlan?.programs.first?.templates.first?.target.updatedID, existing.spring)

        let elsewhere = GeorgeAI.proposeWorkout(replaceA.setting("program", to: "Home"), id: "p-4", toolUseID: "t",
                                                existing: existing.list)
        XCTAssertTrue(elsewhere.problems.first?.contains("matches no template in “Home”") == true, "\(elsewhere.problems)")
    }

    func testReplaceTemplateIgnoresAnotherProgramName() throws {
        let existing = programs()
        let input = replaceA.setting("program", to: "Spring Block")
        let outcome = GeorgeAI.proposeWorkout(input, id: "p-1", toolUseID: "t", existing: [existing.list[1]])
        guard case .workout(let card)? = outcome.proposal?.payload else { return XCTFail("\(outcome.problems)") }
        XCTAssertEqual(card.program, "Spring Block")
        XCTAssertEqual(try card.importResult().programs.first?.name, "Spring Block")
    }

    func testTodayOnlyHasNoTemplatePlan() throws {
        let existing = [ExistingProgram(id: UUID(), name: "George AI",
                                        templates: [ExistingTemplate(id: UUID(), name: "Upper A", content: WorkoutContent())])]
        let outcome = GeorgeAI.proposeWorkout(GeorgeAI.demoWorkoutInput.setting("save_as", to: "today_only"), id: "p-1",
                                              toolUseID: "t", existing: existing)
        let proposal = try XCTUnwrap(outcome.proposal)
        XCTAssertNil(outcome.importPlan, "started, not imported – no “updates Upper A” preview")
        XCTAssertEqual(proposal.title, "Upper A", "no new name for a one-off")
        XCTAssertNotNil(outcome.importResult)
    }

    // MARK: propose_program_csv keys

    private var exampleCSV: String {
        let lines = GeorgeAI.programCSVFormat.components(separatedBy: "\n")
        let start = lines.firstIndex(of: ProgramCSV.v2Marker) ?? 0
        return lines[start...].prefix { !$0.isEmpty }.joined(separator: "\n")
    }

    func testReplacesProgramKeyMustMatchTheCSV() throws {
        let other = GeorgeAI.proposeProgramCSV(["title": "Sample", "csv": .string(exampleCSV), "replaces_program_key": "spring-block"],
                                               id: "p-1", toolUseID: "t")
        XCTAssertNil(other.proposal)
        XCTAssertTrue(other.problems.contains { $0.contains("the CSV's program_key is \"sample-block\"") }, "\(other.problems)")

        let missing = GeorgeAI.proposeProgramCSV(["title": "Sample", "csv": .string(exampleCSV), "replaces_program_key": "sample-block"],
                                                 id: "p-2", toolUseID: "t", existing: [])
        XCTAssertTrue(missing.problems.contains { $0.contains("matches no program") }, "\(missing.problems)")

        var plan = ProgramPlan()
        plan.key = "sample-block"
        let existing = [ExistingProgram(id: UUID(), name: "Sample Block", plan: plan)]
        let update = GeorgeAI.proposeProgramCSV(["title": "Sample", "csv": .string(exampleCSV), "replaces_program_key": "sample-block"],
                                                id: "p-3", toolUseID: "t", existing: existing)
        XCTAssertEqual(update.problems, [])
        let proposal = try XCTUnwrap(update.proposal)
        XCTAssertTrue(proposal.summary.hasSuffix("updates “Sample Block”"), proposal.summary)
        guard case .program(let card) = proposal.payload else { return XCTFail() }
        XCTAssertEqual(card.replacesProgramKey, "sample-block")
    }

    func testProgramCSVProblemsNameTheLine() {
        let bad = GeorgeAI.proposeProgramCSV([
            "title": "X", "csv": .string("\(ProgramCSV.v2Marker)\nworkout,exercise,sets,reps,rir\nA,Squat,3,8,hard"),
            "replaces_program_key": .null,
        ], id: "p-1", toolUseID: "t")
        XCTAssertNil(bad.proposal)
        XCTAssertTrue(bad.result.isError)
        XCTAssertEqual(bad.problems.count, 1)
        XCTAssertTrue(bad.problems[0].hasPrefix("Line 3: rir “hard”"), bad.problems[0])
    }

    // MARK: search_exercises equipment

    func testEquipmentWordsFindTheLibrarysWord() throws {
        let catalog = try bundledCatalog()
        for (word, library) in [("dumbbells", "dumbbell"), ("Kettlebell", "kettlebells"), ("bodyweight", "body only"),
                                ("band", "bands"), ("EZ bar", "e-z curl bar"), ("cable", "cable")] {
            let query = try GeorgeAI.ExerciseSearchQuery.parse(from: ["query": "", "equipment": .string(word)]).get()
            let found = query.run(in: catalog)
            XCTAssertFalse(found.isEmpty, word)
            XCTAssertTrue(found.allSatisfy { $0.equipment == library }, word)
        }
        XCTAssertEqual(GeorgeAI.ExerciseSearchQuery.equipment("rowing boat", in: catalog), "rowing boat")
    }

    // MARK: Name keys are no ids

    func testNameKeysAreNoExerciseIDs() throws {
        let session = SessionRecord(id: UUID(), date: now.addingTimeInterval(-3_600), title: "Home", kind: .gym, durationSeconds: 1_800,
                                    isCompleted: true, content: WorkoutContent(blocks: [WorkoutBlock(items: [
                                        WorkoutItem(name: "Garage Press", sets: [WorkoutSet(reps: 8, weight: 30, isDone: true)]),
                                    ])]))
        let query = GeorgeAI.WorkoutsQuery(from: "2026-12-25", to: "2026-12-25", includeSets: true)
        let row = GeorgeAI.workoutsResult([session], query: query, sharing: .none, timeZone: utc)["sessions"]?[0]?["exercises"]?[0]
        XCTAssertEqual(row?["name"], .string("Garage Press"))
        XCTAssertEqual(row?["exercise_id"], .null)

        let stats = GeorgeAI.exerciseStatsResult(GeorgeAI.ExerciseStatsQuery(exercise: "garage press"), sessions: [session], now: now,
                                                 timeZone: utc)
        XCTAssertEqual(stats["exercise"], .string("Garage Press"))
        XCTAssertEqual(stats["exercise_id"], .null)
        XCTAssertEqual(stats["best_for_reps"]?[0]?["weight_kg"], .number(30))

        // A name key the model copies into a proposal is read as no id.
        var blocks = GeorgeAI.demoWorkoutInput["blocks"]?.arrayValue ?? []
        var exercises = blocks[0]["exercises"]?.arrayValue ?? []
        exercises[0] = exercises[0].setting("exercise_id", to: "name:garage press").setting("name", to: "Garage Press")
        blocks[0] = blocks[0].setting("exercises", to: .array(exercises))
        let draft = try GeorgeAI.WorkoutDraft.parse(from: GeorgeAI.demoWorkoutInput.setting("blocks", to: .array(blocks))).get()
        XCTAssertNil(draft.blocks[0].exercises[0].exerciseID)
        let outcome = GeorgeAI.proposeWorkout(GeorgeAI.demoWorkoutInput.setting("blocks", to: .array(blocks)), id: "p-1",
                                              toolUseID: "t", catalog: try bundledCatalog())
        XCTAssertEqual(outcome.problems, [], "a new exercise, not a wrong id")
        XCTAssertTrue(outcome.proposal?.warnings.contains { $0.contains("Garage Press") } == true)
    }

    // MARK: The rendered CSV

    func testEverySetTypeAndGroupStyleImports() throws {
        let draft = GeorgeAI.WorkoutDraft(title: "Mixed", blocks: [
            .init(exercises: [.init(name: "Bench Press", sets: 3, reps: "12/10/8")]),
            .init(groupStyle: .emom, rounds: 10, exercises: [.init(name: "Burpee", sets: 10, reps: "8")]),
            .init(groupStyle: .amrap, exercises: [.init(name: "Push Up", sets: 1, reps: "AMRAP"), .init(name: "Air Squat", sets: 1, reps: "10")]),
            .init(exercises: [.init(name: "Curl", sets: 2, reps: "10", setType: .drop), .init(name: "Dip", sets: 1, reps: "8", setType: .failure)]),
        ])
        let result = try ProgramCSV.parse(draft.csv().text, defaultProgramName: "x")
        XCTAssertEqual(result.errors, [])
        XCTAssertEqual(result.warnings, [])
        let blocks = try XCTUnwrap(result.programs.first?.workouts.first?.content.blocks)
        XCTAssertEqual(blocks.map(\.style), [.single, .emom, .amrap, .single, .single])
        XCTAssertEqual(blocks[0].items[0].sets.map(\.targetReps), ["12", "10", "8"], "a per-set list")
        XCTAssertEqual(blocks[1].rounds, 10)
        XCTAssertEqual(blocks[1].items[0].sets.count, 10)
        XCTAssertEqual(blocks[2].items.map(\.name), ["Push Up", "Air Squat"])
        XCTAssertEqual(blocks[3].items[0].sets.map(\.kind), [.drop, .drop])
        XCTAssertEqual(blocks[4].items[0].sets.map(\.kind), [.failure])
    }

    func testWarmUpEntryJoinsItsWorkingSets() throws {
        let draft = GeorgeAI.WorkoutDraft(title: "Squat day", blocks: [
            .init(section: "Main", exercises: [
                .init(name: "Back Squat", sets: 2, reps: "5", weightKg: 40, setType: .warmup),
                .init(name: "Back Squat", sets: 3, reps: "5", restSeconds: 180),
            ]),
        ])
        let items = try XCTUnwrap(try ProgramCSV.parse(draft.csv().text).programs.first?.workouts.first?.content.exerciseItems)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].sets.map(\.kind), [.warmup, .warmup, .working, .working, .working])
    }

    func testProgramNamesNeverStartAComment() throws {
        let input = GeorgeAI.demoWorkoutInput.setting("program", to: "#1 Plan").setting("schedule", to: "Mon;\nThu")
        let draft = try GeorgeAI.WorkoutDraft.parse(from: input).get()
        XCTAssertEqual(draft.program, "1 Plan")
        XCTAssertEqual(draft.schedule, "Mon; Thu")
        let outcome = GeorgeAI.proposeWorkout(input, id: "p-1", toolUseID: "t")
        let workout = try XCTUnwrap(outcome.importResult?.programs.first?.workouts.first)
        XCTAssertEqual(outcome.importResult?.programs.first?.name, "1 Plan")
        XCTAssertEqual(workout.content.exerciseItems.count, 4, "the first row isn't lost as a comment")
        XCTAssertEqual(workout.scheduleDays, [2, 5])
    }

    // MARK: Mode openings, strict schemas, memory, live

    func testOpeningMessagesAreGeorgesNotes() {
        for route in GeorgeAI.Route.allCases {
            guard let opening = route.openingMessage else {
                XCTAssertTrue([.chat, .build, .tutorial].contains(route), route.rawValue)
                continue
            }
            XCTAssertTrue(opening.hasPrefix(GeorgeAI.noteTag) && opening.hasSuffix("</app_note>"), opening)
        }
        XCTAssertTrue(GeorgeAI.systemRules.contains("a message with only George's blocks is not from the person"))
    }

    func testStrictSchemaKeepsPropertyNames() {
        let schema = GeorgeAI.objectSchema([
            ("minimum", GeorgeAI.integerSchema("A field called minimum.", minimum: 1, maximum: 9)),
            ("list", GeorgeAI.arraySchema(GeorgeAI.stringSchema(nil, maxLength: 5), description: nil, minItems: 1, maxItems: 3)),
        ], required: ["minimum", "list"])
        let strict = GeorgeAI.strictSchema(schema)
        XCTAssertEqual(strict["properties"]?.keys, ["minimum", "list"])
        XCTAssertNil(strict["properties"]?["minimum"]?["maximum"])
        XCTAssertNil(strict["properties"]?["list"]?["maxItems"])
        XCTAssertNil(strict["properties"]?["list"]?["items"]?["maxLength"])
        XCTAssertEqual(strict["properties"]?["minimum"]?["description"], .string("A field called minimum."))
        for tool in GeorgeAI.Tool.allCases {
            let full = GeorgeAI.schema(of: tool)
            XCTAssertEqual(GeorgeAI.strictSchema(full)["properties"]?.keys, full["properties"]?.keys, tool.rawValue)
        }
    }

    func testMemoryNotesExpireByCalendarDays() throws {
        let vienna = try XCTUnwrap(TimeZone(identifier: "Europe/Vienna"))
        // 2026-03-28 23:30 in Vienna, the night before the clocks go forward.
        let spring = Date(timeIntervalSince1970: 1_774_737_000)
        XCTAssertEqual(ExchangeDate.day(spring, timeZone: vienna), "2026-03-28")
        let note = try GeorgeAI.MemoryNote.parse(from: ["note": "Hotel gym.", "category": "equipment", "expires_days": 1], now: spring,
                                                 timeZone: vienna).get()
        XCTAssertEqual(note.expiresAt.map { ExchangeDate.day($0, timeZone: vienna) }, "2026-03-29")
        XCTAssertEqual(note.expiresAt?.timeIntervalSince(spring), 23 * 3_600)
        // 2026-10-24 00:30 in Vienna, the night before the clocks go back.
        let autumn = Date(timeIntervalSince1970: 1_792_794_600)
        XCTAssertEqual(ExchangeDate.day(autumn, timeZone: vienna), "2026-10-24")
        let short = try GeorgeAI.MemoryNote.parse(from: ["note": "Trip.", "category": "schedule", "expires_days": 1], now: autumn,
                                                  timeZone: vienna).get()
        XCTAssertEqual(short.expiresAt.map { ExchangeDate.day($0, timeZone: vienna) }, "2026-10-25")
        let proposal = GeorgeAI.proposeMemoryNote(["note": "Trip.", "category": "schedule", "expires_days": 1], id: "p-1",
                                                  toolUseID: "t", now: autumn, timeZone: vienna).proposal
        XCTAssertEqual(proposal?.summary, "Schedule: Trip. (until 2026-10-25)")
    }

    func testLiveClampDropsListsAndEmphasis() {
        XCTAssertEqual(GeorgeAI.clampLiveReply("1. Keep *80 kg*.\n2) Rest `2 min`.\n## Breathe"), "Keep 80 kg. Rest 2 min. Breathe")
        XCTAssertEqual(GeorgeAI.clampLiveReply("80 kg. Good set."), "80 kg. Good set.", "a number is no list marker")
        XCTAssertEqual(GeorgeAI.clampLiveReply("   "), "")
    }

    func testLiveStateCompares() {
        let heart = GeorgeAI.HealthDerived(GeorgeAI.HeartRateRecovery(atSetEnd: 150, afterRest: 120, seconds: 60))
        let a = GeorgeAI.LiveSetState(exercise: "Row", setNumber: 1, setCount: 3, reps: 10, heartRate: heart)
        var b = a
        XCTAssertEqual(a, b)
        b.heartRate = GeorgeAI.HealthDerived(GeorgeAI.HeartRateRecovery(atSetEnd: 150, afterRest: 130, seconds: 60))
        XCTAssertNotEqual(a, b)
    }

    // MARK: The chat keeps one card per proposal

    func testProposalAddedTwiceKeepsOneCard() throws {
        var chat = GeorgeAI.Chat(route: .build, createdAt: now)
        var proposal = try XCTUnwrap(GeorgeAI.proposeWorkout(GeorgeAI.demoWorkoutInput, id: "p-1", toolUseID: "t").proposal)
        chat.addProposal(proposal, at: now)
        proposal.summary = "changed"
        chat.addProposal(proposal, at: now)
        XCTAssertEqual(chat.items, [.proposal("p-1")])
        XCTAssertEqual(chat.proposals.map(\.summary), ["changed"])
    }

    func testFingerprintIsWorkedOutOnce() {
        XCTAssertEqual(GeorgeAI.promptFingerprint, GeorgeAI.fingerprint(system: GeorgeAI.system, tools: GeorgeAI.toolSpecs))
        XCTAssertEqual(GeorgeAI.workoutKinds, WorkoutKind.presets.map(\.rawValue))
    }
}
