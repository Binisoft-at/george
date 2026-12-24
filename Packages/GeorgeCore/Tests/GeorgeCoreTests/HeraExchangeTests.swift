import XCTest
@testable import GeorgeCore

/// George 2.0 (hera/docs/SISTER-APPS.md §George): the minutes on `workout.done` / `cardio.done`, the details of
/// each finished workout and the George-only fitness score in the day files – read back with Thalia's
/// reference format file, as Thalia and Hera read them. All numbers are made up.
final class HeraExchangeTests: XCTestCase {
    let vienna = TimeZone(identifier: "Europe/Vienna")!
    let upper = UUID(uuidString: "7A11D2F4-0000-4000-8000-000000000002")!
    var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("hera-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("George", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
    }

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = vienna
        return calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "3B0C5C0E-0000-4000-8000-%012d", n))! }

    func workout(_ n: Int, title: String = "Oberkörper A", template: UUID? = nil, end: Date, minutes: Double = 0,
                 kind: String = "gym", parts: ThaliaParts? = nil, source: ThaliaWorkout.Source = .george, finished: Bool = true,
                 effort: Int = 0, energy: Int = 0, load: ThaliaWorkoutLoad? = nil) -> ThaliaWorkout {
        ThaliaWorkout(id: id(n), title: title, templateID: template, templateTitle: template == nil ? nil : "Oberkörper A",
                      endedAt: end, isFinished: finished, source: source, parts: parts, kind: kind, activeSeconds: minutes * 60,
                      effort: effort, energyBefore: energy, load: load)
    }

    /// Made-up muscles per exercise name (primary 1, helpers 0.5).
    func contributions(_ item: WorkoutItem) -> [MuscleContribution] {
        switch item.name {
        case "Bench": return [.init(group: .chest, weight: 1), .init(group: .triceps, weight: 0.5), .init(group: .shoulders, weight: 0.5)]
        case "Row": return [.init(group: .upperBack, weight: 1), .init(group: .lats, weight: 1), .init(group: .biceps, weight: 0.5)]
        case "Everything": return MuscleGroup.allCases.map { .init(group: $0, weight: 1) }
        default: return []
        }
    }

    func item(_ name: String, _ sets: [(kind: SetKind, reps: Int, kg: Double, rpe: Double?)], at: Date) -> WorkoutItem {
        WorkoutItem(name: name, sets: sets.map {
            WorkoutSet(kind: $0.kind, targetReps: String($0.reps), targetWeight: $0.kg, rpe: $0.rpe, isDone: true, doneAt: at)
        })
    }

    /// A finished upper-body session: a warm-up, working sets with and without RPE, a failure set.
    func record(_ n: Int, end: Date) -> SessionRecord {
        let bench = item("Bench", [(.warmup, 10, 40, nil), (.working, 8, 70, 8), (.working, 8, 70, nil), (.failure, 6, 70, nil)], at: end)
        let row = item("Row", [(.working, 10, 55, 7), (.working, 10, 55, 7.5), (.drop, 12, 40, nil)], at: end)
        return SessionRecord(id: id(n), date: end, title: "Oberkörper A", kind: .gym, durationSeconds: 3120, isCompleted: true,
                             content: WorkoutContent(blocks: [WorkoutBlock(items: [bench]), WorkoutBlock(items: [row])]))
    }

    func dayFile(_ day: String) -> URL { BinisoftExchange.dayFileURL(appFolder: folder, day: day) }

    func sync(_ facts: [String: [ExchangeFact]], today: String = "2026-11-22", hour: Int = 19) throws -> Bool {
        try ThaliaExchangeWriter.sync(facts, source: "george", appFolder: folder, today: today,
                                      now: date(2026, 11, 22, hour), timeZone: vienna)
    }

    /// Thalia's reader (the verbatim `ExchangeFormat.swift`): the file reads with no skipped fact.
    func read(_ day: String) throws -> ExchangeDayFile {
        let data = try Data(contentsOf: dayFile(day))
        guard case .success(let read) = ExchangeReader.dayFile(data, folder: "George", fileName: "\(day).json") else {
            XCTFail("Thalia's reader refused the day file")
            throw CocoaError(.fileReadCorruptFile)
        }
        XCTAssertEqual(read.skipped, [], "no skipped fact")
        return read.file
    }

    /// Hera's join (`AppFacts.recordID`): the UUID after the first "-".
    func heraRecordID(_ text: String) -> UUID? {
        guard let dash = text.firstIndex(of: "-") else { return UUID(uuidString: text) }
        return UUID(uuidString: String(text[text.index(after: dash)...].prefix(36)))
    }

    func canonical(_ data: Data) throws -> Data {
        try JSONSerialization.data(withJSONObject: JSONSerialization.jsonObject(with: data), options: [.sortedKeys])
    }

    // MARK: Minutes on the workout's facts

    func testMinutesSitOnWorkoutAndCardioFactsAndAreLeftOutAtZero() throws {
        let end = date(2026, 11, 22, 18, 58)
        let plain = try XCTUnwrap(ThaliaExport.fact(for: workout(1, template: upper, end: end, minutes: 52.4), timeZone: vienna))
        XCTAssertEqual(plain.value, 52)
        XCTAssertEqual(plain.unit, "min")
        XCTAssertNil(plain.metric, "still a workout.done, no metric")
        XCTAssertTrue(plain.isKnown)

        // With parts: the strength part's minutes are the time outside the cardio part.
        let both = ThaliaExport.facts(for: workout(2, template: upper, end: end, minutes: 65,
                                                   parts: ThaliaParts(strength: true, cardio: true, cardioSeconds: 20 * 60 + 10)),
                                      timeZone: vienna)
        XCTAssertEqual(both.map(\.kind), ["workout.done", "cardio.done"])
        XCTAssertEqual(both.map(\.value), [45, 20])
        XCTAssertEqual(both.map(\.unit), ["min", "min"])

        // A cardio workout without parts: all of it on its workout.done.
        let run = try XCTUnwrap(ThaliaExport.fact(for: workout(3, title: "Run", end: end, minutes: 30, kind: "cardio"), timeZone: vienna))
        XCTAssertEqual(run.value, 30)

        // 0 minutes: no value and no unit – the bytes of before.
        let short = ThaliaExport.facts(for: workout(4, template: upper, end: end, minutes: 0.4,
                                                    parts: ThaliaParts(strength: true, cardio: true, cardioSeconds: 0)), timeZone: vienna)
        XCTAssertTrue(short.allSatisfy { $0.value == nil && $0.unit == nil })
        let cardioOnly = ThaliaExport.facts(for: workout(5, template: upper, end: end, minutes: 20,
                                                         parts: ThaliaParts(strength: true, cardio: true, cardioSeconds: 20 * 60)),
                                            timeZone: vienna)
        XCTAssertEqual(cardioOnly.map(\.value), [nil, 20], "a strength part with no time of its own")
        XCTAssertEqual(cardioOnly.map(\.unit), [nil, "min"])
        XCTAssertEqual(workout(6, end: end, minutes: 10, parts: ThaliaParts(strength: true, cardio: true, cardioSeconds: 900)).workoutMinutes, 0,
                       "never below 0")
    }

    // MARK: Details per workout

    /// The order's sample day, field by field (canonical JSON; the numbers are made up).
    func testTheOrdersSampleDayHasTheSameForm() throws {
        let done = workout(1, template: upper, end: date(2026, 11, 22, 18, 58), minutes: 52, effort: 7,
                           load: ThaliaWorkoutLoad(hardSets: 18, muscleLoad: [.chest: 6.5649]))
        let file = ExchangeDayFile(source: "george", day: "2026-11-22", generatedAt: "2026-11-22T19:02:00+01:00",
                                   facts: ExchangeFact.sorted(ThaliaExport.facts(for: done, timeZone: vienna)))
        let sample = #"{"v":1,"source":"george","day":"2026-11-22","generatedAt":"2026-11-22T19:02:00+01:00","facts":["#
            + #"{"id":"hard_sets-3B0C5C0E-0000-4000-8000-000000000001","kind":"value","metric":"hard_sets","value":18,"ref":"7A11D2F4-0000-4000-8000-000000000002","refTitle":"Oberkörper A","title":"Harte Sätze","at":"2026-11-22T18:58:00+01:00","origin":"app"},"#
            + #"{"id":"muscle_load-3B0C5C0E-0000-4000-8000-000000000001-chest","kind":"value","metric":"muscle_load","value":6.56,"ref":"muscle-chest","refTitle":"Brust","title":"Muskellast · Brust","at":"2026-11-22T18:58:00+01:00","origin":"app"},"#
            + #"{"id":"session_effort-3B0C5C0E-0000-4000-8000-000000000001","kind":"value","metric":"session_effort","value":7,"ref":"7A11D2F4-0000-4000-8000-000000000002","refTitle":"Oberkörper A","title":"Anstrengung","at":"2026-11-22T18:58:00+01:00","origin":"app"},"#
            + #"{"id":"wo-3B0C5C0E-0000-4000-8000-000000000001","kind":"workout.done","ref":"7A11D2F4-0000-4000-8000-000000000002","refTitle":"Oberkörper A","title":"Oberkörper A","value":52,"unit":"min","at":"2026-11-22T18:58:00+01:00","origin":"app"}]}"#
        XCTAssertEqual(try canonical(file.encoded()), try canonical(Data(sample.utf8)))
        let text = String(decoding: try file.encoded(), as: UTF8.self)
        XCTAssertTrue(text.contains(#""value":6.56"#), "2 decimals, written as such: \(text)")
        XCTAssertTrue(text.contains(#""value":18}"#), "whole numbers without a decimal point: \(text)")
    }

    func testEveryDetailHasItsIdRefTitleAndTime() throws {
        let end = date(2026, 11, 22, 18, 58)
        let load = ThaliaWorkoutLoad(hardSets: 14, volumeKg: 6_250.4, muscleLoad: [.chest: 4.2, .upperBack: 3.333, .neck: 0.004])
        let facts = ThaliaExport.facts(for: workout(1, template: upper, end: end, minutes: 52, effort: 8, energy: 2, load: load),
                                       timeZone: vienna)
        let byID = Dictionary(uniqueKeysWithValues: facts.map { ($0.id, $0) })
        let uuid = id(1).uuidString
        XCTAssertEqual(Set(byID.keys), ["wo-\(uuid)", "session_effort-\(uuid)", "energy_before-\(uuid)", "hard_sets-\(uuid)",
                                        "volume_kg-\(uuid)", "muscle_load-\(uuid)-chest", "muscle_load-\(uuid)-upperBack"])
        XCTAssertEqual(byID["session_effort-\(uuid)"]?.value, 8)
        XCTAssertEqual(byID["energy_before-\(uuid)"]?.value, 2)
        XCTAssertEqual(byID["energy_before-\(uuid)"]?.title, "Energie vorher")
        XCTAssertEqual(byID["hard_sets-\(uuid)"]?.value, 14)
        XCTAssertEqual(byID["volume_kg-\(uuid)"]?.value, 6_250, "whole kg")
        XCTAssertEqual(byID["volume_kg-\(uuid)"]?.unit, "kg")
        XCTAssertEqual(byID["volume_kg-\(uuid)"]?.title, "Bewegtes Gewicht")
        XCTAssertEqual(byID["muscle_load-\(uuid)-upperBack"]?.value, 3.33)
        XCTAssertEqual(byID["muscle_load-\(uuid)-upperBack"]?.ref, "muscle-upperBack")
        XCTAssertEqual(byID["muscle_load-\(uuid)-upperBack"]?.refTitle, "Oberer Rücken")
        XCTAssertEqual(byID["muscle_load-\(uuid)-upperBack"]?.title, "Muskellast · Oberer Rücken")
        XCTAssertNil(byID["muscle_load-\(uuid)-neck"], "0.004 rounds to 0: left out")
        for fact in facts {
            XCTAssertEqual(fact.at, "2026-11-22T18:58:00+01:00", "the workout's end")
            XCTAssertEqual(fact.origin, "app")
            XCTAssertEqual(heraRecordID(fact.id), id(1), "Hera joins on the workout's UUID: \(fact.id)")
            if fact.metric != ThaliaExport.muscleLoad {
                XCTAssertEqual(fact.ref, upper.uuidString)
                XCTAssertEqual(fact.refTitle, "Oberkörper A")
            }
            if fact.kind == "value" {
                XCTAssertNil(ExchangeMetric.named(fact.metric ?? ""), "plain-string metric, not in the table")
                XCTAssertFalse(fact.isKnown, "Thalia keeps it as unknown")
            }
        }
        // A free workout: the details carry its kind's ref.
        let free = ThaliaExport.facts(for: workout(2, title: "Tennis", end: end, minutes: 60, kind: "tennis", effort: 6), timeZone: vienna)
        XCTAssertEqual(free.map(\.ref), ["frei-tennis", "frei-tennis"])
        XCTAssertEqual(free.map(\.refTitle), ["Frei · Tennis", "Frei · Tennis"])
    }

    func testUnratedUnaskedAndEmptyDetailsAreLeftOut() {
        let end = date(2026, 11, 22, 9)
        func metrics(_ workout: ThaliaWorkout) -> [String] {
            ThaliaExport.facts(for: workout, timeZone: vienna).compactMap(\.metric)
        }
        XCTAssertEqual(metrics(workout(1, end: end, minutes: 40)), [], "no rating, no check-in, no load")
        XCTAssertFalse(metrics(workout(2, end: end, effort: 0, load: ThaliaWorkoutLoad(hardSets: 3))).contains("session_effort"),
                       "a workout without rating has no session_effort")
        XCTAssertEqual(metrics(workout(3, end: end, effort: 11, energy: 6)), [], "out of range")
        XCTAssertEqual(metrics(workout(4, end: end, effort: -1, energy: -1)), [], "energy check-in skipped")
        XCTAssertEqual(metrics(workout(5, end: end, effort: 1, energy: 1)), ["session_effort", "energy_before"])
        XCTAssertEqual(metrics(workout(6, end: end, load: ThaliaWorkoutLoad(hardSets: 0, volumeKg: 0.4, muscleLoad: [.chest: 0]))), [],
                       "0 hard sets, volume under half a kilo, no load")
        XCTAssertEqual(metrics(workout(7, end: end, load: ThaliaWorkoutLoad(volumeKg: .nan, muscleLoad: [.chest: .infinity]))), [])
        // Not finished, or only from Apple Health: nothing at all.
        XCTAssertEqual(ThaliaExport.facts(for: workout(8, end: end, finished: false, effort: 7, load: ThaliaWorkoutLoad(hardSets: 9))), [])
        XCTAssertEqual(ThaliaExport.facts(for: workout(9, end: end, source: .appleHealth, effort: 7, energy: 3,
                                                       load: ThaliaWorkoutLoad(hardSets: 9, volumeKg: 900, muscleLoad: [.quads: 4]))), [])
        // A watch workout is George's own.
        XCTAssertEqual(metrics(workout(10, end: end, source: .watch, effort: 5)), ["session_effort"])
    }

    /// Hard sets, volume and the load per muscle come exactly from `MuscleEngine.events` of George's sets.
    func testLoadsMatchTheMuscleEngine() throws {
        let records = [record(1, end: date(2026, 11, 22, 18, 58)), record(2, end: date(2026, 11, 21, 8))]
        let effort: (UUID) -> Int = { $0 == self.id(1) ? 7 : 0 }
        let loads = ThaliaWorkoutLoad.byWorkout(records + [records[0]], effort: effort, contributions: contributions)
        XCTAssertEqual(Set(loads.keys), [id(1), id(2)])
        let events = MuscleEngine.events(from: records, effort: effort, contributions: contributions)
        for record in records {
            let own = events.filter { $0.sessionID == record.id }
            let load = try XCTUnwrap(loads[record.id])
            XCTAssertEqual(load.hardSets, own.filter(\.countsOnce).count)
            XCTAssertEqual(load.hardSets, 6, "warm-up not counted, drop and failure sets count")
            XCTAssertEqual(load.volumeKg, record.workingVolumeKg)
            let working: Double = 1120 + 420 + 1100 + 480 // 8 × 70 × 2, 6 × 70, 10 × 55 × 2, 12 × 40
            XCTAssertEqual(load.volumeKg, working, "working volume: no warm-up")
            for group in MuscleGroup.allCases {
                let engine = own.filter { $0.group == group }.reduce(0) { $0 + $1.load }
                XCTAssertEqual(load.muscleLoad[group] ?? 0, engine, accuracy: 1e-9, "\(group)")
            }
        }
        XCTAssertNotEqual(loads[id(1)]?.muscleLoad[.chest], loads[id(2)]?.muscleLoad[.chest], "the effort rating weighs in")

        // Written: the sum of muscle_load per muscle equals the engine's, to the 2 decimals written.
        let workouts = records.map { record in
            workout(record.id == id(1) ? 1 : 2, template: upper, end: record.date, minutes: 52, load: loads[record.id])
        }
        let byDay = ThaliaExport.factsByDay(workouts, today: "2026-11-22", timeZone: vienna)
        XCTAssertTrue(try sync(byDay))
        let written = try read("2026-11-22").facts + read("2026-11-21").facts
        for group in MuscleGroup.allCases {
            let engine = events.filter { $0.group == group }.reduce(0) { $0 + $1.load }
            let facts = written.filter { $0.metric == "muscle_load" && $0.ref == "muscle-\(group.rawValue)" }
            XCTAssertEqual(facts.reduce(0) { $0 + ($1.value ?? 0) }, engine, accuracy: 0.005 * Double(max(1, facts.count)), "\(group)")
            XCTAssertEqual(facts.isEmpty, engine < 0.005, "\(group): a fact exactly where the engine has load")
        }
    }

    func testAtMostOneMuscleFactPerMuscle() throws {
        let end = date(2026, 11, 22, 18)
        let everything = SessionRecord(id: id(1), date: end, title: "Circuit", kind: .gym, durationSeconds: 1800, isCompleted: true,
                                       content: WorkoutContent(blocks: [WorkoutBlock(items: [
                                           item("Everything", [(.working, 10, 20, nil), (.working, 10, 20, nil)], at: end),
                                           item("Everything", [(.working, 8, 25, 9)], at: end),
                                       ])]))
        let load = try XCTUnwrap(ThaliaWorkoutLoad.byWorkout([everything], contributions: contributions)[id(1)])
        let facts = ThaliaExport.facts(for: workout(1, end: end, minutes: 30, load: load), timeZone: vienna)
        let muscles = facts.filter { $0.metric == "muscle_load" }
        XCTAssertEqual(muscles.count, 19)
        XCTAssertEqual(ThaliaExport.maxMuscleFacts, 19)
        XCTAssertEqual(Set(muscles.map(\.ref)).count, 19)
        XCTAssertEqual(Set(muscles.map(\.refTitle)).count, 19, "a German name for each muscle")
        XCTAssertEqual(load.hardSets, 3, "each set once, not once per muscle")
    }

    /// Hera joins the details to a workout: a finished workout with no part performed writes none of either.
    func testNoDetailsForAWorkoutWithoutAWorkoutFact() {
        let end = date(2026, 11, 22, 9)
        let nothing = workout(1, template: upper, end: end, minutes: 12, parts: ThaliaParts(strength: false, cardio: false),
                              effort: 6, energy: 3, load: ThaliaWorkoutLoad(hardSets: 0, volumeKg: 0, muscleLoad: [.quads: 0.2]))
        XCTAssertEqual(ThaliaExport.facts(for: nothing, timeZone: vienna), [])
        let byDay = ThaliaExport.factsByDay([nothing], today: "2026-11-22", timeZone: vienna)
        XCTAssertEqual(byDay["2026-11-22"]?.map(\.id), ["training_min-2026-11-22"], "its minutes still count, as before")
        // Only the cardio part performed: the details go with its cardio.done.
        let cardio = workout(2, template: upper, end: end, minutes: 30, parts: ThaliaParts(strength: false, cardio: true, cardioSeconds: 1800),
                             effort: 6)
        XCTAssertEqual(ThaliaExport.facts(for: cardio, timeZone: vienna).map(\.kind), ["cardio.done", "value"])
    }

    /// A sync duplicate never mixes its details into the copy that counts (the latest finished one), not even onto
    /// another day.
    func testDetailsOfASyncDuplicateComeFromOneCopy() throws {
        let late = workout(1, template: upper, end: date(2026, 11, 22, 0, 10), minutes: 50, effort: 0,
                           load: ThaliaWorkoutLoad(hardSets: 12, volumeKg: 4_000, muscleLoad: [.chest: 4]))
        let early = workout(1, template: upper, end: date(2026, 11, 21, 23, 50), minutes: 50, effort: 8, energy: 4,
                            load: ThaliaWorkoutLoad(hardSets: 12, volumeKg: 4_000, muscleLoad: [.chest: 4]))
        for order in [[late, early], [early, late]] {
            let byDay = ThaliaExport.factsByDay(order, today: "2026-11-22", timeZone: vienna)
            XCTAssertNil(byDay["2026-11-21"], "nothing of the older copy on its day")
            let facts = try XCTUnwrap(byDay["2026-11-22"])
            XCTAssertEqual(facts.compactMap(\.metric).sorted(), ["hard_sets", "muscle_load", "training_min", "volume_kg"],
                           "no effort or energy the counted copy doesn't have")
        }
        // Without a counted copy in the window the other one is the workout, details and all.
        let alone = ThaliaExport.factsByDay([early], today: "2026-11-22", timeZone: vienna)
        XCTAssertEqual(alone["2026-11-21"]?.compactMap(\.metric).sorted(),
                       ["energy_before", "hard_sets", "muscle_load", "session_effort", "training_min", "volume_kg"])
    }

    // MARK: The day files

    func testIdsAreStableAcrossTwoRunsAndOldFactsStayTheSame() throws {
        let records = [record(1, end: date(2026, 11, 22, 18, 58)), record(2, end: date(2026, 11, 22, 7, 30))]
        let loads = ThaliaWorkoutLoad.byWorkout(records, contributions: contributions)
        let detailed = [
            workout(1, template: upper, end: records[0].date, minutes: 52, effort: 7, energy: 4, load: loads[id(1)]),
            workout(2, title: "Morning", end: records[1].date, minutes: 31, kind: "gym",
                    parts: ThaliaParts(strength: true, cardio: true, cardioSeconds: 600), effort: 5, load: loads[id(2)]),
            workout(3, title: "Tennis", end: date(2026, 11, 20, 17), minutes: 90, kind: "tennis"),
        ]
        let first = ThaliaExport.factsByDay(detailed, today: "2026-11-22", timeZone: vienna)
        let second = ThaliaExport.factsByDay(detailed.reversed() + [detailed[0]], today: "2026-11-22", timeZone: vienna)
        XCTAssertEqual(first, second, "the same facts and ids, whatever the order and with a sync duplicate")
        XCTAssertTrue(try sync(first))
        let bytes = try Data(contentsOf: dayFile("2026-11-22"))
        XCTAssertFalse(try sync(second, hour: 20), "nothing changed")
        XCTAssertEqual(try Data(contentsOf: dayFile("2026-11-22")), bytes)

        // The same workouts as George 1.x knew them: every old fact keeps its id, ref, title, time and day,
        // and training_min / cardio_min stay exactly as they were.
        let plain = detailed.map { old -> ThaliaWorkout in
            var copy = old
            copy.effort = 0
            copy.energyBefore = 0
            copy.load = nil
            return copy
        }
        let before = ThaliaExport.factsByDay(plain, today: "2026-11-22", timeZone: vienna)
        XCTAssertEqual(Set(first.keys), Set(before.keys), "the same days")
        for (day, facts) in before {
            let now = try XCTUnwrap(first[day])
            for fact in facts {
                let match = try XCTUnwrap(now.first { $0.id == fact.id }, fact.id)
                XCTAssertEqual(match, fact, "unchanged: \(fact.id)")
            }
            let newOnes = now.filter { fact in !facts.contains { $0.id == fact.id } }
            XCTAssertTrue(newOnes.allSatisfy { $0.kind == "value" && !$0.isKnown }, "only new unknown metrics added")
        }
        XCTAssertEqual(first["2026-11-22"]?.first { $0.metric == "training_min" }?.value, 83)
        XCTAssertEqual(first["2026-11-22"]?.first { $0.metric == "cardio_min" }?.value, 10)
        XCTAssertEqual(first["2026-11-22"]?.first { $0.id == "wo-" + id(2).uuidString }?.value, 21)
        XCTAssertEqual(first["2026-11-22"]?.first { $0.id == "cardio-" + id(2).uuidString }?.value, 10)
        XCTAssertEqual(ThaliaExport.refs([ThaliaTemplate(id: upper, title: "Oberkörper A")]).map(\.id), [upper.uuidString, "frei"],
                       "source.json refs as before")
    }

    func testThaliasReaderAcceptsTheFileAndThreeWorkoutsStayFarUnder256KB() throws {
        let end = date(2026, 11, 22, 18)
        let full = ThaliaWorkoutLoad(hardSets: 40, volumeKg: 25_000, muscleLoad: Dictionary(uniqueKeysWithValues:
            MuscleGroup.allCases.enumerated().map { ($0.element, 1.23 + Double($0.offset)) }))
        let workouts = (1...3).map { n in
            workout(n, title: "Ganzkörper mit einem recht langen Namen \(n)", template: upper, end: end.addingTimeInterval(Double(n) * 3600),
                    minutes: 95, parts: ThaliaParts(strength: true, cardio: true, cardioSeconds: 1500), effort: 9, energy: 3, load: full)
        }
        let byDay = ThaliaExport.factsByDay(workouts, fitness: [FitnessDayFacts(day: "2026-11-22", score: 71, strength: 64, consistency: 80)],
                                            today: "2026-11-22", timeZone: vienna)
        let facts = try XCTUnwrap(byDay["2026-11-22"])
        XCTAssertEqual(facts.count, 3 * (2 + 4 + 19) + 2 + 3)
        XCTAssertTrue(try sync(byDay))
        let size = try Data(contentsOf: dayFile("2026-11-22")).count
        XCTAssertLessThan(size, 256 * 1024)
        XCTAssertLessThan(size, 32 * 1024, "far under: \(size) bytes")
        let file = try read("2026-11-22")
        XCTAssertEqual(file.facts, ExchangeFact.sorted(facts), "every fact read back as written")
        XCTAssertEqual(file.facts.filter(\.isKnown).map(\.kind).sorted(),
                       ["cardio.done", "cardio.done", "cardio.done", "value", "value", "workout.done", "workout.done", "workout.done"],
                       "Thalia uses what it used before (and the minutes); the rest it keeps as unknown")
        XCTAssertTrue(file.facts.allSatisfy(\.isFromApp))
    }

    // MARK: Fitness score

    func testFitnessFactsOfADay() throws {
        let facts = ThaliaExport.fitnessFacts(FitnessDayFacts(day: "2026-11-22", score: 72, strength: 64, consistency: 81))
        XCTAssertEqual(facts.map(\.id), ["fitness_score-2026-11-22", "fitness_strength-2026-11-22", "fitness_consistency-2026-11-22"])
        XCTAssertEqual(facts.map(\.metric), ["fitness_score", "fitness_strength", "fitness_consistency"])
        XCTAssertEqual(facts.map(\.title), ["Fitnesswert", "Kraft", "Beständigkeit"])
        XCTAssertEqual(facts.map(\.value), [72, 64, 81])
        for fact in facts {
            XCTAssertEqual(fact.kind, "value")
            XCTAssertEqual(fact.ref, "george-fitness")
            XCTAssertEqual(fact.refTitle, "Fitnesswert")
            XCTAssertEqual(fact.origin, "app")
            XCTAssertNil(fact.at, "a day's figure")
            XCTAssertNil(fact.unit)
            XCTAssertNil(ExchangeMetric.named(fact.metric ?? ""), "plain-string metric")
        }
        let text = String(decoding: try BinisoftExchange.encode(facts[0]), as: UTF8.self)
        XCTAssertEqual(text, #"{"id":"fitness_score-2026-11-22","kind":"value","metric":"fitness_score","origin":"app","#
                       + #""ref":"george-fitness","refTitle":"Fitnesswert","title":"Fitnesswert","value":72}"#)

        XCTAssertEqual(ThaliaExport.fitnessFacts(FitnessDayFacts(day: "2026-11-22", score: nil, strength: 55)).map(\.metric),
                       ["fitness_strength"], "only what there is")
        XCTAssertEqual(ThaliaExport.fitnessFacts(FitnessDayFacts(day: "2026-11-22", score: 101, strength: -1, consistency: 0)).map(\.metric),
                       ["fitness_consistency"], "0–100 only")
        XCTAssertEqual(ThaliaExport.fitnessFacts(FitnessDayFacts(day: "2026-02-30", score: 50)), [], "not a day")
        XCTAssertEqual(ThaliaExport.fitnessFacts(FitnessDayFacts(day: "2026-11-22", score: nil)), [])
    }

    func testFitnessDaysInTheWindowAreWrittenAndRead() throws {
        let fitness = [
            FitnessDayFacts(day: "2026-11-22", score: 72, strength: 64, consistency: 81),
            FitnessDayFacts(day: "2026-11-22", score: 10), // a second entry for the day: the first counts
            FitnessDayFacts(day: "2026-11-21", score: 71),
            FitnessDayFacts(day: "2026-11-23", score: 73), // tomorrow: not yet
            FitnessDayFacts(day: "2026-09-21", score: 60), // 62 days ago: still in
            FitnessDayFacts(day: "2026-09-20", score: 59), // 63 days ago: out
        ]
        let byDay = ThaliaExport.factsByDay([workout(1, template: upper, end: date(2026, 11, 22, 18), minutes: 45)], fitness: fitness,
                                            today: "2026-11-22", timeZone: vienna)
        XCTAssertEqual(Set(byDay.keys), ["2026-11-22", "2026-11-21", "2026-09-21"])
        XCTAssertEqual(byDay["2026-11-22"]?.first { $0.metric == "fitness_score" }?.value, 72)
        XCTAssertEqual(byDay["2026-11-22"]?.map(\.id), ["fitness_consistency-2026-11-22", "fitness_score-2026-11-22",
                                                        "fitness_strength-2026-11-22", "training_min-2026-11-22",
                                                        "wo-" + id(1).uuidString], "day figures first, then by time")
        XCTAssertTrue(try sync(byDay))
        XCTAssertEqual(try read("2026-11-21").facts.map(\.id), ["fitness_score-2026-11-21"], "a day with only the score gets a file")
        XCTAssertEqual(try read("2026-11-22").facts.count, 5)
        XCTAssertEqual(ThaliaExport.factsByDay([], fitness: fitness, today: "2026-11-22", timeZone: vienna),
                       ThaliaExport.factsByDay([], fitness: fitness, today: "2026-11-22", timeZone: vienna), "stable")
    }
}
