import XCTest
import BinisoftKitCore
@testable import GeorgeCore

/// Training targets read from the Planbasis's own words (PlanBasisTargets.swift). All text is made up.
final class PlanBasisTargetsTests: XCTestCase {
    typealias PT = PlanBasisTargets

    func parsed(_ text: String, title: String = "") -> PT.Parsed { PT.parse(title: title, text: text) }

    // MARK: Sessions a week

    func testSessionsPerWeekInGermanAndEnglish() {
        let cases: [(String, Int?)] = [
            ("Dreimal pro Woche Bewegung", 3),
            ("3x pro Woche Krafttraining", 3),
            ("3 mal die Woche ins Gym", 3),
            ("drei Einheiten Sport", 3),
            ("Zwei Trainingseinheiten pro Woche", 2),
            ("Einmal pro Woche schwimmen", 1),
            ("siebenmal pro Woche bewegen", 7),
            ("viermal wöchentlich laufen", 4),
            ("three times a week", 3),
            ("twice a week strength", 2),
            ("4 sessions per week", 4),
            ("2-3 mal pro Woche Sport", 2),
            ("2 bis 3 Mal pro Woche Training", 2),
            ("An 4 Tagen pro Woche trainieren", 4),
            ("Training 5x/Woche", 5),
            ("alle 2 Tage laufen", 3),
            ("Sport: zehnmal im Monat", nil),
            ("3 mal Sport", nil),
            ("noch einmal lesen", nil),
            ("Täglich Sport", nil),
        ]
        for (text, expected) in cases {
            XCTAssertEqual(parsed(text).sessionsPerWeek, expected, text)
        }
    }

    // MARK: Minutes

    func testMinutesPerSessionAndPerWeek() {
        struct Case { let text: String; let session: Int?; let week: Int? }
        let cases = [
            Case(text: "Dreimal pro Woche Bewegung, je mindestens 30 Minuten.", session: 30, week: nil),
            Case(text: "3x pro Woche jeweils 45 min", session: 45, week: nil),
            Case(text: "150 Minuten pro Woche Ausdauer", session: nil, week: 150),
            Case(text: "150 min/Woche Bewegung", session: nil, week: 150),
            Case(text: "Pro Woche 2 Stunden Sport", session: nil, week: 120),
            Case(text: "Insgesamt 150 Minuten pro Woche, verteilt auf 3 Einheiten", session: nil, week: 150),
            Case(text: "Mindestens 30 Minuten pro Einheit", session: 30, week: nil),
            Case(text: "Jedes Training eine halbe Stunde", session: 30, week: nil),
            Case(text: "Eine Stunde Gym, zweimal pro Woche", session: 60, week: nil),
            Case(text: "1,5 Stunden pro Woche Krafttraining", session: nil, week: 90),
            Case(text: "Eineinhalb Stunden pro Woche Yoga", session: nil, week: 90),
            Case(text: "Twice a week, at least forty five minutes each", session: 45, week: nil),
            Case(text: "Run for half an hour three times a week", session: 30, week: nil),
            Case(text: "an hour of strength training a week", session: nil, week: 60),
            Case(text: "30 bis 45 Minuten laufen, dreimal pro Woche", session: 30, week: nil),
            Case(text: "Zweimal pro Woche 2 Stunden Tennis", session: nil, week: 120),
            Case(text: "Täglich 10 Minuten dehnen", session: nil, week: nil),
            Case(text: "30 minutes a day", session: nil, week: nil),
            Case(text: "Höchstens 45 Minuten", session: nil, week: nil),
            Case(text: "mind. 30 Min. pro Training", session: 30, week: nil),
        ]
        for item in cases {
            let result = parsed(item.text)
            XCTAssertEqual(result.minutesPerSession, item.session, item.text)
            XCTAssertEqual(result.minutesPerWeek, item.week, item.text)
        }
    }

    // MARK: Progressions

