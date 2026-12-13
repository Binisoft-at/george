import XCTest
@testable import GeorgeCore

/// Thalia 1.12 (docs/THALIA.md): a day's training and cardio minutes as `value` facts, and free workouts
/// by kind (`frei-tennis`).
final class ThaliaMinutesTests: XCTestCase {
    let vienna = TimeZone(identifier: "Europe/Vienna")!
    let full = UUID(uuidString: "0A1B2C3D-0000-4000-8000-000000000003")!

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = vienna
        return calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func workout(_ n: Int, title: String = "Full Body", template: UUID?, end: Date, kind: String = "gym", seconds: Double,
                 parts: ThaliaParts? = nil, source: ThaliaWorkout.Source = .george, finished: Bool = true) -> ThaliaWorkout {
        ThaliaWorkout(id: UUID(uuidString: String(format: "5A100000-0000-4000-8000-%012d", n))!, title: title,
                      templateID: template, templateTitle: template == nil ? nil : "Full Body", endedAt: end, isFinished: finished,
                      source: source, parts: parts, kind: kind, activeSeconds: seconds)
    }

    func minutes(_ facts: [ExchangeFact]?, _ metric: String) -> Double? {
        facts?.first { $0.metric == metric }?.value
    }

    // MARK: Minutes of a day

