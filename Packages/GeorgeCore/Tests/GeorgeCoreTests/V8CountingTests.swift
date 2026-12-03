import XCTest
@testable import GeorgeCore

/// v8 Lane D: gym and cardio units in the weekly stats and period totals (A5, A6), what George writes
/// for Thalia for workouts with parts (one `workout.done` for the strength part, one `cardio.done` for
/// the cardio part, deduplicated by fact id), and the working volume the stored number now follows
/// (O3). Neutral workouts built in Swift.
final class V8CountingTests: XCTestCase {
    let vienna = TimeZone(identifier: "Europe/Vienna")!
    let templateID = UUID(uuidString: "0A1B2C3D-0000-4000-8000-00000000000A")!

    // MARK: - Fixtures

    private func bike(_ kind: PhaseKind, minutes: Int, sets count: Int = 1) -> WorkoutItem {
        WorkoutItem(name: "Bike", kind: .cardio, mode: .time,
                    sets: (0..<count).map { _ in WorkoutSet(targetSeconds: minutes * 60) },
                    restSeconds: 0, phase: CardioPhase(kind: kind))
    }

    /// The bike before lifting: an exercise in the strength warm-up, not a phase.
    private func warmUpBike() -> WorkoutBlock {
        WorkoutBlock(section: "WARM-UP",
                     items: [WorkoutItem(name: "Bike", kind: .cardio, mode: .time, sets: [WorkoutSet(targetSeconds: 300)], restSeconds: 0)],
                     part: .strength, role: .warmUp)
    }

    private func strength(_ names: [String] = ["Hack Squat", "Dumbbell Bench Press", "Cable Row"]) -> [WorkoutBlock] {
        names.map { name in
            WorkoutBlock(section: "STRENGTH",
                         items: [WorkoutItem(name: name, sets: [
                             WorkoutSet(kind: .warmup, targetReps: "10", targetWeight: 20),
                             WorkoutSet(targetReps: "8", targetWeight: 40, targetRIR: "2"),
                             WorkoutSet(targetReps: "8", targetWeight: 40, targetRIR: "2"),
                         ], restSeconds: 120)],
                         part: .strength)
        }
    }

    /// Cardio warm-up, main phases, cool-down – one block each.
    private func cardio(_ main: [(PhaseKind, Int)] = [(.zone2, 20)]) -> [WorkoutBlock] {
        ([(PhaseKind.warmUp, 5)] + main + [(.coolDown, 5)]).map {
            WorkoutBlock(section: "CARDIO", items: [bike($0.0, minutes: $0.1)], part: .cardio)
        }
    }

    /// 8 warm-up, 4 × 4 hard with 3 active recovery between, 5 cool-down.
    private func fourByFour() -> [WorkoutBlock] {
        [
            WorkoutBlock(section: "CARDIO", items: [bike(.warmUp, minutes: 8)], part: .cardio),
            WorkoutBlock(section: "CARDIO", style: .interval, rounds: 4, restAfterRoundSeconds: 0,
                         items: [bike(.hard, minutes: 4, sets: 4), bike(.activeRecovery, minutes: 3, sets: 3)],
                         part: .cardio, roundRest: .betweenRounds),
            WorkoutBlock(section: "CARDIO", items: [bike(.coolDown, minutes: 5)], part: .cardio),
        ]
    }

    /// Full body A, B and C: warm-up bike, strength, then their cardio.
    private func appointments() -> [WorkoutContent] {
        [
            WorkoutContent(blocks: [warmUpBike()] + strength() + cardio([(.zone2, 25)])),
            WorkoutContent(blocks: [warmUpBike()] + strength(["Leg Press", "Incline Dumbbell Press", "Lat Pulldown"])
                           + cardio([(.zone2, 20), (.tempo, 5)])),
            WorkoutContent(blocks: [warmUpBike()] + strength(["Split Squat", "Chest Press", "Pull-up"]) + fourByFour()),
        ]
    }

