import XCTest
import BinisoftKitCore
@testable import GeorgeCore

/// The propose tools: workout JSON → George program CSV v2 → George's importer, programs and coach
/// rules through their parsers, tutorials, live set changes, reviews and the decision notes.
final class GeorgeAIProposalTests: XCTestCase {

    private func bundledCatalog() throws -> ExerciseCatalog {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("App/Resources/exercises.json")
        return try ExerciseCatalog(data: try Data(contentsOf: url))
    }

    private func status(_ result: AIToolResult) -> AIJSON? {
        guard case .text(let text) = result.content else { return nil }
        return try? AIJSON.parse(text)
    }

    // MARK: propose_workout

    func testWorkoutRoundTripsThroughTheImporter() throws {
        let outcome = GeorgeAI.proposeWorkout(GeorgeAI.demoWorkoutInput, id: "p-1", toolUseID: "tool-1")
        XCTAssertEqual(outcome.problems, [])
        let proposal = try XCTUnwrap(outcome.proposal)
        XCTAssertEqual(proposal.id, "p-1")
        XCTAssertEqual(proposal.toolUseID, "tool-1")
        XCTAssertEqual(proposal.tool, .proposeWorkout)
        XCTAssertEqual(proposal.state, .pending)
        XCTAssertFalse(outcome.result.isError)
        XCTAssertEqual(status(outcome.result)?["status"], .string("proposed"))
        XCTAssertEqual(status(outcome.result)?["proposal_id"], .string("p-1"))
        XCTAssertEqual(proposal.summary, "Upper A · 4 exercises · 16 sets · about 36 min · new template")
        XCTAssertTrue(proposal.summary.hasSuffix(" · new template"), proposal.summary)

        guard case .workout(let card) = proposal.payload else { return XCTFail("a workout card") }
        XCTAssertEqual(card.program, GeorgeAI.defaultProgramName)
        XCTAssertEqual(card.scheduleDays, [2, 5])
        XCTAssertEqual(card.scheduleText, "Mon · Thu")
        // The demo answers say the card's own minutes and leave room in the 45 asked for.
        let minutes = try XCTUnwrap(card.minutes)
        XCTAssertLessThanOrEqual(minutes, 40)
        XCTAssertTrue(GeorgeAI.demoAnswer(for: .build).contains("about \(minutes) minutes"), GeorgeAI.demoAnswer(for: .build))
        XCTAssertTrue(card.csv.hasPrefix(ProgramCSV.v2Marker + "\n"))
        // The card's CSV reads back as the same workout.
        let result = try card.importResult()
        XCTAssertTrue(result.isV2)
        XCTAssertEqual(result.errors, [])
        let workout = try XCTUnwrap(result.programs.first?.workouts.first)
        XCTAssertEqual(result.programs.first?.name, "George AI")
        XCTAssertEqual(workout.name, "Upper A")
        XCTAssertEqual(workout.subtitle, "Push and pull, 45 minutes")
        XCTAssertEqual(workout.kind, .gym)
        XCTAssertEqual(workout.scheduleDays, [2, 5])
        let blocks = workout.content.blocks
        XCTAssertEqual(blocks.count, 3, "two single exercises and one superset")
        XCTAssertEqual(blocks.map(\.section), ["Main", "Main", "Accessories"])
        XCTAssertEqual(blocks[2].style, .superset)
        XCTAssertEqual(blocks[2].restAfterRoundSeconds, 90)
        let items = workout.content.exerciseItems
        XCTAssertEqual(items.map(\.name), ["Barbell Bench Press - Medium Grip", "Bent Over Barbell Row", "Dumbbell Shoulder Press",
                                           "Wide-Grip Lat Pulldown"])
        XCTAssertEqual(items.map(\.exerciseID), ["fedb:Barbell_Bench_Press_-_Medium_Grip", "fedb:Bent_Over_Barbell_Row",
                                                 "fedb:Dumbbell_Shoulder_Press", "fedb:Wide-Grip_Lat_Pulldown"])
        XCTAssertEqual(items.map(\.sets.count), [4, 4, 4, 4])
        XCTAssertEqual(items[0].sets.first?.targetReps, "6-8")
        XCTAssertEqual(items[0].sets.first?.targetRIR, "1-2")
        XCTAssertEqual(items[0].restSeconds, 180)
        XCTAssertEqual(items[0].muscles, ["chest"])
        XCTAssertEqual(outcome.importResult?.programs.count, 1)
    }

