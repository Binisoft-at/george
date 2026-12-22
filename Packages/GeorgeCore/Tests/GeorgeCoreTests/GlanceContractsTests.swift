import XCTest
@testable import GeorgeCore

/// Redesign wave 1: the contracts the apps, widgets and watch share – links, the glance of a running
/// workout, the new wire fields, the watch's optimistic rest, relevance, alerts, start choices, Siri's
/// sentence, Today's coach line and week agenda. Neutral data only.

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func calendar(firstWeekday: Int = 2) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = firstWeekday
    return calendar
}

private func strength(_ name: String, sets count: Int, done: Int, reps: Int = 8, weightKg: Double? = 60) -> WatchExercise {
    let label = weightKg.map { "\(reps) × \(Format.number($0)) kg" } ?? "\(reps)"
    let sets = (1...count).map { number in
        WatchSet(id: UUID(), index: "\(number)", label: label, isDone: number <= done, reps: reps, targetReps: reps, weightKg: weightKg)
    }
    return WatchExercise(id: UUID(), name: name, detail: "", groupLabel: nil, section: nil, notes: nil, sets: sets)
}

private func liveState(_ exercises: [WatchExercise], current: UUID?, completed: Int = 1) -> WatchLiveState {
    WatchLiveState(sessionID: UUID(), title: "Full Body A", kind: .gym, startedAt: now.addingTimeInterval(-600), accumulatedSeconds: 0,
                   resumedAt: now.addingTimeInterval(-600), isPaused: false, restEndsAt: nil, restTotalSeconds: nil, currentSetID: current,
                   exercises: exercises, completedSets: completed, totalSets: exercises.reduce(0) { $0 + $1.sets.count })
}

// MARK: - AppLink

final class AppLinkTests: XCTestCase {
    func testEveryLinkRoundTrips() {
        let id = UUID()
        let links: [AppLink] = [.today, .live, .liveFinish, .streak, .template(id)]
        for link in links {
            XCTAssertEqual(AppLink.parse(link.url), link, link.url.absoluteString)
        }
        XCTAssertEqual(AppLink.today.url.absoluteString, "binisoft-george://today")
        XCTAssertEqual(AppLink.liveFinish.url.absoluteString, "binisoft-george://live/finish")
        XCTAssertEqual(AppLink.template(id).url.absoluteString, "binisoft-george://template/\(id.uuidString)")
    }

    func testLinksParseLeniently() throws {
        let id = UUID()
        XCTAssertEqual(AppLink.parse(try XCTUnwrap(URL(string: "BINISOFT-GEORGE://Today/"))), .today)
        XCTAssertEqual(AppLink.parse(try XCTUnwrap(URL(string: "binisoft-george://template/\(id.uuidString.lowercased())"))), .template(id))
    }

    func testOtherLinksAreNil() throws {
        let urls = [
            "https://today",
            "george://today",
            "binisoft-george://settings",
            "binisoft-george://live/start",
            "binisoft-george://today/extra",
            "binisoft-george://template/not-a-uuid",
            "binisoft-george://template",
            "file:///tmp/plan.csv",
        ]
        for text in urls {
            XCTAssertNil(AppLink.parse(try XCTUnwrap(URL(string: text))), text)
        }
    }
}

// MARK: - LiveGlance

final class LiveGlanceTests: XCTestCase {
    func testRestRunsFromItsTotalToItsEnd() {
        let bench = strength("Bench Press", sets: 4, done: 1)
        var state = liveState([bench], current: bench.sets[1].id)
        state.restEndsAt = now.addingTimeInterval(64)
        state.restTotalSeconds = 90
        let glance = LiveGlance.make(state, now: now)
        XCTAssertEqual(glance.countdown, LiveGlance.Countdown(start: now.addingTimeInterval(-26), end: now.addingTimeInterval(64), kind: .rest))
        XCTAssertEqual(glance.exercise, "Bench Press")
        XCTAssertEqual(glance.setLine, "8 × 60 kg")
        XCTAssertEqual(glance.setNumber, 2)
        XCTAssertEqual(glance.setCount, 4)
        XCTAssertEqual(glance.eyebrow, GlanceCopy.rest)
        XCTAssertTrue(glance.primaryIsStart, "resting: the button starts the next set")
        XCTAssertNil(glance.holdSide)
        XCTAssertEqual(glance.countdown?.range, now.addingTimeInterval(-26)...now.addingTimeInterval(64))
    }

    func testAPerSideHoldCountsDownTheSideThatRuns() {
        let sets = (1...2).map { WatchSet(id: UUID(), index: "\($0)", label: "30 s", isDone: $0 == 1, seconds: 60, isTimed: true) }
        let plank = WatchExercise(id: UUID(), name: "Side Plank", detail: "", groupLabel: nil, section: nil, notes: nil, sets: sets)
        var state = liveState([plank], current: sets[1].id)
        state.setStartedAt = now.addingTimeInterval(-10)
        state.timedSetSeconds = 60
        state.timedSides = 2

        let first = LiveGlance.make(state, now: now)
        XCTAssertEqual(first.holdSide, 1)
        XCTAssertEqual(first.countdown, LiveGlance.Countdown(start: now.addingTimeInterval(-10), end: now.addingTimeInterval(20), kind: .hold))
        XCTAssertEqual(first.eyebrow, "SIDE 1 OF 2")

        let second = LiveGlance.make(state, now: now.addingTimeInterval(25))
        XCTAssertEqual(second.holdSide, 2)
        XCTAssertEqual(second.countdown, LiveGlance.Countdown(start: now.addingTimeInterval(20), end: now.addingTimeInterval(50), kind: .hold))
        XCTAssertEqual(second.eyebrow, "SIDE 2 OF 2")
        XCTAssertFalse(second.primaryIsStart, "a running hold is logged with Done")

        state.timedSides = nil
        let oneSided = LiveGlance.make(state, now: now)
        XCTAssertNil(oneSided.holdSide)
        XCTAssertEqual(oneSided.eyebrow, GlanceCopy.hold)
        XCTAssertEqual(oneSided.countdown?.end, now.addingTimeInterval(50))
    }