    private func record(_ content: WorkoutContent, kind: WorkoutKind = .gym, on date: Date, title: String = "FULL BODY A") -> SessionRecord {
        SessionRecord(id: UUID(), date: date, title: title, kind: kind, durationSeconds: 3600, isCompleted: true, content: content)
    }

    private func items(_ content: WorkoutContent, part: WorkoutPart, role: BlockRole = .main) -> [WorkoutItem] {
        content.blocks.indices.filter { content.part(ofBlock: $0) == part && (content.blocks[$0].role ?? .main) == role }
            .flatMap { content.blocks[$0].items }
    }

    /// Every set of these items done.
    private func done(_ content: WorkoutContent, _ items: [WorkoutItem]) -> WorkoutContent {
        var content = content
        for item in items { content.setAllSets(of: item.id, done: true) }
        return content
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = vienna
        calendar.firstWeekday = 2
        return calendar
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 18) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private func workout(_ n: Int, title: String = "FULL BODY A", parts: ThaliaParts?, end: Date,
                         template: UUID? = nil) -> ThaliaWorkout {
        ThaliaWorkout(id: UUID(uuidString: String(format: "5A100000-0000-4000-8000-%012d", n))!, title: title,
                      templateID: template ?? templateID, templateTitle: "FULL BODY A", endedAt: end, isFinished: true,
                      parts: parts)
    }

    // MARK: - A5 / A6: units in the stats

    /// A5: three complete appointments are three workouts, three gym and three cardio units – in the
    /// week, in the period's totals and on the Workouts tile.
    func testThreeFullAppointmentsCountThreeGymAndThreeCardio() {
        let monday = date(2027, 3, 1)
        let records = appointments().enumerated().map { index, content -> SessionRecord in
            var performed = content
            performed.markPerformed(parts: [.strength, .cardio], at: monday)
            XCTAssertEqual(performed.units(sessionKind: .gym, isPerformed: true), UnitCounts(gym: 1, cardio: 1))
            return record(performed, on: calendar.date(byAdding: .day, value: index * 2, to: monday)!)
        }
        let week = StatsEngine.weekly(records, calendar: calendar, weeks: 1, now: date(2027, 3, 7))
        XCTAssertEqual(week.count, 1)
        XCTAssertEqual(week[0].sessions, 3, "a workout with two parts is one workout")
        XCTAssertEqual(week[0].workoutDays, 3)
        XCTAssertEqual(week[0].units, UnitCounts(gym: 3, cardio: 3))
        XCTAssertTrue(week[0].hasParts)

        let totals = StatsEngine.totals(of: records, in: DateInterval(start: monday, end: date(2027, 3, 8)))
        XCTAssertEqual(totals.workouts, 3)
        XCTAssertEqual(totals.units, UnitCounts(gym: 3, cardio: 3))
        XCTAssertTrue(totals.hasParts)
        XCTAssertEqual(totals.units.breakdownText, "Gym 3 · Cardio 3")
    }

    /// A6: strength done with its warm-up bike and no cardio is 1 gym, 0 cardio; cardio only is
    /// 0 gym, 1 cardio; warm-ups alone count nothing.
    func testStrengthOnlyCardioOnlyAndWarmUps() {
        let a = appointments()[0]
        let strengthOnly = done(a, items(a, part: .strength, role: .warmUp) + items(a, part: .strength))
        XCTAssertEqual(record(strengthOnly, on: date(2027, 3, 1)).units, UnitCounts(gym: 1, cardio: 0),
                       "the warm-up bike is no cardio unit")

        var skipped = strengthOnly
        skipped.skipOpenSets(in: .cardio, at: date(2027, 3, 1))
        XCTAssertEqual(record(skipped, on: date(2027, 3, 1)).units, UnitCounts(gym: 1, cardio: 0))

        var cardioOnly = a
        cardioOnly.markPerformed(parts: [.cardio], at: date(2027, 3, 1))
        XCTAssertEqual(record(cardioOnly, on: date(2027, 3, 3)).units, UnitCounts(gym: 0, cardio: 1))

        // Warm-ups only – the bike before lifting, the cardio warm-up and cool-down phases.
        let warmUps = done(a, items(a, part: .strength, role: .warmUp)
                           + items(a, part: .cardio).filter { $0.phase?.kind == .warmUp || $0.phase?.kind == .coolDown })
        XCTAssertEqual(record(warmUps, on: date(2027, 3, 4)).units, UnitCounts())

        let records = [record(strengthOnly, on: date(2027, 3, 1)), record(cardioOnly, on: date(2027, 3, 3)),
                       record(warmUps, on: date(2027, 3, 4))]
        let week = StatsEngine.weekly(records, calendar: calendar, weeks: 1, now: date(2027, 3, 7))[0]
        XCTAssertEqual(week.sessions, 3)
        XCTAssertEqual(week.units, UnitCounts(gym: 1, cardio: 1))
        let totals = StatsEngine.totals(of: records, in: DateInterval(start: date(2027, 3, 1, 0), end: date(2027, 3, 8, 0)))
        XCTAssertEqual(totals.units, UnitCounts(gym: 1, cardio: 1))
    }