    func testProgressions() {
        struct Case { let text: String; let step: Int?; let cap: Int?; let every: Int }
        let cases = [
            Case(text: "Jede Woche fünf Minuten länger, höchstens 45 Minuten.", step: 5, cap: 45, every: 1),
            Case(text: "Jede Woche fuenf Minuten laenger, hoechstens 45 Minuten.", step: 5, cap: 45, every: 1),
            Case(text: "Jede Woche 5 Min. länger. Maximal 60 Minuten.", step: 5, cap: 60, every: 1),
            Case(text: "+5 min pro Woche, bis zu 40 Minuten", step: 5, cap: 40, every: 1),
            Case(text: "Laufzeit jede Woche um 5 Minuten steigern", step: 5, cap: nil, every: 1),
            Case(text: "Alle 2 Wochen 10 Minuten mehr, max. 90 Minuten", step: 10, cap: 90, every: 2),
            Case(text: "Add 5 minutes every week, up to 45 minutes", step: 5, cap: 45, every: 1),
            Case(text: "Increase by 10 minutes each week, at most 60 minutes", step: 10, cap: 60, every: 1),
            Case(text: "5 more minutes each week", step: 5, cap: nil, every: 1),
            Case(text: "Dreimal pro Woche, gerne auch mehr, je 30 Minuten", step: nil, cap: nil, every: 1),
            Case(text: "Nicht mehr als 60 Minuten pro Einheit", step: nil, cap: nil, every: 1),
        ]
        for item in cases {
            let result = parsed(item.text)
            XCTAssertEqual(result.progression?.stepMinutes, item.step, item.text)
            XCTAssertEqual(result.progression?.capMinutes, item.cap, item.text)
            if item.step != nil { XCTAssertEqual(result.progression?.everyWeeks, item.every, item.text) }
        }
        let start = parsed("Start mit 20 Minuten pro Lauf, jede Woche 5 Minuten länger, höchstens 45 Minuten")
        XCTAssertEqual(start.minutesPerSession, 20)
        XCTAssertEqual(start.progression, PT.Progression(stepMinutes: 5, capMinutes: 45))
        XCTAssertNil(start.minutesPerWeek, "a progression's week words don't make its base a week's minutes")
        XCTAssertEqual(parsed("Nicht mehr als 60 Minuten pro Einheit").minutesPerSession, nil, "a cap is no target")
    }

    func testProgressionApplied() {
        let p = PT.Progression(stepMinutes: 5, capMinutes: 45)
        XCTAssertEqual(p.applied(to: 30, weeks: 0), 30)
        XCTAssertEqual(p.applied(to: 30, weeks: 2), 40)
        XCTAssertEqual(p.applied(to: 30, weeks: 10), 45)
        XCTAssertEqual(p.applied(to: 50, weeks: 3), 50, "never below the base")
        XCTAssertEqual(p.applied(to: 30, weeks: -3), 30)
        XCTAssertEqual(PT.Progression(stepMinutes: 10, everyWeeks: 2).applied(to: 20, weeks: 5), 40)
        XCTAssertEqual(p.line, "5 min longer each week, up to 45 min")
        XCTAssertEqual(PT.Progression(stepMinutes: 10, everyWeeks: 2).line, "10 min longer every 2 weeks")
    }

    // MARK: Which sections count

    func testTrainingKeywords() {
        let yes = ["Sport", "Training", "Bewegung", "Krafttraining", "Kraft aufbauen", "Gym", "Laufen", "Joggen", "Rad fahren",
                   "Schwimmen", "Workout", "Run", "Strength", "Cardio", "Ausdauer", "Wintersport", "Fitnessstudio", "Yoga",
                   "Spaziergänge", "Exercise", "Mehr bewegen", "Intervalltraining"]
        for word in yes { XCTAssertTrue(PT.isTrainingRelated(text: word), word) }
        let no = ["Lesen", "Laufende Kosten senken", "Transport", "Kraftstoff sparen", "Runter vom Handy", "Rund um die Uhr",
                  "Radio hören", "Gymnasium", "Geld", "Schlaf vor 23 Uhr", "Gemüse"]
        for word in no { XCTAssertFalse(PT.isTrainingRelated(text: word), word) }
        XCTAssertTrue(PT.isTrainingRelated(ThaliaPlanBasisEntry(id: "a", title: "Gesundheit", text: "Dreimal pro Woche laufen")))
    }