    func testACardioPhaseNamesWhatFollowsAndAfterThat() throws {
        let demo = try XCTUnwrap(WatchDemo.screen("live-cardio", now: now))
        let glance = LiveGlance.make(demo.live, now: now.addingTimeInterval(10))
        XCTAssertEqual(glance.countdown?.kind, .phase)
        XCTAssertEqual(glance.countdown?.start, now.addingTimeInterval(-68))
        XCTAssertEqual(glance.countdown?.end, now.addingTimeInterval(172))
        XCTAssertEqual(glance.caption, "Hard 2/4")
        XCTAssertEqual(glance.eyebrow, "HARD 2/4")
        XCTAssertEqual(glance.nextLine, "Next: Active recovery 3:00")
        XCTAssertEqual(glance.nextCaption, "Active recovery 2/4")
        XCTAssertEqual(glance.nextStartsAt, now.addingTimeInterval(172))
        XCTAssertEqual(glance.nextEndsAt, now.addingTimeInterval(352))
        XCTAssertEqual(glance.lineAfterNext, "Next: Hard 4:00")
    }

    func testPausedHasNoCountdown() {
        let bench = strength("Bench Press", sets: 4, done: 1)
        var state = liveState([bench], current: bench.sets[1].id)
        state.restEndsAt = now.addingTimeInterval(64)
        state.restTotalSeconds = 90
        state.markPaused(at: now)
        let glance = LiveGlance.make(state, now: now)
        XCTAssertNil(glance.countdown)
        XCTAssertTrue(glance.isPaused)
        XCTAssertEqual(glance.eyebrow, GlanceCopy.paused)
    }

    func testPrimaryIsStartFollowsTheStartButton() {
        let squat = strength("Back Squat", sets: 4, done: 1)
        var state = liveState([squat], current: squat.sets[1].id)
        XCTAssertTrue(LiveGlance.make(state, now: now).primaryIsStart, "waiting, Start button on (nil from older phones)")
        state.usesStartButton = false
        XCTAssertFalse(LiveGlance.make(state, now: now).primaryIsStart, "one tap per set: Done")
        state.usesStartButton = true
        state.setStartedAt = now.addingTimeInterval(-20)
        XCTAssertFalse(LiveGlance.make(state, now: now).primaryIsStart, "a running set is logged with Done")
    }

    func testTheEyebrowForEachState() {
        let warmUp = WatchSet(id: UUID(), index: "W", label: "8 × 30 kg", isDone: false, reps: 8, weightKg: 30)
        let drop = WatchSet(id: UUID(), index: "D", label: "8 × 40 kg", isDone: false, reps: 8, weightKg: 40)
        let bench = strength("Bench Press", sets: 4, done: 1)
        var exercise = bench
        exercise.sets = [warmUp] + bench.sets + [drop]
        var state = liveState([exercise], current: bench.sets[1].id)
        XCTAssertEqual(LiveGlance.make(state, now: now).eyebrow, "NOW · SET 3 OF 6")
        state.currentSetID = warmUp.id
        XCTAssertEqual(LiveGlance.make(state, now: now).eyebrow, GlanceCopy.nowWarmUp)
        state.currentSetID = drop.id
        XCTAssertEqual(LiveGlance.make(state, now: now).eyebrow, GlanceCopy.nowDropSet)
        state.setStartedAt = now.addingTimeInterval(-5)
        XCTAssertEqual(LiveGlance.make(state, now: now).eyebrow, GlanceCopy.setInProgress)
        state.setStartedAt = nil
        state.currentSetID = nil
        let done = LiveGlance.make(state, now: now)
        XCTAssertEqual(done.eyebrow, GlanceCopy.allSetsDone)
        XCTAssertTrue(done.allSetsDone)
        XCTAssertEqual(done.setNumber, 0)
        XCTAssertFalse(done.primaryIsStart)

        let single = strength("Deadlift", sets: 1, done: 0)
        XCTAssertEqual(LiveGlance.make(liveState([single], current: single.sets[0].id, completed: 0), now: now).eyebrow, "NOW")
    }

    func testGlanceCopy() {
        XCTAssertEqual(GlanceCopy.now(set: 2, of: 4), "NOW · SET 2 OF 4")
        XCTAssertEqual(GlanceCopy.restOver(seconds: 23), "REST OVER +0:23")
        XCTAssertEqual(GlanceCopy.restOver(seconds: 75), "REST OVER +1:15")
        XCTAssertEqual(GlanceCopy.side(1, of: 2), "SIDE 1 OF 2")
        XCTAssertEqual(GlanceCopy.restUpNext, "REST · UP NEXT")
        XCTAssertEqual(GlanceCopy.nextInRound, "NEXT IN ROUND · NO REST")
    }
}

// MARK: - Wire fields

