import XCTest
@testable import GeorgeCore

/// The score over time: smoothing (α ≈ 0.133 a day), gaps, "Updated with new data", the week's change and
/// the personal baseline.
final class FitnessTrackTests: XCTestCase {
    typealias FS = FitnessScore

    static func result(_ score: Double?, coverage: Double = 0.8, version: String = FS.version, variant: FS.Variant = .full,
                       parts: [FS.Part: Double] = [:]) -> FS.Result {
        let partResults = FS.Part.allCases.map { part in
            FS.PartResult(part: part, points: parts[part], confidence: parts[part] == nil ? 0 : 1,
                          weight: FS.weights(for: .fitness)[part] ?? 0)
        }
        return FS.Result(version: version, variant: variant, goal: .fitness, score: score.map { Int($0.rounded()) }, exactScore: score,
                         coverage: coverage, parts: partResults)
    }

    static func day(_ offset: Int, from start: String = "2026-10-01") -> String {
        BinisoftExchange.day(start, adding: offset) ?? start
    }

    static func days(_ scores: [Double?], coverage: Double = 0.8, from start: String = "2026-10-01") -> [FS.DayResult] {
        scores.enumerated().map { FS.DayResult(day: day($0.offset, from: start), result: result($0.element, coverage: coverage)) }
    }

    func testSmoothingFactorIsAboutAThirteenthADay() {
        XCTAssertEqual(FS.smoothing, 1 - exp(-1.0 / 7), accuracy: 1e-12)
        XCTAssertEqual(FS.smoothing, 0.133, accuracy: 0.001)
    }

    func testAStepMovesTheShownScoreSlowly() throws {
        let track = FS.track(Self.days([60] + Array(repeating: 80, count: 21)))
        XCTAssertEqual(track.count, 22)
        XCTAssertEqual(track[0].shown, 60)
        XCTAssertEqual(track[0].restart, .first)
        XCTAssertEqual(try XCTUnwrap(track[1].shown), 60 + 20 * FS.smoothing, accuracy: 1e-9)
        XCTAssertNil(track[1].restart)
        // After a week about 63 % of the way, after three weeks 95 %.
        XCTAssertEqual(try XCTUnwrap(track[7].shown), 80 - 20 * exp(-1), accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(track[21].shown), 80 - 20 * exp(-3), accuracy: 1e-9)
        XCTAssertEqual(track[21].raw, 80)
        // Never past the target, always moving towards it.
        for (a, b) in zip(track.dropFirst(), track.dropFirst(2)) {
            XCTAssertLessThan(try XCTUnwrap(a.shown), try XCTUnwrap(b.shown))
            XCTAssertLessThan(try XCTUnwrap(b.shown), 80)
        }
        // A steady score stays put.
        XCTAssertTrue(FS.track(Self.days(Array(repeating: 71.4, count: 10))).allSatisfy { $0.shown == 71.4 })
        // One odd day barely moves it.
        let odd = FS.track(Self.days([70, 70, 70, 30, 70]))
        XCTAssertEqual(try XCTUnwrap(odd[3].shownScore), 65)
    }

    func testAGapMovesTheScoreAsQuietDaysWould() throws {
        // Day 0: 50, then nothing for two days, then 80 – the same as three days of 80.
        let gap = FS.track(Self.days([50, nil, nil, 80]))
        let steady = FS.track(Self.days([50, 80, 80, 80]))
        XCTAssertNil(gap[1].shown)
        XCTAssertNil(gap[2].shown)
        XCTAssertEqual(try XCTUnwrap(gap[3].shown), 50 + 30 * (1 - pow(1 - FS.smoothing, 3)), accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(gap[3].shown), try XCTUnwrap(steady[3].shown), accuracy: 1e-9)
        // Days missing from the list count the same as days without a score.
        let sparse = FS.track([FS.DayResult(day: "2026-10-01", result: Self.result(50)), FS.DayResult(day: "2026-10-04", result: Self.result(80))])
        XCTAssertEqual(try XCTUnwrap(sparse[1].shown), try XCTUnwrap(steady[3].shown), accuracy: 1e-9)
        // More than four weeks without a score: it starts again.
        let long = FS.track([FS.DayResult(day: "2026-10-01", result: Self.result(50)), FS.DayResult(day: "2026-11-15", result: Self.result(80))])
        XCTAssertEqual(long[1].shown, 80)
        XCTAssertEqual(long[1].restart, .longGap)
        XCTAssertFalse(long[1].isUpdatedWithNewData)
        // Order and duplicates: sorted by day, the last result given for a day wins.
        let shuffled = FS.track([FS.DayResult(day: "2026-10-02", result: Self.result(10)), FS.DayResult(day: "2026-10-01", result: Self.result(50)),
                                 FS.DayResult(day: "2026-10-02", result: Self.result(80)), FS.DayResult(day: "not a day", result: Self.result(1))])
        XCTAssertEqual(shuffled.map(\.day), ["2026-10-01", "2026-10-02"])
        XCTAssertEqual(try XCTUnwrap(shuffled[1].shown), 50 + 30 * FS.smoothing, accuracy: 1e-9)
    }