    func testFoldingAndClauses() {
        XCTAssertEqual(PT.fold("Fünf Größen Übung"), "funf grossen ubung")
        let clauses = PT.clauses("Dreimal pro Woche. 1,5 Stunden; max. 45 Minuten\nNeu")
        XCTAssertEqual(clauses.count, 4)
        XCTAssertEqual(clauses[1].first?.number, 1.5)
        XCTAssertEqual(clauses[2].map(\.word), ["max", "45", "minuten"])
        XCTAssertEqual(PT.words("3x/Woche +5"), ["3", "x", "pro", "woche", "plus", "5"])
    }

    // MARK: The week's targets

    var sample: ThaliaPlanBasisFile {
        ThaliaPlanBasisFile(entries: [
            ThaliaPlanBasisEntry(id: "A1", title: "Sport", text: "- Dreimal pro Woche Bewegung, je mindestens 30 Minuten.",
                                 kind: "regel", order: 0),
            ThaliaPlanBasisEntry(id: "B2", title: "Laufen steigern", text: "Jede Woche fünf Minuten länger, höchstens 45 Minuten.",
                                 kind: "progression", from: "2026-12-01", to: "2027-03-31", order: 1),
            ThaliaPlanBasisEntry(id: "C3", title: "Lesen", text: "Jeden Abend 20 Seiten lesen.", kind: "hinweis", order: 2),
        ])
    }

    func testWeeklyMergesAndAppliesTheProgressionFromItsStart() {
        let before = PT.weekly(sample, on: "2026-11-30")
        XCTAssertEqual(before?.sessionsPerWeek, 3)
        XCTAssertEqual(before?.minutesPerSession, 30, "the progression isn't active yet")
        XCTAssertNil(before?.progression)
        XCTAssertEqual(before?.entryIDs, ["A1"])

        let first = PT.weekly(sample, on: "2026-12-07")
        XCTAssertEqual(first?.minutesPerSession, 30, "six days in: no full week yet")
        XCTAssertEqual(first?.entryIDs, ["A1", "B2"])
        XCTAssertEqual(PT.weekly(sample, on: "2026-12-08")?.minutesPerSession, 35)
        XCTAssertEqual(PT.weekly(sample, on: "2026-12-15")?.minutesPerSession, 40)
        let later = PT.weekly(sample, on: "2027-01-20")
        XCTAssertEqual(later?.minutesPerSession, 45, "capped")
        XCTAssertEqual(later?.progression, PT.Progression(stepMinutes: 5, capMinutes: 45))
        XCTAssertEqual(PT.weekly(sample, on: "2027-04-01")?.minutesPerSession, 30, "the progression ended")
        XCTAssertEqual(later?.headings, ["Sport", "Laufen steigern"])
    }

    func testWeeklyWithoutTrainingSections() {
        XCTAssertNil(PT.weekly(nil, on: "2026-12-24"))
        XCTAssertNil(PT.weekly(ThaliaPlanBasisFile(entries: [ThaliaPlanBasisEntry(id: "a", title: "Lesen", text: "Jeden Tag")]),
                               on: "2026-12-24"))
        let vague = PT.weekly(ThaliaPlanBasisFile(entries: [ThaliaPlanBasisEntry(id: "a", title: "Sport", text: "Mehr bewegen")]),
                              on: "2026-12-24")
        XCTAssertNotNil(vague)
        XCTAssertEqual(vague?.hasTargets, false)
        XCTAssertEqual(vague?.sourceLine, "Thalia's Planbasis has no numbers George can count yet.")
    }

    func testProgressionOnAWeeksMinutes() {
        let file = ThaliaPlanBasisFile(entries: [
            ThaliaPlanBasisEntry(id: "a", title: "Ausdauer", text: "120 Minuten pro Woche. Jede Woche 10 Minuten mehr, höchstens 180 Minuten.",
                                 from: "2026-12-01"),
        ])
        XCTAssertEqual(PT.weekly(file, on: "2026-12-22")?.minutesPerWeek, 150)
        XCTAssertNil(PT.weekly(file, on: "2026-12-22")?.minutesPerSession)
    }