final class GlanceWireTests: XCTestCase {
    func testTheNewFieldsRoundTrip() throws {
        let bench = strength("Bench Press", sets: 2, done: 0)
        var state = liveState([bench], current: bench.sets[0].id, completed: 0)
        state.dueLastTime = "Last 8 × 57.5 kg"
        state.restAfterCurrent = 90
        state.wantsLiveMetrics = false
        state.colorHex = "#FF6B35"
        let decoded = try XCTUnwrap(WatchWire.unpack(WatchWire.pack(state, as: .live), as: WatchLiveState.self))
        XCTAssertEqual(decoded, state)
        XCTAssertEqual(decoded.restAfterCurrent, 90)
        XCTAssertEqual(decoded.wantsLiveMetrics, false)

        let snapshot = WatchSnapshot(generatedAt: now, templates: [], upcoming: [], streak: nil, live: state, unit: .kg, trainingMinutes: 18 * 60)
        let back = try XCTUnwrap(WatchWire.unpack(WatchWire.pack(snapshot, as: .snapshot), as: WatchSnapshot.self))
        XCTAssertEqual(back, snapshot)
        XCTAssertEqual(back.trainingMinutes, 1_080)
    }

    func testAnOlderPhonesJSONDecodesToNil() throws {
        let bench = strength("Bench Press", sets: 2, done: 0)
        var state = liveState([bench], current: bench.sets[0].id, completed: 0)
        state.dueLastTime = "Last 8 × 57.5 kg"
        state.restAfterCurrent = 90
        state.wantsLiveMetrics = true
        state.colorHex = "#FF6B35"
        let snapshot = WatchSnapshot(generatedAt: now, templates: [], upcoming: [], streak: nil, live: state, unit: .kg, trainingMinutes: 420)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: WatchWire.encoder.encode(snapshot)) as? [String: Any])
        var live = try XCTUnwrap(json["live"] as? [String: Any])
        for key in ["dueLastTime", "restAfterCurrent", "wantsLiveMetrics", "colorHex"] {
            XCTAssertNotNil(live.removeValue(forKey: key), key)
        }
        json["live"] = live
        XCTAssertNotNil(json.removeValue(forKey: "trainingMinutes"))
        let old = try WatchWire.decoder.decode(WatchSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.trainingMinutes)
        let oldLive = try XCTUnwrap(old.live)
        XCTAssertNil(oldLive.dueLastTime)
        XCTAssertNil(oldLive.restAfterCurrent)
        XCTAssertNil(oldLive.wantsLiveMetrics)
        XCTAssertNil(oldLive.colorHex)
        XCTAssertEqual(oldLive.exercises, state.exercises)
    }

    func testTheLocalFinishSummaryLeavesPausesOut() {
        let bench = strength("Bench Press", sets: 3, done: 3)
        var state = liveState([bench], current: nil, completed: 3)
        state.accumulatedSeconds = 600
        state.resumedAt = now.addingTimeInterval(-1_200)
        let summary = WatchFinishSummary.local(from: state, at: now, energyKcal: 210, averageHeartRate: 121)
        XCTAssertEqual(summary.sessionID, state.sessionID)
        XCTAssertEqual(summary.title, "Full Body A")
        XCTAssertEqual(summary.finishedAt, now)
        XCTAssertEqual(summary.durationSeconds, 1_800)
        XCTAssertEqual(summary.completedSets, 3)
        XCTAssertEqual(summary.totalSets, 3)
        XCTAssertEqual(summary.energyKcal, 210)
        XCTAssertEqual(summary.averageHeartRate, 121)
        XCTAssertEqual(summary.records, 0)
        XCTAssertNil(summary.streakHeadline)

        state.markPaused(at: now.addingTimeInterval(-300))
        XCTAssertEqual(WatchFinishSummary.local(from: state, at: now, energyKcal: nil, averageHeartRate: nil).durationSeconds, 1_500,
                       "the last 5 minutes were paused")
    }
}

// MARK: - The watch's optimistic rest

final class OptimisticRestTests: XCTestCase {
    private func content() -> (WorkoutContent, WorkoutItem) {
        let item = WorkoutItem(name: "Press", sets: (0..<3).map { _ in WorkoutSet(targetReps: "8", targetWeight: 50) }, restSeconds: 75)
        return (WorkoutContent(blocks: [WorkoutBlock(items: [item])]), item)
    }

    func testAPlainSetRestsTheItemsRest() throws {
        let (content, item) = content()
        let first = try XCTUnwrap(content.locate(setID: item.sets[0].id))
        XCTAssertEqual(content.restIfTicked(first, defaultRest: 120), 75)
        XCTAssertFalse(content.set(at: first)?.isDone ?? true, "worked out on a copy")
        var noRest = content
        noRest.updateItem(id: item.id) { $0.restSeconds = nil }
        XCTAssertEqual(noRest.restIfTicked(first, defaultRest: 120), 120, "the default rest")
        let last = try XCTUnwrap(content.locate(setID: item.sets[2].id))
        var almost = content
        almost.toggleSet(id: item.sets[0].id)
        almost.toggleSet(id: item.sets[1].id)
        XCTAssertNil(almost.restIfTicked(last, defaultRest: 120), "nothing follows the last set")
    }

    func testMidRoundInASupersetHasNoRest() throws {
        let a = WorkoutItem(name: "A", sets: (0..<3).map { _ in WorkoutSet(targetReps: "8") })
        let b = WorkoutItem(name: "B", sets: (0..<3).map { _ in WorkoutSet(targetReps: "10") })
        let content = WorkoutContent(blocks: [WorkoutBlock(style: .superset, restAfterRoundSeconds: 60, items: [a, b])])
        let a1 = try XCTUnwrap(content.locate(setID: a.sets[0].id))
        XCTAssertNil(content.restIfTicked(a1, defaultRest: 90), "B1 follows straight away")
        var ticked = content
        ticked.toggleSet(id: a.sets[0].id)
        let b1 = try XCTUnwrap(content.locate(setID: b.sets[0].id))
        XCTAssertEqual(ticked.restIfTicked(b1, defaultRest: 90), 60, "the round is done: the round rest")
    }

