import XCTest
@testable import GeorgeCore

/// 1.6, "Your Gym Buddy": George's voice – Today's line, the empty pages, the finish, presence –
/// and the rewritten finish quotes and streak words. Direct, short, supportive; no guilt, no
/// pressure, no training through exhaustion. Neutral data only.
final class BuddyCopyTests: XCTestCase {
    // MARK: Today

    func testARunningWorkoutHasNoLine() {
        let running = BuddyCopy.TodayFacts(isWorkoutRunning: true, nextWorkoutTitle: "UPPER", nextWorkoutMinutes: 55,
                                           isRestDay: true, trainedToday: true, daysSinceLastWorkout: 12)
        XCTAssertNil(BuddyCopy.today(running), "the live card comes first")
        XCTAssertNil(BuddyCopy.todayLine(running))
        XCTAssertNil(BuddyCopy.todayLine(.init(isWorkoutRunning: true, hasAnyWorkout: false)))
    }

    func testNothingSetUpPicksAProgramOrAFreeWorkout() {
        let line = BuddyCopy.today(.init(hasAnyWorkout: false))
        XCTAssertEqual(line, BuddyCopy.TodayLine(text: "Pick a program or start a free workout.", moment: .gettingStarted))
        // Never trained and nothing to start: the same way in.
        XCTAssertEqual(BuddyCopy.today(.init(daysSinceLastWorkout: nil))?.moment, .gettingStarted)
        // Trained before but nothing to start (no program): the same.
        XCTAssertEqual(BuddyCopy.todayLine(.init(daysSinceLastWorkout: 3)), BuddyCopy.gettingStarted)
        // A title of blanks is no workout.
        XCTAssertEqual(BuddyCopy.today(.init(nextWorkoutTitle: "  ", nextWorkoutMinutes: 40, daysSinceLastWorkout: 2))?.moment, .gettingStarted)
    }

    func testDoneTodayIsSavedAndAsksForNothingMore() {
        let line = BuddyCopy.today(.init(nextWorkoutTitle: "LOWER", nextWorkoutMinutes: 50, trainedToday: true, daysSinceLastWorkout: 0))
        XCTAssertEqual(line, BuddyCopy.TodayLine(text: "Done for today – your workout is saved.", moment: .doneToday))
        XCTAssertEqual(BuddyCopy.today(.init(isRestDay: true, trainedToday: true, daysSinceLastWorkout: 0))?.moment, .doneToday)
        XCTAssertEqual(BuddyCopy.today(.init(trainedToday: true, hasAnyWorkout: false))?.moment, .doneToday)
    }

    func testARestDayIsPartOfTraining() {
        let line = BuddyCopy.today(.init(nextWorkoutTitle: "UPPER", nextWorkoutMinutes: 55, isRestDay: true, daysSinceLastWorkout: 1))
        XCTAssertEqual(line, BuddyCopy.TodayLine(text: "Recovery is part of training.", moment: .restDay))
        // A rest day is never turned into a nudge, even after a longer break.
        XCTAssertEqual(BuddyCopy.today(.init(nextWorkoutTitle: "UPPER", isRestDay: true, daysSinceLastWorkout: 14))?.moment, .restDay)
        // Nothing set up comes first: there is nothing to rest from.
        XCTAssertEqual(BuddyCopy.today(.init(isRestDay: true, hasAnyWorkout: false))?.moment, .gettingStarted)
    }

    func testAfterTenDaysWeEaseBackIn() {
        let back = BuddyCopy.today(.init(nextWorkoutTitle: "UPPER", nextWorkoutMinutes: 55, daysSinceLastWorkout: 10))
        XCTAssertEqual(back, BuddyCopy.TodayLine(text: "We can ease back in with a suitable workout.", moment: .comeback))
        XCTAssertEqual(BuddyCopy.today(.init(daysSinceLastWorkout: 120))?.moment, .comeback, "also without a next workout")
        XCTAssertEqual(BuddyCopy.today(.init(nextWorkoutTitle: "UPPER", nextWorkoutMinutes: 55, daysSinceLastWorkout: 9))?.moment, .invitation)
        XCTAssertEqual(BuddyCopy.comebackDays, 10)
    }