    /// Workouts without parts (all older data) count one unit of their kind; the tile adds nothing.
    func testLegacySessionsCountOneByKind() {
        let plain = WorkoutContent(blocks: [WorkoutBlock(items: [WorkoutItem(name: "Bike", mode: .time,
                                                                             sets: [WorkoutSet(targetSeconds: 600, seconds: 600, isDone: true)])])])
        let records = [record(plain, kind: .gym, on: date(2027, 3, 1)), record(plain, kind: .cardio, on: date(2027, 3, 2)),
                       record(plain, kind: .hiit, on: date(2027, 3, 3)), record(plain, kind: .yoga, on: date(2027, 3, 4))]
        let week = StatsEngine.weekly(records, calendar: calendar, weeks: 1, now: date(2027, 3, 7))[0]
        XCTAssertEqual(week.units, UnitCounts(gym: 1, cardio: 2, other: 1))
        XCTAssertFalse(week.hasParts)
        let totals = StatsEngine.totals(of: records, in: DateInterval(start: date(2027, 3, 1, 0), end: date(2027, 3, 8, 0)))
        XCTAssertEqual(totals.workouts, 4)
        XCTAssertEqual(totals.units, UnitCounts(gym: 1, cardio: 2, other: 1))
        XCTAssertFalse(totals.hasParts, "the Workouts tile stays as it was")
        XCTAssertEqual(totals.units.breakdownText, "Gym 1 · Cardio 2 · Other 1")
        XCTAssertEqual(PeriodTotals().units, UnitCounts())
        XCTAssertFalse(PeriodTotals().hasParts)
    }

    /// Units land in the week of the workout; days and the streak's rescue rule are unchanged.
    func testUnitsByWeekAndDaysUnchanged() {
        var full = appointments()[2]
        full.markPerformed(parts: [.strength, .cardio], at: date(2027, 3, 1))
        let plain = WorkoutContent(blocks: [WorkoutBlock(items: [WorkoutItem(name: "Row", sets: [WorkoutSet(reps: 8, weight: 30, isDone: true)])])])
        let records = [record(full, on: date(2027, 2, 24)), record(full, on: date(2027, 3, 2, 8)), record(plain, on: date(2027, 3, 2, 19))]
        let weeks = StatsEngine.weekly(records, calendar: calendar, weeks: 2, now: date(2027, 3, 7))
        XCTAssertEqual(weeks.map(\.units), [UnitCounts(gym: 1, cardio: 1), UnitCounts(gym: 2, cardio: 1)])
        XCTAssertEqual(weeks.map(\.hasParts), [true, true])
        XCTAssertEqual(weeks.map(\.sessions), [1, 2])
        XCTAssertEqual(weeks.map(\.workoutDays), [1, 1], "two workouts on one day are one training day")
        XCTAssertEqual(weeks.map(\.effectiveDays), [1, 1])
    }

    // MARK: - Thalia

