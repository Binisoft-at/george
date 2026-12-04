import XCTest
@testable import GeorgeCore

/// Merging copies two devices made: a routine both edited, and records restored twice with one id.
final class MergeDecisionTests: XCTestCase {
    private let made = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func stamp(created: TimeInterval = 0, updated: TimeInterval) -> DuplicateMerge.Stamp {
        DuplicateMerge.Stamp(createdAt: made.addingTimeInterval(created), updatedAt: made.addingTimeInterval(updated))
    }

    // MARK: A routine in two "Stretch & Yoga" folders

    func testRoutineEditedOnBothDevicesKeepsBoth() {
        let kept = stamp(updated: 600)
        let other = stamp(created: 5, updated: 900)
        XCTAssertEqual(DuplicateMerge.outcome(other: other, kept: kept, sameContent: false), .keepBoth)
        XCTAssertEqual(DuplicateMerge.outcome(other: kept, kept: other, sameContent: false), .keepBoth, "the same on every device")
    }

    func testRoutineEditedTheSameWayOnBothStaysOnce() {
        XCTAssertEqual(DuplicateMerge.outcome(other: stamp(updated: 900), kept: stamp(updated: 600), sameContent: true), .takeOther)
        XCTAssertEqual(DuplicateMerge.outcome(other: stamp(updated: 600), kept: stamp(updated: 900), sameContent: true), .keepKept)
    }

    func testRoutineEditedOnOneDeviceTakesThatVersion() {
        let fresh = stamp(updated: 1)
        let edited = stamp(updated: 900)
        XCTAssertEqual(DuplicateMerge.outcome(other: edited, kept: fresh, sameContent: false), .takeOther)
        XCTAssertEqual(DuplicateMerge.outcome(other: fresh, kept: edited, sameContent: false), .keepKept)
        XCTAssertEqual(DuplicateMerge.outcome(other: fresh, kept: stamp(updated: 0), sameContent: false), .keepKept)
    }

    // MARK: Copies made at the same moment

    func testCopiesMadeOnTwoDevicesHaveOneOldest() {
        XCTAssertTrue(DuplicateMerge.keepIsDecided([made, made.addingTimeInterval(5)]))
        XCTAssertTrue(DuplicateMerge.keepIsDecided([made.addingTimeInterval(5), made]))
        XCTAssertTrue(DuplicateMerge.keepIsDecided([made]))
        XCTAssertTrue(DuplicateMerge.keepIsDecided([]))
    }

    func testCopiesRestoredTwiceLeaveTheKeeperOpen() {
        // One backup restored on two devices: the same `createdAt` on both – each device would keep
        // the copy it lists first (its own) and delete the other's.
        XCTAssertFalse(DuplicateMerge.keepIsDecided([made, made]))
        // iCloud rounds the other device's copy to the millisecond.
        XCTAssertFalse(DuplicateMerge.keepIsDecided([made.addingTimeInterval(0.000_4), made]))
        XCTAssertFalse(DuplicateMerge.keepIsDecided([made.addingTimeInterval(9), made, made]))
    }

    func testTwinsNewerThanTheOldestDontMatter() {
        // Every device keeps the oldest and deletes both newer copies.
        XCTAssertTrue(DuplicateMerge.keepIsDecided([made.addingTimeInterval(9), made, made.addingTimeInterval(9)]))
    }

    // MARK: Records sharing an id

    func testKeeperIsTheCopyChangedLast() {
        XCTAssertEqual(DuplicateMerge.keeper([stamp(updated: 10), stamp(updated: 50), stamp(updated: 20)]), 1)
    }

    func testKeeperOfIdenticalCopiesIsTheFirst() {
        XCTAssertEqual(DuplicateMerge.keeper([stamp(updated: 10), stamp(updated: 10)]), 0)
    }

    func testRunningWorkoutAlwaysStays() {
        XCTAssertEqual(DuplicateMerge.keeper([stamp(updated: 10), stamp(updated: 50)], running: [true, false]), 0)
        XCTAssertNil(DuplicateMerge.keeper([stamp(updated: 10), stamp(updated: 50)], running: [true, true]), "two running copies: hands off")
        XCTAssertNil(DuplicateMerge.keeper([]))
    }

    // MARK: A workout restored twice

    private func copy(updated: TimeInterval, performed: Bool = true, started: TimeInterval? = 3_600, active: Double = 3_000) -> DuplicateMerge.SessionCopy {
        DuplicateMerge.SessionCopy(stamp: stamp(updated: updated), isPerformed: performed,
                                   startedAt: started.map { made.addingTimeInterval($0) }, activeSeconds: active)
    }

    func testWeightFixedOnOneCopyLeavesOneWorkout() {
        // Restored on two devices, a weight fixed on one later: the same workout, not two.
        XCTAssertEqual(DuplicateMerge.sessionFates([copy(updated: 10), copy(updated: 900)]), [.delete, .keep])
        XCTAssertEqual(DuplicateMerge.sessionFates([copy(updated: 10), copy(updated: 900), copy(updated: 10)]), [.delete, .keep, .delete],
                       "the two unedited copies don't stay as workouts of their own")
    }