    func testTheNextWorkoutIsAnInvitation() {
        XCTAssertEqual(BuddyCopy.today(.init(nextWorkoutTitle: "UPPER", nextWorkoutMinutes: 55, daysSinceLastWorkout: 2)),
                       BuddyCopy.TodayLine(text: "Ready when you are – about 55 min.", moment: .invitation))
        XCTAssertEqual(BuddyCopy.todayLine(.init(nextWorkoutTitle: "UPPER", daysSinceLastWorkout: 2)), "Ready when you are.")
        XCTAssertEqual(BuddyCopy.todayLine(.init(nextWorkoutTitle: "UPPER", nextWorkoutMinutes: 0, daysSinceLastWorkout: 2)), "Ready when you are.")
        XCTAssertEqual(BuddyCopy.todayLine(.init(nextWorkoutTitle: "UPPER", nextWorkoutMinutes: -5, daysSinceLastWorkout: 2)), "Ready when you are.")
        // Never trained, with a workout ready: the first one.
        XCTAssertEqual(BuddyCopy.todayLine(.init(nextWorkoutTitle: "Full Body A", nextWorkoutMinutes: 45, daysSinceLastWorkout: nil)),
                       "Ready for your first workout – about 45 min.")
        XCTAssertEqual(BuddyCopy.invitation(minutes: nil, firstWorkout: true), "Ready for your first workout.")
        // The title stays on the card: the line never repeats it.
        let titled = BuddyCopy.todayLine(.init(nextWorkoutTitle: "PUSH DAY", nextWorkoutMinutes: 60, daysSinceLastWorkout: 1)) ?? ""
        XCTAssertFalse(titled.contains("PUSH DAY"))
    }

    func testEveryTodayLineFitsOnOneLine() {
        XCTAssertEqual(BuddyCopy.maxLineLength, TodayCoachLine.maxLength)
        let titles: [String?] = [nil, "", "UPPER", String(repeating: "Very long workout name ", count: 8)]
        let minutes: [Int?] = [nil, 0, 1, 55, 240, 99_999, Int.max]
        let days: [Int?] = [nil, 0, 1, 9, 10, 400]
        var moments = Set<BuddyCopy.TodayMoment>()
        for title in titles {
            for minute in minutes {
                for day in days {
                    for rest in [false, true] {
                        for trained in [false, true] {
                            for any in [false, true] {
                                let facts = BuddyCopy.TodayFacts(nextWorkoutTitle: title, nextWorkoutMinutes: minute, isRestDay: rest,
                                                                 trainedToday: trained, daysSinceLastWorkout: day, hasAnyWorkout: any)
                                guard let line = BuddyCopy.today(facts) else { return XCTFail("only a running workout has no line") }
                                XCTAssertLessThanOrEqual(line.text.count, BuddyCopy.maxLineLength, line.text)
                                XCTAssertFalse(line.text.isEmpty)
                                moments.insert(line.moment)
                            }
                        }
                    }
                }
            }
        }
        XCTAssertEqual(moments, Set(BuddyCopy.TodayMoment.allCases), "every rule is reachable")
        // A length that doesn't fit is left out rather than cut.
        XCTAssertEqual(BuddyCopy.invitation(minutes: Int.max, firstWorkout: true), "Ready for your first workout.")
        XCTAssertEqual(BuddyCopy.invitation(minutes: 240), "Ready when you are – about 240 min.")
    }

    // MARK: Empty pages

    func testEmptyPagesSayOneThingAndOfferOneAction() {
        for kind in BuddyCopy.EmptyKind.allCases {
            let state = BuddyCopy.emptyState(kind)
            XCTAssertFalse(state.title.isEmpty, "\(kind)")
            XCTAssertTrue(state.message.hasSuffix("."), "\(kind): one sentence")
            XCTAssertFalse(state.message.dropLast().contains(". "), "\(kind): one sentence")
            if let action = state.actionTitle { XCTAssertFalse(action.isEmpty, "\(kind)") }
        }
        XCTAssertEqual(BuddyCopy.emptyState(.noWorkouts),
                       BuddyCopy.EmptyState(title: "No Workouts Yet", message: "Pick a program or start a free workout.", actionTitle: "Start Workout"))
        XCTAssertEqual(BuddyCopy.emptyState(.noPrograms).actionTitle, "New Program")
        XCTAssertEqual(BuddyCopy.emptyState(.noTemplates).actionTitle, "New Template")
        XCTAssertEqual(BuddyCopy.emptyState(.emptyHistory).actionTitle, "New Workout")
        XCTAssertNil(BuddyCopy.emptyState(.noSearchResults).actionTitle, "nothing to start from a search")
        XCTAssertNil(BuddyCopy.emptyState(.noExercisesFound).actionTitle)
    }

    // MARK: Finish

    func testSavedAndMissingValues() {
        XCTAssertEqual(BuddyCopy.workoutSaved, "Your workout is saved.")
        XCTAssertNil(BuddyCopy.missingValues(count: 0))
        XCTAssertNil(BuddyCopy.missingValues(count: -1))
        XCTAssertEqual(BuddyCopy.missingValues(count: 1), "1 set is missing a value. You can add it or leave it open.")
        XCTAssertEqual(BuddyCopy.missingValues(count: 3), "3 sets are missing a value. You can add them or leave them open.")
        XCTAssertEqual(BuddyCopy.addMissingValues, "Add Values")
    }

