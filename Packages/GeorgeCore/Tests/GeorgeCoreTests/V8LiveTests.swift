import XCTest
@testable import GeorgeCore

/// v8 Lane B: live cardio phases – pages, chaining, catch-up after the app slept, skip and stop –
/// the 38-minute pace, the finish status of part sessions, the coach's phase lines and the watch
/// protocol (skip, phase schedule, week labels). Neutral data only.
final class V8LiveTests: XCTestCase {
    // MARK: - Fixtures

    private func phaseItem(_ kind: PhaseKind, minutes: Int, sets count: Int = 1, rpe: IntensityRange? = nil, notes: String? = nil) -> WorkoutItem {
        WorkoutItem(name: "Bike", kind: .cardio, mode: .time,
                    sets: (0..<count).map { _ in WorkoutSet(targetSeconds: minutes * 60) },
                    restSeconds: 0, notes: notes, phase: CardioPhase(kind: kind, rpe: rpe))
    }

    /// 8 min warm-up, 4 × 4 min hard with 3 min active recovery between, 5 min cool-down.
    private func fourByFour(part: WorkoutPart? = .cardio) -> [WorkoutBlock] {
        [
            WorkoutBlock(section: "CARDIO", items: [phaseItem(.warmUp, minutes: 8)], part: part),
            WorkoutBlock(section: "CARDIO", style: .interval, rounds: 4, restAfterRoundSeconds: 0,
                         items: [phaseItem(.hard, minutes: 4, sets: 4, rpe: IntensityRange(low: 7, high: 8)),
                                 phaseItem(.activeRecovery, minutes: 3, sets: 3)],
                         part: part, roundRest: .betweenRounds),
            WorkoutBlock(section: "CARDIO", items: [phaseItem(.coolDown, minutes: 5)], part: part),
        ]
    }

    private func strengthBlock() -> WorkoutBlock {
        WorkoutBlock(section: "STRENGTH",
                     items: [WorkoutItem(name: "Goblet Squat", sets: [WorkoutSet(targetReps: "8"), WorkoutSet(targetReps: "8")], restSeconds: 90)],
                     part: .strength)
    }

    /// Strength, then the 4 × 4.
    private func partSession() -> WorkoutContent {
        WorkoutContent(blocks: [strengthBlock()] + fourByFour())
    }

    /// The phase sets in the order they run.
    private func phaseIDs(_ content: WorkoutContent) -> [UUID] {
        content.phaseSteps().map(\.setID)
    }

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - Pages and chaining

    func testConsecutivePhaseBlocksOfOnePartAreOnePage() {
        let content = partSession()
        XCTAssertEqual(content.liveSegments(), [.block(0), .phases([1, 2, 3])])
        XCTAssertEqual(content.liveSegment(ofBlock: 2), .phases([1, 2, 3]))
        // A phase warm-up of the strength part is a page of its own, never chained into the cardio.
        var withWarmUp = content
        withWarmUp.blocks.insert(WorkoutBlock(items: [phaseItem(.warmUp, minutes: 5)], part: .strength, role: .warmUp), at: 0)
        XCTAssertEqual(withWarmUp.liveSegments(), [.phases([0]), .block(1), .phases([2, 3, 4])])
        // Plain workouts: one page per block, as before.
        let plain = WorkoutContent(blocks: [strengthBlock(), strengthBlock()].map { var b = $0; b.part = nil; return b })
        XCTAssertEqual(plain.liveSegments(), [.block(0), .block(1)])
    }

    func testPhasesChainWarmUpHardRecoveryAlternatelyThenCoolDown() {
        let content = partSession()
        var kinds: [PhaseKind] = []
        guard var ref = content.locate(setID: phaseIDs(content)[0]) else { return XCTFail("no warm-up") }
        kinds.append(content.item(at: ref)?.phase?.kind ?? .easy)
        while let next = content.chainedPhase(after: ref) {
            kinds.append(content.item(at: next)?.phase?.kind ?? .easy)
            ref = next
        }
        XCTAssertEqual(kinds, [.warmUp, .hard, .activeRecovery, .hard, .activeRecovery, .hard, .activeRecovery, .hard, .coolDown])
        // A skipped phase is passed over; the chain never goes back to an earlier open one.
        var skipped = content
        let ids = phaseIDs(content)
        skipped.skipSet(id: ids[2], at: start)
        let afterHard = skipped.chainedPhase(after: skipped.locate(setID: ids[1])!)
        XCTAssertEqual(afterHard.flatMap { skipped.set(at: $0)?.id }, ids[3])
        XCTAssertNil(content.chainedPhase(after: content.locate(setID: ids.last!)!), "the segment ends with the cool-down")
        // An exercise never chains.
        XCTAssertNil(content.chainedPhase(after: WorkoutContent.SetRef(blockIndex: 0, itemIndex: 0, setIndex: 0)))
    }