    func testASetFollowedByItsDropSetHasNoRest() throws {
        let item = WorkoutItem(name: "Curl", sets: [WorkoutSet(targetReps: "10", targetWeight: 15), WorkoutSet(kind: .drop, targetReps: "10", targetWeight: 10)],
                               restSeconds: 60)
        let content = WorkoutContent(blocks: [WorkoutBlock(items: [item])])
        let first = try XCTUnwrap(content.locate(setID: item.sets[0].id))
        XCTAssertNil(content.restIfTicked(first, defaultRest: 90))
    }

    func testACardioPhaseHasNoRest() throws {
        let hard = WorkoutItem(name: "Bike", kind: .cardio, mode: .time, sets: (0..<2).map { _ in WorkoutSet(targetSeconds: 240) },
                               restSeconds: 0, phase: CardioPhase(kind: .hard))
        let easy = WorkoutItem(name: "Bike", kind: .cardio, mode: .time, sets: (0..<2).map { _ in WorkoutSet(targetSeconds: 180) },
                               restSeconds: 0, phase: CardioPhase(kind: .activeRecovery))
        let content = WorkoutContent(blocks: [WorkoutBlock(style: .interval, rounds: 2, restAfterRoundSeconds: 0, items: [hard, easy])])
        let first = try XCTUnwrap(content.locate(setID: hard.sets[0].id))
        XCTAssertNil(content.restIfTicked(first, defaultRest: 90))
    }

    func testLoggingTheCurrentSetStartsItsRestFromNow() {
        let bench = strength("Bench Press", sets: 3, done: 0)
        var state = liveState([bench], current: bench.sets[0].id, completed: 0)
        state.restAfterCurrent = 90
        state.setStartedAt = now.addingTimeInterval(-40)
        XCTAssertTrue(state.logSetAndRest(bench.sets[0].id, reps: 7, weightKg: 62.5, now: now))
        XCTAssertEqual(state.restEndsAt, now.addingTimeInterval(90))
        XCTAssertEqual(state.restTotalSeconds, 90)
        XCTAssertNil(state.restAfterCurrent, "it was the logged set's")
        XCTAssertEqual(state.currentSetID, bench.sets[1].id)
        XCTAssertEqual(state.lastSetEndedAt, now)
        XCTAssertNil(state.setStartedAt)
        XCTAssertEqual(state.completedSets, 1)
        XCTAssertEqual(state.exercises[0].sets[0].reps, 7)
        XCTAssertEqual(state.exercises[0].sets[0].weightKg, 62.5)
        XCTAssertFalse(state.logSetAndRest(bench.sets[0].id, reps: nil, weightKg: nil, now: now), "already done")
    }

    func testNoRestForAnotherSetOrWithoutOne() {
        let bench = strength("Bench Press", sets: 3, done: 0)
        var other = liveState([bench], current: bench.sets[0].id, completed: 0)
        other.restAfterCurrent = 90
        XCTAssertTrue(other.logSetAndRest(bench.sets[2].id, reps: nil, weightKg: nil, now: now))
        XCTAssertNil(other.restEndsAt, "set 3 ticked ahead: set 1 is still due, no rest")
        XCTAssertEqual(other.restAfterCurrent, 90, "still set 1's")
        XCTAssertEqual(other.currentSetID, bench.sets[0].id)

        var none = liveState([bench], current: bench.sets[0].id, completed: 0)
        XCTAssertTrue(none.logSetAndRest(bench.sets[0].id, reps: nil, weightKg: nil, now: now))
        XCTAssertNil(none.restEndsAt, "an older phone sends no rest")

        var short = liveState([bench], current: bench.sets[0].id, completed: 0)
        short.restAfterCurrent = 1
        XCTAssertTrue(short.logSetAndRest(bench.sets[0].id, reps: nil, weightKg: nil, now: now))
        XCTAssertNil(short.restEndsAt, "a rest over within a second doesn't start, as on the phone")
        XCTAssertNil(short.restAfterCurrent)
    }
}

// MARK: - Relevance

