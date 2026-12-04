import XCTest
@testable import GeorgeCore

/// Review of the running workout: the watch's recording of a workout that ended on another device.
final class V8LiveLaneTests: XCTestCase {
    let here = "11111111-1111-1111-1111-111111111111"
    let mac = "22222222-2222-2222-2222-222222222222"
    let pad = "33333333-3333-3333-3333-333333333333"
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Ended on another device

    func testTakenOverAndFinishedOnAnIPadInOneImportThrowsTheRecordingAway() {
        // "Continue Here" on the iPad at 0:20, finished there at 0:50; this iPhone sees both at once.
        let claim = t0.addingTimeInterval(1200)
        let end = t0.addingTimeInterval(3000)
        let now = t0.addingTimeInterval(3100)
        let onPad = LiveOwner(id: pad, kind: .pad)
        XCTAssertEqual(WatchOnlyLink.stepAfterEnding(.performed(endedAt: end), owner: onPad, claimedAt: claim,
                                                     recordingSince: t0, localID: here, now: now), .discard)
        // Another iPhone, or a kind this build doesn't know, saves it itself as well.
        XCTAssertEqual(WatchOnlyLink.stepAfterEnding(.performed(endedAt: end), owner: LiveOwner(id: pad, kind: .phone), claimedAt: claim,
                                                     recordingSince: t0, localID: here, now: now), .discard)
        XCTAssertEqual(WatchOnlyLink.stepAfterEnding(.performed(endedAt: end), owner: LiveOwner(id: pad, kind: nil), claimedAt: claim,
                                                     recordingSince: t0, localID: here, now: now), .discard)
    }

    func testEndedFromOutsideOrOnAMacSavesTheRecordingAtTheEnd() {
        let end = t0.addingTimeInterval(3000)
        let now = t0.addingTimeInterval(3100)
        let onPad = LiveOwner(id: pad, kind: .pad)
        // "Start … Anyway" on the iPad claims it as it ends it: nothing was saved to Apple Health there.
        XCTAssertEqual(WatchOnlyLink.stepAfterEnding(.performed(endedAt: end), owner: onPad, claimedAt: now,
                                                     recordingSince: t0, localID: here, now: now), .end(at: end))
        // The same moment (the claim's precision lost on the way): ended from outside too.
        XCTAssertEqual(WatchOnlyLink.stepAfterEnding(.performed(endedAt: end), owner: onPad, claimedAt: end.addingTimeInterval(-0.4),
                                                     recordingSince: t0, localID: here, now: now), .end(at: end))
        // A Mac has no Apple Health: the watch's recording is the workout's there too.
        XCTAssertEqual(WatchOnlyLink.stepAfterEnding(.performed(endedAt: end), owner: LiveOwner(id: mac, kind: .mac),
                                                     claimedAt: t0.addingTimeInterval(1200), recordingSince: t0, localID: here, now: now),
                       .end(at: end))
        // Ended while this iPhone's own claim stands (left running, ended stale elsewhere), or without any claim.
        XCTAssertEqual(WatchOnlyLink.stepAfterEnding(.performed(endedAt: end), owner: LiveOwner(id: here, kind: .phone),
                                                     claimedAt: t0, recordingSince: t0, localID: here, now: now), .end(at: end))
        XCTAssertEqual(WatchOnlyLink.stepAfterEnding(.performed(endedAt: end), owner: nil, claimedAt: nil,
                                                     recordingSince: t0, localID: here, now: now), .end(at: end))
        // Discarded or deleted there: thrown away, as before.
        XCTAssertEqual(WatchOnlyLink.stepAfterEnding(.notDone, owner: onPad, claimedAt: t0.addingTimeInterval(1200),
                                                     recordingSince: t0, localID: here, now: now), .discard)
        XCTAssertEqual(WatchOnlyLink.stepAfterEnding(.deleted, owner: onPad, claimedAt: nil,
                                                     recordingSince: t0, localID: here, now: now), .discard)
    }
}