    // MARK: - Catch-up

    func testCatchUpTicksThreePhasesThatEndedWhileSuspended() {
        var content = partSession()
        let ids = phaseIDs(content)
        content.updateSet(id: ids[0]) { $0.startedAt = self.start }
        let warmUpEnd = start.addingTimeInterval(480)
        // Warm-up (8:00), hard 1 (4:00) and recovery 1 (3:00) are over; 1:40 into hard 2.
        let now = warmUpEnd.addingTimeInterval(240 + 180 + 100)
        let result = PhaseChain.catchUp(content, runningSetID: ids[0], endsAt: warmUpEnd, now: now)
        XCTAssertEqual(result.ticks.map(\.setID), Array(ids[0..<3]))
        XCTAssertEqual(result.ticks.map(\.doneAt), [warmUpEnd, warmUpEnd.addingTimeInterval(240), warmUpEnd.addingTimeInterval(420)])
        XCTAssertEqual(result.ticks.map(\.startedAt), [start, warmUpEnd, warmUpEnd.addingTimeInterval(240)])
        XCTAssertEqual(result.ticks.map(\.seconds), [480, 240, 180])
        XCTAssertEqual(result.current, PhaseChain.Running(setID: ids[3], startedAt: warmUpEnd.addingTimeInterval(420),
                                                          endsAt: warmUpEnd.addingTimeInterval(660)))
        PhaseChain.apply(result.ticks, to: &content)
        XCTAssertEqual(content.completedSets, 3)
        XCTAssertEqual(content.set(id: ids[1])?.doneAt, warmUpEnd.addingTimeInterval(240))
        XCTAssertEqual(content.set(id: ids[1])?.seconds, 240)
        XCTAssertNil(content.set(id: ids[1])?.outcome)
    }

    func testNoCatchUpWhilePausedRunningOrLeftForHours() {
        let content = partSession()
        let id = phaseIDs(content)[0]
        let end = start.addingTimeInterval(480)
        let paused = PhaseChain.catchUp(content, runningSetID: id, endsAt: end, now: end.addingTimeInterval(600), isPaused: true)
        XCTAssertTrue(paused.ticks.isEmpty)
        XCTAssertNil(paused.current)
        let left = PhaseChain.catchUp(content, runningSetID: id, endsAt: end, now: end.addingTimeInterval(PhaseChain.catchUpLimit + 1))
        XCTAssertTrue(left.ticks.isEmpty)
        XCTAssertNil(left.current)
        // Still running: nothing ticked, the phase runs on.
        let running = PhaseChain.catchUp(content, runningSetID: id, endsAt: end, now: start.addingTimeInterval(100))
        XCTAssertTrue(running.ticks.isEmpty)
        XCTAssertEqual(running.current?.setID, id)
        // A strength exercise never runs as a phase.
        let exercise = content.blocks[0].items[0].sets[0].id
        XCTAssertTrue(PhaseChain.catchUp(content, runningSetID: exercise, endsAt: end, now: end.addingTimeInterval(60)).ticks.isEmpty)
    }

    func testCatchUpNeverCrossesTheEndOfItsSegment() {
        // A strength warm-up phase, the strength block, then the cardio: hours later only the warm-up ends.
        var content = partSession()
        content.blocks.insert(WorkoutBlock(items: [phaseItem(.warmUp, minutes: 5)], part: .strength, role: .warmUp), at: 0)
        let warmUp = content.blocks[0].items[0].sets[0].id
        let end = start.addingTimeInterval(300)
        let result = PhaseChain.catchUp(content, runningSetID: warmUp, endsAt: end, now: end.addingTimeInterval(3_600))
        XCTAssertEqual(result.ticks.map(\.setID), [warmUp])
        XCTAssertNil(result.current)
        // The whole 4 × 4 left to run out: every phase ticked, the cool-down last, nothing after it.
        let cardio = partSession()
        let ids = phaseIDs(cardio)
        let all = PhaseChain.catchUp(cardio, runningSetID: ids[0], endsAt: end, now: end.addingTimeInterval(3_000))
        XCTAssertEqual(all.ticks.map(\.setID), ids)
        XCTAssertNil(all.current)
        XCTAssertEqual(all.ticks.last?.doneAt, end.addingTimeInterval(2280 - 480))
    }