final class WidgetRelevanceRuleTests: XCTestCase {
    private let cal = calendar()
    /// 2027-01-15 is a Friday; days start at midnight UTC.
    private var day: Date { cal.startOfDay(for: now) }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date { day.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60)) }

    func testALiveWorkoutComesFirst() {
        let entries = WidgetRelevanceRule.entries(now: at(9), isLive: true, plannedToday: true, hasSuggestion: true, doneTodayAt: nil,
                                                  trainingMinutes: 18 * 60, calendar: cal)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.date, at(9))
        XCTAssertEqual(entries.first?.score, WidgetRelevanceRule.Score.live)

        let windows = WidgetRelevanceRule.windows(now: at(9), isLive: true, plannedToday: false, hasSuggestion: false, doneTodayAt: nil,
                                                  trainingMinutes: nil, calendar: cal)
        XCTAssertEqual(windows.count, 1)
        XCTAssertEqual(windows.first?.interval, DateInterval(start: at(9), end: at(11)))
        XCTAssertEqual(windows.first?.kind, .live)
    }

    func testPlannedBeforeTheWindowPeaksAnHourAhead() {
        let entries = WidgetRelevanceRule.entries(now: at(9), isLive: false, plannedToday: true, hasSuggestion: false, doneTodayAt: nil,
                                                  trainingMinutes: 18 * 60, calendar: cal)
        XCTAssertEqual(entries.map(\.date), [at(9), at(17), at(20), at(24)])
        XCTAssertEqual(entries.map(\.score), [40, 90, 40, 0])
        XCTAssertEqual(entries.map(\.duration), [8 * 3600, 3 * 3600, 4 * 3600, 0] as [TimeInterval])

        let windows = WidgetRelevanceRule.windows(now: at(9), isLive: false, plannedToday: true, hasSuggestion: false, doneTodayAt: nil,
                                                  trainingMinutes: 18 * 60, calendar: cal)
        XCTAssertEqual(windows.first?.interval, DateInterval(start: at(17, 15), end: at(20, 15)))
        XCTAssertEqual(windows.first?.kind, .scheduled)
    }

    func testInsideTheWindow() {
        let entries = WidgetRelevanceRule.entries(now: at(17, 30), isLive: false, plannedToday: false, hasSuggestion: true, doneTodayAt: nil,
                                                  trainingMinutes: 18 * 60, calendar: cal)
        XCTAssertEqual(entries.map(\.date), [at(17, 30), at(20), at(24)])
        XCTAssertEqual(entries.map(\.score), [60, 20, 0])

        let windows = WidgetRelevanceRule.windows(now: at(17, 30), isLive: false, plannedToday: false, hasSuggestion: true, doneTodayAt: nil,
                                                  trainingMinutes: 18 * 60, calendar: cal)
        XCTAssertEqual(windows.first?.interval, DateInterval(start: at(17, 15), end: at(20, 15)), "still the whole window")
        XCTAssertEqual(windows.first?.kind, .informational, "a suggestion only informs")

        let over = WidgetRelevanceRule.windows(now: at(21), isLive: false, plannedToday: true, hasSuggestion: false, doneTodayAt: nil,
                                               trainingMinutes: 18 * 60, calendar: cal)
        XCTAssertTrue(over.isEmpty, "the window is over")
    }

    func testDoneTodayDropsLowThreeHoursLater() {
        let entries = WidgetRelevanceRule.entries(now: at(12), isLive: false, plannedToday: true, hasSuggestion: true, doneTodayAt: at(11),
                                                  trainingMinutes: 18 * 60, calendar: cal)
        XCTAssertEqual(entries.map(\.date), [at(12), at(14), at(24)])
        XCTAssertEqual(entries.map(\.score), [30, 5, 0])
        let later = WidgetRelevanceRule.entries(now: at(15), isLive: false, plannedToday: false, hasSuggestion: false, doneTodayAt: at(11),
                                                trainingMinutes: nil, calendar: cal)
        XCTAssertEqual(later.map(\.score), [5, 0])

        XCTAssertTrue(WidgetRelevanceRule.windows(now: at(12), isLive: false, plannedToday: true, hasSuggestion: true, doneTodayAt: at(11),
                                                  trainingMinutes: 18 * 60, calendar: cal).isEmpty)
        let yesterday = WidgetRelevanceRule.windows(now: at(12), isLive: false, plannedToday: true, hasSuggestion: false,
                                                    doneTodayAt: at(-3), trainingMinutes: 18 * 60, calendar: cal)
        XCTAssertEqual(yesterday.count, 1, "done yesterday doesn't count today")
    }

    func testMidnightEndsTheDay() {
        let entries = WidgetRelevanceRule.entries(now: at(20), isLive: false, plannedToday: true, hasSuggestion: false, doneTodayAt: nil,
                                                  trainingMinutes: 23 * 60 + 30, calendar: cal)
        XCTAssertEqual(entries.map(\.date), [at(20), at(22, 30), at(24)], "the peak's end lies past midnight")
        XCTAssertEqual(entries.map(\.score), [40, 90, 0])
        XCTAssertEqual(entries.last?.duration, 0)

        let windows = WidgetRelevanceRule.windows(now: at(20), isLive: false, plannedToday: true, hasSuggestion: false, doneTodayAt: nil,
                                                  trainingMinutes: 23 * 60 + 30, calendar: cal)
        XCTAssertEqual(windows.first?.interval, DateInterval(start: at(22, 45), end: at(24)), "never past midnight")

        let early = WidgetRelevanceRule.windows(now: at(0, 5), isLive: false, plannedToday: true, hasSuggestion: false, doneTodayAt: nil,
                                                trainingMinutes: 15, calendar: cal)
        XCTAssertEqual(early.first?.interval, DateInterval(start: at(0), end: at(2, 30)), "nor before it: 23:30 yesterday + 3 h")
    }

    func testWithoutATrainingTime() {
        let planned = WidgetRelevanceRule.entries(now: at(8), isLive: false, plannedToday: true, hasSuggestion: true, doneTodayAt: nil,
                                                  trainingMinutes: nil, calendar: cal)
        XCTAssertEqual(planned.map(\.score), [40, 0], "planned: 40 all day")
        XCTAssertEqual(planned.first?.duration, 16 * 3600)
        let suggestion = WidgetRelevanceRule.entries(now: at(8), isLive: false, plannedToday: false, hasSuggestion: true, doneTodayAt: nil,
                                                     trainingMinutes: nil, calendar: cal)
        XCTAssertEqual(suggestion.map(\.score), [20, 0])
        let nothing = WidgetRelevanceRule.entries(now: at(8), isLive: false, plannedToday: false, hasSuggestion: false, doneTodayAt: nil,
                                                  trainingMinutes: nil, calendar: cal)
        XCTAssertEqual(nothing.map(\.score), [0, 0])

        let windows = WidgetRelevanceRule.windows(now: at(8), isLive: false, plannedToday: true, hasSuggestion: false, doneTodayAt: nil,
                                                  trainingMinutes: nil, calendar: cal)
        XCTAssertEqual(windows.first?.interval, DateInterval(start: at(7), end: at(21)))
        XCTAssertEqual(windows.first?.kind, .informational)
        XCTAssertTrue(WidgetRelevanceRule.windows(now: at(8), isLive: false, plannedToday: false, hasSuggestion: true, doneTodayAt: nil,
                                                  trainingMinutes: nil, calendar: cal).isEmpty, "a suggestion without a time: no window")
    }
}

