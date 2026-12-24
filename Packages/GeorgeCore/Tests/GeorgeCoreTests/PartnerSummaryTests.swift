import XCTest
@testable import GeorgeCore

/// What partners see of a day (`GDay`): only George's own workouts – Apple Health workouts, the full
/// fitness score and kcal never get in. The week of Monday 2026-12-21 in Vienna; made-up workouts.
final class PartnerSummaryTests: XCTestCase {
    let vienna = TimeZone(identifier: "Europe/Vienna")!
    var calendar: Calendar { .training(timeZone: vienna) }
    let me = "_a1f0000000000000000000000000000a"
    let squatID = "fedb:Barbell_Squat"
    let library = ["fedb:Barbell_Squat": "Barbell Squat", "fedb:Plank": "Plank"]

    func date(_ month: Int, _ day: Int, _ hour: Int = 18, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: month == 1 ? 2027 : 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    func lift(_ name: String, id: String?, _ sets: [(reps: Int, kg: Double)], kind: WorkoutKind? = nil, warmup: Bool = false) -> WorkoutItem {
        var all = sets.map { WorkoutSet(reps: $0.reps, weight: $0.kg, isDone: true) }
        if warmup { all.insert(WorkoutSet(kind: .warmup, reps: 10, weight: 20, isDone: true), at: 0) }
        return WorkoutItem(exerciseID: id, name: name, kind: kind, sets: all)
    }

    func session(_ date: Date, minutes: Double = 50, kind: WorkoutKind = .gym, items: [WorkoutItem] = [],
                 origin: PartnerSession.Origin = .george, rescue: Bool = false, kcal: Double = 0) -> PartnerSession {
        PartnerSession(record: SessionRecord(id: UUID(), date: date, title: "Workout", kind: kind, durationSeconds: minutes * 60,
                                             energyKcal: kcal, isCompleted: true, content: WorkoutContent(blocks: [WorkoutBlock(items: items)])),
                       isRescue: rescue, origin: origin)
    }

    func input(_ sessions: [PartnerSession], goal: Int = 3, rescueCountsDouble: Bool = true, breaks: Set<Date> = [],
               scores: [PartnerScore] = []) -> PartnerSummary.Input {
        PartnerSummary.Input(sessions: sessions, streak: StreakConfig(defaultGoal: goal, rescueCountsDouble: rescueCountsDouble),
                             minimumMinutes: 10, rescueMinutes: 5, breakWeeks: breaks, scores: scores)
    }

    func days(_ input: PartnerSummary.Input, sharing: PartnerSharing = .defaults, from: Date? = nil, now: Date) -> [PartnerRecords.Day] {
        PartnerSummary.days(input, user: me, sharing: sharing, from: from ?? date(12, 14, 0), through: now, calendar: calendar, now: now,
                            libraryName: { self.library[$0] })
    }

    func day(_ key: String, in list: [PartnerRecords.Day]) throws -> PartnerRecords.Day {
        try XCTUnwrap(list.first { $0.day == key }, "no record for \(key)")
    }

    // MARK: -

    func testDefaultsShareTheAgreedNumbers() {
        let d = PartnerSharing.defaults
        // Owner decision 2026-12-24: everything on; each person turns off what they keep to themselves.
        XCTAssertTrue(PartnerSharing.Choice.allCases.allSatisfy { d[$0] }, "all on by default")
        XCTAssertEqual([d.workoutDays, d.minutes, d.sessions, d.goalStatus, d.records, d.hardSets, d.volume, d.fitnessScore, d.workoutDetails],
                       Array(repeating: true, count: 9))
        XCTAssertEqual(PartnerSharing.Choice.allCases.count, 9)
        XCTAssertTrue(PartnerSharing.Choice.allCases.allSatisfy { !$0.title.isEmpty && $0.detail.hasSuffix(".") })
        var copy = d
        copy[.volume] = false
        XCTAssertFalse(copy.volume)
        XCTAssertFalse(copy.shares(.volume))
        XCTAssertTrue(d.shares(.volume))
        copy[.workoutDetails] = false
        XCTAssertFalse(copy.workoutDetails)
        XCTAssertTrue(d.shares(.teamGoal))
        XCTAssertFalse(PartnerSharing(goalStatus: false).shares(.teamGoal))
        XCTAssertFalse(PartnerSharing(hardSets: false).shares(.sets))
    }

    func testADayFromAGeorgeWorkout() throws {
        let workout = session(date(12, 21, 18), minutes: 50, items: [
            lift("Squat", id: squatID, [(5, 100), (5, 100), (5, 100)], warmup: true),
            lift("Grandma's secret lift", id: "custom:0001", [(10, 20), (10, 20)]),
            lift("Hamstring stretch", id: nil, [(1, 0), (1, 0)], kind: .stretch),
        ])
        let list = days(input([workout]), now: date(12, 21, 20))
        XCTAssertEqual(list.map(\.day), ["2026-12-21"])
        let monday = try day("2026-12-21", in: list)
        XCTAssertEqual(monday.user, me)
        XCTAssertEqual(monday.workoutDay, true)
        XCTAssertEqual(monday.sessions, 1)
        XCTAssertEqual(monday.minutes, 50)
        XCTAssertEqual(monday.cardioMinutes, 0)
        XCTAssertEqual(monday.hardSets, 5, "working sets of strength work: no warm-ups, no stretching")
        XCTAssertEqual(monday.volumeKg, 1900, "on by default: 3 × 5 × 100 + 2 × 10 × 20, no warm-ups")
        XCTAssertEqual(monday.records, 0, "the first time is never a record")
        XCTAssertEqual(monday.highlights, [])
        XCTAssertNil(monday.fitnessScore, "no score handed in")
        XCTAssertEqual(monday.goal, PartnerGoal(goal: 3, days: 1, weekStart: "2026-12-21", state: .onTrack))
        XCTAssertEqual(monday.goal?.progressText, "1 of 3 this week")
        XCTAssertEqual(monday.modifiedAt, PartnerRecords.normalized(date(12, 21, 20)))
    }

    func testRecordsShowLibraryOrTypedNames() throws {
        let before = session(date(12, 14), items: [
            lift("Squats with my own typo", id: squatID, [(5, 100)]),
            lift("Grandma's secret lift", id: "custom:0001", [(10, 20)]),
            lift("Private move", id: nil, [(10, 20)]),
        ])
        let after = session(date(12, 21), items: [
            lift("Squats with my own typo", id: squatID, [(5, 105)]),
            lift("Grandma's secret lift", id: "custom:0001", [(10, 25)]),
            lift("Private move", id: nil, [(10, 25)]),
        ])
        let list = days(input([before, after]), now: date(12, 21, 20))
        let monday = try day("2026-12-21", in: list)
        XCTAssertEqual(monday.records, 3, "one per exercise")
        // Owner decision 2026-12-24: the person's own exercises go with the names they gave them.
        XCTAssertEqual(Set(monday.highlights ?? []), [PartnerHighlight(exercise: "Barbell Squat", metric: .weight),
                                                      PartnerHighlight(exercise: "Grandma's secret lift", metric: .weight),
                                                      PartnerHighlight(exercise: "Private move", metric: .weight)])
        XCTAssertEqual(try day("2026-12-14", in: list).records, 0)
        let json = String(decoding: try PartnerRecords.encode(monday), as: UTF8.self)
        for hidden in ["typo", "custom:", "fedb:", "name:"] {
            XCTAssertFalse(json.contains(hidden), "\(hidden) must not leave the device")
        }
        XCTAssertEqual(monday.highlights?.first { $0.exercise == "Barbell Squat" }?.text, "Barbell Squat – heaviest weight")
        // Records not shared: no count, no names.
        let hidden = try day("2026-12-21", in: days(input([before, after]), sharing: PartnerSharing(records: false), now: date(12, 21, 20)))
        XCTAssertNil(hidden.records)
        XCTAssertNil(hidden.highlights)
    }

    func testExerciseNamesTypedNamesOnlyForOwnExercises() {
        let name = { (key: String, typed: String) in PartnerSummary.exerciseName(key, typedName: typed, libraryName: { self.library[$0] }) }
        XCTAssertEqual(name(squatID, "Squats with my own typo"), "Barbell Squat", "a library exercise keeps the library's name")
        XCTAssertEqual(name("custom:1234", "  Grandma's   lift "), "Grandma's lift")
        XCTAssertEqual(name("name:my move", "My move"), "My move")
        XCTAssertEqual(name("fedb:Not_In_The_Library", "Old name"), "Old name")
        XCTAssertEqual(name("custom:1", "Line one\nline two"), "Custom exercise", "the name filter still applies")
        XCTAssertEqual(name("custom:1", "Scheiße"), "Custom exercise")
        XCTAssertEqual(name("custom:1", String(repeating: "a", count: 61)), "Custom exercise")
        XCTAssertEqual(name("custom:1", String(repeating: "a", count: 60)), String(repeating: "a", count: 60))
    }

    func testExerciseNamesNeverUseTypedText() {
        let name = { (key: String) in PartnerSummary.exerciseName(key, libraryName: { self.library[$0] }) }
        XCTAssertEqual(name(squatID), "Barbell Squat")
        XCTAssertEqual(name("custom:1234"), "Custom exercise")
        XCTAssertEqual(name("name:my move"), "Custom exercise")
        XCTAssertEqual(name("fedb:Not_In_The_Library"), "Custom exercise")
        XCTAssertEqual(PartnerSummary.exerciseName("fedb:x", libraryName: { _ in "  " }), "Custom exercise")
        // Even a resolver that would answer for custom ids isn't asked.
        XCTAssertEqual(PartnerSummary.exerciseName("custom:1", libraryName: { _ in "Leaked" }), "Custom exercise")
    }

    func testNothingFromAppleHealthGetsIn() throws {
        let george = session(date(12, 21, 9), minutes: 40, items: [lift("Squat", id: squatID, [(5, 100)])], kcal: 999)
        // Apple Health workouts: a long run the same day and one the next day.
        let healthRun = session(date(12, 21, 18), minutes: 75, kind: .cardio, origin: .appleHealth, kcal: 888)
        let healthNext = session(date(12, 22, 18), minutes: 60, kind: .cardio, origin: .appleHealth)
        let scores = [PartnerScore(basis: .includesHealth, day: date(12, 21), value: 88),
                      PartnerScore(basis: .georgeOnly, day: date(12, 21), value: 61),
                      PartnerScore(basis: .includesHealth, day: date(12, 22), value: 90)]
        let sharing = PartnerSharing(volume: true, fitnessScore: true)
        let list = days(input([george, healthRun, healthNext], goal: 2, scores: scores), sharing: sharing, now: date(12, 22, 20))
        let monday = try day("2026-12-21", in: list)
        XCTAssertEqual(monday.sessions, 1)
        XCTAssertEqual(monday.minutes, 40, "the Health run's 75 minutes stay out")
        XCTAssertEqual(monday.cardioMinutes, 0)
        XCTAssertEqual(monday.fitnessScore, 61, "only the George-only score")
        let tuesday = try day("2026-12-22", in: list)   // today: only for the goal
        XCTAssertEqual(tuesday.sessions, 0)
        XCTAssertEqual(tuesday.workoutDay, false)
        XCTAssertEqual(tuesday.minutes, 0)
        XCTAssertNil(tuesday.fitnessScore, "the full score never goes")
        XCTAssertEqual(tuesday.goal?.days, 1, "a Health workout doesn't count for the shared goal")
        XCTAssertEqual(PartnerSummary.georgeSessions([george, healthRun]).count, 1)
        // No Health-derived or energy field anywhere in the JSON.
        for record in list {
            let json = String(decoding: try PartnerRecords.encode(record), as: UTF8.self).lowercased()
            for word in ["kcal", "energy", "heart", "bodymass", "weightkg", "hrv", "sleep", "999", "888", "88,", "90"] {
                XCTAssertFalse(json.contains(word), "\(word) in \(json)")
            }
        }
    }

    func testWorkoutDaysFollowTheStreakRules() throws {
        let tooShort = session(date(12, 21), minutes: 2)
        let loggedSets = session(date(12, 22), minutes: 1, items: [lift("Squat", id: squatID, [(5, 100), (5, 100), (5, 100)])])
        let rescue = session(date(12, 23), minutes: 5, rescue: true)
        let list = days(input([tooShort, loggedSets, rescue], goal: 4), now: date(12, 23, 20))
        XCTAssertEqual(try day("2026-12-21", in: list).workoutDay, false, "2 minutes are no training day")
        XCTAssertEqual(try day("2026-12-21", in: list).sessions, 1, "but still a workout")
        XCTAssertEqual(try day("2026-12-22", in: list).workoutDay, true, "3 sets of strength count")
        XCTAssertEqual(try day("2026-12-23", in: list).workoutDay, true, "a rescue workout counts")
        XCTAssertEqual(try day("2026-12-23", in: list).goal?.days, 3, "the rescue counts double, as in the streak")
    }

    func testGoalStatesThroughTheWeek() throws {
        let mon = session(date(12, 21)), tue = session(date(12, 22))
        // Goal 4 after Monday and Tuesday.
        let goal4 = input([mon, tue], goal: 4)
        XCTAssertEqual(try day("2026-12-22", in: days(goal4, now: date(12, 22, 20))).goal?.state, .onTrack)
        // A past day reads as of its end: after Tuesday 5 days are left for 2.
        XCTAssertEqual(try day("2026-12-22", in: days(goal4, now: date(12, 25, 20))).goal?.state, .onTrack)
        // Friday evening, nothing today: Sat and Sun are still open for 2 (today counts until it ends).
        XCTAssertEqual(try day("2026-12-25", in: days(goal4, now: date(12, 25, 20))).goal?.state, .onTrack)
        XCTAssertEqual(try day("2026-12-26", in: days(goal4, now: date(12, 26, 20))).goal?.state, .tight)
        // Sunday: one day for 2 – a rescue workout would still make it …
        XCTAssertEqual(try day("2026-12-27", in: days(goal4, now: date(12, 27, 20))).goal?.state, .tight)
        // … unless rescues don't count double.
        let noRescue = input([mon, tue], goal: 4, rescueCountsDouble: false)
        XCTAssertEqual(try day("2026-12-27", in: days(noRescue, now: date(12, 27, 20))).goal?.state, .outOfReach)
        // Met with goal 2.
        XCTAssertEqual(try day("2026-12-22", in: days(input([mon, tue], goal: 2), now: date(12, 22, 20))).goal?.state, .met)
        XCTAssertEqual(try day("2026-12-22", in: days(input([mon, tue], goal: 2), now: date(12, 22, 20))).goal?.progressText,
                       "2 of 2 this week")
    }

    func testTheLastDayOfAWeekKeepsItsFinalState() throws {
        let mon = session(date(12, 21)), tue = session(date(12, 22)), sun = session(date(12, 27))
        let later = date(12, 29, 20)
        let notReached = try day("2026-12-27", in: days(input([mon, tue, sun], goal: 4), now: later))
        XCTAssertEqual(notReached.goal, PartnerGoal(goal: 4, days: 3, weekStart: "2026-12-21", state: .notReached))
        XCTAssertEqual(try day("2026-12-27", in: days(input([mon, tue, sun], goal: 3), now: later)).goal?.state, .met)
        // A break week is neutral, during the week and after it.
        let breaks: Set<Date> = [date(12, 23)]
        XCTAssertEqual(try day("2026-12-21", in: days(input([mon], goal: 3, breaks: breaks), now: date(12, 21, 20))).goal?.state, .onBreak)
        let finalBreak = try day("2026-12-27", in: days(input([sun], goal: 3, breaks: breaks), now: later))
        XCTAssertEqual(finalBreak.goal?.state, .onBreak)
        XCTAssertEqual(finalBreak.goal?.progressText, "Break week")
        // The new week starts fresh.
        XCTAssertEqual(try day("2026-12-29", in: days(input([mon, tue, sun], goal: 3), now: later)).goal?.weekStart, "2026-12-28")
    }

    func testATrainedWeekEndsWithItsFinalStatus() throws {
        // Goal 3, two workouts in the week of 14 December, none on its Sunday.
        let mon = session(date(12, 14)), wed = session(date(12, 16))
        let tuesday = date(12, 22, 20)
        let list = days(input([mon, wed]), now: tuesday)
        XCTAssertEqual(list.map(\.day), ["2026-12-14", "2026-12-16", "2026-12-20", "2026-12-22"])
        let sunday = try day("2026-12-20", in: list)
        XCTAssertEqual(sunday.goal, PartnerGoal(goal: 3, days: 2, weekStart: "2026-12-14", state: .notReached))
        XCTAssertEqual(sunday.sessions, 0)
        XCTAssertEqual(sunday.workoutDay, false)
        XCTAssertEqual(try day("2026-12-16", in: list).goal?.state, .onTrack, "Wednesday as of its end: 4 days left for 1")
        // On the Sunday itself it was today's live record; the rebuild a day later replaces it.
        let onSunday = days(input([mon, wed]), now: date(12, 20, 20))
        XCTAssertEqual(try day("2026-12-20", in: onSunday).goal?.state, .tight, "one workout tonight still makes it")
        let changes = PartnerSummary.changes(built: list, existing: onSunday, user: me, firstDay: "2026-12-14", lastDay: "2026-12-22")
        XCTAssertEqual(changes.save.map(\.day), ["2026-12-20", "2026-12-22"])
        XCTAssertTrue(changes.delete.isEmpty)
        // The recap reads the final status.
        let member = PartnerRecords.Member(user: me, displayName: "Ana", joinedAt: date(12, 1))
        let recap = try XCTUnwrap(PartnerRecap.week(starting: "2026-12-14", days: list, members: [me: member], me: me))
        XCTAssertEqual(recap.lines.first?.goalMet, false)
        // A week without George workouts gets no record, and nothing closes while the goal is private.
        XCTAssertFalse(days(input([wed]), now: tuesday).contains { $0.day == "2026-12-13" })
        XCTAssertEqual(days(input([mon, wed]), sharing: PartnerSharing(goalStatus: false), now: tuesday).map(\.day),
                       ["2026-12-14", "2026-12-16"])
    }

    func testARescueStillCountsOnTheLastDayAfterAWorkout() throws {
        // Goal 4: Monday, Tuesday and Sunday evening – one more needed, and Sunday is the last day.
        let mon = session(date(12, 21)), tue = session(date(12, 22)), sun = session(date(12, 27, 18))
        let late = date(12, 27, 20)
        XCTAssertEqual(try day("2026-12-27", in: days(input([mon, tue, sun], goal: 4), now: late)).goal?.state, .tight,
                       "a rescue workout tonight counts double, as the streak says")
        XCTAssertEqual(try day("2026-12-27", in: days(input([mon, tue, sun], goal: 4, rescueCountsDouble: false), now: late)).goal?.state,
                       .outOfReach)
        let rescued = session(date(12, 23), minutes: 5, rescue: true)
        XCTAssertEqual(try day("2026-12-27", in: days(input([mon, rescued, sun], goal: 5), now: late)).goal?.state, .outOfReach,
                       "the week's rescue is used")
    }

    func testTodayHasARecordOnlyWhileTheGoalIsShared() throws {
        let mon = session(date(12, 21))
        let shared = days(input([mon]), now: date(12, 23, 8))
        XCTAssertEqual(shared.map(\.day), ["2026-12-21", "2026-12-23"])
        let today = try day("2026-12-23", in: shared)
        XCTAssertEqual(today.goal?.state, .onTrack)
        XCTAssertEqual(today.sessions, 0)
        let quiet = days(input([mon]), sharing: PartnerSharing(goalStatus: false), now: date(12, 23, 8))
        XCTAssertEqual(quiet.map(\.day), ["2026-12-21"])
        XCTAssertNil(quiet.first?.goal)
    }

    func testFieldsFollowTheSharingChoices() throws {
        let workout = session(date(12, 21), minutes: 45, items: [lift("Squat", id: squatID, [(5, 100), (5, 100)], warmup: true)])
        let minimal = PartnerSharing(workoutDays: true, minutes: false, sessions: false, hardSets: false, goalStatus: false, records: false)
        let monday = try day("2026-12-21", in: days(input([workout]), sharing: minimal, now: date(12, 21, 20)))
        XCTAssertEqual(monday.workoutDay, true)
        XCTAssertNil(monday.sessions)
        XCTAssertNil(monday.minutes)
        XCTAssertNil(monday.cardioMinutes)
        XCTAssertNil(monday.hardSets)
        XCTAssertNil(monday.goal)
        XCTAssertNil(monday.records)
        let none = PartnerSharing(workoutDays: false, minutes: false, sessions: false, hardSets: false, goalStatus: false, records: false,
                                  volume: false, fitnessScore: false, workoutDetails: false)
        XCTAssertTrue(days(input([workout]), sharing: none, now: date(12, 21, 20)).isEmpty, "sharing nothing writes nothing")
        var detailsOnly = none
        detailsOnly.workoutDetails = true
        XCTAssertTrue(days(input([workout]), sharing: detailsOnly, now: date(12, 21, 20)).isEmpty, "workout details are GSession records")
        // Volume when turned on: working sets only, whole kg.
        let volume = try day("2026-12-21", in: days(input([workout]), sharing: PartnerSharing(volume: true), now: date(12, 21, 20)))
        XCTAssertEqual(volume.volumeKg, 1000)
    }

    func testCardioMinutes() throws {
        let run = session(date(12, 21, 7), minutes: 30.4, kind: .cardio)
        let lifting = session(date(12, 21, 18), minutes: 45, items: [lift("Squat", id: squatID, [(5, 100)])])
        let monday = try day("2026-12-21", in: days(input([run, lifting]), now: date(12, 21, 20)))
        XCTAssertEqual(monday.minutes, 75)
        XCTAssertEqual(monday.cardioMinutes, 30)
        XCTAssertEqual(monday.sessions, 2)

        // A workout with a strength and a cardio part: the cardio part's time.
        let bike = { (kind: PhaseKind, minutes: Int) in
            WorkoutItem(name: "Bike", kind: .cardio, mode: .time, sets: [WorkoutSet(targetSeconds: minutes * 60)], restSeconds: 0,
                        phase: CardioPhase(kind: kind))
        }
        var content = WorkoutContent(blocks: [
            WorkoutBlock(section: "STRENGTH", items: [WorkoutItem(name: "Leg Press", sets: [WorkoutSet(targetReps: "8", targetWeight: 80),
                                                                                            WorkoutSet(targetReps: "8", targetWeight: 80)])],
                         part: .strength),
            WorkoutBlock(section: "CARDIO", items: [bike(.warmUp, 5)], part: .cardio),
            WorkoutBlock(section: "CARDIO", items: [bike(.zone2, 20)], part: .cardio),
        ])
        content.markPerformed(parts: [.strength, .cardio], at: date(12, 22))
        let parts = try XCTUnwrap(ThaliaParts(content: content))
        XCTAssertGreaterThan(parts.cardioSeconds, 0)
        let mixed = PartnerSession(record: SessionRecord(id: UUID(), date: date(12, 22), title: "Mixed", kind: .gym, durationSeconds: 3600,
                                                         isCompleted: true, content: content))
        let tuesday = try day("2026-12-22", in: days(input([mixed]), now: date(12, 22, 20)))
        XCTAssertEqual(tuesday.minutes, 60)
        XCTAssertEqual(tuesday.cardioMinutes, Int((Double(parts.cardioSeconds) / 60).rounded()))
        XCTAssertEqual(tuesday.hardSets, 2)
    }

    func testTheRangeStaysWithinTwelveWeeksAndToday() {
        let now = date(12, 21, 20)
        let old = session(calendar.addingDays(-100, to: now))
        let kept = session(calendar.addingDays(-83, to: now))
        let gone = session(calendar.addingDays(-84, to: now))
        let list = PartnerSummary.days(input([old, kept, gone]), user: me, sharing: PartnerSharing(goalStatus: false),
                                       from: calendar.addingDays(-200, to: now), through: calendar.addingDays(3, to: now),
                                       calendar: calendar, now: now, libraryName: { _ in nil })
        XCTAssertEqual(list.map(\.day), ["2026-09-29"], "83 days back is the oldest kept; nothing after today")
        // With the goal shared, the kept week also gets its closing Sunday, and today its status.
        let withGoal = PartnerSummary.days(input([old, kept, gone]), user: me, sharing: .defaults,
                                           from: calendar.addingDays(-200, to: now), through: calendar.addingDays(3, to: now),
                                           calendar: calendar, now: now, libraryName: { _ in nil })
        XCTAssertEqual(withGoal.map(\.day), ["2026-09-29", "2026-10-04", "2026-12-21"])
        let keys = PartnerSummary.dayKeys(from: calendar.addingDays(-200, to: now), through: calendar.addingDays(3, to: now),
                                          calendar: calendar, now: now)
        XCTAssertEqual(keys?.first, "2026-09-29")
        XCTAssertEqual(keys?.last, "2026-12-21")
        XCTAssertNil(PartnerSummary.dayKeys(from: calendar.addingDays(1, to: now), through: calendar.addingDays(3, to: now),
                                            calendar: calendar, now: now), "only days ahead: nothing")
        let full = PartnerSummary.fullRange(now: now, calendar: calendar)
        XCTAssertEqual(PartnerRecords.dayKey(for: full.from, calendar: calendar), "2026-09-29")
        let recent = PartnerSummary.recentRange(now: date(12, 23), calendar: calendar)
        XCTAssertEqual(PartnerRecords.dayKey(for: recent.from, calendar: calendar), "2026-12-14", "last week and this one")
        XCTAssertEqual(recent.through, date(12, 23))
    }

    func testChangesUploadOnlyWhatChanged() {
        let stamp = date(12, 21, 20)
        func record(_ day: String, sessions: Int, user: String? = nil, at: Date? = nil) -> PartnerRecords.Day {
            PartnerRecords.Day(user: user ?? me, day: day, modifiedAt: at ?? stamp, sessions: sessions)
        }
        let existing = [record("2026-12-20", sessions: 1, at: date(12, 20)), record("2026-12-21", sessions: 1, at: date(12, 21, 9)),
                        record("2026-12-22", sessions: 2, at: date(12, 21, 9)), record("2026-12-10", sessions: 1),
                        record("2026-12-21", sessions: 5, user: "_other")]
        let built = [record("2026-12-20", sessions: 1), record("2026-12-21", sessions: 2), record("2026-12-23", sessions: 1)]
        let changes = PartnerSummary.changes(built: built, existing: existing, user: me, firstDay: "2026-12-14", lastDay: "2026-12-23")
        XCTAssertEqual(changes.save.map(\.day), ["2026-12-21", "2026-12-23"], "the unchanged 20th isn't sent again")
        XCTAssertEqual(changes.delete, [PartnerRecords.Name.day(me, day: "2026-12-22")], "the deleted workout's day goes; the 10th is outside")
        XCTAssertFalse(changes.isEmpty)
        XCTAssertTrue(PartnerSummary.changes(built: [], existing: [], user: me, firstDay: "2026-12-14", lastDay: "2026-12-23").isEmpty)
    }
}