    func testScheduleCoversTheRestOfTheSegmentWithClockTimes() {
        let content = partSession()
        let ids = phaseIDs(content)
        let end = start.addingTimeInterval(240)
        let schedule = PhaseChain.schedule(content, runningSetID: ids[1], endsAt: end)
        XCTAssertEqual(schedule.map(\.setID), Array(ids[1...]))
        XCTAssertEqual(schedule.first?.startsAt, start)
        XCTAssertEqual(schedule[1].startsAt, end)
        XCTAssertEqual(schedule[1].kind, .activeRecovery)
        XCTAssertEqual(schedule[2].round, 2)
        XCTAssertEqual(schedule[2].roundCount, 4)
        XCTAssertEqual(schedule.last?.endsAt, end.addingTimeInterval(3 * 180 + 3 * 240 + 300))
        XCTAssertEqual(PhaseChain.schedule(content, runningSetID: ids[1], endsAt: end, limit: 3).count, 3)
        XCTAssertTrue(PhaseChain.schedule(content, runningSetID: content.blocks[0].items[0].sets[0].id, endsAt: end).isEmpty)
    }

    // MARK: - Skip and stop

    func testSkippedAndStoppedPhasesAreClosedNeverDoneAndNeverDueAgain() {
        var content = partSession()
        let ids = phaseIDs(content)
        content.stopSet(id: ids[0], elapsedSeconds: 130, at: start)
        content.skipSet(id: ids[1], at: start)
        XCTAssertEqual(content.set(id: ids[0])?.outcome, .stopped)
        XCTAssertEqual(content.set(id: ids[0])?.seconds, 130)
        XCTAssertEqual(content.set(id: ids[1])?.outcome, .skipped)
        XCTAssertFalse(content.set(id: ids[0])?.isDone ?? true)
        XCTAssertFalse(content.set(id: ids[1])?.isDone ?? true)
        XCTAssertEqual(content.completedSets, 0)
        // Everything else done: nothing is due, the plan never wraps back to the closed phases.
        for b in content.blocks.indices {
            for i in content.blocks[b].items.indices {
                for set in content.blocks[b].items[i].sets where !set.isClosed { content.toggleSet(id: set.id, at: start) }
            }
        }
        XCTAssertNil(content.nextPendingSet())
        XCTAssertNil(content.nextPendingSet(after: content.locate(setID: ids.last!)))
        // A stopped phase that ran counts as worked; the plain "stopped early" rule still holds.
        var stoppedOnly = partSession()
        stoppedOnly.stopSet(id: phaseIDs(stoppedOnly)[0], elapsedSeconds: 60, at: start)
        XCTAssertTrue(stoppedOnly.hasWorkedSets)
        XCTAssertTrue(RunningWorkout.endedStatusIsPartial(stoppedOnly))
        var stoppedAtZero = partSession()
        stoppedAtZero.stopSet(id: phaseIDs(stoppedAtZero)[0], elapsedSeconds: 0, at: start)
        XCTAssertFalse(RunningWorkout.endedStatusIsPartial(stoppedAtZero))
    }