// MARK: - Rest alert

final class RestAlertPolicyTests: XCTestCase {
    func testOnlyAWatchThatIsThereMakesTheAlertQuiet() {
        for recording in [false, true] {
            for stopped in [false, true] {
                for heard in [false, true] {
                    for headphones in [false, true] {
                        let style = RestAlertPolicy.style(watchRecording: recording, watchStopped: stopped,
                                                          watchHeardAgo: heard ? 30 : 600, headphonesConnected: headphones)
                        let quiet = recording && !stopped && heard && !headphones
                        XCTAssertEqual(style, quiet ? .passive : .active, "\(recording) \(stopped) \(heard) \(headphones)")
                    }
                }
            }
        }
    }

    func testNeverHeardAndTheBoundary() {
        XCTAssertEqual(RestAlertPolicy.style(watchRecording: true, watchStopped: false, watchHeardAgo: nil, headphonesConnected: false), .active)
        XCTAssertEqual(RestAlertPolicy.style(watchRecording: true, watchStopped: false, watchHeardAgo: 90, headphonesConnected: false), .passive)
        XCTAssertEqual(RestAlertPolicy.style(watchRecording: true, watchStopped: false, watchHeardAgo: 90.5, headphonesConnected: false), .active)
    }
}

// MARK: - Watch start choices

final class WatchStartResolverTests: XCTestCase {
    private let cal = calendar()

    private func template(_ name: String, suggested: Bool = false) -> WatchTemplate {
        WatchTemplate(id: UUID(), name: name, subtitle: "", kind: .gym, programName: "Strength Basics", exerciseCount: 6,
                      estimatedMinutes: 55, isSuggested: suggested)
    }

    func testTodaysPlanIsNext() {
        let upper = WatchSessionSummary(id: UUID(), title: "UPPER", kind: .gym, date: now, status: "planned", stageLabel: "W9")
        let later = WatchSessionSummary(id: UUID(), title: "LOWER", kind: .gym, date: now.addingTimeInterval(2 * 86_400), status: "planned")
        let full = template("FULL", suggested: true)
        let snapshot = WatchSnapshot(generatedAt: now, templates: [template("CORE"), full], upcoming: [later, upper], streak: nil, live: nil, unit: .kg)
        let choices = WatchStartResolver.choices(snapshot: snapshot, now: now, calendar: cal)
        XCTAssertEqual(choices.map(\.title), ["UPPER", "FULL", "CORE", "LOWER"])
        XCTAssertEqual(choices[0].command, .startSession(upper.id))
        XCTAssertEqual(choices[0].subtitle, "W9 · Today")
        XCTAssertTrue(choices[0].isNext)
        XCTAssertEqual(choices[1].command, .startTemplate(full.id))
        XCTAssertEqual(choices[1].subtitle, "6 exercises · ~55 min")
        XCTAssertFalse(choices[1].isNext)
        XCTAssertEqual(choices[3].subtitle, "Sun", "2027-01-17")
        XCTAssertEqual(Set(choices.map(\.id)).count, choices.count)
    }

    func testWithoutAPlanTheSuggestionIsNextAndFiveAtMost() {
        let full = template("FULL", suggested: true)
        let others = (1...6).map { template("T\($0)") }
        let missed = WatchSessionSummary(id: UUID(), title: "PUSH", kind: .gym, date: now.addingTimeInterval(-86_400), status: "planned")
        let snapshot = WatchSnapshot(generatedAt: now, templates: others + [full], upcoming: [missed], streak: nil, live: nil, unit: .kg)
        let choices = WatchStartResolver.choices(snapshot: snapshot, now: now, calendar: cal)
        XCTAssertEqual(choices.count, WatchStartResolver.maxChoices)
        XCTAssertEqual(choices.first?.command, .startTemplate(full.id))
        XCTAssertEqual(choices.first?.isNext, true)
        XCTAssertEqual(choices.map(\.title), ["FULL", "T1", "T2", "T3", "T4"])

        let unsuggested = WatchSnapshot(generatedAt: now, templates: [], upcoming: [missed], streak: nil, live: nil, unit: .kg)
        let only = WatchStartResolver.choices(snapshot: unsuggested, now: now, calendar: cal)
        XCTAssertEqual(only.map(\.subtitle), ["Missed · Thu"])
        XCTAssertEqual(only.first?.isNext, false, "a missed day isn't today's plan")
    }

    func testAnEmptySnapshotOffersOpenGeorge() {
        for snapshot in [nil, WatchSnapshot(generatedAt: now, templates: [], upcoming: [], streak: nil, live: nil, unit: .kg)] {
            let choices = WatchStartResolver.choices(snapshot: snapshot, now: now, calendar: cal)
            XCTAssertEqual(choices.count, 1)
            XCTAssertEqual(choices.first?.title, "Open George")
            XCTAssertNil(choices.first?.command)
        }
    }
}

