import XCTest
@testable import GeorgeCore

/// The finish screen's name for a new template, from the sets per body region.
final class WorkoutNameTests: XCTestCase {
    func testDeadliftDayIsLowerBodyNotCore() {
        // Deadlift (lower back, hamstrings, glutes) plus kettlebell swings: three muscles tie.
        let sets: [MuscleGroup: Double] = [.lowerBack: 3, .hamstrings: 5, .glutes: 5]
        XCTAssertEqual(MuscleGroup.workoutName(for: sets), "Lower Body")
    }

    func testTheSampleFullDayIsFullBody() {
        // The sample program's FULL day: deadlift, pull-ups, push-ups, swings, Russian twists.
        let sets: [MuscleGroup: Double] = [.lowerBack: 3, .hamstrings: 5, .glutes: 5, .lats: 4.5, .biceps: 3, .chest: 3,
                                           .triceps: 3, .abs: 2, .obliques: 2]
        XCTAssertEqual(MuscleGroup.workoutName(for: sets), "Full Body")
    }

    func testOneRegionNamesItself() {
        XCTAssertEqual(MuscleGroup.workoutName(for: [.chest: 4, .lats: 4, .shoulders: 3]), "Upper Body")
        XCTAssertEqual(MuscleGroup.workoutName(for: [.abs: 3, .obliques: 2]), "Core")
        XCTAssertEqual(MuscleGroup.workoutName(for: [.quads: 4, .glutes: 4, .abs: 2]), "Lower Body", "8 of 10 sets")
    }

    func testEvenSplitAndNothing() {
        XCTAssertEqual(MuscleGroup.workoutName(for: [.chest: 5, .quads: 5]), "Full Body")
        XCTAssertNil(MuscleGroup.workoutName(for: [:]))
        XCTAssertNil(MuscleGroup.workoutName(for: [.chest: 0]))
    }

    func testTheSameAnswerEveryTime() {
        // Built in different orders, the dictionary iterates differently; the name doesn't change.
        let a: [MuscleGroup: Double] = [.lowerBack: 3, .hamstrings: 3, .glutes: 3, .chest: 6]
        var b: [MuscleGroup: Double] = [:]
        for muscle in [MuscleGroup.chest, .glutes, .hamstrings, .lowerBack] { b[muscle] = a[muscle] }
        XCTAssertEqual(MuscleGroup.workoutName(for: a), MuscleGroup.workoutName(for: b))
        XCTAssertEqual(MuscleGroup.workoutName(for: a), "Full Body", "lower 6, upper 6, core 3")
    }
}
