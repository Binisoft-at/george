import XCTest
import BinisoftKitCore
@testable import GeorgeCore

/// What the app shows of the score (FitnessScore+Overview.swift) and the demo history. Made-up values only.
final class FitnessOverviewTests: XCTestCase {
    typealias FS = FitnessScore
    let vienna = TimeZone(identifier: "Europe/Vienna")!
    var calendar: Calendar { Calendar.training(timeZone: vienna) }

    var now: Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = vienna
        return c.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 18))!
    }

    func testDemoHistoryHasScoresForBothVariants() {
        let demo = FS.demoHistory(today: now, calendar: calendar)
        XCTAssertEqual(demo.full.count, BinisoftExchange.keepDays)
        XCTAssertEqual(demo.georgeOnly.count, BinisoftExchange.keepDays)
        XCTAssertEqual(demo.full.last?.day, "2026-12-24")
        XCTAssertTrue(demo.full.allSatisfy { $0.result.hasScore && $0.result.variant == .full })
        XCTAssertTrue(demo.georgeOnly.allSatisfy { $0.result.hasScore && $0.result.mayLeaveDevice })
        // Slowly improving: the last week is above the first.
        let first = demo.full.prefix(7).compactMap(\.result.exactScore).reduce(0, +) / 7
        let last = demo.full.suffix(7).compactMap(\.result.exactScore).reduce(0, +) / 7
        XCTAssertGreaterThan(last, first)
        // Every part of the full demo has data (the detail screen shows all five).
        XCTAssertEqual(demo.full.last?.result.parts.filter(\.hasData).count, 5)
    }

    func testOverviewOfTheDemo() {
        let demo = FS.demoHistory(today: now, calendar: calendar)
        let overview = FS.Overview(today: "2026-12-24", full: demo.full, georgeOnly: demo.georgeOnly)
        XCTAssertNotNil(overview.fullToday)
        XCTAssertNotNil(overview.shownToday?.shownScore)
        XCTAssertNotNil(overview.georgeOnlyShownToday?.shownScore)
        XCTAssertEqual(overview.baseline?.firstDay, demo.full.first?.day)
        XCTAssertNotNil(overview.changeSinceStart)
        XCTAssertGreaterThan(overview.changeSinceStart ?? 0, 0)
        XCTAssertEqual(overview.exchange.count, BinisoftExchange.keepDays)
        XCTAssertEqual(overview.exchange.last?.day, "2026-12-24")
        XCTAssertNotNil(overview.exchange.last?.score)
    }

    func testOverviewKeepsTheStoredBaselineAndPastExchangeDays() {
        let demo = FS.demoHistory(today: now, calendar: calendar)
        let stored = FS.Baseline(score: 40, firstDay: "2026-08-01", lastDay: "2026-08-28", days: 28)
        let pastDay = FS.ExchangeDay(day: "2026-12-20", score: 11, strength: 12, consistency: 13)
        let todayStored = FS.ExchangeDay(day: "2026-12-24", score: 1)
        let overview = FS.Overview(today: "2026-12-24", full: demo.full, georgeOnly: demo.georgeOnly, storedBaseline: stored,
                                   storedExchange: [pastDay, todayStored])
        XCTAssertEqual(overview.baseline, stored)
        XCTAssertEqual(overview.exchange.first { $0.day == "2026-12-20" }, pastDay)
        XCTAssertNotEqual(overview.exchange.first { $0.day == "2026-12-24" }?.score, 1)
    }

    /// The change since the start comes from the numbers as shown: 78.6 shows as 79, a start of 70.4 as 70,
    /// so the change is +9 (not the 8.2 → 8 of the unrounded values).
    func testChangeSinceStartAddsUpWithTheShownNumbers() {
        var overview = FS.Overview(today: "2026-12-24", full: [], georgeOnly: [])
        overview.fullTrack = [FS.ShownDay(day: "2026-12-24", raw: 80, shown: 78.6, coverage: 0.85)]
        overview.baseline = FS.Baseline(score: 70.4, firstDay: "2026-10-01", lastDay: "2026-10-28", days: 28)
        XCTAssertEqual(overview.shownToday?.shownScore, 79)
        XCTAssertEqual(overview.baseline?.rounded, 70)
        XCTAssertEqual(overview.changeSinceStart, 9)
        // A start of 70.5 shows as 71: then +8.
        overview.baseline = FS.Baseline(score: 70.5, firstDay: "2026-10-01", lastDay: "2026-10-28", days: 28)
        XCTAssertEqual(overview.changeSinceStart, (overview.shownToday?.shownScore ?? 0) - (overview.baseline?.rounded ?? 0))
        XCTAssertEqual(overview.changeSinceStart, 8)
        // No shown score today: no change.
        overview.fullTrack = [FS.ShownDay(day: "2026-12-24", raw: nil, shown: nil, coverage: 0.2)]
        XCTAssertNil(overview.changeSinceStart)
    }

    func testEmptyOverview() {
        let overview = FS.Overview(today: "2026-12-24", full: [], georgeOnly: [])
        XCTAssertNil(overview.fullToday)
        XCTAssertNil(overview.shownToday)
        XCTAssertNil(overview.baseline)
        XCTAssertNil(overview.changeSinceStart)
        XCTAssertNil(overview.whyLine)
        XCTAssertTrue(overview.exchange.isEmpty)
    }

    func testWhyLine() {
        XCTAssertEqual(FS.whyLine([FS.PartChange(part: .strength, points: 2.4), FS.PartChange(part: .cardio, points: -1.2)]),
                       "Strength up 2 · Cardio down 1")
        XCTAssertNil(FS.whyLine([FS.PartChange(part: .body, points: 0.3)]))
        XCTAssertNil(FS.whyLine([]))
    }

    func testWeekWhyNeedsBothDays() {
        let demo = FS.demoHistory(today: now, calendar: calendar)
        XCTAssertFalse(FS.weekWhy(demo.full, today: "2026-12-24").isEmpty)
        XCTAssertTrue(FS.weekWhy(Array(demo.full.suffix(3)), today: "2026-12-24").isEmpty)
    }
}