// MARK: - Siri's sentence

final class WorkoutStatusLineTests: XCTestCase {
    func testKilograms() {
        let bench = strength("Bench Press", sets: 4, done: 1)
        var state = liveState([bench], current: bench.sets[1].id)
        XCTAssertEqual(WorkoutStatusLine.compose(live: state, unit: .kg, next: nil, now: now), "Bench Press, set 2 of 4: 8 × 60 kg.")
        state.restEndsAt = now.addingTimeInterval(44.2)
        state.restTotalSeconds = 90
        XCTAssertEqual(WorkoutStatusLine.compose(live: state, unit: .kg, next: nil, now: now), "Bench Press, set 2 of 4: 8 × 60 kg. Rest 0:45 left.")
        state.markPaused(at: now)
        XCTAssertEqual(WorkoutStatusLine.compose(live: state, unit: .kg, next: nil, now: now), "Bench Press, set 2 of 4: 8 × 60 kg. Paused.")
    }

    func testPounds() {
        let bench = strength("Bench Press", sets: 4, done: 1, weightKg: 100 / WeightUnit.poundsPerKilogram)
        let state = liveState([bench], current: bench.sets[1].id)
        XCTAssertEqual(WorkoutStatusLine.compose(live: state, unit: .lb, next: nil, now: now), "Bench Press, set 2 of 4: 8 × 100 lb.")
    }

    func testBodyweightHoldsAndTheEnd() {
        let pushUps = strength("Push-up", sets: 3, done: 0, reps: 12, weightKg: nil)
        var state = liveState([pushUps], current: pushUps.sets[0].id, completed: 0)
        XCTAssertEqual(WorkoutStatusLine.compose(live: state, unit: .kg, next: nil, now: now), "Push-up, set 1 of 3: 12 reps.")

        let plank = WatchExercise(id: UUID(), name: "Plank", detail: "", groupLabel: nil, section: nil, notes: nil,
                                  sets: [WatchSet(id: UUID(), index: "1", label: "45s", isDone: false, seconds: 45, isTimed: true)])
        var hold = liveState([plank], current: plank.sets[0].id, completed: 0)
        hold.setStartedAt = now.addingTimeInterval(-15)
        hold.timedSetSeconds = 45
        XCTAssertEqual(WorkoutStatusLine.compose(live: hold, unit: .kg, next: nil, now: now), "Plank: 45 seconds. 0:30 left.")

        state.currentSetID = nil
        state.exercises[0].sets = state.exercises[0].sets.map { var set = $0; set.isDone = true; return set }
        XCTAssertEqual(WorkoutStatusLine.compose(live: state, unit: .kg, next: nil, now: now), "All sets done. Finish when you're ready.")
    }

    func testNotLive() {
        XCTAssertEqual(WorkoutStatusLine.compose(live: nil, unit: .kg, next: (title: "UPPER", minutes: 55), now: now), "Next up: UPPER, about 55 min.")
        XCTAssertEqual(WorkoutStatusLine.compose(live: nil, unit: .kg, next: (title: "UPPER", minutes: nil), now: now), "Next up: UPPER.")
        XCTAssertEqual(WorkoutStatusLine.compose(live: nil, unit: .kg, next: nil, now: now), "Nothing planned right now.")
    }
}

// MARK: - Today's coach line

final class TodayCoachLineTests: XCTestCase {
    private let fresher = UUID()

    func testAFresherWorkoutForTiredMuscles() {
        let line = TodayCoachLine.pick(.init(fatiguedMuscles: ["Legs"], readinessScore: 0.62, fresherTemplate: (fresher, "FULL"), lowEnergyToday: true))
        XCTAssertEqual(line, TodayCoachLine.Line(text: "Legs still recovering – FULL is fresher.", tone: .caution, action: .startFresher(fresher)))
        let two = TodayCoachLine.pick(.init(fatiguedMuscles: ["Chest", "Triceps"], fresherTemplate: (fresher, "LOWER")))
        XCTAssertEqual(two?.text, "Chest & triceps still recovering – LOWER is fresher.")
        let long = TodayCoachLine.pick(.init(fatiguedMuscles: ["Legs"], fresherTemplate: (fresher, String(repeating: "Long name ", count: 6))))
        XCTAssertEqual(long?.text, "Still recovering – a fresher workout is ready.")
        XCTAssertEqual(long?.action, .startFresher(fresher))
    }

    func testTiredMusclesWithLowReadiness() {
        let line = TodayCoachLine.pick(.init(fatiguedMuscles: ["Legs"], readinessScore: 0.62, lowEnergyToday: true))
        XCTAssertEqual(line, TodayCoachLine.Line(text: "Legs 62 % ready – go by feel today.", tone: .caution))
        XCTAssertNil(TodayCoachLine.pick(.init(fatiguedMuscles: ["Legs"], readinessScore: 0.9)), "ready enough, nothing else applies")
    }

    func testLowEnergy() {
        let line = TodayCoachLine.pick(.init(lowEnergyToday: true, daysLeftForGoal: 2, slackDays: 0, lastDoneText: "Mon"))
        XCTAssertEqual(line, TodayCoachLine.Line(text: "Low energy today – hold last time's numbers.", tone: .calm))
    }