    /// A full appointment: exactly one `workout.done` and one `cardio.done`, no fact for the whole.
    func testPartSessionWritesOneWorkoutDoneAndOneCardioDone() throws {
        let end = date(2026, 11, 22, 18)
        let facts = ThaliaExport.facts(for: workout(1, parts: ThaliaParts(strength: true, cardio: true), end: end), timeZone: vienna)
        XCTAssertEqual(facts.map(\.id), ["wo-5A100000-0000-4000-8000-000000000001", "cardio-5A100000-0000-4000-8000-000000000001"])
        XCTAssertEqual(facts.map(\.kind), [.workoutDone, .cardioDone])
        let gym = facts[0], cardio = facts[1]
        XCTAssertEqual(gym.ref, templateID.uuidString)
        XCTAssertEqual(gym.refTitle, "FULL BODY A")
        XCTAssertEqual(gym.title, "FULL BODY A")
        XCTAssertEqual(cardio.ref, templateID.uuidString)
        XCTAssertEqual(cardio.refTitle, "FULL BODY A")
        XCTAssertEqual(cardio.title, "FULL BODY A · Cardio")
        XCTAssertEqual(gym.at, "2026-11-22T18:00:00+01:00")
        XCTAssertEqual(cardio.at, gym.at, "the session's end")
        for fact in facts {
            XCTAssertEqual(fact.origin, .app)
            XCTAssertNil(fact.value)
            XCTAssertNil(fact.unit)
            XCTAssertNil(fact.metric)
        }
        XCTAssertEqual(ThaliaExport.fact(for: workout(1, parts: ThaliaParts(strength: true, cardio: true), end: end), timeZone: vienna), gym)

        // A free workout with parts: the free ref for both.
        let free = ThaliaWorkout(id: UUID(), title: " ", templateID: nil, templateTitle: nil, endedAt: end, isFinished: true,
                                 parts: ThaliaParts(strength: true, cardio: true))
        XCTAssertEqual(ThaliaExport.facts(for: free, timeZone: vienna).map(\.ref), ["frei", "frei"])
        XCTAssertEqual(ThaliaExport.facts(for: free, timeZone: vienna).map(\.title), ["Freies Workout", "Freies Workout · Cardio"])

        // From the content: both parts performed.
        var full = appointments()[0]
        full.markPerformed(parts: [.strength, .cardio], at: end)
        XCTAssertEqual(ThaliaParts(content: full), ThaliaParts(strength: true, cardio: true))
    }

    /// Strength only → only `workout.done`; cardio only → only `cardio.done`; neither (warm-ups only),
    /// not finished or from Apple Health → nothing.
    func testOnlyPerformedPartsAreWritten() throws {
        let end = date(2026, 11, 22, 18)
        let a = appointments()[0]
        let strengthOnly = done(a, items(a, part: .strength, role: .warmUp) + items(a, part: .strength))
        let gymParts = try XCTUnwrap(ThaliaParts(content: strengthOnly))
        XCTAssertEqual(gymParts, ThaliaParts(strength: true, cardio: false))
        XCTAssertEqual(ThaliaExport.facts(for: workout(1, parts: gymParts, end: end), timeZone: vienna).map(\.kind), [.workoutDone])

        var cardioOnly = a
        cardioOnly.markPerformed(parts: [.cardio], at: end)
        let cardioParts = try XCTUnwrap(ThaliaParts(content: cardioOnly))
        XCTAssertEqual(cardioParts, ThaliaParts(strength: false, cardio: true))
        let cardioFacts = ThaliaExport.facts(for: workout(2, parts: cardioParts, end: end), timeZone: vienna)
        XCTAssertEqual(cardioFacts.map(\.id), ["cardio-5A100000-0000-4000-8000-000000000002"])
        XCTAssertNil(ThaliaExport.fact(for: workout(2, parts: cardioParts, end: end)), "no workout.done for cardio only")

        let warmUps = done(a, items(a, part: .strength, role: .warmUp)
                           + items(a, part: .cardio).filter { $0.phase?.kind == .warmUp })
        let none = try XCTUnwrap(ThaliaParts(content: warmUps))
        XCTAssertEqual(none, ThaliaParts(strength: false, cardio: false))
        XCTAssertEqual(ThaliaExport.facts(for: workout(3, parts: none, end: end)), [])

        // A cardio part stopped early (a phase ran, then the rest was skipped) still counts.
        var stopped = a
        let steps = stopped.phaseSteps(in: .cardio)
        stopped.toggleSet(id: steps[0].setID)
        stopped.stopSet(id: steps[1].setID, elapsedSeconds: 300, at: end)
        stopped.skipOpenSets(in: .cardio, at: end)
        XCTAssertEqual(ThaliaParts(content: stopped), ThaliaParts(strength: false, cardio: true))

        var unfinished = workout(4, parts: ThaliaParts(strength: true, cardio: true), end: end)
        unfinished.isFinished = false
        XCTAssertEqual(ThaliaExport.facts(for: unfinished), [])
        var health = workout(5, parts: ThaliaParts(strength: true, cardio: true), end: end)
        health.source = .appleHealth
        XCTAssertEqual(ThaliaExport.facts(for: health), [])

        // Without parts: nil, written as one workout.
        XCTAssertNil(ThaliaParts(content: WorkoutContent(blocks: strength().map { var b = $0; b.part = nil; return b })))
    }