    func testSetsMissingAValueCountsDoneSetsWithoutTheirNumber() {
        var content = WorkoutContent()
        content.append(items: [
            // Reps: a target number counts as the value; "AMRAP" without logged reps doesn't.
            WorkoutItem(name: "Bench", sets: [
                WorkoutSet(targetReps: "8", targetWeight: 60, isDone: true),
                WorkoutSet(targetReps: "AMRAP", targetWeight: 50, isDone: true),
                WorkoutSet(targetReps: "AMRAP", reps: 12, isDone: true),
                WorkoutSet(targetReps: "AMRAP"), // open: not missing, just not done
            ]),
            // Bodyweight reps: no weight is fine.
            WorkoutItem(name: "Push-up", sets: [WorkoutSet(reps: 15, isDone: true)]),
            WorkoutItem(name: "Plank", mode: .time, sets: [WorkoutSet(isDone: true), WorkoutSet(targetSeconds: 60, isDone: true)]),
            WorkoutItem(name: "Row 500 m", mode: .distance, sets: [WorkoutSet(isDone: true), WorkoutSet(meters: 500, isDone: true)]),
        ], asGroup: false)
        // A cardio phase's time comes from the clock: never missing.
        content.append(items: [WorkoutItem(name: "Warm-up", mode: .time, sets: [WorkoutSet(isDone: true)], phase: CardioPhase(kind: .warmUp))], asGroup: false)
        XCTAssertEqual(BuddyCopy.setsMissingAValue(in: content), 3)
        XCTAssertEqual(BuddyCopy.setsMissingAValue(in: WorkoutContent()), 0)
        XCTAssertEqual(BuddyCopy.missingValues(count: BuddyCopy.setsMissingAValue(in: content)),
                       "3 sets are missing a value. You can add them or leave them open.")
    }

    // MARK: Presence

    func testPresence() {
        XCTAssertEqual(BuddyCopy.Presence.standard, .compact)
        XCTAssertEqual(BuddyCopy.Presence.allCases.map(\.title), ["Full", "Compact", "Quiet"])
        XCTAssertFalse(BuddyCopy.Presence.quiet.showsFigure)
        XCTAssertFalse(BuddyCopy.Presence.quiet.showsLines)
        XCTAssertTrue(BuddyCopy.Presence.compact.showsFigure && BuddyCopy.Presence.compact.showsLines)
        XCTAssertTrue(BuddyCopy.Presence.full.showsFigure && BuddyCopy.Presence.full.showsLines)
        XCTAssertEqual(BuddyCopy.Presence(rawValue: "quiet"), .quiet, "stored by its raw value")
        for presence in BuddyCopy.Presence.allCases { XCTAssertTrue(presence.detail.hasSuffix(".")) }
    }

    // MARK: The voice

    /// Everything George says as the buddy, the finish quotes included.
    private var everyLine: [String] {
        var lines = [BuddyCopy.role, BuddyCopy.promise, BuddyCopy.gettingStarted, BuddyCopy.comeback, BuddyCopy.restDay,
                     BuddyCopy.doneToday, BuddyCopy.workoutSaved, BuddyCopy.presenceFooter, BuddyCopy.addMissingValues,
                     BuddyCopy.invitation(minutes: 55), BuddyCopy.invitation(minutes: nil, firstWorkout: true)]
        lines += [1, 2].compactMap { BuddyCopy.missingValues(count: $0) }
        lines += BuddyCopy.EmptyKind.allCases.flatMap { kind -> [String] in
            let state = BuddyCopy.emptyState(kind)
            return [state.title, state.message] + [state.actionTitle].compactMap { $0 }
        }
        lines += BuddyCopy.Presence.allCases.flatMap { [$0.title, $0.detail] }
        lines += FinishQuote.records + FinishQuote.lowEnergy + FinishQuote.partial + FinishQuote.long + FinishQuote.general
        lines += FinishQuote.streak.map { String(format: $0, 4) }
        return lines
    }

    func testNoGuiltNoPressureNoToughness() {
        let banned = ["!", "missed", "lazy", "weak", "fail", "excuse", "discipline", "push through", "no pain", "don't care",
                      "didn't feel like", "count double", "low battery", "who you are", "superpower", "limit", "harder",
                      "disappoint", "guaranteed", "must"]
        for line in everyLine {
            let lower = line.lowercased()
            for word in banned { XCTAssertFalse(lower.contains(word), "“\(line)” says “\(word)”") }
            XCTAssertFalse(line.unicodeScalars.contains { $0.properties.isEmojiPresentation }, "no emoji: \(line)")
        }
    }

    // MARK: Finish quotes