    func testNoDayToSpare() {
        let line = TodayCoachLine.pick(.init(readinessScore: 1, daysLeftForGoal: 2, slackDays: 0, lastDoneText: "Mon"))
        XCTAssertEqual(line?.text, "2 days left for your goal – today keeps the streak.")
        XCTAssertEqual(TodayCoachLine.pick(.init(daysLeftForGoal: 1, slackDays: 0))?.text, "1 day left for your goal – today keeps the streak.")
        XCTAssertNil(TodayCoachLine.pick(.init(daysLeftForGoal: 2, slackDays: 1)), "a day to spare")
        XCTAssertNil(TodayCoachLine.pick(.init(daysLeftForGoal: 0, slackDays: 0)), "goal met")
    }

    func testAllRecovered() {
        XCTAssertEqual(TodayCoachLine.pick(.init(readinessScore: 0.97, lastDoneText: "Mon")),
                       TodayCoachLine.Line(text: "Last done Mon – everything's recovered.", tone: .good))
        XCTAssertNil(TodayCoachLine.pick(.init(fatiguedMuscles: ["Back"], readinessScore: 0.9, lastDoneText: "Mon")), "not all recovered")
        XCTAssertNil(TodayCoachLine.pick(.init(readinessScore: 0.5, lastDoneText: "Mon")))
    }

    func testNothingToSayAndTheLengthLimit() {
        XCTAssertNil(TodayCoachLine.pick(.init()))
        XCTAssertNil(TodayCoachLine.pick(.init(lastDoneText: String(repeating: "x", count: 40))))
        let inputs: [TodayCoachLine.Input] = [
            .init(fatiguedMuscles: ["Quadriceps", "Hamstrings"], readinessScore: 0.4, fresherTemplate: (fresher, "Upper Body Strength")),
            .init(fatiguedMuscles: ["Quadriceps", "Hamstrings", "Glutes"], readinessScore: 0.4),
            .init(lowEnergyToday: true),
            .init(daysLeftForGoal: 3, slackDays: 0),
            .init(lastDoneText: "Wed"),
        ]
        for input in inputs {
            let line = TodayCoachLine.pick(input)
            XCTAssertNotNil(line)
            XCTAssertLessThanOrEqual(line?.text.count ?? 0, TodayCoachLine.maxLength, line?.text ?? "")
        }
    }
}

// MARK: - This week

final class WeekAgendaTests: XCTestCase {
    private func entry(_ title: String, day: Date, _ state: WeekAgenda.Entry.State, color: String? = "#FF6B35") -> WeekAgenda.Entry {
        WeekAgenda.Entry(id: UUID(), title: title, initial: String(title.prefix(1)), colorHex: color, day: day, state: state)
    }

    func testDoneWinsOverPlannedAndAPastPlanIsMissed() {
        let cal = calendar(firstWeekday: 2)
        // Monday 2027-01-11 … Sunday 2027-01-17; today is Friday 15.
        let monday = cal.date(from: DateComponents(year: 2027, month: 1, day: 11))!
        let today = cal.date(from: DateComponents(year: 2027, month: 1, day: 15, hour: 9))!
        func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: monday)!.addingTimeInterval(10 * 3600) }
        let entries = [
            entry("Upper", day: day(0), .planned),
            entry("Upper", day: day(0), .done),
            entry("Lower", day: day(2), .planned),
            entry("Full", day: day(4), .planned, color: nil),
        ]
        let days = WeekAgenda.build(weekStart: monday, today: today, entries: entries,
                                    scheduled: [1: (title: "Mobility", initial: "M", colorHex: nil), 4: (title: "Core", initial: "C", colorHex: nil)],
                                    lowEnergyWeekdays: [6, 4], calendar: cal)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.map(\.mark), [.done, .none, .missed, .none, .planned(colorHex: nil, initial: "F"), .none, .scheduled(initial: "M")])
        XCTAssertEqual(days[0].entries.map(\.state), [.done, .planned], "done ones first")
        XCTAssertEqual(days[0].accessibilityText, "Monday 11, done Upper")
        XCTAssertEqual(days[2].accessibilityText, "Wednesday 13, missed Lower", "a past Wednesday isn't scheduled any more")
        XCTAssertEqual(days[4].accessibilityText, "Friday 15, today, planned Full, energy often dips")
        XCTAssertEqual(days[6].accessibilityText, "Sunday 17, scheduled Mobility")
        XCTAssertEqual(days.map(\.isToday), [false, false, false, false, true, false, false])
        XCTAssertEqual(days.map(\.isLowEnergy), [false, false, false, false, true, false, false], "Wednesday is over")
        XCTAssertEqual(days.first?.date, monday)
    }

    func testASundayWeek() {
        let cal = calendar(firstWeekday: 1)
        let sunday = cal.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 15))!
        let today = cal.date(from: DateComponents(year: 2027, month: 1, day: 12))!
        let days = WeekAgenda.build(weekStart: sunday, today: today, entries: [entry("Lower", day: sunday, .done)],
                                    scheduled: [7: (title: "Core", initial: "C", colorHex: nil)], lowEnergyWeekdays: [], calendar: cal)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.first?.date, cal.startOfDay(for: sunday))
        XCTAssertEqual(days.first?.mark, .done)
        XCTAssertEqual(days.first?.accessibilityText, "Sunday 10, done Lower")
        XCTAssertEqual(days[2].accessibilityText, "Tuesday 12, today")
        XCTAssertEqual(days.last?.mark, .scheduled(initial: "C"))
        XCTAssertEqual(days.last?.accessibilityText, "Saturday 16, scheduled Core")
    }
}