    func testWorkoutCardSchedule() throws {
        var card = GeorgeAI.WorkoutCard(title: "Upper A", saveAs: .newTemplate, replacesWorkoutKey: nil, program: "George AI", csv: "",
                                        exerciseCount: 4, minutes: 40, scheduleDays: [1, 5, 2])
        XCTAssertEqual(card.scheduleText, "Mon · Thu · Sun", "Monday first, Sunday last")
        card.saveAs = .todayOnly
        XCTAssertNil(card.scheduleText, "a today-only workout has no weekdays")
        card.saveAs = .newTemplate
        card.scheduleDays = nil
        XCTAssertNil(card.scheduleText)
        // A card saved before the weekdays were kept still reads.
        let old = Data(#"{"title":"Upper A","saveAs":"new_template","program":"George AI","csv":"","exerciseCount":4,"minutes":24}"#.utf8)
        let decoded = try JSONDecoder().decode(GeorgeAI.WorkoutCard.self, from: old)
        XCTAssertNil(decoded.scheduleDays)
        XCTAssertEqual(decoded.minutes, 24)
    }

    func testRenderedCSVCells() {
        let draft = GeorgeAI.WorkoutDraft(title: "Legs, heavy", kind: .gym, saveAs: .todayOnly, program: "Home", blocks: [
            .init(section: "Warm-up", exercises: [.init(name: "Goblet Squat", sets: 2, reps: "10", weightKg: 12.5, setType: .warmup)]),
            .init(groupStyle: .circuit, rounds: 3, restAfterRoundSeconds: 120, exercises: [
                .init(name: "Walking Lunge", sets: 1, reps: "12", restSeconds: 0, perSide: true, muscles: ["quadriceps", "glutes"]),
                .init(name: "Plank", sets: 1, durationSeconds: 45, restSeconds: 30, notes: "Keep\nthe hips level"),
            ]),
        ])
        let rendered = draft.csv()
        let lines = rendered.text.components(separatedBy: "\n")
        XCTAssertEqual(lines[0], ProgramCSV.v2Marker)
        XCTAssertEqual(lines[1], GeorgeAI.WorkoutDraft.header.joined(separator: ","))
        XCTAssertEqual(lines[2], "Home,\"Legs, heavy\",,gym,,,,Warm-up,,,,,Goblet Squat,,warmup,2,10,12.5,,,,,,")
        XCTAssertEqual(lines[3], ",,,,,,,,A,circuit,3,2 min,Walking Lunge,,,1,12,,,0 s,,yes,quadriceps;glutes,")
        XCTAssertEqual(lines[4], ",,,,,,,,A,,,,Plank,,,1,,,45 s,30 s,,,,Keep the hips level")
        XCTAssertEqual(rendered.paths, [3: "blocks[0].exercises[0]", 4: "blocks[1].exercises[0]", 5: "blocks[1].exercises[1]"])
        let parsed = try? ProgramCSV.parse(rendered.text, defaultProgramName: "x")
        XCTAssertEqual(parsed?.errors, [])
        let workout = parsed?.programs.first?.workouts.first
        XCTAssertEqual(workout?.content.blocks.last?.style, .circuit)
        XCTAssertEqual(workout?.content.blocks.last?.rounds, 3)
        XCTAssertEqual(workout?.content.exerciseItems.first?.sets.first?.kind, .warmup)
        XCTAssertEqual(workout?.content.exerciseItems.first?.sets.first?.targetWeight, 12.5)
        XCTAssertEqual(workout?.content.exerciseItems[1].perSide, true)
        XCTAssertEqual(workout?.content.exerciseItems[2].mode, .time)
    }

    func testWorkoutInputProblemsNameTheField() {
        var input = GeorgeAI.demoWorkoutInput
        let block = AIJSON.object([
            AIJSON.Member("section", .null), AIJSON.Member("group_style", .null), AIJSON.Member("rounds", .null),
            AIJSON.Member("rest_after_round_s", .null),
            AIJSON.Member("exercises", .array([
                .object([
                    AIJSON.Member("exercise_id", .null), AIJSON.Member("name", "Squat"), AIJSON.Member("sets", 0),
                    AIJSON.Member("reps", "lots"), AIJSON.Member("weight_kg", .null), AIJSON.Member("duration_s", .null),
                    AIJSON.Member("rest_s", .null), AIJSON.Member("rir", "hard"), AIJSON.Member("per_side", false),
                    AIJSON.Member("set_type", "working"), AIJSON.Member("muscles", ["toes"]), AIJSON.Member("notes", .null),
                ]),
            ])),
        ])
        input = input.setting("blocks", to: .array([block])).setting("save_as", to: "replace_template")
        let outcome = GeorgeAI.proposeWorkout(input, id: "p-1", toolUseID: "t")
        XCTAssertNil(outcome.proposal)
        XCTAssertTrue(outcome.result.isError)
        XCTAssertEqual(status(outcome.result)?["status"], .string("not_proposed"))
        let problems = outcome.problems.joined(separator: "\n")
        XCTAssertTrue(problems.contains("replaces_workout_key"), problems)
        XCTAssertTrue(problems.contains("blocks[0].exercises[0].sets"), problems)
        XCTAssertTrue(problems.contains("blocks[0].exercises[0].reps: \"lots\""), problems)
        XCTAssertTrue(problems.contains("blocks[0].exercises[0].rir"), problems)
        XCTAssertTrue(problems.contains("\"toes\""), problems)
    }

    func testRepsCells() {
        XCTAssertEqual(GeorgeAI.repsCell("8"), "8")
        XCTAssertEqual(GeorgeAI.repsCell("8–10"), "8-10")
        XCTAssertEqual(GeorgeAI.repsCell(" 12 / 10 / 8 "), "12/10/8")
        XCTAssertEqual(GeorgeAI.repsCell("amrap"), "AMRAP")
        XCTAssertNil(GeorgeAI.repsCell("10-8"))
        XCTAssertNil(GeorgeAI.repsCell("0"))
        XCTAssertNil(GeorgeAI.repsCell("8-10/6"))
        XCTAssertNil(GeorgeAI.repsCell("many"))
        XCTAssertEqual(GeorgeAI.timeCell(90), "90 s")
        XCTAssertEqual(GeorgeAI.timeCell(120), "2 min")
    }

    func testCatalogChecksIDsAndNames() throws {
        let catalog = try bundledCatalog()
        XCTAssertEqual(GeorgeAI.proposeWorkout(GeorgeAI.demoWorkoutInput, id: "p-1", toolUseID: "t", catalog: catalog).problems, [])
        var input = GeorgeAI.demoWorkoutInput
        var blocks = input["blocks"]?.arrayValue ?? []
        var exercises = blocks[0]["exercises"]?.arrayValue ?? []
        exercises[0] = exercises[0].setting("exercise_id", to: "fedb:Made_Up_Press")
        exercises[1] = exercises[1].setting("exercise_id", to: .null).setting("name", to: "Zorbing Row Deluxe")
        blocks[0] = blocks[0].setting("exercises", to: .array(exercises))
        input = input.setting("blocks", to: .array(blocks))
        let outcome = GeorgeAI.proposeWorkout(input, id: "p-1", toolUseID: "t", catalog: catalog)
        XCTAssertEqual(outcome.problems.count, 1)
        XCTAssertTrue(outcome.problems[0].hasPrefix("blocks[0].exercises[0].exercise_id"), outcome.problems[0])
        // Fixing the id leaves only a warning for the unknown name.
        exercises[0] = exercises[0].setting("exercise_id", to: "fedb:Barbell_Bench_Press_-_Medium_Grip")
        blocks[0] = blocks[0].setting("exercises", to: .array(exercises))
        let fixed = GeorgeAI.proposeWorkout(input.setting("blocks", to: .array(blocks)), id: "p-2", toolUseID: "t", catalog: catalog)
        XCTAssertEqual(fixed.problems, [])
        XCTAssertTrue(fixed.proposal?.warnings.contains { $0.contains("Zorbing Row Deluxe") } == true, "\(fixed.proposal?.warnings ?? [])")
    }

    private func existingPrograms() -> (programs: [ExistingProgram], upper: UUID) {
        let upper = UUID()
        var plan = ProgramPlan()
        plan.templateKeys = ["upper-a": upper]
        let program = ExistingProgram(id: UUID(), name: "Spring Block", isArchived: false, plan: plan, notes: "",
                                      templates: [ExistingTemplate(id: upper, name: "Upper A", content: WorkoutContent())])
        let george = ExistingProgram(id: UUID(), name: "George AI", isArchived: false, plan: nil, notes: "",
                                     templates: [ExistingTemplate(id: UUID(), name: "Upper A", content: WorkoutContent())])
        return ([program, george], upper)
    }

    func testNewTemplateGetsAFreeName() throws {
        let existing = existingPrograms()
        let outcome = GeorgeAI.proposeWorkout(GeorgeAI.demoWorkoutInput, id: "p-1", toolUseID: "t", existing: existing.programs)
        XCTAssertEqual(outcome.problems, [])
        let proposal = try XCTUnwrap(outcome.proposal)
        XCTAssertEqual(proposal.title, "Upper A (2)")
        XCTAssertTrue(proposal.warnings.contains { $0.contains("“Upper A (2)”") })
        let plan = try XCTUnwrap(outcome.importPlan)
        XCTAssertEqual(plan.programs.first?.existingName, "George AI")
        XCTAssertEqual(plan.programs.first?.templates.first?.target, .create("Upper A (2)"))
    }

    func testReplaceTemplateFindsItsProgram() throws {
        let existing = existingPrograms()
        let input = GeorgeAI.demoWorkoutInput.setting("save_as", to: "replace_template").setting("replaces_workout_key", to: "upper-a")
        let outcome = GeorgeAI.proposeWorkout(input, id: "p-2", toolUseID: "t", existing: existing.programs)
        XCTAssertEqual(outcome.problems, [])
        let proposal = try XCTUnwrap(outcome.proposal)
        guard case .workout(let card) = proposal.payload else { return XCTFail() }
        XCTAssertEqual(card.program, "Spring Block")
        XCTAssertEqual(card.replacesWorkoutKey, "upper-a")
        XCTAssertTrue(proposal.summary.hasSuffix("replaces upper-a"), proposal.summary)
        let action = try XCTUnwrap(outcome.importPlan?.programs.first)
        XCTAssertEqual(action.existingName, "Spring Block")
        XCTAssertEqual(action.templates.first?.target.updatedID, existing.upper)

        // By the template's id too.
        let byID = GeorgeAI.proposeWorkout(input.setting("replaces_workout_key", to: .string(existing.upper.uuidString)), id: "p-3",
                                           toolUseID: "t", existing: existing.programs)
        XCTAssertEqual(byID.importPlan?.programs.first?.templates.first?.target.updatedID, existing.upper)

        let unknown = GeorgeAI.proposeWorkout(input.setting("replaces_workout_key", to: "lower-z"), id: "p-4", toolUseID: "t",
                                              existing: existing.programs)
        XCTAssertNil(unknown.proposal)
        XCTAssertTrue(unknown.problems[0].contains("\"lower-z\" matches no template"))
    }

    func testTodayOnlySummary() throws {
        let input = GeorgeAI.demoWorkoutInput.setting("save_as", to: "today_only")
        let proposal = try XCTUnwrap(GeorgeAI.proposeWorkout(input, id: "p-1", toolUseID: "t").proposal)
        XCTAssertTrue(proposal.summary.hasSuffix(" · for today"))
    }

    // MARK: propose_program_csv

    private var exampleProgramCSV: String {
        let lines = GeorgeAI.programCSVFormat.components(separatedBy: "\n")
        let start = lines.firstIndex(of: ProgramCSV.v2Marker) ?? 0
        return lines[start...].prefix { !$0.isEmpty }.joined(separator: "\n")
    }

    func testProgramCSVProposal() throws {
        let input: AIJSON = ["title": "Example", "csv": .string("```csv\n" + exampleProgramCSV + "\n```"), "replaces_program_key": .null]
        let outcome = GeorgeAI.proposeProgramCSV(input, id: "p-5", toolUseID: "t", existing: [])
        XCTAssertEqual(outcome.problems, [])
        let proposal = try XCTUnwrap(outcome.proposal)
        XCTAssertEqual(proposal.tool, .proposeProgramCSV)
        XCTAssertTrue(proposal.summary.contains("workouts"), proposal.summary)
        XCTAssertTrue(proposal.summary.contains("4 weeks"), proposal.summary)
        XCTAssertTrue(proposal.summary.hasSuffix("new program"), proposal.summary)
        guard case .program(let card) = proposal.payload else { return XCTFail() }
        XCTAssertFalse(card.csv.contains("```"), "the fence is gone")
        XCTAssertEqual(try card.importResult().errors, [])
    }

    func testProgramCSVProblemsHaveLineNumbers() {
        let missing = GeorgeAI.proposeProgramCSV(["title": "X", "csv": "workout,exercise\nA,Squat", "replaces_program_key": .null],
                                                 id: "p-1", toolUseID: "t")
        XCTAssertNil(missing.proposal)
        XCTAssertTrue(missing.problems.contains { $0.hasPrefix("Line 1: start the file with") }, "\(missing.problems)")
        let bad = GeorgeAI.proposeProgramCSV([
            "title": "X", "csv": .string("\(ProgramCSV.v2Marker)\nworkout,exercise,sets,reps,rir\nA,Squat,3,8,hard"), "replaces_program_key": .null,
        ], id: "p-1", toolUseID: "t")
        XCTAssertTrue(bad.problems.contains { $0.hasPrefix("Line 3:") } || bad.proposal?.warnings.contains { $0.hasPrefix("Line 3:") } == true,
                      "\(bad.problems) \(bad.proposal?.warnings ?? [])")
        let empty = GeorgeAI.proposeProgramCSV(["title": "X", "csv": "", "replaces_program_key": .null], id: "p-1", toolUseID: "t")
        XCTAssertTrue(empty.result.isError)
    }

    // MARK: propose_coach_rules

    func testCoachRulesProposal() throws {
        let csv = """
        \(CoachRulesCSV.marker)
        \(CoachRulesCSV.header.joined(separator: ","))
        Barbell Bench Press - Medium Grip,fedb:Barbell_Bench_Press_-_Medium_Grip,,main_lift,6,10,1-3,double,2.5,kg,3,5,,3,deload,10,hold,reduce_sets,
        Face Pull,,,prehab,15,20,,,,,,,,,,,,,
        """
        let outcome = GeorgeAI.proposeCoachRules(["csv": .string(csv), "summary": "Bench gets a deload rule."], id: "p-2", toolUseID: "t")
        XCTAssertEqual(outcome.problems, [])
        let proposal = try XCTUnwrap(outcome.proposal)
        XCTAssertEqual(proposal.summary, "Rules for 2 exercises")
        guard case .coachRules(let card) = proposal.payload else { return XCTFail() }
        XCTAssertEqual(card.ruleCount, 2)
        XCTAssertEqual(card.summary, "Bench gets a deload rule.")
        XCTAssertEqual(try card.rules().rules.map(\.exercise), ["Barbell Bench Press - Medium Grip", "Face Pull"])

        let noHeader = GeorgeAI.proposeCoachRules(["csv": "just words", "summary": .null], id: "p-3", toolUseID: "t")
        XCTAssertNil(noHeader.proposal)
        XCTAssertTrue(noHeader.problems[0].hasPrefix("Line 1:"))
    }

    // MARK: propose_tutorial

    func testTutorialRendersAsInstructions() throws {
        let input = GeorgeAIFixtures.tutorialInput
        let outcome = GeorgeAI.proposeTutorial(input, id: "p-1", toolUseID: "t", catalog: try bundledCatalog())
        XCTAssertEqual(outcome.problems, [])
        let proposal = try XCTUnwrap(outcome.proposal)
        XCTAssertEqual(proposal.summary, "Romanian Deadlift · 3 steps · 2 cues")
        guard case .tutorial(let tutorial) = proposal.payload else { return XCTFail() }
        XCTAssertEqual(tutorial.instructionsText, """
        Setup
        - Stand tall, bar at the hips, feet hip-width.

        Steps
        1. Push the hips back.
        2. Lower the bar along the legs to mid-shin.
        3. Drive the hips forward to stand.

        Cues
        - Long spine
        - Bar close

        Common mistakes
        - Rounding the back

        Breathing
        In on the way down, out at the top.

        Easier
        - Dumbbell Romanian Deadlift

        Harder
        - Pause at the bottom

        Safety
        - Stop if your lower back hurts.

        Muscles: hamstrings, glutes
        """)
        XCTAssertEqual(tutorial.videoSearchURL()?.absoluteString, "https://www.youtube.com/results?search_query=romanian%20deadlift%20technique")
        XCTAssertNotNil(GeorgeAI.Tutorial(name: "Plank", steps: ["Hold."]).videoSearchURL())
        XCTAssertEqual(GeorgeAI.Tutorial(name: "Plank", steps: ["Hold."]).instructionsText, "Steps\n1. Hold.")
    }

    func testTutorialProblems() {
        XCTAssertTrue(GeorgeAI.proposeTutorial(["name": "Plank", "steps": []], id: "p-1", toolUseID: "t").result.isError)
        XCTAssertTrue(GeorgeAI.proposeTutorial(["name": "Plank", "steps": ["Hold"], "muscles": ["toes"]], id: "p-1", toolUseID: "t")
            .problems[0].contains("\"toes\""))
        let noSafety = GeorgeAI.proposeTutorial(["name": "Plank", "steps": ["Hold"]], id: "p-1", toolUseID: "t")
        XCTAssertEqual(noSafety.proposal?.warnings.count, 1)
    }

    // MARK: propose_set_change

    func testSetChangeOnlyLive() throws {
        let input: AIJSON = ["exercise_id": .null, "exercise": "Bench Press", "set_numbers": [4, 3, 3], "weight_kg": 77.5,
                             "reps": 8, "rest_s": 120, "reason": "Last set was RIR 0"]
        let notLive = GeorgeAI.proposeSetChange(input, id: "p-1", toolUseID: "t", isLive: false)
        XCTAssertNil(notLive.proposal)
        XCTAssertEqual(status(notLive.result)?["available"], .bool(false))

        let outcome = GeorgeAI.proposeSetChange(input, id: "p-1", toolUseID: "t", isLive: true)
        let proposal = try XCTUnwrap(outcome.proposal)
        guard case .setChange(let change) = proposal.payload else { return XCTFail() }
        XCTAssertEqual(change.setNumbers, [3, 4])
        XCTAssertEqual(change.chipText(), "Sets 3–4: 77.5 kg × 8 · rest 2 min")
        XCTAssertEqual(GeorgeAI.SetChange(exercise: "Row", setNumbers: [4], reps: 10, reason: "").chipText(), "Set 4: 10 reps")
        XCTAssertEqual(GeorgeAI.SetChange(exercise: "Row", setNumbers: [1, 3, 5], weightKg: 60, reason: "").chipText(), "Sets 1, 3, 5: 60 kg")

        // Done sets never change; the rest is the exercise's.
        var item = WorkoutItem(name: "Bench Press", sets: [
            WorkoutSet(targetReps: "8", targetWeight: 80, reps: 8, weight: 80, isDone: true),
            WorkoutSet(targetReps: "8", targetWeight: 80, reps: 7, weight: 80, isDone: true),
            WorkoutSet(targetReps: "8", targetWeight: 80),
            WorkoutSet(targetReps: "8", targetWeight: 80),
        ], restSeconds: 150)
        item = GeorgeAI.SetChange(exercise: "Bench Press", setNumbers: [2, 3, 4, 9], weightKg: 77.5, reps: 8, restSeconds: 120, reason: "")
            .applied(to: item)
        XCTAssertEqual(item.sets[1].weight, 80)
        XCTAssertEqual(item.sets[1].reps, 7)
        XCTAssertEqual(item.sets[2].effectiveWeight, 77.5)
        XCTAssertEqual(item.sets[3].effectiveWeight, 77.5)
        XCTAssertEqual(item.sets[3].effectiveReps, 8)
        XCTAssertEqual(item.restSeconds, 120)

        let nothing = GeorgeAI.proposeSetChange(["exercise": "Row", "set_numbers": [1], "reason": "x"], id: "p-2", toolUseID: "t",
                                                isLive: true)
        XCTAssertTrue(nothing.result.isError)
    }

    // MARK: publish_review

    func testReview() throws {
        let published = GeorgeAI.publishReview(GeorgeAI.demoReviewInput)
        XCTAssertEqual(status(published.result)?["status"], .string("shown"))
        let review = try XCTUnwrap(published.review)
        XCTAssertEqual(review.headline, "Steady full-body day – every set done")
        XCTAssertEqual(review.nextTime.first?.exerciseID, "fedb:Barbell_Deadlift")
        XCTAssertTrue(review.plainText.hasPrefix("Steady full-body day – every set done\n\nWent well\n- Every planned set done.\n- Deadlift:"))
        XCTAssertTrue(review.plainText.contains("Next time\n- Deadlift: 2.5 kg more for 3 × 5."))
        XCTAssertTrue(review.plainText.hasSuffix("Recovery\nSleep well tonight – heavy deadlifts take a day to recover from."))
        let long = GeorgeAI.Review.parse(from: ["headline": .string(String(repeating: "a", count: 200))])
        XCTAssertEqual(try long.get().headline.count, GeorgeAI.Review.maxHeadlineLength)
        XCTAssertTrue(GeorgeAI.publishReview(["wins": ["x"]]).result.isError)
    }

    // MARK: Decisions

    func testDecisionNotes() {
        XCTAssertEqual(GeorgeAI.decisionNote("p-3", .addedAsTemplate("Upper A")), "p-3: added as template 'Upper A'.")
        XCTAssertEqual(GeorgeAI.decisionNote("p-4", .discarded), "p-4: discarded.")
        XCTAssertEqual(GeorgeAI.decisionNote("p-5", .edited("3 sets instead of 4")), "p-5: added after the person changed it: 3 sets instead of 4.")
        XCTAssertEqual(GeorgeAI.decisionNote("p-6", .appliedCoachRules(1)), "p-6: coach rules added for 1 exercise.")
        XCTAssertEqual(GeorgeAI.state(after: .discarded), .discarded)
        XCTAssertEqual(GeorgeAI.state(after: .undone), .undone)
        XCTAssertEqual(GeorgeAI.state(after: .remembered), .added)
        XCTAssertEqual(GeorgeAI.note("p-3: discarded."), "<app_note>p-3: discarded.</app_note>")
    }

    func testProposalIDs() throws {
        XCTAssertEqual(GeorgeAI.nextProposalID(after: []), "p-1")
        let one = try XCTUnwrap(GeorgeAI.proposeWorkout(GeorgeAI.demoWorkoutInput, id: "p-9", toolUseID: "t").proposal)
        XCTAssertEqual(GeorgeAI.nextProposalID(after: [one]), "p-10")
    }

    func testProposalsAreCodable() throws {
        let workout = try XCTUnwrap(GeorgeAI.proposeWorkout(GeorgeAI.demoWorkoutInput, id: "p-1", toolUseID: "t").proposal)
        let note = try XCTUnwrap(GeorgeAI.proposeMemoryNote(["note": "Home gym: dumbbells to 30 kg.", "category": "equipment",
                                                             "expires_days": 10], id: "p-2", toolUseID: "t",
                                                            now: Date(timeIntervalSinceReferenceDate: 800_000_000)).proposal)
        let data = try JSONEncoder().encode([workout, note])
        XCTAssertEqual(try JSONDecoder().decode([GeorgeAI.Proposal].self, from: data), [workout, note])
    }
}