    func testDateMovedOnOneCopyLeavesOneWorkout() {
        XCTAssertEqual(DuplicateMerge.sessionFates([copy(updated: 10), copy(updated: 900, started: 3_600 + 86_400)]), [.delete, .keep])
    }

    func testPerformedCopyStaysOverAPlannedOneTouchedLater() {
        // Done on one device (a run: no sets, the same content); the planned copy on the other was
        // moved or refreshed after.
        let fates = DuplicateMerge.sessionFates([copy(updated: 100), copy(updated: 900, performed: false, started: nil, active: 0)])
        XCTAssertEqual(fates, [.keep, .delete])
    }

    func testDoneTwiceAtOtherTimesIsTwoWorkouts() {
        let fates = DuplicateMerge.sessionFates([copy(updated: 10, started: 3_600, active: 3_000),
                                                 copy(updated: 900, started: 3_600 + 86_400, active: 2_400)])
        XCTAssertEqual(fates, [.ownID, .keep])
        let three = DuplicateMerge.sessionFates([copy(updated: 10, started: 3_600, active: 3_000),
                                                 copy(updated: 900, started: 3_600 + 86_400, active: 2_400),
                                                 copy(updated: 20, started: 3_600, active: 3_000)])
        XCTAssertEqual(three, [.ownID, .keep, .delete], "the third is the first one again")
    }

    func testPlannedCopiesKeepTheOneChangedLast() {
        let planned = { (updated: TimeInterval) in self.copy(updated: updated, performed: false, started: nil, active: 0) }
        XCTAssertEqual(DuplicateMerge.sessionFates([planned(5), planned(50)]), [.delete, .keep])
        XCTAssertNil(DuplicateMerge.sessionFates([]))
    }

    func testNobodyHoldsTheLeaseClaimsIt() {
        XCTAssertEqual(DuplicateMerge.leaseStep(nil, me: "A", now: made, lastImport: made), .claim)
    }

    func testFreshClaimWaitsForTimeAndAnImport() {
        let lease = DuplicateMerge.MergeLease(holder: "A", since: made, renewed: made)
        let later = made.addingTimeInterval(DuplicateMerge.leaseSettle + 1)
        XCTAssertEqual(DuplicateMerge.leaseStep(lease, me: "A", now: made.addingTimeInterval(60), lastImport: made.addingTimeInterval(30)), .wait,
                       "too early: another device's claim may still be on its way")
        XCTAssertEqual(DuplicateMerge.leaseStep(lease, me: "A", now: later, lastImport: made.addingTimeInterval(-5)), .wait,
                       "no import since the claim")
        XCTAssertEqual(DuplicateMerge.leaseStep(lease, me: "A", now: later, lastImport: nil), .wait)
        XCTAssertEqual(DuplicateMerge.leaseStep(lease, me: "A", now: later, lastImport: made.addingTimeInterval(120)), .merge)
    }

    func testOtherHolderMergesAndThisDeviceWaits() {
        let lease = DuplicateMerge.MergeLease(holder: "B", since: made, renewed: made)
        let later = made.addingTimeInterval(DuplicateMerge.leaseSettle * 5)
        XCTAssertEqual(DuplicateMerge.leaseStep(lease, me: "A", now: later, lastImport: later), .wait)
    }

    func testStaleLeaseIsFreeAgain() {
        let lease = DuplicateMerge.MergeLease(holder: "B", since: made, renewed: made.addingTimeInterval(100))
        let stale = made.addingTimeInterval(100 + DuplicateMerge.leaseLifetime + 1)
        XCTAssertEqual(DuplicateMerge.leaseStep(lease, me: "A", now: stale, lastImport: stale), .claim)
        XCTAssertEqual(DuplicateMerge.leaseStep(lease, me: "B", now: stale, lastImport: stale), .claim, "its own old lease is claimed afresh")
        let renewed = DuplicateMerge.MergeLease(holder: "B", since: made, renewed: stale.addingTimeInterval(-60))
        XCTAssertEqual(DuplicateMerge.leaseStep(renewed, me: "B", now: stale, lastImport: stale), .merge, "renewed by merging: still its lease")
    }

    func testLeaseRoundTripsThroughSyncedExtras() {
        var extras = SettingsExtras()
        XCTAssertNil(extras.idMergeLease)
        let lease = DuplicateMerge.MergeLease(holder: "install-1", since: made, renewed: made.addingTimeInterval(30))
        extras.idMergeLease = lease
        XCTAssertEqual(SettingsExtras(data: extras.encoded()).idMergeLease, lease)
        extras.idMergeLease = nil
        XCTAssertNil(extras.idMergeLease)
        XCTAssertTrue(extras.values.isEmpty)
    }
}