    func testClosingAPartMovesOnFromTheDueSetAndAPausedScheduleStandsStill() {
        // "Finish strength now" on the second set: the plan moves on from it to the cardio's first phase.
        var content = partSession()
        let strength = content.blocks[0].items[0].sets.map(\.id)
        content.toggleSet(id: strength[0], at: start)
        let due = content.locate(setID: strength[1])
        content.skipOpenSets(in: .strength, at: start)
        XCTAssertEqual(content.nextPendingSet(after: due).flatMap { content.set(at: $0)?.id }, phaseIDs(content)[0])
        XCTAssertEqual(content.set(id: strength[0])?.isDone, true, "a done set stays done")
        // "Skip cardio" while a strength set is due: that set stays open (and due).
        var skipCardio = partSession()
        skipCardio.skipOpenSets(in: .cardio, at: start)
        XCTAssertEqual(skipCardio.blocks[0].items[0].sets.map(\.isClosed), [false, false])
        XCTAssertTrue(phaseIDs(skipCardio).allSatisfy { skipCardio.set(id: $0)?.outcome == .skipped })
        // Paused on the watch: the phase stands still – no clock moves it on, no boundary buzzes.
        let hard = WatchPhase(setID: UUID(), title: "Hard", detail: "", startsAt: start, endsAt: start.addingTimeInterval(240))
        let recovery = WatchPhase(setID: UUID(), title: "Active recovery", detail: "", startsAt: hard.endsAt,
                                  endsAt: hard.endsAt.addingTimeInterval(180))
        let paused = WatchPhaseSchedule(phases: [hard, recovery], pausedRemaining: 100)
        XCTAssertEqual(paused.current(at: start.addingTimeInterval(1_000))?.setID, hard.setID)
        XCTAssertNil(paused.nextBoundary(after: start))
        XCTAssertEqual(WatchPhaseSchedule(phases: [hard, recovery]).current(at: start.addingTimeInterval(1_000))?.setID, recovery.setID,
                       "after the last boundary the last phase stays until the phone moves on")
    }

    // MARK: - Pace

    func testFourByFourPaceIs38MinutesAndPhasesTakeExactlyTheirTime() {
        let content = WorkoutContent(blocks: fourByFour())
        XCTAssertEqual(WorkoutPace.plannedSeconds(of: content, defaultRest: 90), 2280)
        XCTAssertEqual(content.phaseSteps(of: content.liveSegments()[0]).last?.offset, 2280 - 300)
        let hard = content.blocks[1].items[0]
        XCTAssertEqual(PaceTracker.workSeconds(for: hard.sets[0], item: hard), 240)
        var started = content
        started.toggleSet(id: content.blocks[0].items[0].sets[0].id, at: start)
        XCTAssertEqual(WorkoutPace.remainingSeconds(in: started, defaultRest: 90), 1800)
    }

    // MARK: - Finish status

    func testFinishStatusOfPartSessions() {
        var content = partSession()
        let strength = content.blocks[0].items[0].sets.map(\.id)
        XCTAssertFalse(content.finishesComplete)
        for id in strength { content.toggleSet(id: id, at: start) }
        // Strength done, cardio not started: stopped early.
        XCTAssertFalse(content.finishesComplete)
        XCTAssertFalse(TakenOverDiscard.earlierPartIsComplete(content))
        // "Skip cardio and finish": completed.
        content.skipOpenSets(in: .cardio, at: start)
        XCTAssertTrue(content.finishesComplete)
        XCTAssertTrue(TakenOverDiscard.earlierPartIsComplete(content))
        // Cardio only (strength skipped), all phases done: completed.
        var cardioOnly = partSession()
        cardioOnly.skipOpenSets(in: .strength, at: start)
        for id in phaseIDs(cardioOnly) { cardioOnly.toggleSet(id: id, at: start) }
        XCTAssertTrue(cardioOnly.finishesComplete)
        // A stopped phase leaves the cardio part partial.
        var stopped = partSession()
        for set in stopped.blocks[0].items[0].sets { stopped.toggleSet(id: set.id, at: start) }
        stopped.stopSet(id: phaseIDs(stopped)[1], elapsedSeconds: 100, at: start)
        stopped.skipOpenSets(in: .cardio, at: start)
        XCTAssertFalse(stopped.finishesComplete)
        // Plain workouts as before: every set done, or no sets at all.
        var plain = WorkoutContent(blocks: [WorkoutBlock(items: [WorkoutItem(name: "Row", sets: [WorkoutSet(targetReps: "10")])])])
        XCTAssertFalse(plain.finishesComplete)
        plain.toggleSet(id: plain.blocks[0].items[0].sets[0].id, at: start)
        XCTAssertTrue(plain.finishesComplete)
        XCTAssertTrue(WorkoutContent().finishesComplete)
        XCTAssertEqual(plain.requiredVersion, 2)
    }