    func testFinishQuotesKeepTheirPick() {
        XCTAssertTrue(FinishQuote.records.contains(FinishQuote.pick(.init(hasRecord: true, energyBefore: 1), seed: 5)), "a confirmed record first")
        XCTAssertTrue(FinishQuote.lowEnergy.contains(FinishQuote.pick(.init(energyBefore: 2, completion: 0.5), seed: 1)))
        XCTAssertTrue(FinishQuote.partial.contains(FinishQuote.pick(.init(completion: 0.5, minutes: 90), seed: 1)))
        XCTAssertEqual(FinishQuote.pick(.init(streakWeeks: 6), seed: 2), "Week 6 of your streak. Steady weeks like this add up.")
        XCTAssertEqual(FinishQuote.pick(.init(streakWeeks: 6), seed: 3), FinishQuote.general[3], "odd seeds skip the streak line")
        XCTAssertEqual(FinishQuote.pick(.init(minutes: 80), seed: 4), FinishQuote.long[0])
        XCTAssertTrue(FinishQuote.general.contains(FinishQuote.pick(.init(), seed: -7)))
        // The same seed, the same line.
        XCTAssertEqual(FinishQuote.pick(.init(), seed: 42), FinishQuote.pick(.init(), seed: 42))
        // The lowest seed doesn't trap.
        XCTAssertTrue(FinishQuote.general.contains(FinishQuote.pick(.init(), seed: .min)))
    }

    func testLowEnergyPraisesASensibleChoiceNotToughness() {
        for line in FinishQuote.lowEnergy {
            let lower = line.lowercased()
            XCTAssertTrue(["lighter", "adjust", "easing off"].contains { lower.contains($0) }, line)
            XCTAssertFalse(lower.contains("hard day") || lower.contains("full effort") || lower.contains("showed up"), line)
        }
    }

    // MARK: Streak words

    private func summary(_ status: CurrentWeekStatus, needed: Int, weeks: Int = 4) -> StreakSummary {
        let week = CurrentWeek(weekStart: Date(timeIntervalSince1970: 1_800_000_000), goal: 3, workoutDays: 3 - needed, effectiveDays: 3 - needed,
                               neededDays: needed, remainingDays: needed, workedOutToday: false, hadRescue: false, status: status, dots: [])
        return StreakSummary(currentWeeks: weeks, bestWeeks: weeks, streakWorkoutDays: 12, totalWorkoutDays: 20, credits: 0, maxCredits: 2,
                             weeksUntilNextCredit: 1, thisWeek: week, history: [])
    }

    func testStreakWordsStayCalm() {
        XCTAssertEqual(summary(.tight, needed: 2).headline, "2 more days this week — no day to spare")
        XCTAssertEqual(summary(.tight, needed: 1).headline, "1 more day this week — no day to spare")
        XCTAssertEqual(summary(.rescueAvailable, needed: 2).headline, "A quick workout today keeps your streak")
        XCTAssertEqual(summary(.onBreak, needed: 0).headline, "Break week — your streak is safe")
        let all: [CurrentWeekStatus] = [.goalMet, .onTrack, .tight, .rescueAvailable, .creditWillCover, .atRisk, .fresh, .onBreak]
        for status in all {
            let headline = summary(status, needed: 2).headline
            XCTAssertFalse(headline.contains("Every day counts"), headline)
            XCTAssertFalse(headline.contains("!"), headline)
        }
    }

    // MARK: Presence on the watch

    func testQuietReachesTheWatchAndOlderPhonesKeepGeorge() throws {
        let quiet = WatchSnapshot(templates: [], upcoming: [], streak: nil, live: nil, unit: .kg, buddyQuiet: true)
        let decoded = try JSONDecoder().decode(WatchSnapshot.self, from: JSONEncoder().encode(quiet))
        XCTAssertEqual(decoded.buddyQuiet, true)
        // A phone from before 1.6 sends no such key: George shows as before.
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(quiet)) as? [String: Any])
        json.removeValue(forKey: "buddyQuiet")
        let older = try JSONDecoder().decode(WatchSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(older.buddyQuiet)
        XCTAssertNil(WatchSnapshot(templates: [], upcoming: [], streak: nil, live: nil, unit: .kg).buddyQuiet)
    }

    func testARestDayReachesTheGlancesForThatDayOnly() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .current
        let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22)))
        let rest = WatchRestDay(day: day, reason: "Goal met · 3 of 3 days")
        XCTAssertTrue(rest.isOn(day.addingTimeInterval(20 * 3600), calendar: calendar))
        XCTAssertFalse(rest.isOn(day.addingTimeInterval(25 * 3600), calendar: calendar))
        let snapshot = WatchSnapshot(templates: [], upcoming: [], streak: nil, live: nil, unit: .kg, restDay: rest)
        let decoded = try JSONDecoder().decode(WatchSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded.restDay, rest)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        json.removeValue(forKey: "restDay")
        XCTAssertNil(try JSONDecoder().decode(WatchSnapshot.self, from: JSONSerialization.data(withJSONObject: json)).restDay)
    }
}