    /// An adapted cardio part (easy instead of the planned intervals) is still a `cardio.done`.
    func testAdaptedCardioStillWritesCardioDone() throws {
        let template = WorkoutContent(
            blocks: [warmUpBike()] + strength(["Split Squat", "Chest Press", "Pull-up"]) + fourByFour(),
            plan: TemplatePlan(variants: [
                PlanVariant(id: "easy", alternative: "easy", title: "Easy aerobic instead of intervals",
                            slots: [BlockSlot(part: .cardio)], blocks: cardio([(.zone2, 20)])),
            ])
        )
        var session = template.resolved(PlanSelection(stage: 9, alternatives: ["easy"], reason: "two busy days"),
                                        programWeek: 9, plan: nil)
        session.markPerformed(parts: [.strength, .cardio], at: date(2026, 11, 22))
        let cardioSummary = try XCTUnwrap(session.partSummaries().last)
        XCTAssertEqual(cardioSummary.part, .cardio)
        XCTAssertTrue(cardioSummary.isAdapted)
        XCTAssertFalse(cardioSummary.showsAsCompletedIntervals)
        let parts = try XCTUnwrap(ThaliaParts(content: session))
        XCTAssertEqual(parts, ThaliaParts(strength: true, cardio: true))
        let facts = ThaliaExport.facts(for: workout(1, parts: parts, end: date(2026, 11, 22)), timeZone: vienna)
        XCTAssertEqual(facts.map(\.kind), [.workoutDone, .cardioDone])
    }

    /// `factsByDay` counts a fact once by its id: a workout that sync duplicated writes one
    /// `workout.done` and one `cardio.done`; different workouts all count.
    func testFactsByDayDedupesByFactID() {
        let today = "2026-11-22"
        let both = ThaliaParts(strength: true, cardio: true)
        let byDay = ThaliaExport.factsByDay([
            workout(1, parts: both, end: date(2026, 11, 22, 18)),
            workout(1, parts: both, end: date(2026, 11, 22, 18)), // the same workout twice (sync duplicate)
            workout(1, parts: ThaliaParts(strength: true, cardio: false), end: date(2026, 11, 22, 17)), // an older copy
            workout(2, parts: both, end: date(2026, 11, 22, 7)),
            workout(3, parts: nil, end: date(2026, 11, 22, 12)), // without parts
        ], today: today, timeZone: vienna)
        XCTAssertEqual(byDay[today]?.map(\.id), [
            "cardio-5A100000-0000-4000-8000-000000000002", "wo-5A100000-0000-4000-8000-000000000002",
            "wo-5A100000-0000-4000-8000-000000000003",
            "cardio-5A100000-0000-4000-8000-000000000001", "wo-5A100000-0000-4000-8000-000000000001",
        ])
        XCTAssertEqual(byDay[today]?.filter { $0.id.hasSuffix("000000000001") }.map(\.at),
                       ["2026-11-22T18:00:00+01:00", "2026-11-22T18:00:00+01:00"], "the latest end wins")

        // Copies that differ in what was performed: each fact once, from the copy with the latest end
        // that has it.
        let mixed = ThaliaExport.factsByDay([
            workout(4, parts: ThaliaParts(strength: true, cardio: false), end: date(2026, 11, 22, 19)),
            workout(4, parts: both, end: date(2026, 11, 22, 18)),
        ], today: today, timeZone: vienna)
        XCTAssertEqual(mixed[today]?.map(\.id), ["cardio-5A100000-0000-4000-8000-000000000004", "wo-5A100000-0000-4000-8000-000000000004"])
        XCTAssertEqual(mixed[today]?.map(\.at), ["2026-11-22T18:00:00+01:00", "2026-11-22T19:00:00+01:00"])
    }