    func testNewDataStartsAgainAsUpdatedNotImproved() throws {
        var days = Self.days([60, 60, 60], coverage: 0.55)
        days.append(FS.DayResult(day: Self.day(3), result: Self.result(75, coverage: 0.85)))
        days.append(FS.DayResult(day: Self.day(4), result: Self.result(75, coverage: 0.90)))
        let track = FS.track(days)
        XCTAssertEqual(track[3].shown, 75)
        XCTAssertEqual(track[3].restart, .newData)
        XCTAssertTrue(track[3].isUpdatedWithNewData)
        XCTAssertNil(track[4].restart, "a small rise is no restart")
        // A coverage drop never restarts.
        let drop = FS.track(Self.days([80], coverage: 0.95) + [FS.DayResult(day: Self.day(1), result: Self.result(60, coverage: 0.6))])
        XCTAssertNil(drop[1].restart)
        XCTAssertEqual(try XCTUnwrap(drop[1].shown), 80 - 20 * FS.smoothing, accuracy: 1e-9)
    }

    func testOtherFormulaVersionsAndDaysWithoutAScoreShowNothing() {
        let track = FS.track([FS.DayResult(day: "2026-10-01", result: Self.result(70, version: "gfs-0")),
                              FS.DayResult(day: "2026-10-02", result: Self.result(nil, coverage: 0.3)),
                              FS.DayResult(day: "2026-10-03", result: Self.result(64))])
        XCTAssertNil(track[0].shown)
        XCTAssertNil(track[1].shown)
        XCTAssertNil(track[1].band)
        XCTAssertEqual(track[1].coverage, 0.3)
        XCTAssertEqual(track[2].shown, 64)
        XCTAssertEqual(track[2].restart, .first)
        XCTAssertEqual(track[2].band, .solid)
    }

    func testTheWeeksChangeAndItsArrow() throws {
        let track = FS.track(Self.days((0..<15).map { 60 + Double($0) }))
        XCTAssertNil(track[6].weekChange)
        let change = try XCTUnwrap(track[14].weekChange)
        XCTAssertEqual(change, try XCTUnwrap(track[14].shown) - (try XCTUnwrap(track[7].shown)), accuracy: 1e-9)
        XCTAssertTrue(track[14].showsWeekArrow)
        let flat = FS.track(Self.days([70, 70, 70, 70, 70, 70, 70, 71]))
        XCTAssertEqual(try XCTUnwrap(flat[7].weekChange), FS.smoothing, accuracy: 1e-9)
        XCTAssertFalse(flat[7].showsWeekArrow, "under 2 points: no arrow")
        // Without a score 7 days before: no change.
        let gap = FS.track(Self.days([70, nil, nil, nil, nil, nil, nil, nil, 74]))
        XCTAssertNotNil(gap[8].shown)
        XCTAssertNil(gap[8].weekChange)
    }

    func testTheBaselineIsTheFirst28DaysWithAScore() throws {
        XCTAssertNil(FS.baseline(Self.days([70, 70, 70, 70, 70, 70])), "under a week: none yet")
        let provisional = try XCTUnwrap(FS.baseline(Self.days([60, nil, 62, 64, 66, 68, 70, 72])))
        XCTAssertEqual(provisional.score, (60 + 62 + 64 + 66 + 68 + 70 + 72) / 7, accuracy: 1e-9)
        XCTAssertEqual(provisional.days, 7)
        XCTAssertFalse(provisional.isSettled)
        XCTAssertEqual(provisional.firstDay, "2026-10-01")
        XCTAssertEqual(provisional.lastDay, "2026-10-08")
        // 28 days with a score (days without one don't count), later days don't move it.
        var scores: [Double?] = [nil, nil]
        scores += (0..<28).map { Double(50 + $0 % 5) }
        scores += [nil]
        scores += Array(repeating: 95, count: 30)
        let settled = try XCTUnwrap(FS.baseline(Self.days(scores)))
        XCTAssertTrue(settled.isSettled)
        XCTAssertEqual(settled.days, 28)
        XCTAssertEqual(settled.firstDay, Self.day(2))
        XCTAssertEqual(settled.lastDay, Self.day(29))
        let mean = (0..<28).reduce(0.0) { $0 + Double(50 + $1 % 5) } / 28
        XCTAssertEqual(settled.score, mean, accuracy: 1e-9)
        XCTAssertEqual(settled.rounded, Int(mean.rounded()))
        XCTAssertEqual(settled.version, FS.version)
        XCTAssertEqual(try XCTUnwrap(settled.change(80)), 80 - mean, accuracy: 1e-9)
        XCTAssertNil(settled.change(nil))
        // Another formula's days don't count.
        let old = (0..<10).map { FS.DayResult(day: Self.day($0), result: Self.result(40, version: "gfs-0")) }
        XCTAssertNil(FS.baseline(old))
        // Codable, so the app can keep it.
        let data = try JSONEncoder().encode(settled)
        XCTAssertEqual(try JSONDecoder().decode(FS.Baseline.self, from: data), settled)
    }

    func testWhyItChangedNamesTheTopTwoParts() {
        var old = FS.compute(FitnessScoreTests.person())
        var new = old
        // Shares stay; points move: strength up most, recovery down a bit, cardio a little.
        func set(_ result: inout FS.Result, _ part: FS.Part, _ delta: Double) {
            guard let index = result.parts.firstIndex(where: { $0.part == part }) else { return }
            result.parts[index].points = (result.parts[index].points ?? 0) + delta
        }
        set(&new, .strength, 10)
        set(&new, .recovery, -6)
        set(&new, .cardio, 1)
        let why = FS.whyChanged(from: old, to: new)
        XCTAssertEqual(why.map(\.part), [.strength, .recovery])
        XCTAssertGreaterThan(why[0].points, 0)
        XCTAssertLessThan(why[1].points, 0)
        XCTAssertEqual(FS.whyChanged(from: old, to: old), [])
        old.parts.removeAll { $0.part == .body }
        XCTAssertEqual(FS.whyChanged(from: old, to: new, limit: 5).count, 4, "a part that appears counts as a change")
    }
}
