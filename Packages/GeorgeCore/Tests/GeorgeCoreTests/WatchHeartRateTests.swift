import XCTest
@testable import GeorgeCore

/// The heart-rate guide a cardio phase carries to the watch, and where a reading sits against it.
final class WatchHeartRateTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testReadingsSitBelowInsideOrAboveTheGuide() {
        let guide = IntensityRange(low: 140, high: 155)
        XCTAssertEqual(guide.position(of: 120), .below)
        XCTAssertEqual(guide.position(of: 139.4), .below)
        XCTAssertEqual(guide.position(of: 139.6), .within)
        XCTAssertEqual(guide.position(of: 140), .within)
        XCTAssertEqual(guide.position(of: 155), .within)
        XCTAssertEqual(guide.position(of: 155.4), .within)
        XCTAssertEqual(guide.position(of: 156), .above)
        XCTAssertEqual(IntensityRange(low: 130, high: 130).position(of: 130), .within)
    }

    func testThePhaseCarriesItsGuideBothWaysAndOlderPhonesSendNone() throws {
        let hard = WatchPhase(setID: UUID(), title: "Hard", detail: "Z4 · RPE 7–8 · HR guide 140–155", round: 1, roundCount: 4,
                              startsAt: start, endsAt: start.addingTimeInterval(240), heartRate: IntensityRange(low: 140, high: 155))
        let decoded = try WatchWire.decoder.decode(WatchPhase.self, from: WatchWire.encoder.encode(hard))
        XCTAssertEqual(decoded, hard)
        XCTAssertEqual(decoded.heartRate, IntensityRange(low: 140, high: 155))

        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: WatchWire.encoder.encode(hard)) as? [String: Any])
        json.removeValue(forKey: "heartRate")
        let older = try WatchWire.decoder.decode(WatchPhase.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(older.heartRate)
        XCTAssertEqual(older.title, "Hard")
        XCTAssertEqual(older.detail, hard.detail)
    }

    func testTheDetailDropsTheGuideOnlyWhenTheWatchShowsIt() {
        var phase = WatchPhase(setID: UUID(), title: "Hard", detail: "Z4 · RPE 7–8 · HR guide 140–155 · Level 6",
                               startsAt: start, endsAt: start.addingTimeInterval(240))
        XCTAssertEqual(phase.detailWithoutHeartRate, phase.detail)
        phase.heartRate = IntensityRange(low: 140, high: 155)
        XCTAssertEqual(phase.detailWithoutHeartRate, "Z4 · RPE 7–8 · Level 6")
        phase.detail = "HR guide 140–155"
        XCTAssertEqual(phase.detailWithoutHeartRate, "")
    }
}

/// The watch's demo screens pick the layout they are named after.
final class WatchDemoTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testEveryDemoScreenIsARunningWorkoutThatCodesBothWays() throws {
        for name in WatchDemo.screens {
            let demo = try XCTUnwrap(WatchDemo.screen(name, now: now), name)
            XCTAssertFalse(demo.live.isPaused, name)
            XCTAssertNotNil(demo.live.currentSetID, name)
            XCTAssertGreaterThan(demo.heartRate, 0, name)
            let decoded = try WatchWire.decoder.decode(WatchLiveState.self, from: WatchWire.encoder.encode(demo.live))
            XCTAssertEqual(decoded, demo.live, name)
            let snapshot = demo.snapshot(at: now)
            XCTAssertEqual(snapshot.live, demo.live, name)
            XCTAssertEqual(snapshot.generatedAt, now, name)
            XCTAssertEqual(demo.isRestoredAtLaunch, name == "live-launch", name)
        }
        XCTAssertNil(WatchDemo.screen("home", now: now))
        XCTAssertEqual(WatchDemo.screen("live-launch", now: now)?.live.phaseSchedule?.phases.count,
                       WatchDemo.screen("live-cardio", now: now)?.live.phaseSchedule?.phases.count)
    }

    func testTheCardioDemoRunsTheSecondHardPhaseInsideItsGuide() throws {
        let demo = try XCTUnwrap(WatchDemo.screen("live-cardio", now: now))
        let schedule = try XCTUnwrap(demo.live.phaseSchedule)
        let phase = try XCTUnwrap(schedule.current(at: now.addingTimeInterval(10)))
        XCTAssertEqual(phase.caption, "Hard 2/4")
        XCTAssertEqual(phase.setID, demo.live.currentSetID)
        XCTAssertEqual(phase.heartRate?.position(of: demo.heartRate), .within)
        XCTAssertEqual(phase.detailWithoutHeartRate, "Z4 · RPE 7–8")
        XCTAssertEqual(schedule.next(after: phase)?.title, "Active recovery")
        XCTAssertNil(demo.live.restEndsAt)
    }

    func testTheRestHoldAndSetDemosShowWhatTheyAreNamedAfter() throws {
        let later = now.addingTimeInterval(10)
        let rest = try XCTUnwrap(WatchDemo.screen("live-rest", now: now)).live
        XCTAssertGreaterThan(try XCTUnwrap(rest.restEndsAt), later)
        XCTAssertNil(rest.phaseSchedule)

        let hold = try XCTUnwrap(WatchDemo.screen("live-hold", now: now)).live
        XCTAssertNil(hold.restEndsAt)
        XCTAssertNil(hold.phaseSchedule)
        let holdEnd = try XCTUnwrap(hold.setStartedAt).addingTimeInterval(TimeInterval(try XCTUnwrap(hold.timedSetSeconds)))
        XCTAssertGreaterThan(holdEnd, later)

        let set = try XCTUnwrap(WatchDemo.screen("live-set", now: now)).live
        XCTAssertNil(set.restEndsAt)
        XCTAssertNil(set.setStartedAt)
        XCTAssertNil(set.phaseSchedule)
    }
}
