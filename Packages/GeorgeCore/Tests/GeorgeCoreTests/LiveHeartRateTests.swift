import XCTest
@testable import GeorgeCore

final class LiveHeartRateTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testNoUsableReadingIsNil() {
        XCTAssertNil(LiveHeartRate(bpm: nil, receivedAt: now))
        XCTAssertNil(LiveHeartRate(bpm: 0, receivedAt: now))
        XCTAssertNil(LiveHeartRate(bpm: -3, receivedAt: now))
        XCTAssertNil(LiveHeartRate(bpm: .nan, receivedAt: now))
        XCTAssertNil(LiveHeartRate(bpm: .infinity, receivedAt: now))
        XCTAssertEqual(LiveHeartRate(bpm: 147.6, receivedAt: now)?.whole, 148)
    }

    func testFreshForTwentySecondsThenGone() throws {
        let reading = try XCTUnwrap(LiveHeartRate(bpm: 132, receivedAt: now))
        XCTAssertTrue(reading.isFresh(at: now))
        XCTAssertTrue(reading.isFresh(at: now.addingTimeInterval(5)))
        XCTAssertTrue(reading.isFresh(at: now.addingTimeInterval(20)))
        XCTAssertFalse(reading.isFresh(at: now.addingTimeInterval(20.5)))
        XCTAssertFalse(reading.isFresh(at: now.addingTimeInterval(600)))
        // Stamped a moment ahead of this clock: still the reading of now.
        XCTAssertTrue(reading.isFresh(at: now.addingTimeInterval(-2)))
    }

    func testPositionAgainstTheGuide() throws {
        let guide = IntensityRange(low: 140, high: 155)
        XCTAssertNil(try XCTUnwrap(LiveHeartRate(bpm: 150, receivedAt: now)).position(in: nil))
        XCTAssertEqual(try XCTUnwrap(LiveHeartRate(bpm: 139.4, receivedAt: now)).position(in: guide), .below)
        XCTAssertEqual(try XCTUnwrap(LiveHeartRate(bpm: 139.6, receivedAt: now)).position(in: guide), .within)
        XCTAssertEqual(try XCTUnwrap(LiveHeartRate(bpm: 155, receivedAt: now)).position(in: guide), .within)
        XCTAssertEqual(try XCTUnwrap(LiveHeartRate(bpm: 156, receivedAt: now)).position(in: guide), .above)
    }

    func testWording() {
        let guide = IntensityRange(low: 140, high: 155)
        XCTAssertEqual(LiveHeartRate.guideLine(guide, position: .within), "In zone 140–155")
        XCTAssertEqual(LiveHeartRate.guideLine(guide, position: .below), "Below 140–155")
        XCTAssertEqual(LiveHeartRate.guideLine(guide, position: .above), "Above 140–155")
        XCTAssertEqual(LiveHeartRate.guideLine(guide, position: nil), "Guide 140–155")
        XCTAssertEqual(LiveHeartRate.spoken(bpm: 148, guide: guide, position: .within), "Heart rate 148, inside the guide 140–155")
        XCTAssertEqual(LiveHeartRate.spoken(bpm: nil, guide: guide, position: nil), "Heart rate not available, guide 140–155")
        XCTAssertEqual(LiveHeartRate.spoken(bpm: 120, guide: nil, position: nil), "Heart rate 120")
    }

    func testCardioDemoIsOnePageOfPhasesWithGuides() throws {
        let content = WorkoutContent(blocks: LiveCardioDemo.blocks())
        let segments = content.liveSegments()
        XCTAssertEqual(segments.count, 1)
        let segment = try XCTUnwrap(segments.first)
        XCTAssertTrue(segment.isPhases)
        let steps = content.phaseSteps(of: segment)
        // Warm-up, 4 × hard with 3 recoveries between, cool-down.
        XCTAssertEqual(steps.map(\.kind), [.warmUp, .hard, .activeRecovery, .hard, .activeRecovery, .hard, .activeRecovery, .hard, .coolDown])
        XCTAssertEqual(steps.reduce(0) { $0 + $1.seconds }, (5 + 4 * 4 + 3 * 3 + 5) * 60)
        let hard = try XCTUnwrap(steps.first { $0.kind == .hard })
        XCTAssertEqual(content.item(at: hard.ref)?.phase?.heartRate, LiveCardioDemo.hardGuide)
        XCTAssertEqual(content.set(at: hard.ref)?.effectiveLoad, "Level 8")
        XCTAssertEqual(LiveCardioDemo.hardGuide.position(of: LiveCardioDemo.heartRate), .within)
    }
}