    func testRoundPositionsAndTheWaitBeforeCardio() {
        var content = partSession()
        let ids = phaseIDs(content)
        let recovery = content.locate(setID: ids[4])!
        XCTAssertEqual(content.roundPosition(of: recovery)?.round, 2)
        XCTAssertEqual(content.roundPosition(of: recovery)?.count, 4)
        XCTAssertNil(content.roundPosition(of: content.locate(setID: ids[0])!))
        XCTAssertNil(content.roundPosition(of: WorkoutContent.SetRef(blockIndex: 0, itemIndex: 0, setIndex: 0)))
        // Strength done: cardio waits for a tap; once a phase starts, it doesn't.
        XCTAssertFalse(content.awaitsCardio)
        for set in content.blocks[0].items[0].sets { content.toggleSet(id: set.id, at: start) }
        XCTAssertTrue(content.awaitsCardio)
        content.updateSet(id: ids[0]) { $0.startedAt = self.start }
        XCTAssertFalse(content.awaitsCardio)
        // "Skip strength" live asks too; "Cardio only" chosen when planning (no time) doesn't.
        var skippedLive = partSession()
        skippedLive.skipOpenSets(in: .strength, at: start)
        XCTAssertTrue(skippedLive.awaitsCardio)
        var cardioOnly = partSession()
        for i in cardioOnly.blocks[0].items[0].sets.indices { cardioOnly.blocks[0].items[0].sets[i].outcome = .skipped }
        XCTAssertFalse(cardioOnly.awaitsCardio)
        XCTAssertEqual(cardioOnly.nextPendingSet().flatMap { cardioOnly.set(at: $0)?.id }, phaseIDs(cardioOnly)[0])
    }

    // MARK: - Coach

    func testCoachSaysPhasesAndLoads() {
        let content = WorkoutContent(blocks: fourByFour())
        let hard = content.blocks[1].items[0]
        XCTAssertEqual(CoachScript.phaseStart(item: hard, set: hard.sets[1], round: 2, of: 4), "Hard, round 2 of 4. 4 minutes. RPE 7 to 8.")
        let recovery = phaseItem(.activeRecovery, minutes: 3, notes: "Easy pedalling")
        XCTAssertEqual(CoachScript.phaseStart(item: recovery, set: recovery.sets[0], round: nil, of: nil), "Active recovery, 3 minutes. Easy pedalling.")
        XCTAssertEqual(CoachScript.phaseNotice(title: "Hard", round: 2, of: 4, seconds: 240, intensity: "RPE 7–8"), "Hard · round 2 of 4 – 4:00 · RPE 7–8")
        XCTAssertEqual(CoachScript.phaseNotice(title: "Active recovery", round: nil, of: nil, seconds: 180, intensity: ""), "Active recovery – 3:00")
        XCTAssertEqual(CoachScript.roundText(2, of: 4), "Round 2 of 4")
        XCTAssertNil(CoachScript.roundText(1, of: 1))
        let band = WorkoutItem(name: "Band Row", sets: [WorkoutSet(targetReps: "15", targetLoad: "Medium band")])
        XCTAssertEqual(CoachScript.setUp(item: band, set: band.sets[0], unit: .kg, isFirst: false), "Band Row: 15 reps, Medium band.")
    }

    // MARK: - Watch protocol

    func testSkipCommandAndOldCommandsCodeBothWays() throws {
        let id = UUID()
        let envelope = WatchCommandEnvelope(command: .skipSet(id), sentAt: start, sessionID: id)
        let data = try WatchWire.encoder.encode(envelope)
        XCTAssertEqual(try WatchWire.decoder.decode(WatchCommandEnvelope.self, from: data).command, .skipSet(id))
        // A command as a v7 watch sends it still decodes.
        let old = #"{"command":{"undoSet":{"_0":"\#(id.uuidString)"}},"sentAt":1800000000}"#
        XCTAssertEqual(try WatchWire.decoder.decode(WatchCommandEnvelope.self, from: Data(old.utf8)).command, .undoSet(id))
        XCTAssertEqual(WatchSnapshot.currentProtocolVersion, 2)
        XCTAssertTrue(WatchSnapshot(templates: [], upcoming: [], streak: nil, live: nil, unit: .kg).readsSkipSet)
        XCTAssertFalse(WatchSnapshot(templates: [], upcoming: [], streak: nil, live: nil, unit: .kg, protocolVersion: 1).readsSkipSet)
        XCTAssertFalse(WatchSnapshot(templates: [], upcoming: [], streak: nil, live: nil, unit: .kg, protocolVersion: nil).readsSkipSet)
    }

