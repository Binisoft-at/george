import XCTest
@testable import GeorgeCore

/// CSV v2 import, export, re-import planning (DESIGN §3, tests A1, A2, A4, A7). Neutral data only.
final class V8ImportTests: XCTestCase {

    // MARK: - Files

    static func repoFile(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path)
    }

    static func fixture(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/v8/\(name)")
    }

    static func text(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    /// The first ```csv block of docs/CSV_FORMAT.md (the v1 example).
    static func formatGuideExample() throws -> String {
        let doc = try text(repoFile("docs/CSV_FORMAT.md"))
        let start = try XCTUnwrap(doc.range(of: "```csv\n"))
        let end = try XCTUnwrap(doc.range(of: "```", range: start.upperBound..<doc.endIndex))
        return String(doc[start.upperBound..<end.lowerBound])
    }

    // MARK: - A1 golden snapshot (recorded with the v7 parser, before v8 changed it)

    struct GoldenSet: Codable, Equatable {
        var kind: String
        var targetReps: String?
        var targetWeight: String?
        var targetLoad: String?
        var targetSeconds: Int?
        var targetMeters: String?
        var targetRPE: String?
    }

    struct GoldenItem: Codable, Equatable {
        var name: String
        var exerciseID: String?
        var kind: String?
        var mode: String
        var perSide: Bool
        var restSeconds: Int?
        var tempo: String?
        var notes: String?
        var links: [String]
        var equipment: String?
        var muscles: [String]
        var imageURL: String?
        var sets: [GoldenSet]
    }

    struct GoldenBlock: Codable, Equatable {
        var section: String?
        var style: String
        var rounds: Int?
        var restAfterRoundSeconds: Int?
        var items: [GoldenItem]
    }

    struct GoldenWorkout: Codable, Equatable {
        var name: String
        var subtitle: String
        var kind: String
        var notes: String
        var order: Int
        var scheduleDays: [Int]
        var estimatedMinutes: Int?
        var tags: [String]
        var structureSignature: [String]
        var blocks: [GoldenBlock]
    }

    struct GoldenProgram: Codable, Equatable {
        var name: String
        var notes: String
        var colorHex: String?
        var workouts: [GoldenWorkout]
    }

    struct GoldenResult: Codable, Equatable {
        var rowCount: Int
        var warnings: [String]
        var programs: [GoldenProgram]
    }

    /// Numbers as Swift prints them (shortest round-trip form, the same on every platform).
    private static func number(_ value: Double?) -> String? {
        value.map { String($0) }
    }

    static func golden(_ result: CSVImportResult) -> GoldenResult {
        GoldenResult(
            rowCount: result.rowCount,
            warnings: result.warnings.map { "\($0.line): \($0.message)" },
            programs: result.programs.map { program in
                GoldenProgram(name: program.name, notes: program.notes, colorHex: program.colorHex, workouts: program.workouts.map { workout in
                    GoldenWorkout(
                        name: workout.name, subtitle: workout.subtitle, kind: workout.kind.rawValue, notes: workout.notes,
                        order: workout.order, scheduleDays: workout.scheduleDays, estimatedMinutes: workout.estimatedMinutes,
                        tags: workout.tags, structureSignature: workout.content.structureSignature,
                        blocks: workout.content.blocks.map { block in
                            GoldenBlock(section: block.section, style: block.style.rawValue, rounds: block.rounds,
                                        restAfterRoundSeconds: block.restAfterRoundSeconds, items: block.items.map { item in
                                GoldenItem(
                                    name: item.name, exerciseID: item.exerciseID, kind: item.kind?.rawValue, mode: item.mode.rawValue,
                                    perSide: item.perSide, restSeconds: item.restSeconds, tempo: item.tempo, notes: item.notes,
                                    links: item.links, equipment: item.equipment, muscles: item.muscles, imageURL: item.imageURL,
                                    sets: item.sets.map { set in
                                        GoldenSet(kind: set.kind.rawValue, targetReps: set.targetReps, targetWeight: number(set.targetWeight),
                                                  targetLoad: set.targetLoad, targetSeconds: set.targetSeconds,
                                                  targetMeters: number(set.targetMeters), targetRPE: number(set.targetRPE))
                                    })
                            })
                        })
                })
            })
    }

    /// The v1 inputs A1 pins: both samples, the format guide's example, a v1 file with a "Week" column.
    static func v1Inputs() throws -> [String: String] {
        [
            "elastic-bands-tennis": try text(repoFile("samples/elastic-bands-tennis.csv")),
            "gym-strength-block": try text(repoFile("samples/gym-strength-block.csv")),
            "csv-format-example": try formatGuideExample(),
            "v1-with-week-column": try text(fixture("v1-with-week-column.csv")),
        ]
    }

    func testV1FilesUnchanged() throws {
        let data = try Data(contentsOf: Self.fixture("a1-golden.json"))
        let expected = try JSONDecoder().decode([String: GoldenResult].self, from: data)
        let inputs = try Self.v1Inputs()
        XCTAssertEqual(Set(expected.keys), Set(inputs.keys))
        for (name, csv) in inputs {
            let result = try ProgramCSV.parse(csv)
            XCTAssertEqual(Self.golden(result), expected[name], name)
            XCTAssertFalse(result.isV2, name)
            XCTAssertTrue(result.errors.isEmpty, name)
            for workout in result.programs.flatMap(\.workouts) {
                // Plain v7-style content: format 2, none of the v3 keys.
                XCTAssertEqual(workout.content.requiredVersion, 2, name)
                let json = try XCTUnwrap(String(data: workout.content.encodedData(), encoding: .utf8))
                XCTAssertTrue(json.contains("\"version\":2"), name)
                for key in ["\"part\"", "\"role\"", "\"roundRest\"", "\"phase\"", "\"targetRIR\"", "\"plan\"", "\"origin\""] {
                    XCTAssertFalse(json.contains(key), "\(name): \(key)")
                }
            }
            XCTAssertNil(result.programs.first?.plan, name)
        }
        // A spreadsheet's "Week" (and "RIR") column is listed, not read.
        let week = try ProgramCSV.parse(try XCTUnwrap(inputs["v1-with-week-column"]))
        XCTAssertEqual(week.ignoredColumns, ["Week", "RIR"])
        XCTAssertNotNil(week.ignoredColumnsNote)
        XCTAssertNil(try ProgramCSV.parse(try XCTUnwrap(inputs["gym-strength-block"])).ignoredColumnsNote)

        // The store's matching: a v1 file whose program name is taken updates it (after a
        // confirmation) instead of adding "UPPER (2)" copies.
        let result = try ProgramCSV.parse(try XCTUnwrap(inputs["gym-strength-block"]))
        let imported = result.programs[0]
        var older = imported.workouts[0].content
        older.blocks.removeLast()
        let upperID = UUID()
        let existing = ExistingProgram(id: UUID(), name: imported.name.uppercased(), templates: [
            ExistingTemplate(id: upperID, name: imported.workouts[0].name, content: older),
        ])
        let plan = ImportPlanner.plan(result, existing: [existing], sessions: [])
        XCTAssertTrue(plan.canApply)
        XCTAssertEqual(plan.programs[0].target, .update(existing.id, matchedBy: .name))
        XCTAssertEqual(plan.programs[0].templates[0].target, .update(upperID, matchedBy: .name))
        XCTAssertTrue(plan.needsConfirmation)
        XCTAssertNil(plan.programs[0].plan, "a v1 file keeps the program's plan")
        for action in plan.programs[0].templates.dropFirst() {
            guard case .create(let name) = action.target else { return XCTFail("\(action.target)") }
            XCTAssertFalse(name.contains("("), name)
        }
    }

    // MARK: - The 12-week fixture

    private func twelveWeeks() throws -> CSVImportResult {
        try ProgramCSV.parse(try Self.text(Self.fixture("twelve-weeks.csv")))
    }

    private func workout(_ name: String, in result: CSVImportResult) throws -> ImportedWorkout {
        try XCTUnwrap(result.programs.first?.workouts.first { $0.name == name })
    }

    func testTwelveWeekFixtureImportsCleanly() throws {
        let result = try twelveWeeks()
        XCTAssertTrue(result.isV2)
        XCTAssertEqual(result.errors, [])
        XCTAssertEqual(result.warnings, [])
        let program = try XCTUnwrap(result.programs.first)
        XCTAssertEqual(program.key, "twelve-weeks")
        let plan = try XCTUnwrap(program.plan)
        XCTAssertEqual(plan.start, "2027-01-04")
        XCTAssertEqual(plan.weekCount, 12)
        XCTAssertEqual(plan.end, "2027-03-30")
        XCTAssertEqual(plan.specialWeeks, [PlanWeek(week: 7, kind: .deload, label: "Deload"), PlanWeek(week: 12, kind: .test, label: "Test week")])
        XCTAssertEqual(plan.zones.count, 7)
        XCTAssertEqual(plan.guide(for: .hard)?.rpe, IntensityRange(low: 7, high: 8))
        XCTAssertEqual(plan.guide(for: .zone2)?.zone, "Z2")
        XCTAssertEqual(program.workouts.map(\.key), ["A", "B", "C"])
        // Every week has its own strength prescription: the base is week 1's (copied, new ids).
        let a = try workout("FULL BODY A", in: result)
        let w1 = try XCTUnwrap(a.content.plan?.variants.first { $0.id == "w1" })
        XCTAssertEqual(a.content.prescriptionSignature(part: .strength),
                       WorkoutContent(blocks: a.content.prescription(forWeek: 1)).prescriptionSignature(part: .strength))
        XCTAssertTrue(Set(a.content.blocks.map(\.id)).isDisjoint(with: w1.blocks.map(\.id)))
        XCTAssertEqual(a.content.blocks.first?.role, .warmUp, "the strength warm-up is written once, in the base")
        XCTAssertEqual(a.content.blocks.first?.part, .strength)
        // One picker entry for the short version, differing by week.
        XCTAssertEqual(a.content.alternatives(forWeek: 1).map(\.title), ["Short version"])
        XCTAssertEqual(a.content.alternatives(forWeek: 9).map(\.id), ["short"])
        let shortW1 = a.content.resolved(PlanSelection(stage: 1, alternatives: ["short"]), programWeek: 1, plan: plan)
        let shortW9 = a.content.resolved(PlanSelection(stage: 9, alternatives: ["short"]), programWeek: 9, plan: plan)
        XCTAssertEqual(shortW1.exerciseItems.map(\.name), ["Bike", "Hack Squat", "Dumbbell Bench Press"])
        XCTAssertEqual(shortW9.exerciseItems.map(\.name), ["Bike", "Hack Squat", "Seated Cable Row"])
        XCTAssertEqual(shortW9.plannedSeconds(part: .cardio), 25 * 60)
        // The week note names the benchmark weeks.
        let c = try workout("FULL BODY C", in: result)
        XCTAssertEqual(c.content.plan?.variants.first { $0.id == "w9-11" }?.title, "Interval benchmark")
        XCTAssertEqual(c.content.plan?.variants.first { $0.id == "w9-11" }?.note, "Same bike and settings each time")
    }

    /// A2: the cardio minutes of every week come from the imported data (the requirements' table).
    func testTwelveWeekCardioMinutes() throws {
        let result = try twelveWeeks()
        let plan = result.programs[0].plan
        let table: [[Int]] = [
            [25, 25, 25], [30, 30, 30], [35, 35, 25], [35, 38, 28], [40, 40, 34], [40, 42, 31],
            [30, 25, 25], [40, 40, 31], [45, 42, 38], [45, 45, 38], [45, 45, 38], [30, 40, 30],
        ]
        let sums = [75, 90, 95, 101, 114, 113, 80, 111, 125, 128, 128, 100]
        let workouts = try ["FULL BODY A", "FULL BODY B", "FULL BODY C"].map { try workout($0, in: result) }
        for week in 1...12 {
            let minutes = workouts.map { w -> Int in
                let session = w.content.resolved(PlanSelection(stage: week), programWeek: week, plan: plan)
                XCTAssertEqual(session.plannedSeconds(part: .cardio) % 60, 0)
                return session.plannedSeconds(part: .cardio) / 60
            }
            XCTAssertEqual(minutes, table[week - 1], "week \(week)")
            XCTAssertEqual(minutes.reduce(0, +), sums[week - 1], "week \(week)")
        }
        // 4 × 4 = 38 minutes: 8 + 4 × 4 hard + 3 × 3 recovery only between + 5 – never 41.
        let c = workouts[2].content.resolved(PlanSelection(stage: 9), programWeek: 9, plan: plan)
        let steps = c.phaseSteps(in: .cardio)
        XCTAssertEqual(steps.map(\.kind), [.warmUp, .hard, .activeRecovery, .hard, .activeRecovery, .hard, .activeRecovery, .hard, .coolDown])
        XCTAssertEqual(steps.map(\.seconds), [480, 240, 180, 240, 180, 240, 180, 240, 300])
        XCTAssertEqual(c.plannedSeconds(part: .cardio), 2280)
        // The interval group written without recovery_placement rests between rounds too.
        let week3 = workouts[2].content.resolved(PlanSelection(stage: 3), programWeek: 3, plan: plan)
        let group = try XCTUnwrap(week3.blocks.first { $0.style == .interval })
        XCTAssertEqual(group.roundRest, .betweenRounds)
        XCTAssertEqual(group.restAfterRoundSeconds, 0)
        XCTAssertEqual(group.items.map { $0.sets.count }, [3, 2])
        XCTAssertTrue(group.items.allSatisfy { $0.restSeconds == 0 })
    }

    /// A4: deload and test weeks use their own, reduced prescriptions.
    func testDeloadAndTestWeeks() throws {
        let result = try twelveWeeks()
        let plan = try XCTUnwrap(result.programs[0].plan)
        let workouts = try ["FULL BODY A", "FULL BODY B", "FULL BODY C"].map { try workout($0, in: result) }
        let main: Set<String> = ["Hack Squat", "Dumbbell Bench Press", "Seated Cable Row", "Romanian Deadlift", "Lat Pulldown",
                                 "Split Squat", "Chest Press"]
        for w in workouts {
            let deload = w.content.resolved(PlanSelection(stage: 7), programWeek: 7, plan: plan)
            XCTAssertEqual(deload.origin?.weekKind, .deload)
            for item in deload.exerciseItems where item.name != "Bike" {
                let working = item.sets.filter { $0.kind == .working }
                if main.contains(item.name) {
                    XCTAssertEqual(working.count, 2, item.name)
                    XCTAssertEqual(Set(working.map(\.targetReps)), ["8"], item.name)
                    XCTAssertEqual(Set(working.map(\.targetRIR)), ["4"], item.name)
                } else {
                    XCTAssertEqual(working.count, 1, item.name)
                }
            }
            // Cardio in the deload week is easy only.
            XCTAssertTrue(deload.phaseSteps(in: .cardio).allSatisfy { [.warmUp, .zone2, .coolDown].contains($0.kind) })

            let test = w.content.resolved(PlanSelection(stage: 12), programWeek: 12, plan: plan)
            XCTAssertEqual(test.origin?.weekKind, .test)
            for item in test.exerciseItems where item.name != "Bike" {
                let expected = item.name == "Pull-up" ? 3 : (main.contains(item.name) ? 2 : 1)
                XCTAssertEqual(item.sets.filter { $0.kind == .working }.count, expected, item.name)
            }
            for week in [1, 7, 9, 12] {
                let session = w.content.resolved(PlanSelection(stage: week), programWeek: week, plan: plan)
                // RIR never becomes RPE.
                XCTAssertTrue(session.allItems.flatMap(\.sets).allSatisfy { $0.targetRPE == nil }, "week \(week)")
                // The zone table is written into the session's phases.
                for item in session.allItems {
                    guard let phase = item.phase else { continue }
                    XCTAssertEqual(phase.rpe, plan.guide(for: phase.kind)?.rpe, "\(w.name) week \(week) \(phase.kind)")
                }
            }
        }
        // Week 1: the pull-up baseline (3 sets) and the reduced main lifts; RDL at RIR 2–3 in normal weeks.
        let c1 = workouts[2].content.resolved(PlanSelection(stage: 1), programWeek: 1, plan: plan)
        XCTAssertEqual(c1.exerciseItems.first { $0.name == "Pull-up" }?.sets.count, 3)
        XCTAssertEqual(c1.exerciseItems.first { $0.name == "Split Squat" }?.sets.map(\.targetRIR), ["3-4", "3-4"])
        let b5 = workouts[1].content.resolved(PlanSelection(stage: 5), programWeek: 5, plan: plan)
        XCTAssertEqual(Set(b5.exerciseItems.first { $0.name == "Romanian Deadlift" }?.sets.map(\.targetRIR) ?? []), ["2-3"])
        XCTAssertEqual(plan.excludedFromProgression, [7, 12])
    }

    // MARK: - A7 re-import

    /// What the store would hold after applying `plan` (ids for new programs and templates).
    private func applied(_ plan: ImportPlan, _ result: CSVImportResult, onto existing: [ExistingProgram]) -> [ExistingProgram] {
        var programs = existing
        for action in plan.programs {
            let imported = result.programs[action.importedIndex]
            var program: ExistingProgram
            if let id = action.target.updatedID, let index = programs.firstIndex(where: { $0.id == id }) {
                program = programs.remove(at: index)
            } else {
                guard case .create(let name) = action.target else { continue }
                program = ExistingProgram(id: UUID(), name: name)
            }
            program.notes = imported.notes
            var programPlan = action.plan ?? program.plan
            for template in action.templates {
                let workout = imported.workouts[template.importedIndex]
                let id = template.target.updatedID ?? UUID()
                program.templates.removeAll { $0.id == id }
                program.templates.append(ExistingTemplate(id: id, name: workout.name, content: template.content))
                if let key = template.key { programPlan?.templateKeys[key] = id }
            }
            program.plan = programPlan
            programs.append(program)
        }
        return programs
    }

    func testReimportCreatesNoDuplicates() throws {
        let result = try twelveWeeks()
        let first = ImportPlanner.plan(result, existing: [], sessions: [])
        XCTAssertTrue(first.canApply)
        XCTAssertEqual(first.programs.map(\.target), [.create("Twelve Week Block")])
        var store = applied(first, result, onto: [])
        let programID = store[0].id
        let ids = Dictionary(uniqueKeysWithValues: store[0].templates.map { ($0.name, $0.id) })
        XCTAssertEqual(store[0].plan?.templateKeys, ["A": ids["FULL BODY A"]!, "B": ids["FULL BODY B"]!, "C": ids["FULL BODY C"]!])

        // The same file again: every program and template is updated in place, nothing is created.
        let again = ImportPlanner.plan(result, existing: store, sessions: [])
        XCTAssertTrue(again.canApply)
        XCTAssertEqual(again.programs.map(\.target), [.update(programID, matchedBy: .key)])
        XCTAssertEqual(again.programs[0].templates.map(\.target), ["FULL BODY A", "FULL BODY B", "FULL BODY C"].map {
            .update(ids[$0]!, matchedBy: .key)
        })
        XCTAssertFalse(again.needsConfirmation, "nothing changes")
        XCTAssertEqual(again.programs[0].kept, [])

        // Renamed in the app and loads typed in: still the same template, the loads stay.
        var a = try XCTUnwrap(store[0].templates.first { $0.name == "FULL BODY A" })
        a.name = "Legs and Push"
        var content = try XCTUnwrap(a.content)
        let squat = try XCTUnwrap(content.blocks.firstIndex { $0.items.first?.name == "Hack Squat" })
        content.blocks[squat].items[0].sets[0].targetWeight = 60
        var plan = try XCTUnwrap(content.plan)
        let w9 = try XCTUnwrap(plan.variants.firstIndex { $0.id == "w8-11" })
        for s in plan.variants[w9].blocks[0].items[0].sets.indices { plan.variants[w9].blocks[0].items[0].sets[s].targetWeight = 70 }
        content.plan = plan
        a.content = content
        store[0].templates = store[0].templates.map { $0.id == a.id ? a : $0 }
        let renamed = ImportPlanner.plan(result, existing: store, sessions: [])
        let actionA = try XCTUnwrap(renamed.programs[0].templates.first { $0.target.updatedID == a.id })
        XCTAssertEqual(actionA.target, .update(a.id, matchedBy: .key))
        XCTAssertEqual(actionA.renamedFrom, "Legs and Push")
        XCTAssertEqual(actionA.keptLoads, 4)
        XCTAssertEqual(actionA.content.blocks[squat].items[0].sets[0].targetWeight, 60)
        XCTAssertEqual(actionA.content.plan?.variants.first { $0.id == "w8-11" }?.blocks[0].items[0].sets.map(\.targetWeight), [70, 70, 70])
        XCTAssertFalse(actionA.changesContent, "kept loads are no change")
        XCTAssertTrue(renamed.needsConfirmation, "a rename is said")

        // Untouched planned sessions of a changed template are made again; touched ones are not.
        var oldB = try XCTUnwrap(store[0].templates.first { $0.name == "FULL BODY B" })
        var bContent = try XCTUnwrap(oldB.content)
        bContent.blocks.removeLast()
        oldB.content = bContent
        store[0].templates = store[0].templates.map { $0.id == oldB.id ? oldB : $0 }
        let untouched = bContent.resolved(PlanSelection(stage: 2), programWeek: 2, plan: store[0].plan)
        var ticked = untouched
        _ = ticked.toggleSet(id: ticked.blocks[0].items[0].sets[0].id)
        let sessions = [
            ExistingPlannedSession(id: UUID(), templateID: oldB.id, isUntouched: untouched.isUntouchedPlan),
            ExistingPlannedSession(id: UUID(), templateID: oldB.id, isUntouched: ticked.isUntouchedPlan),
            ExistingPlannedSession(id: UUID(), templateID: ids["FULL BODY C"]!, isUntouched: true),
        ]
        let changed = ImportPlanner.plan(result, existing: store, sessions: sessions)
        XCTAssertEqual(changed.programs[0].refreshSessions, [sessions[0].id])
        XCTAssertTrue(changed.programs[0].templates.first { $0.target.updatedID == oldB.id }?.changesContent ?? false)
        let newB = try XCTUnwrap(changed.programs[0].templates.first { $0.target.updatedID == oldB.id }?.content)
        let refreshed = try XCTUnwrap(PlanResolution.refreshed(session: untouched, template: newB, programWeek: 2, plan: store[0].plan,
                                                                prefill: { _ in nil }))
        XCTAssertEqual(refreshed.prescriptionSignature(), newB.resolved(PlanSelection(stage: 2), programWeek: 2, plan: store[0].plan).prescriptionSignature())
        XCTAssertNil(PlanResolution.refreshed(session: ticked, template: newB, programWeek: 2, plan: store[0].plan, prefill: { _ in nil }))

        // A key that now points into another program is an error, not a silent copy.
        var other = ExistingProgram(id: UUID(), name: "Other")
        let c = try XCTUnwrap(store[0].templates.first { $0.name == "FULL BODY C" })
        other.templates = [c]
        store[0].templates.removeAll { $0.id == c.id }
        let moved = ImportPlanner.plan(result, existing: store + [other], sessions: [])
        XCTAssertFalse(moved.canApply)
        XCTAssertTrue(moved.errors.contains { $0.message.contains("“C”") && $0.message.contains("“Other”") }, "\(moved.errors)")
    }

    func testAmbiguousNamesAreErrors() throws {
        let result = try ProgramCSV.parse("""
        program,workout,exercise,sets,reps
        Home,DAY A,Squat,3,10
        """)
        let one = ExistingProgram(id: UUID(), name: "Home")
        let two = ExistingProgram(id: UUID(), name: "home")
        let programs = ImportPlanner.plan(result, existing: [one, two], sessions: [])
        XCTAssertEqual(programs.errors.map(\.message), ["2 programs are named “Home” – choose one"])
        XCTAssertFalse(programs.canApply)
        // Choosing one (or a new program) settles it.
        XCTAssertTrue(ImportPlanner.plan(result, existing: [one, two], sessions: [], destinations: [0: .into(two.id)]).canApply)
        let copy = ImportPlanner.plan(result, existing: [one, two], sessions: [], destinations: [0: .newProgram])
        XCTAssertEqual(copy.programs[0].target, .create("Home (2)"))

        let doubled = ExistingProgram(id: UUID(), name: "Home", templates: [
            ExistingTemplate(id: UUID(), name: "DAY A", content: WorkoutContent()),
            ExistingTemplate(id: UUID(), name: "Day A", content: WorkoutContent()),
        ])
        let workouts = ImportPlanner.plan(result, existing: [doubled], sessions: [])
        XCTAssertEqual(workouts.errors.map(\.message), ["2 workouts are named “DAY A” in “Home” – add workout_key or rename one"])
        // An archived program is updated and stays archived.
        var archived = ExistingProgram(id: UUID(), name: "Home", isArchived: true)
        archived.notes = "Mine"
        let update = ImportPlanner.plan(result, existing: [archived], sessions: [])
        XCTAssertTrue(update.programs[0].staysArchived)
        XCTAssertEqual(update.programs[0].kept, [])
    }

    /// A program George exported without a plan (keys are its ids) comes back as the same program,
    /// matched by id, and stays plain: no plan, so its sessions stay v7-style.
    func testPlainProgramStaysPlainThroughExportAndImport() throws {
        let sample = try ProgramCSV.parse(try Self.text(Self.repoFile("samples/gym-strength-block.csv"))).programs[0]
        let programID = UUID()
        let templates = sample.workouts.map { ExistingTemplate(id: UUID(), name: $0.name, content: $0.content) }
        let existing = ExistingProgram(id: programID, name: "Renamed in the app", notes: sample.notes, templates: templates)
        let csv = ProgramCSV.export(ProgramCSV.ExportProgram(
            name: existing.name, notes: sample.notes, key: programID.uuidString,
            workouts: zip(sample.workouts, templates).map { workout, template in
                ProgramCSV.ExportWorkout(name: workout.name, subtitle: workout.subtitle, kind: workout.kind, order: workout.order,
                                         scheduleDays: workout.scheduleDays, notes: workout.notes, tags: workout.tags,
                                         content: workout.content, key: template.id.uuidString)
            }))
        let result = try ProgramCSV.parse(csv)
        XCTAssertTrue(result.isV2)
        XCTAssertEqual(result.warnings, [])
        XCTAssertNil(result.programs[0].plan)
        XCTAssertTrue(result.programs[0].workouts.allSatisfy { $0.content.requiredVersion == 2 })
        let plan = ImportPlanner.plan(result, existing: [existing], sessions: [])
        XCTAssertEqual(plan.programs[0].target, .update(programID, matchedBy: .id))
        XCTAssertEqual(plan.programs[0].templates.map(\.target), templates.map { .update($0.id, matchedBy: .id) })
        XCTAssertNil(plan.programs[0].plan)
        XCTAssertTrue(plan.programs[0].templates.allSatisfy { !$0.changesContent && $0.key == nil })
        XCTAssertFalse(plan.needsConfirmation)
        XCTAssertEqual(plan.programs[0].notes, .unchanged)

        // The same file into another program (as a v7 import "into" one could): the exported ids of the
        // original's workouts make copies there – an update by name where one is named the same.
        let upper = ExistingTemplate(id: UUID(), name: templates[0].name, content: templates[0].content)
        let other = ExistingProgram(id: UUID(), name: "Other", templates: [upper])
        let copy = ImportPlanner.plan(result, existing: [existing, other], sessions: [], destinations: [0: .into(other.id)])
        XCTAssertEqual(copy.errors, [])
        XCTAssertEqual(copy.programs[0].templates.map(\.target),
                       [ImportPlan.Target.update(upper.id, matchedBy: .name)] + sample.workouts.dropFirst().map { ImportPlan.Target.create($0.name) })
        // Found by itself, the program's ids must be its own: a workout moved to another program is an error.
        let moved = ExistingProgram(id: programID, name: existing.name, templates: Array(templates.dropFirst()))
        let elsewhere = ExistingProgram(id: UUID(), name: "Elsewhere", templates: [templates[0]])
        XCTAssertFalse(ImportPlanner.plan(result, existing: [moved, elsewhere], sessions: []).canApply)
    }

    /// Own workout keys (not exported ids) without program values: the program keeps a plan with only
    /// those keys, for the next import – and its workouts still make plain sessions (no origin, format
    /// 2, editable on v7), as without a plan.
    func testAKeysOnlyPlanKeepsSessionsPlain() throws {
        let csv = """
        # George program CSV v2
        program,workout,workout_key,exercise,sets,reps
        Plain Block,UPPER,upper,Bench Press,3,8
        Plain Block,LOWER,lower,Squat,3,8
        """
        let result = try ProgramCSV.parse(csv)
        XCTAssertEqual(result.errors, [])
        XCTAssertNil(result.programs[0].plan)
        let plan = ImportPlanner.plan(result, existing: [], sessions: [])
        XCTAssertTrue(plan.canApply)
        let store = applied(plan, result, onto: [])
        let keysOnly = try XCTUnwrap(store[0].plan, "the keys are kept for a re-import")
        XCTAssertEqual(Set(keysOnly.templateKeys.keys), ["upper", "lower"])
        XCTAssertFalse(keysOnly.shapesSessions)
        for template in store[0].templates {
            let content = try XCTUnwrap(template.content)
            XCTAssertFalse(content.hasPlan)
            let session = content.resolved(PlanSelection(), programWeek: nil, plan: keysOnly)
            XCTAssertNil(session.origin, template.name)
            XCTAssertEqual(session.requiredVersion, 2, template.name)
            XCTAssertEqual(session.blocks.flatMap(\.items).map(\.name), content.blocks.flatMap(\.items).map(\.name))
            // Anything a session is resolved with makes it a plan session again.
            for shaping in [ProgramPlan(start: "2027-03-01"), ProgramPlan(weekCount: 4),
                            ProgramPlan(specialWeeks: [PlanWeek(week: 3, kind: .deload)]),
                            ProgramPlan(zones: [ZoneGuide(kind: .zone2, zone: "Z2")])] {
                XCTAssertTrue(shaping.shapesSessions)
                XCTAssertNotNil(content.resolved(PlanSelection(), programWeek: nil, plan: shaping).origin)
            }
        }
    }

    /// A single workout shared as CSV (no program values, no zone rows) and imported again updates
    /// that workout and leaves the program's calendar and intensity guide alone.
    func testASharedWorkoutKeepsTheProgramCalendar() throws {
        let result = try twelveWeeks()
        let first = ImportPlanner.plan(result, existing: [], sessions: [])
        let store = applied(first, result, onto: [])
        let program = store[0]
        let a = try XCTUnwrap(program.templates.first { $0.name == "FULL BODY A" })
        let content = try XCTUnwrap(a.content).applyingZoneGuides(program.plan?.zones ?? [])
        let shared = ProgramCSV.export(ProgramCSV.ExportProgram(name: program.name, workouts: [
            ProgramCSV.ExportWorkout(name: a.name, subtitle: "", kind: .gym, order: 1, scheduleDays: [2], notes: "", content: content, key: "A"),
        ]))
        let back = try ProgramCSV.parse(shared)
        XCTAssertEqual(back.errors, [])
        XCTAssertEqual(back.warnings, [])
        XCTAssertNil(back.programs[0].plan, "no program values, no zone rows")
        let plan = ImportPlanner.plan(back, existing: store, sessions: [])
        XCTAssertEqual(plan.programs[0].templates.map(\.target), [.update(a.id, matchedBy: .key)])
        XCTAssertEqual(plan.programs[0].plan, program.plan, "the calendar, the guide and the keys stay")
        XCTAssertEqual(plan.programs[0].kept, ["FULL BODY B", "FULL BODY C"])
        // Each phase carries its guide instead of a zone row.
        let phase = try XCTUnwrap(back.programs[0].workouts[0].content.allItems.first { $0.phase?.kind == .zone2 }?.phase)
        XCTAssertEqual(phase.rpe, IntensityRange(low: 3, high: 4))
        XCTAssertEqual(phase.zone, "Z2")
    }

    /// A plan too long for one answer comes as one block per workout, each with the same head (marker,
    /// header, program row, plan rows, zone rows). Imported one after another they fill one program:
    /// the next block finds it by program_key, adds its workout and keeps the ones before; the calendar,
    /// the intensity guide and every workout key stay. Importing a block again updates only its workout.
    func testABlockPerWorkoutFillsOneProgram() throws {
        let lines = try Self.text(Self.repoFile("samples/strength-cardio-weeks.csv"))
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let startA = try XCTUnwrap(lines.firstIndex { $0.contains(",FULL BODY A,") })
        let startC = try XCTUnwrap(lines.firstIndex { $0.contains(",FULL BODY C,") })
        let head = lines[..<startA]
        let whole = try ProgramCSV.parse(lines.joined(separator: "\n"))
        let blockA = try ProgramCSV.parse((head + lines[startA..<startC]).joined(separator: "\n"))
        let blockC = try ProgramCSV.parse((head + lines[startC...]).joined(separator: "\n"))
        for block in [blockA, blockC] {
            XCTAssertEqual(block.errors, [])
            XCTAssertEqual(block.warnings, [])
        }

        let first = ImportPlanner.plan(blockA, existing: [], sessions: [])
        XCTAssertEqual(first.programs.map(\.target), [.create("Sample Block")])
        var store = applied(first, blockA, onto: [])
        let programID = store[0].id
        let a = try XCTUnwrap(store[0].templates.first)

        let second = ImportPlanner.plan(blockC, existing: store, sessions: [])
        XCTAssertTrue(second.canApply)
        XCTAssertEqual(second.programs.map(\.target), [.update(programID, matchedBy: .key)])
        XCTAssertEqual(second.programs[0].templates.map(\.target), [.create("FULL BODY C")])
        XCTAssertEqual(second.programs[0].kept, ["FULL BODY A"])
        XCTAssertFalse(second.needsConfirmation, "adding a workout changes none")
        XCTAssertEqual(second.programs[0].plan, store[0].plan, "same head: the calendar, the guide and A's key stay")
        store = applied(second, blockC, onto: store)

        XCTAssertEqual(store.map(\.id), [programID])
        let program = store[0]
        XCTAssertEqual(program.templates.map(\.name), ["FULL BODY A", "FULL BODY C"])
        XCTAssertEqual(program.templates[0].id, a.id)
        XCTAssertEqual(program.templates[0].content, a.content, "A is kept as it was")
        let c = program.templates[1]
        XCTAssertEqual(program.plan?.templateKeys, ["A": a.id, "C": c.id])
        var calendar = try XCTUnwrap(program.plan)
        calendar.templateKeys = [:]
        XCTAssertEqual(calendar, whole.programs[0].plan, "the same plan as one file")
        for template in program.templates {
            let workout = try XCTUnwrap(whole.programs[0].workouts.first { $0.name == template.name })
            XCTAssertTrue(try XCTUnwrap(template.content).sameForImport(as: workout.content), template.name)
        }

        // A corrected block later updates its workout by key and leaves the other alone.
        let again = ImportPlanner.plan(blockA, existing: store, sessions: [])
        XCTAssertEqual(again.programs.map(\.target), [.update(programID, matchedBy: .key)])
        XCTAssertEqual(again.programs[0].templates.map(\.target), [.update(a.id, matchedBy: .key)])
        XCTAssertEqual(again.programs[0].kept, ["FULL BODY C"])
        XCTAssertFalse(again.needsConfirmation)
        XCTAssertEqual(again.programs[0].plan, program.plan)
    }

    func testANewProgramCopyLeavesTheKeyToTheOriginal() throws {
        let result = try twelveWeeks()
        let original = ExistingProgram(id: UUID(), name: "Twelve Week Block", plan: ProgramPlan(key: "twelve-weeks"))
        let copy = ImportPlanner.plan(result, existing: [original], sessions: [], destinations: [0: .newProgram])
        XCTAssertEqual(copy.programs[0].target, .create("Twelve Week Block (2)"))
        XCTAssertNil(copy.programs[0].plan?.key)
        XCTAssertEqual(copy.programs[0].plan?.weekCount, 12)
        let into = ImportPlanner.plan(result, existing: [original], sessions: [])
        XCTAssertEqual(into.programs[0].target, .update(original.id, matchedBy: .key))
        XCTAssertEqual(into.programs[0].plan?.key, "twelve-weeks")
        // Into another program chosen in the preview: it keeps its own key (none stays none), so the
        // next import still finds the original by key instead of two programs with one key.
        let other = ExistingProgram(id: UUID(), name: "Other", plan: ProgramPlan(key: "other"))
        let plain = ExistingProgram(id: UUID(), name: "Plain")
        let chosen = ImportPlanner.plan(result, existing: [original, other, plain], sessions: [], destinations: [0: .into(other.id)])
        XCTAssertEqual(chosen.programs[0].target, .update(other.id, matchedBy: .chosen))
        XCTAssertEqual(chosen.programs[0].plan?.key, "other")
        let intoPlain = ImportPlanner.plan(result, existing: [original, other, plain], sessions: [], destinations: [0: .into(plain.id)])
        XCTAssertNil(intoPlain.programs[0].plan?.key)
        XCTAssertEqual(intoPlain.programs[0].plan?.weekCount, 12)
        // Nobody else has the key: the chosen program takes it.
        XCTAssertEqual(ImportPlanner.plan(result, existing: [plain], sessions: [], destinations: [0: .into(plain.id)]).programs[0].plan?.key,
                       "twelve-weeks")
    }

    // MARK: - Export

    private func export(_ program: ImportedProgram) -> String {
        ProgramCSV.export(ProgramCSV.ExportProgram(
            name: program.name, notes: program.notes, color: program.colorHex, key: program.key, plan: program.plan,
            workouts: program.workouts.map {
                ProgramCSV.ExportWorkout(name: $0.name, subtitle: $0.subtitle, kind: $0.kind, order: $0.order, scheduleDays: $0.scheduleDays,
                                         notes: $0.notes, tags: $0.tags, content: $0.content, key: $0.key ?? "")
            }))
    }

    func testExportRoundTripOfPlans() throws {
        for source in [try twelveWeeks(), try ProgramCSV.parse(try Self.text(Self.repoFile("samples/strength-cardio-weeks.csv")))] {
            let program = source.programs[0]
            let csv = export(program)
            XCTAssertTrue(csv.hasPrefix("# George program CSV v2\n" + ProgramCSV.exportHeader.joined(separator: ",") + "\n"))
            let back = try ProgramCSV.parse(csv)
            XCTAssertEqual(back.errors, [], program.name)
            XCTAssertEqual(back.warnings, [], program.name)
            XCTAssertEqual(back.ignoredColumns, [])
            let again = back.programs[0]
            XCTAssertEqual(again.key, program.key)
            XCTAssertEqual(again.plan, program.plan)
            XCTAssertEqual(again.workouts.map(\.key), program.workouts.map(\.key))
            for (a, b) in zip(program.workouts, again.workouts) {
                XCTAssertEqual(a.name, b.name)
                XCTAssertEqual(a.scheduleDays, b.scheduleDays)
                XCTAssertTrue(b.content.sameForImport(as: a.content), a.name)
                XCTAssertEqual(b.content.plan?.variants.map(\.id), a.content.plan?.variants.map(\.id))
            }
            // A re-export is the same text.
            XCTAssertEqual(export(again), csv)
        }
    }

    func testLogExportTellsPartsAndPhasesApart() throws {
        let result = try twelveWeeks()
        let c = try workout("FULL BODY C", in: result)
        var session = c.content.resolved(PlanSelection(stage: 9), programWeek: 9, plan: result.programs[0].plan)
        let steps = session.phaseSteps(in: .cardio)
        _ = session.toggleSet(id: steps[0].setID)
        session.stopSet(id: steps[1].setID, elapsedSeconds: 100, at: Date())
        session.skipSet(id: steps[2].setID, at: Date())
        let log = ProgramCSV.LogSession(date: Date(), title: "C", program: "Block", kind: .gym, durationSeconds: 60, status: "partial",
                                        content: session)
        let rows = CSVReader.parse(ProgramCSV.exportLog([log])).map(\.fields)
        let header = rows[0]
        XCTAssertEqual(Array(header.suffix(5)), ["part", "phase", "outcome", "rir", "stage_week"])
        func column(_ name: String) -> [String] { rows.dropFirst().map { $0[header.firstIndex(of: name)!] } }
        let phases = column("phase").filter { !$0.isEmpty }
        XCTAssertEqual(phases.first, "warm_up")
        XCTAssertEqual(Array(column("outcome").filter { !$0.isEmpty }.prefix(3)), ["done", "stopped", "skipped"])
        XCTAssertTrue(column("stage_week").allSatisfy { $0 == "9" })
        XCTAssertEqual(Set(column("part")), ["strength", "cardio"])
        XCTAssertTrue(rows.dropFirst().allSatisfy { $0.count == header.count })
    }

    // MARK: - Detection and validation

    func testV2Detection() throws {
        // The comment line, also below other comments and with more words after it.
        let marked = try ProgramCSV.parse("# exported\n# George Program CSV v2 – sample\nworkout,exercise,week\nA,Squat,2\n")
        XCTAssertTrue(marked.isV2)
        XCTAssertEqual(marked.ignoredColumns, [])
        // An unambiguous column.
        XCTAssertTrue(try ProgramCSV.parse("workout,exercise,training_part\nA,Squat,strength\n").isV2)
        XCTAssertTrue(try ProgramCSV.parse("workout,exercise,cardio_phase,duration\nA,Bike,easy,5 min\n").isV2)
        // Generic names alone keep a file v1: the cells are ignored and the columns listed.
        let generic = try ProgramCSV.parse("workout,exercise,sets,week,rir,role,zone\nA,Squat,3,2,2,main,Z2\n")
        XCTAssertFalse(generic.isV2)
        XCTAssertEqual(generic.ignoredColumns, ["week", "rir", "role", "zone"])
        XCTAssertNil(generic.programs[0].workouts[0].content.plan)
        XCTAssertNil(generic.programs[0].workouts[0].content.allItems[0].sets[0].targetRIR)
        // Not a marker: another version, or the line below the header.
        XCTAssertFalse(try ProgramCSV.parse("# George program CSV v20\nworkout,exercise,week\nA,Squat,2\n").isV2)
        XCTAssertFalse(try ProgramCSV.parse("workout,exercise,week\n# George program CSV v2\nA,Squat,2\n").isV2)
        // Unknown columns are listed in v2 too.
        XCTAssertEqual(try ProgramCSV.parse("# George program CSV v2\nworkout,exercise,colour_code\nA,Squat,red\n").ignoredColumns, ["colour_code"])
    }

    func testValidationErrorsNameTheirLine() throws {
        let csv = """
        # George program CSV v2
        program,program_start,program_weeks,program_end,workout,workout_key,week,week_kind,training_part,role,cardio_phase,exercise,sets,reps,rir,duration,mode,recovery_placement,group,group_style,rounds,notes,variant_title
        P,2027-02-30,60,,,,,,,,,,,,,,,,,,,,
        P,2027-03-01,4,2027-03-10,,,,,,,,,,,,,,,,,,,
        P,2027-03-08,,,,,,,,,,,,,,,,,,,,,
        ,,,,,,9,deload,,,,,,,,,,,,,,,
        ,,,,,,3-4,deload,,,,,,,,,,,,,,,
        ,,,,,,5,holiday,,,,,,,,,,,,,,,
        ,,,,A,a,,,strength,,,Squat,3,8,,,,,,,,,
        ,,,,A,b,,,strength,,,Row,3,8,,,,,,,,,
        ,,,,B,a,,,strength,,,Press,3,8,,,,,,,,,
        ,,,,A,,1-2,,strength,,,Squat,3,8,two,,,,,,,,
        ,,,,A,,1/3,,cardio,,intervall,Bike,,,,5 min,,,,,,,
        ,,,,A,,1/3,,cardio,,hard,Bike,,,,,,,,,,,
        ,,,,A,,1/3,,cardio,,hard,Bike,,,,4 min,reps,,,,,,
        ,,,,A,,1/3,,sport,,,Bike,,,,,,,,,,,
        ,,,,A,,1/3,,cardio,lead,,Bike,,,,,,,,,,,
        ,,,,A,,1/3,,cardio,,easy,Bike,,,,5 min,,later,,,,,
        ,,,,A,,x,,cardio,,easy,Bike,,,,5 min,,,,,,,
        ,,,,A,,3,,cardio,,easy,Bike,,,,5 min,,,,,,,
        ,,,,A,,1/3,,cardio,,easy,Bike,,,,5 min,,,,,,,
        ,,,,A,,8,,,,,,,,,,,,,,,Note,
        ,,,,C,,,,,,,Lunge,3,8,,,,,,,,,
        ,,,,C,,,,strength,,,Curl,3,8,,,,,,,,,
        ,,,,A,,,,strength,,,Dip,3,8,,,,,,,,,,extra
        """
        let result = try ProgramCSV.parse(csv)
        let expected = [
            CSVWarning(line: 3, message: "program_start “2027-02-30” is not a date – write 2027-03-01 or 01.03.2027"),
            CSVWarning(line: 3, message: "program_weeks “60” – write a number of weeks from 1 to 52"),
            CSVWarning(line: 5, message: "program_start is 2027-03-01 on line 4 and 2027-03-08 on line 5"),
            CSVWarning(line: 7, message: "A plan row (week_kind, week_label) needs one week, e.g. 7"),
            CSVWarning(line: 8, message: "week_kind “holiday” – use normal, deload or test"),
            CSVWarning(line: 10, message: "A has two workout keys: “a” on line 9 and “b” on line 10"),
            CSVWarning(line: 11, message: "workout_key “a” is on A (line 9) and on B (line 11)"),
            CSVWarning(line: 12, message: "rir “two” – write a number from 0 to 10 or a range like 2-3"),
            CSVWarning(line: 13, message: "cardio_phase “intervall” – use warm_up, easy, zone2, tempo, hard, active_recovery or cool_down"),
            CSVWarning(line: 14, message: "Bike (hard) needs a duration, e.g. 4 min"),
            CSVWarning(line: 15, message: "Bike (hard) has mode “reps” – a cardio phase is timed: leave mode empty"),
            CSVWarning(line: 16, message: "training_part “sport” – use strength or cardio"),
            CSVWarning(line: 17, message: "role “lead” – use warm_up, main or cool_down"),
            CSVWarning(line: 18, message: "recovery_placement “later” – use after_each_round or between_rounds"),
            CSVWarning(line: 19, message: "week “x” – write 3, 3-6, 1/3 or 2-6/8-11"),
            CSVWarning(line: 25, message: "24 cells, the header has 23 – a comma inside a cell needs quotes"),
            CSVWarning(line: 4, message: "program_end 2027-03-10 is before the end of week 4 (2027-03-28)"),
            CSVWarning(line: 6, message: "week 9 is outside 1–4 (program_weeks)"),
            CSVWarning(line: 22, message: "week 8 is outside 1–4 (program_weeks)"),
            CSVWarning(line: 22, message: "A has no rows for week 8 – a week note needs the week (and variant) of its rows"),
            CSVWarning(line: 21, message: "Week 3 of A cardio is in two week groups: lines 20 and 21"),
            CSVWarning(line: 24, message: "C mixes rows with and without training_part (line 23 has none) – give every row of it a part"),
        ]
        XCTAssertEqual(result.errors, expected, result.errors.map(\.text).joined(separator: "\n"))
        XCTAssertEqual(Set(result.errors.map(\.text)).count, result.errors.count, "each problem once")
    }

    func testVariantIdsAndAlternativeGroups() throws {
        let csv = """
        # George program CSV v2
        workout,week,variant,variant_title,training_part,cardio_phase,exercise,duration,sets,reps
        A,,,,cardio,easy,Bike,20 min,,
        A,,Short Version,,cardio,easy,Bike,10 min,,
        A,,w1,,cardio,easy,Bike,10 min,,
        A,,short,Short,cardio,easy,Bike,10 min,,
        A,1,short,,cardio,easy,Bike,12 min,,
        A,2,easy,,cardio,easy,Bike,12 min,,
        A,2-3,easy,,cardio,easy,Bike,15 min,,
        A,,quick,,strength,,Squat,,2,8
        A,,quick,Quick,,,,,,
        """
        let result = try ProgramCSV.parse(csv)
        XCTAssertEqual(result.errors.map(\.text), [
            "Line 4: variant “Short Version” – use up to 32 letters, digits, - or _ (e.g. short)",
            "Line 5: variant “w1” looks like a week (w3) – use a name such as short or easy",
            "Line 7: The alternative “short” of A cardio has rows for every week (line 6) and for some weeks (line 7) – give all of its rows a week, or none",
            "Line 9: Week 2 of A cardio is in two groups of the alternative “easy”: lines 8 and 9",
        ])
        // A note row for an alternative offered in every week: its title and note.
        let quick = try XCTUnwrap(result.programs[0].workouts[0].content.plan?.variants.first { $0.id == "quick" })
        XCTAssertEqual(quick.title, "Quick")
    }

    func testWarningsDoNotBlock() throws {
        let csv = """
        # George program CSV v2
        workout,week,training_part,cardio_phase,exercise,duration,rest,group,group_style,rounds,recovery_placement,rest_after_round,zone,sets
        A,1,cardio,warm_up,Bike,8,,,,,,,,
        A,1,cardio,hard,Bike,4 min,60,I,interval,4,after_each_round,,,
        A,1,cardio,active_recovery,Bike,3 min,,I,,,,,,
        A,1,cardio,cool_down,Bike,5 min,,,,,,,,
        A,1,strength,,Squat,,abc,S,circuit,3,between_rounds,0,Z2,3
        """
        let result = try ProgramCSV.parse(csv)
        XCTAssertEqual(result.errors, [])
        XCTAssertEqual(result.warnings.map(\.text), [
            "Line 3: Warm-up is 8 seconds – write 8 min for minutes",
            "Line 4: Rest on a cardio phase is left out: phases run back to back – add an active_recovery phase",
            "Line 7: Couldn't read rest “abc” for Squat.",
            "Line 7: zone and hr_guide are read only on cardio_phase rows – left out for Squat",
            "Line 4: after_each_round puts an active recovery right before the cool-down – leave recovery_placement empty for recovery only between rounds",
            "Line 7: between_rounds changes nothing here: the group has no active_recovery phase and no rest_after_round",
        ])
        // Plan and zone values where they aren't read are said, not lost silently.
        let misplaced = try ProgramCSV.parse("""
        # George program CSV v2
        workout,week,week_kind,cardio_phase,exercise,sets
        A,7,deload,,,
        A,,,zone2,,
        A,,deload,,Squat,3
        ,3,,zone2,,
        """)
        XCTAssertEqual(misplaced.errors, [])
        XCTAssertEqual(misplaced.warnings.map(\.text), [
            "Line 3: week_kind and week_label are read only on plan rows (workout and exercise empty) – left out",
            "Line 4: cardio_phase without an exercise is a zone row only when workout and week are empty – left out",
            "Line 5: week_kind and week_label are read only on plan rows (workout and exercise empty) – left out",
            "Line 6: cardio_phase without an exercise is a zone row only when workout and week are empty – left out",
        ])
        XCTAssertNil(misplaced.programs[0].plan, "a phase with a week makes no zone row")
        // A phase on its own has no round to rest after either.
        let single = try ProgramCSV.parse("""
        # George program CSV v2
        workout,training_part,cardio_phase,exercise,duration,rest_after_round
        A,cardio,zone2,Bike,20 min,60
        """)
        XCTAssertEqual(single.warnings.map(\.text), ["Line 3: Rest on a cardio phase is left out: phases run back to back – add an active_recovery phase"])
        XCTAssertNil(single.programs[0].workouts[0].content.blocks[0].restAfterRoundSeconds)
        // Without program values the file may update a program that has a start; a new one has none.
        let missingStart = "Imported Program has weeks but no program_start – George can't show the current week; you choose the week before Start"
        XCTAssertEqual(ImportPlanner.plan(result, existing: [], sessions: []).warnings.last?.message, missingStart)
        let started = ExistingProgram(id: UUID(), name: "Imported Program", plan: ProgramPlan(start: "2027-01-04"))
        XCTAssertFalse(ImportPlanner.plan(result, existing: [started], sessions: []).warnings.contains { $0.message == missingStart })
        // after_each_round written: the recovery follows every round, the last one too.
        let content = result.programs[0].workouts[0].content
        let group = try XCTUnwrap(content.plan?.variants.first?.blocks.first { $0.style == .interval })
        XCTAssertEqual(group.roundRest, .afterEachRound)
        XCTAssertEqual(group.items.map { $0.sets.count }, [4, 4])
        XCTAssertEqual(group.items[0].restSeconds, 0)
    }

    /// Base rows of a part that week groups fill in every week are never used – a week group replaces
    /// the whole part, not single exercises. Said once per workout and part, with the base rows' lines;
    /// not said without program_weeks, when a week still uses the base, for the importer's own copy of
    /// the lowest week, or for a base that is the lowest week written out (as George exports it).
    func testBaseRowsNoWeekUsesAreSaid() throws {
        let head = """
        # George program CSV v2
        program,program_start,program_weeks,workout,week,training_part,role,exercise,set_type,sets,reps,duration
        Block,2027-03-01,3,FULL BODY A,,strength,warm_up,Bike,,,,5 min

        """
        let base = """
        ,,,,,strength,,Squat,warmup,1,5,
        ,,,,,strength,,Squat,,3,8,
        ,,,,,strength,,Bench Press,,3,8,

        """
        let everyWeek = """
        ,,,,1-2,strength,,Squat,,3,10,
        ,,,,3,strength,,Squat,,2,8,
        """
        let unused = try ProgramCSV.parse(head + base + everyWeek)
        XCTAssertEqual(unused.errors, [])
        XCTAssertEqual(unused.warnings.map(\.text), [
            "Line 4: Base strength rows (lines 4–6) of FULL BODY A are never used: every week has its own strength rows – a week group replaces the whole part",
        ])
        // The base still counts in week 3.
        let used = try ProgramCSV.parse(head + base + ",,,,1-2,strength,,Squat,,3,10,")
        XCTAssertEqual(used.warnings, [])
        // Without program_weeks nobody knows the last week.
        let open = try ProgramCSV.parse((head + base + everyWeek).replacingOccurrences(of: "2027-03-01,3,", with: "2027-03-01,,"))
        XCTAssertEqual(open.warnings, [])
        // No base rows: the importer copies week 1 into the base, which says nothing.
        let groupsOnly = try ProgramCSV.parse(head + everyWeek)
        XCTAssertEqual(groupsOnly.warnings, [])
        XCTAssertEqual(groupsOnly.programs[0].workouts[0].content.exerciseItems.map(\.name), ["Bike", "Squat"])
        // A base that is week 1 written out again loses nothing.
        let exported = try ProgramCSV.parse(head + ",,,,,strength,,Squat,,3,10,\n" + everyWeek)
        XCTAssertEqual(exported.warnings, [])
        // A workout without parts: the main rows.
        let plain = try ProgramCSV.parse("""
        # George program CSV v2
        program,program_start,program_weeks,workout,week,exercise,sets
        Block,2027-03-01,2,A,,Squat,3
        ,,,,1,Squat,2
        ,,,,2,Squat,4
        """)
        XCTAssertEqual(plain.warnings.map(\.text), [
            "Line 3: Base rows (line 3) of A are never used: every week has its own rows – a week group replaces all of them",
        ])
    }

    // MARK: - Time notation, weeks, dates

    func testLooseSecondsOldAndNew() {
        // Kept exactly.
        let kept: [(String, Int?)] = [
            ("30", 30), ("30s", 30), ("45 sec", 45), ("1:30", 90), ("1:02:05", 3725), ("2m", 120), ("2 min", 120),
            ("1h", 3600), ("1h30m", 5400), ("90''", 90), ("90\"", 90), ("4'", 240), ("2,5 min", 150), ("2.5 min", 150),
            ("1 hr", 3600), ("10 minutes", 600), ("4 min. 30 sec", 240),
            ("5-8 min", nil), ("4x4", nil), ("abc", nil), ("", nil),
        ]
        for (raw, seconds) in kept { XCTAssertEqual(LooseParse.seconds(raw), seconds, raw) }
        // New: German units, with or without a dot.
        let new: [(String, Int)] = [
            ("4 Min.", 240), ("4 min.", 240), ("30 Sek.", 30), ("30 Sekunden", 30), ("1 Sekunde", 1), ("20 Minuten", 1200),
            ("1 Minute", 60), ("1 Std.", 3600), ("2 Stunden", 7200), ("1 Stunde", 3600), ("4 Min. 30 Sek.", 270), ("30s.", 30),
        ]
        for (raw, seconds) in new { XCTAssertEqual(LooseParse.seconds(raw), seconds, raw) }
        XCTAssertNil(LooseParse.seconds("4 Wochen"))
        XCTAssertNil(LooseParse.seconds("5-8 Min."))
    }

    func testWeekSpecsAndDays() {
        XCTAssertEqual(LooseParse.weeks("3"), [3])
        XCTAssertEqual(LooseParse.weeks("3-6"), [3, 4, 5, 6])
        XCTAssertEqual(LooseParse.weeks("1/3"), [1, 3])
        XCTAssertEqual(LooseParse.weeks("2-6/8-11"), [2, 3, 4, 5, 6, 8, 9, 10, 11])
        XCTAssertEqual(LooseParse.weeks("1, 3; 5 | 7 9"), [1, 3, 5, 7, 9])
        XCTAssertEqual(LooseParse.weeks("3 – 4"), [3, 4])
        for bad in ["", "0", "6-3", "W3", "01.03.2027", "1-", "x"] { XCTAssertNil(LooseParse.weeks(bad), bad) }
        XCTAssertEqual(Format.weekSpec([1, 2, 4]), "1-2/4")
        XCTAssertEqual(Format.weekSpec([3]), "3")
        XCTAssertEqual(Format.weekSpec([9, 10, 11, 2, 3, 4, 5, 6]), "2-6/9-11")
        XCTAssertEqual(LooseParse.day("2027-03-01"), "2027-03-01")
        XCTAssertEqual(LooseParse.day("2027-3-1"), "2027-03-01")
        XCTAssertEqual(LooseParse.day("01.03.2027"), "2027-03-01")
        XCTAssertEqual(LooseParse.day("1.3.2027"), "2027-03-01")
        for bad in ["2027-02-30", "31.04.2027", "03/01/2027", "2027-13-01", "tomorrow"] { XCTAssertNil(LooseParse.day(bad), bad) }
    }

    // MARK: - The sample and the documented example

    /// The sample is written for March 2027; loaded, it starts in the week you load it (on its own
    /// weekday, a Monday), so it never reads "Plan ended" and never waits months. The file stays as it is.
    func testSampleStartsInTheWeekItIsLoaded() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Vienna"))
        func day(_ y: Int, _ m: Int, _ d: Int, hour: Int = 9) -> Date {
            calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
        }
        let sample = try ProgramCSV.parse(try Self.text(Self.repoFile("samples/strength-cardio-weeks.csv")))
        let plan = try XCTUnwrap(sample.programs[0].plan)
        XCTAssertEqual(plan.start, "2027-03-01")
        XCTAssertEqual(plan.end, "2027-03-29")
        for (now, start, end) in [
            (day(2026, 12, 2), "2026-11-30", "2026-12-28"),          // a Wednesday: back to its Monday
            (day(2026, 11, 30, hour: 0), "2026-11-30", "2026-12-28"), // the Monday itself, just after midnight
            (day(2026, 12, 6, hour: 23), "2026-11-30", "2026-12-28"), // Sunday night is still that week
            (day(2027, 3, 1), "2027-03-01", "2027-03-29"),           // the written week stays
            (day(2027, 10, 28), "2027-10-25", "2027-11-22"),         // after the written plan: moved forward
        ] {
            let moved = plan.movedToWeek(of: now, calendar: calendar)
            XCTAssertEqual(moved.start, start, "\(now)")
            XCTAssertEqual(moved.end, end, "\(now)")
            XCTAssertEqual(moved.position(on: now, calendar: calendar), .week(1), "\(now)")
            XCTAssertEqual(moved.weekCount, plan.weekCount)
            XCTAssertEqual(moved.specialWeeks, plan.specialWeeks)
            XCTAssertEqual(moved.zones, plan.zones)
            XCTAssertEqual(moved.key, plan.key)
        }
        XCTAssertEqual(ProgramPlan(key: "plain").movedToWeek(of: day(2026, 12, 2), calendar: calendar), ProgramPlan(key: "plain"))
        XCTAssertNil(ProgramPlan(start: "2027-03-01").movedToWeek(of: day(2026, 12, 2), calendar: calendar).end)
    }

    func testSampleAndDocumentedExampleImportWithoutWarnings() throws {
        let doc = try Self.text(Self.repoFile("docs/CSV_FORMAT.md"))
        let prompt = try Self.text(Self.repoFile("docs/AI_PROMPT.md"))
        func example(in text: String) throws -> String {
            let start = try XCTUnwrap(text.range(of: "```csv\n# George program CSV v2\n"))
            let end = try XCTUnwrap(text.range(of: "```", range: start.upperBound..<text.endIndex))
            return "# George program CSV v2\n" + String(text[start.upperBound..<end.lowerBound])
        }
        let sample = try Self.text(Self.repoFile("samples/strength-cardio-weeks.csv"))
        for (name, csv) in [("sample", sample), ("CSV_FORMAT", try example(in: doc)), ("AI_PROMPT", try example(in: prompt))] {
            let result = try ProgramCSV.parse(csv)
            XCTAssertTrue(result.isV2, name)
            XCTAssertEqual(result.errors, [], name)
            XCTAssertEqual(result.warnings, [], name)
            XCTAssertEqual(result.ignoredColumns, [], name)
            let program = try XCTUnwrap(result.programs.first)
            let plan = program.plan
            let a = try XCTUnwrap(program.workouts.first { $0.key == "A" })
            let c = try XCTUnwrap(program.workouts.first { $0.key == "C" })
            func cardio(_ w: ImportedWorkout, _ week: Int, _ alternatives: [String] = []) -> Int {
                w.content.resolved(PlanSelection(stage: week, alternatives: alternatives), programWeek: week, plan: plan)
                    .plannedSeconds(part: .cardio) / 60
            }
            XCTAssertEqual((1...4).map { cardio(a, $0) }, [25, 30, 25, 30], name)
            XCTAssertEqual((1...4).map { cardio(c, $0) }, [28, 38, 25, 38], name)
            XCTAssertEqual([1, 2, 4].map { cardio(c, $0, ["easy"]) }, [30, 30, 30], name)
            XCTAssertEqual((1...4).map { cardio(a, $0, ["short"]) }, [25, 25, 25, 25], name)
            XCTAssertEqual(c.content.alternatives(forWeek: 3), [], "no easy version in the deload week")
            let fourByFour = c.content.resolved(PlanSelection(stage: 2), programWeek: 2, plan: plan)
            XCTAssertEqual(fourByFour.estimatedSeconds() - fourByFour.plannedSeconds(part: .strength), 2280, name)
            XCTAssertEqual(fourByFour.origin?.versionNote, "Interval benchmark · Same bike and settings each time", name)
        }
        // Both documents show the same example in the compact header the prompt recommends, with a
        // warm-up set that every week group repeats and muscles on every strength row.
        XCTAssertEqual(try example(in: doc), try example(in: prompt))
        let header = try XCTUnwrap(try example(in: prompt).split(separator: "\n").dropFirst().first)
        XCTAssertTrue(prompt.contains("compact header (keep the names exactly; leave out nothing, add a column from the full header only if you need it):\n\(header)\n"))
        for column in ["hr_guide", "set_type", "muscles"] { XCTAssertTrue(header.split(separator: ",").contains(Substring(column)), column) }
        let program = try XCTUnwrap(try ProgramCSV.parse(try example(in: prompt)).programs.first)
        let c = try XCTUnwrap(program.workouts.first { $0.key == "C" })
        for week in 1...4 {
            let squat = try XCTUnwrap(c.content.resolved(PlanSelection(stage: week), programWeek: week, plan: program.plan)
                .exerciseItems.first { $0.name == "Split Squat" })
            XCTAssertEqual(squat.sets.first?.kind, .warmup, "week \(week)")
            XCTAssertEqual(squat.muscles, ["quadriceps", "glutes"], "week \(week)")
        }
    }
}
