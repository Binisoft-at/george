import XCTest
@testable import GeorgeCore

/// Next time's weights come from last time; every set can show the best weight done for its reps.
final class RepRecordsTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_790_000_000)

    private func performed(_ name: String, _ sets: [(reps: Int, kg: Double)], kind: SetKind = .working) -> WorkoutItem {
        WorkoutItem(name: name, sets: sets.map { WorkoutSet(kind: kind, targetReps: "\($0.reps)", reps: $0.reps, weight: $0.kg, isDone: true) })
    }

    // MARK: Rep records

    func testBestIsTheHeaviestWeightForAtLeastTheReps() throws {
        var index = RepRecordIndex()
        let squat = performed("Squat", [(5, 100), (8, 90), (3, 110)])
        index.add(WorkoutContent(blocks: [WorkoutBlock(items: [squat])]), date: day)
        let key = squat.exerciseKey
        XCTAssertEqual(index.best(for: key, reps: 5)?.weightKg, 100)
        XCTAssertEqual(index.best(for: key, reps: 4)?.weightKg, 100, "5 reps count for 4")
        XCTAssertEqual(index.best(for: key, reps: 3)?.weightKg, 110)
        XCTAssertEqual(index.best(for: key, reps: 1)?.weightKg, 110)
        XCTAssertEqual(index.best(for: key, reps: 8)?.weightKg, 90)
        XCTAssertNil(index.best(for: key, reps: 9))
        XCTAssertNil(index.best(for: key, reps: 0))
        XCTAssertNil(index.best(for: "name:bench press", reps: 5))

        let best = try XCTUnwrap(index.best(for: key, reps: 4))
        XCTAssertEqual(best.label(forReps: 4, unit: .kg), "Best for 4 reps: 100 kg × 5")
        XCTAssertEqual(index.best(for: key, reps: 5)?.label(forReps: 5, unit: .kg), "Best for 5 reps: 100 kg")
        XCTAssertEqual(index.best(for: key, reps: 1)?.label(forReps: 1, unit: .kg), "Best for 1 rep: 110 kg × 3")
    }

    func testLaterWorkoutsRaiseTheRecordAndTiesKeepTheFirstDate() {
        var index = RepRecordIndex()
        let first = performed("Bench Press", [(8, 60)])
        index.add(WorkoutContent(blocks: [WorkoutBlock(items: [first])]), date: day)
        let later = day.addingTimeInterval(7 * 86_400)
        index.add(WorkoutContent(blocks: [WorkoutBlock(items: [performed("Bench Press", [(8, 60), (6, 57.5)])])]), date: later)
        XCTAssertEqual(index.best(for: first.exerciseKey, reps: 8)?.date, day, "matched, not beaten")
        XCTAssertEqual(index.best(for: first.exerciseKey, reps: 6)?.weightKg, 60, "8 reps at 60 beats 6 at 57.5")
        index.add(WorkoutContent(blocks: [WorkoutBlock(items: [performed("Bench Press", [(8, 62.5)])])]), date: later)
        XCTAssertEqual(index.best(for: first.exerciseKey, reps: 8)?.weightKg, 62.5)
        XCTAssertEqual(index.best(for: first.exerciseKey, reps: 8)?.date, later)
    }

    func testOnlyDoneWeightedRepSetsOfExercisesCount() {
        var index = RepRecordIndex()
        var undone = WorkoutItem(name: "Row", sets: [WorkoutSet(targetReps: "10", targetWeight: 200)])
        undone.sets.append(WorkoutSet(targetReps: "10", reps: 10, weight: 50, isDone: true))
        let warmups = performed("Row", [(10, 150)], kind: .warmup)
        let timed = WorkoutItem(name: "Row", mode: .time, sets: [WorkoutSet(reps: 10, weight: 300, isDone: true)])
        let band = WorkoutItem(name: "Row", sets: [WorkoutSet(reps: 10, weight: 400, isDone: true)], equipment: "Band")
        let bodyweight = WorkoutItem(name: "Row", sets: [WorkoutSet(reps: 20, isDone: true)])
        index.add(WorkoutContent(blocks: [WorkoutBlock(items: [undone, warmups, timed, band, bodyweight])]), date: day)
        XCTAssertEqual(index.best(for: undone.exerciseKey, reps: 1)?.weightKg, 50)
        XCTAssertNil(index.best(for: undone.exerciseKey, reps: 11))
    }

    func testTestWeeksCount() {
        var index = RepRecordIndex()
        var content = WorkoutContent(blocks: [WorkoutBlock(items: [performed("Deadlift", [(1, 180)])])])
        content.origin = SessionOrigin(programWeek: 6, weekKind: .test)
        index.add(content, date: day)
        XCTAssertEqual(index.best(for: "name:deadlift", reps: 1)?.weightKg, 180)
    }

    // MARK: Next time starts from last time

    private let lastTime = [
        WorkoutSet(kind: .warmup, reps: 8, weight: 40, isDone: true),
        WorkoutSet(reps: 8, weight: 82.5, isDone: true),
        WorkoutSet(reps: 7, weight: 82.5, isDone: true),
        WorkoutSet(targetReps: "8", targetWeight: 80, isDone: true),
    ]

    private func planned(week: WeekKind?) -> WorkoutContent {
        let item = WorkoutItem(name: "Squat", sets: [WorkoutSet(kind: .warmup, targetReps: "8", targetWeight: 30)]
                               + (0..<3).map { _ in WorkoutSet(targetReps: "8", targetWeight: 75) } + [WorkoutSet(targetReps: "8")])
        var content = WorkoutContent(blocks: [WorkoutBlock(items: [item])])
        if let week { content.origin = SessionOrigin(programWeek: 3, weekKind: week) }
        return content
    }

    func testLastTimeReplacesPlannedWeightsInANormalWeek() {
        for week in [nil, WeekKind.normal] {
            var content = planned(week: week)
            content.applyPrevious { _ in self.lastTime }
            // Warm-up from the warm-up; working sets pair in order; a set ticked without typing
            // counts with its planned weight; a fourth set takes the last one done.
            XCTAssertEqual(content.allItems[0].sets.map(\.targetWeight), [40, 82.5, 82.5, 80, 80], "week \(String(describing: week))")
            XCTAssertEqual(content.allItems[0].sets.map(\.targetReps), ["8", "8", "8", "8", "8"], "reps stay as planned")
        }
    }

    func testDeloadAndTestWeeksKeepTheirPlannedWeights() {
        for week in [WeekKind.deload, .test] {
            var content = planned(week: week)
            content.applyPrevious { _ in self.lastTime }
            XCTAssertEqual(content.allItems[0].sets.map(\.targetWeight), [30, 75, 75, 75, 80], "\(week): only the empty set is filled")
        }
    }

    func testNothingFromLastTimeKeepsThePlan() {
        var content = planned(week: .normal)
        content.applyPrevious { _ in nil }
        XCTAssertEqual(content.allItems[0].sets.map(\.targetWeight), [30, 75, 75, 75, nil])
        content.applyPrevious { _ in [WorkoutSet(reps: 12, isDone: true)] }
        XCTAssertEqual(content.allItems[0].sets.map(\.targetWeight), [30, 75, 75, 75, nil], "bodyweight last time: no weight to take")
    }
}