    func testPhaseScheduleAndWeekLabelsCodeBothWays() throws {
        let content = partSession()
        var live = WatchLiveState(sessionID: UUID(), title: "FULL BODY", kind: .gym, startedAt: start, accumulatedSeconds: 0,
                                  resumedAt: start, isPaused: false, restEndsAt: nil, restTotalSeconds: nil, currentSetID: nil,
                                  exercises: WatchLiveState.exercises(from: content, unit: .kg), completedSets: 0, totalSets: content.totalSets)
        let hard = WatchPhase(setID: UUID(), title: "Hard", detail: "RPE 7–8", round: 2, roundCount: 4,
                              startsAt: start, endsAt: start.addingTimeInterval(240))
        let recovery = WatchPhase(setID: UUID(), title: "Active recovery", detail: "", startsAt: hard.endsAt, endsAt: hard.endsAt.addingTimeInterval(180))
        live.phaseSchedule = WatchPhaseSchedule(phases: [hard, recovery])
        let decoded = try WatchWire.decoder.decode(WatchLiveState.self, from: WatchWire.encoder.encode(live))
        XCTAssertEqual(decoded, live)
        XCTAssertEqual(decoded.phaseSchedule?.current(at: start.addingTimeInterval(250))?.title, "Active recovery")
        XCTAssertEqual(decoded.phaseSchedule?.next(after: hard)?.setID, recovery.setID)
        XCTAssertEqual(decoded.phaseSchedule?.nextBoundary(after: start.addingTimeInterval(10)), hard.endsAt)
        XCTAssertEqual(hard.caption, "Hard 2/4")
        XCTAssertEqual(recovery.caption, "Active recovery")
        // Phase sets show their title and closed state.
        XCTAssertEqual(live.exercises.map(\.name), ["Goblet Squat", "Warm-up", "Hard", "Active recovery", "Cool-down"])
        // A state as an older phone sends it (no schedule, no outcome) still decodes.
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: WatchWire.encoder.encode(live)) as? [String: Any])
        json.removeValue(forKey: "phaseSchedule")
        let old = try WatchWire.decoder.decode(WatchLiveState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.phaseSchedule)
        // Week labels: new ones round-trip, old templates and sessions decode without.
        let template = WatchTemplate(id: UUID(), name: "FULL BODY", subtitle: "", kind: .gym, programName: "", exerciseCount: 6,
                                     estimatedMinutes: 110, stageLabel: "W9")
        XCTAssertEqual(try WatchWire.decoder.decode(WatchTemplate.self, from: WatchWire.encoder.encode(template)).stageLabel, "W9")
        var templateJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: WatchWire.encoder.encode(template)) as? [String: Any])
        templateJSON.removeValue(forKey: "stageLabel")
        XCTAssertNil(try WatchWire.decoder.decode(WatchTemplate.self, from: JSONSerialization.data(withJSONObject: templateJSON)).stageLabel)
        let summary = WatchSessionSummary(id: UUID(), title: "FULL BODY", kind: .gym, date: start, status: "planned", stageLabel: "W7 · Deload")
        XCTAssertEqual(try WatchWire.decoder.decode(WatchSessionSummary.self, from: WatchWire.encoder.encode(summary)).stageLabel, "W7 · Deload")
    }

    func testWatchSetsCarryTheClosedStateOfPhases() {
        var content = partSession()
        let ids = phaseIDs(content)
        content.skipSet(id: ids[0], at: start)
        content.stopSet(id: ids[1], elapsedSeconds: 90, at: start)
        let sets = WatchLiveState.exercises(from: content, unit: .kg).flatMap(\.sets)
        XCTAssertEqual(sets.first { $0.id == ids[0] }?.outcome, "skipped")
        XCTAssertEqual(sets.first { $0.id == ids[1] }?.outcome, "stopped")
        XCTAssertTrue(sets.first { $0.id == ids[1] }?.isClosed ?? false)
        XCTAssertNil(sets.first { $0.id == ids[2] }?.outcome)
    }
}
