import XCTest
@testable import GeorgeCore

/// The best weight for the reps on the watch's open set rows: the phone writes `WatchSet.best`, an
/// optional wire field, so older phones and watches still read each other. Neutral data only.
final class WatchSetBestTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Goblet Squat: a warm-up, a done working set, two open working sets; then a timed plank.
    private func makeContent() -> WorkoutContent {
        let squat = WorkoutItem(name: "Goblet Squat", sets: [
            WorkoutSet(kind: .warmup, targetReps: "10", targetWeight: 10),
            WorkoutSet(targetReps: "8", targetWeight: 20, reps: 8, weight: 20, isDone: true),
            WorkoutSet(targetReps: "8", targetWeight: 20),
            WorkoutSet(targetReps: "6", targetWeight: 22),
        ])
        let plank = WorkoutItem(name: "Plank", mode: .time, sets: [WorkoutSet(targetSeconds: 45)])
        return WorkoutContent(blocks: [WorkoutBlock(items: [squat]), WorkoutBlock(items: [plank])])
    }

    func testBestIsAskedForOpenSetsOnlyAndRoundTrips() throws {
        let content = makeContent()
        var asked: [UUID] = []
        let exercises = WatchLiveState.exercises(from: content, unit: .kg, workoutKind: .gym) { item, set in
            asked.append(set.id)
            // The phone's guards live in its closure; this one answers reps sets that ask for reps.
            guard item.mode == .reps, set.kind != .warmup, let reps = set.targetRepsValue else { return nil }
            return "Best for \(reps) reps: 25 kg"
        }
        let squatSets = content.blocks[0].items[0].sets
        // The done set is never asked; the warm-up and the hold are asked and answer nil.
        XCTAssertEqual(asked, [squatSets[0].id, squatSets[2].id, squatSets[3].id, content.blocks[1].items[0].sets[0].id])
        XCTAssertEqual(exercises[0].sets.map(\.best), [nil, nil, "Best for 8 reps: 25 kg", "Best for 6 reps: 25 kg"])
        XCTAssertEqual(exercises[1].sets.map(\.best), [nil])

        // The whole live state carries it to the watch and back.
        let live = WatchLiveState(sessionID: UUID(), title: "Legs", kind: .gym, startedAt: start, accumulatedSeconds: 0,
                                  resumedAt: start, isPaused: false, restEndsAt: nil, restTotalSeconds: nil,
                                  currentSetID: squatSets[2].id, exercises: exercises,
                                  completedSets: content.completedSets, totalSets: content.totalSets)
        let decoded = try WatchWire.decoder.decode(WatchLiveState.self, from: WatchWire.encoder.encode(live))
        XCTAssertEqual(decoded, live)
        XCTAssertEqual(decoded.exercises[0].sets[2].best, "Best for 8 reps: 25 kg")
        let unpacked = try XCTUnwrap(WatchWire.unpack(WatchWire.pack(live, as: .live), as: WatchLiveState.self))
        XCTAssertEqual(unpacked.exercises[0].sets[3].best, "Best for 6 reps: 25 kg")
    }

    func testSetsWithoutABestEncodeAsBeforeAndOldPayloadsDecode() throws {
        // Without the closure (older call sites) nothing is written.
        let plain = WatchLiveState.exercises(from: makeContent(), unit: .kg)
        XCTAssertTrue(plain.flatMap(\.sets).allSatisfy { $0.best == nil })
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: WatchWire.encoder.encode(plain[0].sets[2])) as? [String: Any])
        XCTAssertNil(json["best"], "no new key for a set without a best")

        // A newer phone's set decodes on this side; an older phone's set (no key) reads nil.
        let set = WatchSet(id: UUID(), index: "2", label: "8 × 20 kg", isDone: false, reps: 8, targetReps: 8, weightKg: 20,
                           best: "Best for 8 reps: 25 kg × 10")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: WatchWire.encoder.encode(set)) as? [String: Any])
        XCTAssertEqual(object["best"] as? String, "Best for 8 reps: 25 kg × 10")
        XCTAssertEqual(try WatchWire.decoder.decode(WatchSet.self, from: WatchWire.encoder.encode(set)), set)
        object.removeValue(forKey: "best")
        let old = try WatchWire.decoder.decode(WatchSet.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(old.best)
        XCTAssertEqual(old.label, set.label)
        XCTAssertEqual(old.weightKg, 20)
    }
}
