import XCTest
@testable import GeorgeCore

/// Which times a finished workout's heart rate is read from Apple Health on a device that kept none.
final class HeartRateWindowTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
    private func window(_ from: Double, _ to: Double) -> DateInterval { DateInterval(start: at(from), end: at(to)) }

    func testOneSittingIsReadFromStartToEnd() {
        let windows = MeasuredNumbers.heartRateWindows(healthWorkouts: [], start: start, end: at(70), activeSeconds: 55 * 60)
        XCTAssertEqual(windows, [window(0, 70)], "15 minutes of pauses")
    }

    func testWorkoutContinuedNextDayReadsNothingWithoutItsHealthWorkouts() {
        let windows = MeasuredNumbers.heartRateWindows(healthWorkouts: [], start: start, end: at(24 * 60 + 30), activeSeconds: 60 * 60)
        XCTAssertEqual(windows, [], "the night between the parts isn't the workout's")
    }

    func testContinuedWorkoutIsReadOverItsParts() {
        let parts = [window(24 * 60, 24 * 60 + 25), window(0, 40)]
        let windows = MeasuredNumbers.heartRateWindows(healthWorkouts: parts, start: start, end: at(24 * 60 + 25), activeSeconds: 62 * 60)
        XCTAssertEqual(windows, [window(0, 40), window(24 * 60, 24 * 60 + 25)])
    }

    func testOnePartInHealthIsNotTheWholeWorkout() {
        // The first part wasn't saved to Apple Health: its heart rate would stand for the whole workout.
        let windows = MeasuredNumbers.heartRateWindows(healthWorkouts: [window(24 * 60, 24 * 60 + 25)], start: start,
                                                       end: at(24 * 60 + 25), activeSeconds: 65 * 60)
        XCTAssertEqual(windows, [])
    }

    func testHealthWorkoutOfOneSittingIsUsedAsIs() {
        // Ended at the last set on the watch: a little shorter than George's clock.
        let windows = MeasuredNumbers.heartRateWindows(healthWorkouts: [window(0, 48)], start: start, end: at(52), activeSeconds: 50 * 60)
        XCTAssertEqual(windows, [window(0, 48)])
    }

    func testTimesEnteredByHandAreTheWorkout() {
        XCTAssertEqual(MeasuredNumbers.heartRateWindows(healthWorkouts: [], start: start, end: at(90), activeSeconds: 0), [window(0, 90)])
        XCTAssertEqual(MeasuredNumbers.heartRateWindows(healthWorkouts: [], start: start, end: start, activeSeconds: 0), [])
        XCTAssertEqual(MeasuredNumbers.heartRateWindows(healthWorkouts: [], start: nil, end: at(30), activeSeconds: 600), [])
    }
}