    /// Two workouts on one day, one of them with a strength and a cardio part: the day's minutes are
    /// their durations (rounded as George shows them), the cardio minutes the cardio part.
    func testMinutesOfADayWithTwoWorkoutsOneWithParts() throws {
        let today = "2026-11-22"
        let both = ThaliaParts(strength: true, cardio: true, cardioSeconds: 20 * 60 + 10)
        let byDay = ThaliaExport.factsByDay([
            workout(1, template: full, end: date(2026, 11, 22, 18), seconds: 64 * 60 + 40, parts: both), // 65 min, 20 of it cardio
            workout(2, title: "Morning", template: nil, end: date(2026, 11, 22, 7), seconds: 29 * 60 + 20), // 29 min, gym
        ], today: today, timeZone: vienna)
        let facts = try XCTUnwrap(byDay[today])
        XCTAssertEqual(minutes(facts, "training_min"), 94)
        XCTAssertEqual(minutes(facts, "cardio_min"), 20)

        let training = try XCTUnwrap(facts.first { $0.metric == "training_min" })
        XCTAssertEqual(training, ExchangeFact(id: "training_min-2026-11-22", kind: "value", ref: "training_min",
                                              refTitle: "Trainingsminuten", value: 94, unit: "min", metric: "training_min",
                                              origin: .app))
        let cardio = try XCTUnwrap(facts.first { $0.metric == "cardio_min" })
        XCTAssertEqual(cardio.id, "cardio_min-2026-11-22")
        XCTAssertEqual(cardio.ref, "cardio_min")
        XCTAssertEqual(cardio.refTitle, "Cardio-Minuten")
        XCTAssertEqual(cardio.unit, "min")
        XCTAssertEqual(cardio.kind, "value")
        XCTAssertNil(cardio.at)
        XCTAssertTrue(facts.allSatisfy(\.isKnown))
        // The workouts' own facts are unchanged.
        XCTAssertEqual(facts.filter { $0.metric == nil }.map(\.kind).sorted(), ["cardio.done", "workout.done", "workout.done"])

        let text = String(decoding: try ExchangeDayFile(source: "george", day: today, generatedAt: "2026-11-22T19:00:00+01:00",
                                                        facts: facts).encoded(), as: UTF8.self)
        XCTAssertTrue(text.contains(#"{"id":"training_min-2026-11-22","kind":"value","metric":"training_min","origin":"app","#
                                    + #""ref":"training_min","refTitle":"Trainingsminuten","unit":"min","value":94}"#), text)
    }

    /// A cardio workout without parts is all cardio; a cardio part never counts more than its workout.
    func testCardioMinutesOfWorkoutsWithoutParts() {
        let today = "2026-11-22"
        let byDay = ThaliaExport.factsByDay([
            workout(1, title: "Run", template: nil, end: date(2026, 11, 22, 7), kind: "cardio", seconds: 30 * 60),
            workout(2, title: "Intervals", template: nil, end: date(2026, 11, 22, 8), kind: "hiit", seconds: 15 * 60),
            workout(3, title: "Yoga", template: nil, end: date(2026, 11, 22, 9), kind: "yoga", seconds: 20 * 60),
            workout(4, template: full, end: date(2026, 11, 22, 10), seconds: 10 * 60,
                    parts: ThaliaParts(strength: false, cardio: true, cardioSeconds: 40 * 60)),
        ], today: today, timeZone: vienna)
        XCTAssertEqual(minutes(byDay[today], "training_min"), 75)
        XCTAssertEqual(minutes(byDay[today], "cardio_min"), 55)
    }

    /// Only George's own finished workouts count: one from Apple Health, a planned one and a sync
    /// duplicate add nothing; a day without workouts, or with 0 minutes, gets no minutes fact.
    func testHealthWorkoutsDuplicatesAndEmptyDaysAddNoMinutes() {
        let today = "2026-11-22"
        let byDay = ThaliaExport.factsByDay([
            workout(1, template: full, end: date(2026, 11, 22, 18), seconds: 45 * 60),
            workout(1, template: full, end: date(2026, 11, 22, 18), seconds: 45 * 60), // sync duplicate
            workout(2, title: "Run", template: nil, end: date(2026, 11, 22, 7), kind: "cardio", seconds: 30 * 60, source: .appleHealth),
            workout(3, template: full, end: date(2026, 11, 22, 9), seconds: 50 * 60, finished: false),
            workout(4, title: "Watch", template: full, end: date(2026, 11, 21, 9), seconds: 12, source: .watch), // 0 min
        ], today: today, timeZone: vienna)
        XCTAssertEqual(minutes(byDay[today], "training_min"), 45)
        XCTAssertNil(minutes(byDay[today], "cardio_min"), "no cardio that day")
        XCTAssertEqual(byDay["2026-11-21"]?.map(\.kind), ["workout.done"], "a workout under half a minute: no minutes")
        XCTAssertNil(byDay["2026-11-20"], "a day without workouts")
        XCTAssertEqual(ThaliaExport.factsByDay([], today: today, timeZone: vienna), [:])
    }

    /// The day of the minutes is the day the workout ended, like `workout.done`.
    func testMinutesFollowTheWorkoutsEnd() {
        let late = ISO8601DateFormatter().date(from: "2026-11-22T23:30:00Z")! // 00:30 in Vienna
        let byDay = ThaliaExport.factsByDay([workout(1, template: full, end: late, seconds: 3600)], today: "2026-11-23", timeZone: vienna)
        XCTAssertEqual(Array(byDay.keys), ["2026-11-23"])
        XCTAssertEqual(byDay["2026-11-23"]?.first { $0.metric == "training_min" }?.id, "training_min-2026-11-23")
    }

    /// Minutes are written, then stay byte for byte when nothing changed.
    func testWrittenMinutesAreStable() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("thalia-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("George", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let workouts = [workout(1, template: full, end: date(2026, 11, 22, 18), seconds: 3600),
                        workout(2, title: "Tennis", template: nil, end: date(2026, 11, 22, 11), kind: "tennis", seconds: 5400)]
        func sync(at hour: Int) throws -> Bool {
            try ThaliaExchangeWriter.sync(ThaliaExport.factsByDay(workouts, today: "2026-11-22", timeZone: vienna), source: "george",
                                          appFolder: folder, today: "2026-11-22", now: date(2026, 11, 22, hour), timeZone: vienna)
        }
        XCTAssertTrue(try sync(at: 19))
        let first = try Data(contentsOf: BinisoftExchange.dayFileURL(appFolder: folder, day: "2026-11-22"))
        XCTAssertFalse(try sync(at: 20))
        XCTAssertEqual(try Data(contentsOf: BinisoftExchange.dayFileURL(appFolder: folder, day: "2026-11-22")), first)
        guard case .success(let read) = ExchangeReader.dayFile(first, folder: "George", fileName: "2026-11-22.json") else {
            return XCTFail("unreadable")
        }
        XCTAssertEqual(read.skipped, [])
        // Tennis isn't cardio: no cardio minutes. Facts without a time first, then by time.
        XCTAssertEqual(read.file.facts.map(\.id), ["training_min-2026-11-22", "wo-5A100000-0000-4000-8000-000000000002",
                                                   "wo-5A100000-0000-4000-8000-000000000001"])
        XCTAssertEqual(read.file.facts.first?.value, 150)
        XCTAssertEqual(read.file.facts[1].ref, "frei-tennis")
    }

    // MARK: Free workouts by kind

    func testFreeWorkoutsCarryTheirKind() throws {
        let end = date(2026, 11, 22, 18)
        func fact(_ kind: String) throws -> ExchangeFact {
            try XCTUnwrap(ThaliaExport.fact(for: workout(1, title: "Free", template: nil, end: end, kind: kind, seconds: 0), timeZone: vienna))
        }
        XCTAssertEqual(try fact("tennis").ref, "frei-tennis")
        XCTAssertEqual(try fact("tennis").refTitle, "Frei · Tennis")
        XCTAssertEqual(try fact("mobility").ref, "frei-mobility")
        XCTAssertEqual(try fact("mobility").refTitle, "Frei · Mobility & Prehab")
        XCTAssertEqual(try fact("gym").ref, "frei-gym")
        XCTAssertEqual(try fact("Tennis Drills").ref, "frei-tennis-drills")
        XCTAssertEqual(try fact("Rückenschule").ref, "frei-ruckenschule")
        XCTAssertEqual(try fact("Fußball").ref, "frei-fussball")
        // Without a kind: "frei", as before.
        XCTAssertEqual(try fact("other").ref, "frei")
        XCTAssertEqual(try fact("").ref, "frei")
        XCTAssertEqual(try fact("").refTitle, "Freies Workout")
        // Stable: built twice the same; the id never depends on the kind.
        XCTAssertEqual(try fact("tennis"), try fact("tennis"))
        XCTAssertEqual(try fact("tennis").id, try fact("").id)
        // A template's workouts keep the template as their ref, whatever their kind.
        let templated = try XCTUnwrap(ThaliaExport.fact(for: workout(2, template: full, end: end, kind: "tennis", seconds: 0)))
        XCTAssertEqual(templated.ref, full.uuidString)
        for kind in ["tennis", "Tennis Drills", "Rückenschule", "Fußball", "class", "walking"] {
            let ref = ThaliaExport.freeRef(kind: kind)
            XCTAssertNotNil(ref.range(of: #"^frei-[a-z0-9]+(-[a-z0-9]+)*$"#, options: .regularExpression), ref)
        }
    }

    /// A free workout with parts: both facts carry its kind's ref.
    func testFreeWorkoutWithPartsCarriesTheKindOnBothFacts() {
        let facts = ThaliaExport.facts(for: workout(1, title: "Gym + Run", template: nil, end: date(2026, 11, 22, 18), kind: "gym",
                                                    seconds: 3600, parts: ThaliaParts(strength: true, cardio: true)), timeZone: vienna)
        XCTAssertEqual(facts.map(\.ref), ["frei-gym", "frei-gym"])
        XCTAssertEqual(facts.map(\.refTitle), ["Frei · Gym", "Frei · Gym"])
    }

    /// `source.json`: "frei" and every kind of free workout George has, after the templates.
    func testSourceListsFreeKinds() {
        let refs = ThaliaExport.refs([ThaliaTemplate(id: full, title: "Full Body")],
                                     freeKinds: ["tennis", "gym", "tennis", "other", "", "Tennis Drills", "cardio"])
        XCTAssertEqual(refs.map(\.id), [full.uuidString, "frei", "frei-cardio", "frei-gym", "frei-tennis", "frei-tennis-drills"])
        XCTAssertEqual(refs.map(\.title), ["Full Body", "Freies Workout", "Frei · Cardio", "Frei · Gym", "Frei · Tennis", "Frei · Tennis Drills"])
        XCTAssertTrue(refs.allSatisfy { $0.kind == "workout" })
        XCTAssertEqual(ThaliaExport.refs([]).map(\.id), ["frei"], "without free workouts: as before")
    }
}