    /// The writer reads the parts from the stored bytes: content without a `"part"` key is never
    /// decoded and is written as one workout; a `"part"` in a note doesn't fool it.
    func testPartsFromStoredContent() throws {
        XCTAssertNil(ThaliaParts(stored: nil))
        XCTAssertNil(ThaliaParts(stored: Data()))
        let plain = try XCTUnwrap(WorkoutContent(blocks: strength().map { var b = $0; b.part = nil; return b }).encoded())
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains(#""part""#))
        XCTAssertNil(ThaliaParts(stored: plain))
        let noted = try XCTUnwrap(WorkoutContent(blocks: [WorkoutBlock(notes: "part", items: [WorkoutItem(name: "Row")])]).encoded())
        XCTAssertTrue(String(decoding: noted, as: UTF8.self).contains(#""part""#))
        XCTAssertNil(ThaliaParts(stored: noted))

        var full = appointments()[1]
        full.markPerformed(parts: [.cardio], at: Date())
        XCTAssertEqual(ThaliaParts(stored: try XCTUnwrap(full.encoded())), ThaliaParts(strength: false, cardio: true))
    }

    /// `cardio.done` is written and read back like any fact; Thalia keeps it as a kind it doesn't
    /// count yet. The links: `app:george:workout[=<ref>]` as before, `app:george:cardio[=<ref>]` proposed.
    func testCardioDoneFileAndLinks() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("thalia-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("George", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let facts = ThaliaExport.factsByDay([workout(1, parts: ThaliaParts(strength: true, cardio: true), end: date(2026, 11, 22, 18))],
                                            today: "2026-11-22", timeZone: vienna)
        XCTAssertTrue(try ThaliaExchangeWriter.sync(facts, source: "george", appFolder: folder, today: "2026-11-22",
                                                    now: date(2026, 11, 22, 19), timeZone: vienna))
        let data = try Data(contentsOf: BinisoftExchange.dayFileURL(appFolder: folder, day: "2026-11-22"))
        guard case .success(let read) = ExchangeReader.dayFile(data, folder: "George", fileName: "2026-11-22.json") else {
            return XCTFail("unreadable day file")
        }
        XCTAssertEqual(read.skipped, [])
        XCTAssertEqual(read.file.facts.map(\.kind.rawValue), ["cardio.done", "workout.done"])
        XCTAssertEqual(String(decoding: data, as: UTF8.self),
                       #"{"day":"2026-11-22","facts":[{"at":"2026-11-22T18:00:00+01:00","id":"cardio-5A100000-0000-4000-8000-000000000001","#
                       + #""kind":"cardio.done","origin":"app","ref":"0A1B2C3D-0000-4000-8000-00000000000A","refTitle":"FULL BODY A","#
                       + #""title":"FULL BODY A · Cardio"},{"at":"2026-11-22T18:00:00+01:00","id":"wo-5A100000-0000-4000-8000-000000000001","#
                       + #""kind":"workout.done","origin":"app","ref":"0A1B2C3D-0000-4000-8000-00000000000A","refTitle":"FULL BODY A","#
                       + #""title":"FULL BODY A"}],"generatedAt":"2026-11-22T19:00:00+01:00","source":"george","v":1}"#)

        XCTAssertEqual(ExchangeKind.cardioDone.rawValue, "cardio.done")
        XCTAssertTrue(ExchangeKind.cardioDone.isCounted)
        XCTAssertFalse(ExchangeKind.cardioDone.isKnown, "Thalia doesn't count it yet")
        XCTAssertEqual(ExchangeKind.known.count, 6)

        XCTAssertEqual(ThaliaExport.workoutLink(templateID: templateID), "app:george:workout=0A1B2C3D-0000-4000-8000-00000000000A")
        XCTAssertEqual(ThaliaExport.cardioLink(templateID: templateID), "app:george:cardio=0A1B2C3D-0000-4000-8000-00000000000A")
        XCTAssertEqual(ThaliaExport.cardioLink(templateID: nil), "app:george:cardio")
        let catalog = ExchangeCatalog(measures: [
            .init(code: "m1", title: "Workouts", link: ThaliaExport.workoutLink(templateID: templateID)),
            .init(code: "m2", title: "Cardio", link: ThaliaExport.cardioLink(templateID: templateID)),
        ])
        XCTAssertEqual(catalog.measures(linkedTo: ThaliaExport.workoutLink(templateID: templateID)).map(\.code), ["m1"])
        XCTAssertEqual(catalog.measures(linkedTo: ThaliaExport.cardioLink(templateID: templateID)).map(\.code), ["m2"])
    }

    // MARK: - Counted once

    /// A phase or warm-up never counts twice: one appointment is one workout and at most one unit
    /// per part, the warm-up bike adds no cardio unit and no fact, and the cardio warm-up or cool-down
    /// alone performs no part.
    func testPhasesAndWarmUpsAreNeverCountedTwice() throws {
        var full = appointments()[2]
        full.markPerformed(parts: [.strength, .cardio], at: date(2026, 11, 22))
        let units = record(full, on: date(2026, 11, 22)).units
        XCTAssertEqual(units, UnitCounts(gym: 1, cardio: 1))
        XCTAssertEqual(units.total, 2, "the warm-up bike and nine phases are still two units")
        let facts = ThaliaExport.facts(for: workout(1, parts: try XCTUnwrap(ThaliaParts(content: full)), end: date(2026, 11, 22)))
        XCTAssertEqual(facts.count, 2)

        let c = appointments()[2]
        let ends = done(c, items(c, part: .cardio).filter { $0.phase?.kind == .warmUp || $0.phase?.kind == .coolDown })
        XCTAssertEqual(record(ends, on: date(2026, 11, 22)).units, UnitCounts())
        XCTAssertEqual(ThaliaParts(content: ends), ThaliaParts(strength: false, cardio: false))
    }

    // MARK: - Units of an interval, history prewarm (O1)

    /// `GeorgeStore.unitCounts(in:)` sums `StatsEngine.totals(of:in:).units` – over the history index,
    /// or, before it is in, over the interval's workouts read from the store: the same number either way,
    /// start included, end not.
    func testUnitsOfAnIntervalIncludeTheStartNotTheEnd() {
        var full = appointments()[0]
        full.markPerformed(parts: [.strength, .cardio], at: date(2027, 3, 1))
        let plain = WorkoutContent(blocks: [WorkoutBlock(items: [WorkoutItem(name: "Row", sets: [WorkoutSet(reps: 8, weight: 30, isDone: true)])])])
        let week = DateInterval(start: date(2027, 3, 1, 0), end: date(2027, 3, 8, 0))
        let all = [record(full, on: week.start), record(plain, kind: .cardio, on: date(2027, 3, 4)), record(full, on: week.end),
                   record(full, on: week.start.addingTimeInterval(-1))]
        XCTAssertEqual(StatsEngine.totals(of: all, in: week).units, UnitCounts(gym: 1, cardio: 2))
        let inWeek = all.filter { $0.date >= week.start && $0.date < week.end }
        XCTAssertEqual(StatsEngine.totals(of: inWeek, in: week).units,
                       inWeek.reduce(UnitCounts()) { $0 + $1.units }, "only the interval's workouts: the same units")
    }

    /// The index the prewarm installs is the store as it was read; the next read compares the stamps
    /// once. A workout made planned again meanwhile is dropped and nothing is decoded again.
    func testPrewarmedIndexIsReconciledByStamps() {
        func stamp(_ status: String) -> HistoryStamp { HistoryStamp(updatedAt: date(2027, 3, 1), status: status, title: "FULL BODY A") }
        let kept = record(appointments()[0], on: date(2027, 3, 1)), undone = record(appointments()[1], on: date(2027, 3, 2))
        let entries = Dictionary(uniqueKeysWithValues: [kept, undone].map {
            ($0.id, HistoryIndex.Entry(stamp: stamp("completed"), record: $0, effort: 0))
        })
        var index = HistoryIndex()
        index.update(to: entries.mapValues(\.stamp)) { _ in entries }
        XCTAssertEqual(index.records.map(\.id), [kept.id, undone.id])

        var decoded: [UUID] = []
        XCTAssertTrue(index.update(to: [kept.id: stamp("completed")]) { ids in
            decoded += ids
            return [:]
        })
        XCTAssertEqual(index.records.map(\.id), [kept.id])
        XCTAssertFalse(index.contains(undone.id))
        XCTAssertEqual(decoded, [], "nothing changed for the workout that is still performed")
    }

    // MARK: - O3

    /// The stored volume number now follows the working volume (warm-ups left out), as the stats do;
    /// phases add none.
    func testWorkingVolumeLeavesOutWarmUpsAndPhases() {
        var full = appointments()[0]
        full.markPerformed(parts: [.strength, .cardio], at: date(2026, 11, 22))
        // Three exercises: a warm-up 10 × 20 and two working sets 8 × 40 each.
        XCTAssertEqual(full.workingVolumeKg(workoutKind: .gym), 3 * 2 * 8 * 40)
        XCTAssertEqual(full.volumeKg, 3 * (10 * 20 + 2 * 8 * 40), "the total, as v7 stored it")
        let week = StatsEngine.weekly([record(full, on: date(2026, 11, 22))], calendar: calendar, weeks: 1, now: date(2026, 11, 22))[0]
        XCTAssertEqual(week.volumeKg, full.workingVolumeKg(workoutKind: .gym))
    }

    /// "Working sets" counts exercises only: the done cardio phases of a session are no sets.
    func testWorkingSetsLeaveOutPhases() {
        var full = appointments()[0]
        full.markPerformed(parts: [.strength, .cardio], at: date(2026, 11, 22))
        let phaseSets = full.allItems.filter { $0.phase != nil }.flatMap(\.sets).filter(\.isDone).count
        XCTAssertGreaterThan(phaseSets, 0)
        // Three exercises with two working sets each (their warm-up sets left out), and the bike before
        // lifting – an exercise, not a phase.
        XCTAssertEqual(full.workingSets, 3 * 2 + 1)
        let totals = StatsEngine.totals(of: [record(full, on: date(2026, 11, 22))],
                                        in: DateInterval(start: date(2026, 11, 22, 0), end: date(2026, 11, 23, 0)))
        XCTAssertEqual(totals.sets, 3 * 2 + 1)
        let week = StatsEngine.weekly([record(full, on: date(2026, 11, 22))], calendar: calendar, weeks: 1, now: date(2026, 11, 22))[0]
        XCTAssertEqual(week.sets, 3 * 2 + 1)
        XCTAssertEqual(full.donePhases, phaseSets)
        // Cardio only: no working sets, the phases are what was done.
        var cardio = appointments()[0]
        cardio.markPerformed(parts: [.cardio], at: date(2026, 11, 22))
        XCTAssertEqual(cardio.workingSets, 0)
        XCTAssertEqual(cardio.donePhases, phaseSets)
        XCTAssertEqual(appointments()[0].donePhases, 0, "nothing done yet")
    }
}