    func testProgressionWithoutAStartStaysAtTheBase() {
        let file = ThaliaPlanBasisFile(entries: [
            ThaliaPlanBasisEntry(id: "a", title: "Laufen", text: "Dreimal pro Woche je 20 Minuten, jede Woche 5 Minuten länger"),
        ])
        XCTAssertEqual(PT.weekly(file, on: "2026-12-22")?.minutesPerSession, 20)
        let changed = ThaliaPlanBasisFile(entries: [
            ThaliaPlanBasisEntry(id: "a", title: "Laufen", text: "Dreimal pro Woche je 20 Minuten, jede Woche 5 Minuten länger",
                                 modifiedAt: ExchangeDate.parse("2026-12-01T10:00:00Z")),
        ])
        XCTAssertEqual(PT.weekly(changed, on: "2026-12-22", timeZone: TimeZone(identifier: "UTC")!)?.minutesPerSession, 35)
    }

    func testLines() {
        XCTAssertEqual(PT.Weekly(sessionsPerWeek: 3, minutesPerSession: 30).line, "3 sessions a week, at least 30 min")
        XCTAssertEqual(PT.Weekly(sessionsPerWeek: 3, minutesPerSession: 30).sourceLine,
                       "From Thalia's Planbasis: 3 sessions a week, at least 30 min")
        XCTAssertEqual(PT.Weekly(sessionsPerWeek: 1).line, "1 session a week")
        XCTAssertEqual(PT.Weekly(minutesPerSession: 20).line, "Sessions of at least 20 min")
        XCTAssertEqual(PT.Weekly(minutesPerWeek: 150).line, "150 min a week")
        XCTAssertEqual(PT.Weekly(sessionsPerWeek: 3, minutesPerWeek: 150).line, "3 sessions a week, 150 min a week in total")
        XCTAssertEqual(PT.Weekly().line, "")
    }

    // MARK: AI

    func testAISummary() {
        let json = PT.aiSummary(sample, on: "2026-12-24")
        XCTAssertEqual(json["source"]?.stringValue, "thalia_planbasis")
        XCTAssertEqual(json["health_derived"]?.boolValue, false)
        XCTAssertEqual(json["entries"]?.arrayValue?.count, 2, "only training sections")
        XCTAssertEqual(json["entries"]?[0]?["title"]?.stringValue, "Sport")
        XCTAssertEqual(json["entries"]?[1]?["from"]?.stringValue, "2026-12-01")
        XCTAssertEqual(json["targets"]?["sessions_per_week"]?.intValue, 3)
        XCTAssertEqual(json["targets"]?["min_minutes_per_session"]?.intValue, 45)
        XCTAssertEqual(json["targets"]?["progression"]?["cap_minutes"]?.intValue, 45)
        XCTAssertEqual(json["targets"]?["summary"]?.stringValue, "3 sessions a week, at least 45 min")
        XCTAssertNil(json["this_week"])
        XCTAssertFalse(json.jsonString.contains("Lesen"), "other sections stay out")

        let week = PlanFit.Week(weekStart: "2026-12-21", trainingDays: 2, countedDays: 1, minutes: 70,
                                targets: PT.Weekly(sessionsPerWeek: 3, minutesPerSession: 45))
        let withWeek = PT.aiSummary(sample, on: "2026-12-24", progress: week, adherence: 0.75)
        XCTAssertEqual(withWeek["this_week"]?["sessions_left"]?.intValue, 2)
        XCTAssertEqual(withWeek["this_week"]?["met"]?.boolValue, false)
        XCTAssertEqual(withWeek["weeks_met_share_last_4"]?.doubleValue, 0.75)

        let empty = PT.aiSummary(nil, on: "2026-12-24")
        XCTAssertEqual(empty["entries"]?.arrayValue?.count, 0)
        XCTAssertNotNil(empty["note"])
        XCTAssertEqual(PT.aiSummary(sample, on: "2026-12-24").jsonString, json.jsonString, "the same bytes every time")
    }
}
