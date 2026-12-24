import XCTest
@testable import GeorgeCore

/// Workout details (`GSession`) and workouts partners send each other (`GWorkout`) – owner decision
/// 2026-12-24: everything shared by default, each part can be turned off, never Apple Health. The
/// week of Monday 2026-12-21 in Vienna; made-up workouts and users.
final class PartnerWorkoutsTests: XCTestCase {
    let vienna = TimeZone(identifier: "Europe/Vienna")!
    var calendar: Calendar { .training(timeZone: vienna) }
    let me = "_a1f0000000000000000000000000000a"
    let ben = "_b2f0000000000000000000000000000b"
    let eve = "_e5f0000000000000000000000000000e"
    let circleID = UUID(uuidString: "C1C1C1C1-0000-4000-8000-000000000001")!
    let workoutID = UUID(uuidString: "0000BEEF-0000-4000-8000-000000000001")!
    let squatID = "fedb:Barbell_Squat"
    let library = ["fedb:Barbell_Squat": "Barbell Squat", "fedb:Plank": "Plank"]

    func date(_ month: Int, _ day: Int, _ hour: Int = 18, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: month == 1 ? 2027 : 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    func lift(_ name: String, id: String?, _ sets: [(reps: Int, kg: Double)], warmup: Bool = false) -> WorkoutItem {
        var all = sets.map { WorkoutSet(reps: $0.reps, weight: $0.kg, isDone: true) }
        if warmup { all.insert(WorkoutSet(kind: .warmup, reps: 10, weight: 20, isDone: true), at: 0) }
        return WorkoutItem(exerciseID: id, name: name, sets: all)
    }

    func session(_ date: Date, id: UUID = UUID(), title: String = "Upper A", minutes: Double = 50, kind: WorkoutKind = .gym,
                 items: [WorkoutItem] = [], origin: PartnerSession.Origin = .george, effort: Int? = nil,
                 kcal: Double = 0) -> PartnerSession {
        PartnerSession(record: SessionRecord(id: id, date: date, title: title, kind: kind, durationSeconds: minutes * 60,
                                             energyKcal: kcal, isCompleted: true, content: WorkoutContent(blocks: [WorkoutBlock(items: items)])),
                       origin: origin, effort: effort)
    }

    func sessions(_ list: [PartnerSession], sharing: PartnerSharing = .defaults, from: Date? = nil,
                  now: Date) -> [PartnerRecords.Session] {
        PartnerSummary.sessions(PartnerSummary.Input(sessions: list), user: me, sharing: sharing, from: from ?? date(12, 14, 0),
                                through: now, calendar: calendar, now: now, libraryName: { self.library[$0] })
    }

    // MARK: Names

    func testSessionAndWorkoutNames() {
        typealias N = PartnerRecords.Name
        XCTAssertEqual(N.session(me, workout: workoutID), "session-\(me)-0000BEEF-0000-4000-8000-000000000001")
        XCTAssertEqual(N.parse(N.session(me, workout: workoutID)), .session(user: me, workout: workoutID))
        XCTAssertEqual(N.parse(N.session("_odd-user", workout: workoutID)), .session(user: "_odd-user", workout: workoutID))
        XCTAssertEqual(N.parse(N.session(me, workout: workoutID))?.recordType, .session)
        XCTAssertEqual(N.workout(workoutID), "workout-0000BEEF-0000-4000-8000-000000000001")
        XCTAssertEqual(N.parse(N.workout(workoutID)), .workout(workoutID))
        XCTAssertEqual(N.parse(N.workout(workoutID))?.recordType, .workout)
        for broken in ["session-", "session-\(me)", "session-0000BEEF-0000-4000-8000-000000000001",
                       "session-__defaultOwner__-0000BEEF-0000-4000-8000-000000000001", "workout-xyz"] {
            XCTAssertNil(N.parse(broken), broken)
        }
        XCTAssertEqual(N.belongs(N.session(me, workout: workoutID), to: me), true)
        XCTAssertEqual(N.belongs(N.session(me, workout: workoutID), to: ben), false)
        XCTAssertNil(N.belongs(N.workout(workoutID), to: me), "a shared workout names its sender in the payload")
        XCTAssertEqual(PartnerRecords.Session.recordType, .session)
        XCTAssertEqual(PartnerRecords.SharedWorkout.recordType, .workout)
    }

    // MARK: Workout details

    func testAWorkoutWithItsDetails() throws {
        let before = session(date(12, 14), items: [lift("Squat", id: squatID, [(5, 95)])])
        let workout = session(date(12, 21, 18), id: workoutID, title: "  Upper   A ", minutes: 52.4, items: [
            lift("Squats with my own typo", id: squatID, [(5, 100), (3, 110), (8, 90)], warmup: true),
            lift("Grandma's secret lift", id: "custom:0001", [(10, 20), (12, 20)]),
            WorkoutItem(exerciseID: "fedb:Plank", name: "Plank", mode: .time,
                        sets: [WorkoutSet(seconds: 45, isDone: true), WorkoutSet(seconds: 60, isDone: true)]),
            WorkoutItem(exerciseID: nil, name: "Skipped move", sets: [WorkoutSet(reps: 10, weight: 10)]),
        ], effort: 7, kcal: 640)
        let list = sessions([before, workout], from: date(12, 21, 0), now: date(12, 21, 20))
        XCTAssertEqual(list.map(\.workoutID), [workoutID], "only the days asked for; earlier workouts still count for records")
        let shared = try XCTUnwrap(list.first)
        XCTAssertEqual(shared.user, me)
        XCTAssertEqual(shared.day, "2026-12-21")
        XCTAssertEqual(shared.title, "Upper A", "filtered as names are")
        XCTAssertEqual(shared.kind, .gym)
        XCTAssertEqual(shared.durationSeconds, 3144, "George's own timer")
        XCTAssertEqual(shared.effort, 7)
        XCTAssertEqual(shared.setsDone, 7, "working sets only, no warm-ups, nothing undone")
        XCTAssertEqual(shared.hardSets, 7)
        XCTAssertEqual(shared.volumeKg, 1550 + 440)
        XCTAssertEqual(shared.exercises.map(\.name), ["Barbell Squat", "Grandma's secret lift", "Plank"])
        XCTAssertEqual(shared.exercises.map(\.setsDone), [3, 2, 2])
        XCTAssertEqual(shared.exercises[0].best, PartnerBestSet(weightKg: 110, reps: 3), "the highest estimated max")
        XCTAssertEqual(shared.exercises[0].volumeKg, 1550)
        XCTAssertEqual(shared.exercises[1].best, PartnerBestSet(weightKg: 20, reps: 12))
        XCTAssertEqual(shared.exercises[2].best, PartnerBestSet(seconds: 60))
        XCTAssertNil(shared.exercises[2].volumeKg)
        XCTAssertEqual(shared.records, [PartnerHighlight(exercise: "Barbell Squat", metric: .weight)])
        XCTAssertEqual(shared.factsText, "52 min · 3 exercises · 7 sets")
        XCTAssertEqual(shared.exercises[0].best?.text(), "110 kg × 3")
        XCTAssertEqual(shared.exercises[2].best?.text(), "1:00")
        // Nothing from Apple Health or the kcal estimate, and no ids.
        let json = String(decoding: try PartnerRecords.encode(shared), as: UTF8.self)
        for hidden in ["640", "kcal", "energy", "heart", "typo", "custom:", "fedb:", "Skipped"] {
            XCTAssertFalse(json.contains(hidden), "\(hidden) must not leave the device")
        }
        XCTAssertEqual(try PartnerRecords.decode(PartnerRecords.Session.self, from: PartnerRecords.encode(shared)), shared)
    }

    func testOnlyGeorgeWorkoutsAndOnlyWhatIsShared() throws {
        let george = session(date(12, 21, 9), id: workoutID, items: [lift("Squat", id: squatID, [(5, 100)])], effort: 6)
        let health = session(date(12, 21, 18), minutes: 75, kind: .cardio, origin: .appleHealth)
        let watch = session(date(12, 22, 7), title: "Run", minutes: 30, kind: .cardio, origin: .watch)
        let list = sessions([george, health, watch], now: date(12, 22, 20))
        XCTAssertEqual(list.count, 2, "the Health run stays out; George on the watch counts")
        XCTAssertEqual(list.last?.title, "Run")
        XCTAssertNil(list.last?.effort, "not rated")

        // Details off: no GSession at all.
        XCTAssertTrue(sessions([george], sharing: PartnerSharing(workoutDetails: false), now: date(12, 21, 20)).isEmpty)
        // Each number follows its own choice.
        let lean = try XCTUnwrap(sessions([george], sharing: PartnerSharing(minutes: false, hardSets: false, records: false, volume: false),
                                          now: date(12, 21, 20)).first)
        XCTAssertNil(lean.durationSeconds)
        XCTAssertNil(lean.hardSets)
        XCTAssertNil(lean.volumeKg)
        XCTAssertNil(lean.records)
        XCTAssertNil(lean.exercises.first?.volumeKg)
        XCTAssertEqual(lean.exercises.first?.best, PartnerBestSet(weightKg: 100, reps: 5), "the best set is a workout detail")
        XCTAssertEqual(lean.effort, 6)
        XCTAssertEqual(lean.factsText, "1 exercise · 1 set")
    }

    func testTitlesAndNamesThatDontPassTheFilter() throws {
        let workout = session(date(12, 21), id: workoutID, title: "Line one\nline two",
                              items: [lift(String(repeating: "x", count: 61), id: "custom:9", [(5, 50)])])
        let shared = try XCTUnwrap(sessions([workout], now: date(12, 21, 20)).first)
        XCTAssertEqual(shared.title, "Gym", "the kind's name instead")
        XCTAssertEqual(shared.exercises.first?.name, "Custom exercise")
        // A record another app wrote with a bad title or name is filtered again when read.
        var odd = shared
        odd.title = "Scheiße"
        odd.exercises[0].name = "Arschloch"
        odd.records = [PartnerHighlight(exercise: "Line\nbreak", metric: .weight)]
        let shown = PartnerSummary.shown(odd)
        XCTAssertEqual(shown.title, "Gym")
        XCTAssertEqual(shown.exercises.first?.name, "Custom exercise")
        XCTAssertEqual(shown.records?.first?.exercise, "Custom exercise")
        XCTAssertEqual(PartnerSummary.shown(shown), shown, "filtering twice changes nothing")
    }

    func testBandAndBodyweightBestSets() {
        let band = PartnerSummary.bestSet([WorkoutSet(reps: 15, isDone: true, load: "Light"), WorkoutSet(reps: 8, isDone: true, load: "Heavy")],
                                          mode: .reps, usesBand: true)
        XCTAssertEqual(band, PartnerBestSet(reps: 8, band: "Heavy band"), "a heavier band beats more reps")
        XCTAssertEqual(band?.text(), "Heavy band × 8")
        let bodyweight = PartnerSummary.bestSet([WorkoutSet(reps: 12, isDone: true), WorkoutSet(reps: 15, isDone: true)], mode: .reps, usesBand: false)
        XCTAssertEqual(bodyweight, PartnerBestSet(reps: 15))
        XCTAssertEqual(bodyweight?.text(), "15 reps")
        let distance = PartnerSummary.bestSet([WorkoutSet(meters: 400, isDone: true), WorkoutSet(meters: 800, isDone: true)], mode: .distance, usesBand: false)
        XCTAssertEqual(distance?.text(), "800 m")
        XCTAssertEqual(PartnerBestSet(weightKg: 100, reps: 5).text(unit: .lb), "220.46 lb × 5")
        XCTAssertNil(PartnerSummary.bestSet([WorkoutSet(isDone: true)], mode: .reps, usesBand: false))
    }

    func testSessionChangesUploadOnlyWhatChanged() throws {
        let kept = session(date(12, 21, 9), items: [lift("Squat", id: squatID, [(5, 100)])])
        let edited = session(date(12, 22, 9), id: workoutID, items: [lift("Squat", id: squatID, [(5, 100)])])
        let gone = session(date(12, 22, 18), items: [lift("Squat", id: squatID, [(5, 90)])])
        let earlier = sessions([kept, edited, gone], now: date(12, 22, 20))
        XCTAssertEqual(earlier.count, 3)
        // Later: one workout edited (more sets), one deleted, one unchanged.
        var more = edited
        more.record.content = WorkoutContent(blocks: [WorkoutBlock(items: [lift("Squat", id: squatID, [(5, 100), (5, 100)])])])
        let built = sessions([kept, more], now: date(12, 22, 21))
        let changes = PartnerSummary.sessionChanges(built: built, existing: earlier, user: me, firstDay: "2026-12-21", lastDay: "2026-12-22")
        XCTAssertEqual(changes.save.map(\.workoutID), [workoutID])
        XCTAssertEqual(changes.delete, [PartnerRecords.Name.session(me, workout: gone.record.id)])
        XCTAssertFalse(changes.isEmpty)
        // Someone else's records and days outside the range are left alone.
        let theirs = PartnerRecords.Session(user: ben, workoutID: UUID(), day: "2026-12-22", startedAt: date(12, 22), title: "Legs",
                                            kind: .gym, modifiedAt: date(12, 22))
        let unchanged = PartnerSummary.sessionChanges(built: built, existing: built + [theirs], user: me, firstDay: "2026-12-21", lastDay: "2026-12-22")
        XCTAssertTrue(unchanged.isEmpty)
        let outside = PartnerSummary.sessionChanges(built: [], existing: earlier, user: me, firstDay: "2026-12-23", lastDay: "2026-12-23")
        XCTAssertTrue(outside.isEmpty)
    }

    func testLongWorkoutsKeepTheirFirstExercises() {
        let many = (0..<50).map { PartnerExercise(name: "Move \($0)", setsDone: 1) }
        let session = PartnerRecords.Session(user: me, workoutID: workoutID, day: "2026-12-21", startedAt: date(12, 21), title: "Long",
                                             kind: .gym, modifiedAt: date(12, 21), effort: 11, exercises: many)
        XCTAssertEqual(session.exercises.count, PartnerRecords.Session.maxExercises)
        XCTAssertNil(session.effort, "only 1–10")
    }

    // MARK: Shared workouts

    func csv() -> String {
        let content = WorkoutContent(blocks: [WorkoutBlock(items: [lift("Squat", id: squatID, [(5, 100), (5, 100)])])])
        let workout = ProgramCSV.ExportWorkout(name: "Upper A", subtitle: "", kind: .gym, order: 1, scheduleDays: [], notes: "",
                                               content: content)
        return ProgramCSV.export(programName: "Upper A", workouts: [workout])
    }

    func testASharedWorkoutImportsBack() throws {
        let shared = PartnerRecords.SharedWorkout(id: workoutID, from: me, title: "Upper A", kind: .gym, exerciseCount: 1, csv: csv(),
                                                  createdAt: date(12, 21, 10))
        XCTAssertTrue(shared.isValid)
        XCTAssertEqual(shared.recordName, "workout-" + workoutID.uuidString)
        XCTAssertEqual(shared.author, me)
        XCTAssertEqual(shared.modifiedAt, shared.createdAt)
        XCTAssertEqual(shared.factsText, "1 exercise · Gym")
        let decoded = try PartnerRecords.decode(PartnerRecords.SharedWorkout.self, from: PartnerRecords.encode(shared))
        XCTAssertEqual(decoded, shared)
        let parsed = try ProgramCSV.parse(decoded.csv)
        XCTAssertTrue(parsed.errors.isEmpty)
        XCTAssertEqual(parsed.programs.first?.workouts.first?.name, "Upper A")
        // Who gets it.
        XCTAssertTrue(shared.isFor(ben))
        XCTAssertFalse(shared.isFor(me), "never the sender")
        let toBen = PartnerRecords.SharedWorkout(from: me, to: ben, title: "Upper A", kind: .gym, exerciseCount: 1, csv: csv(), createdAt: date(12, 21))
        XCTAssertTrue(toBen.isFor(ben))
        XCTAssertFalse(toBen.isFor(eve))
        XCTAssertEqual(PartnerCopy.sharedWorkout(toBen, from: "Alex"), "Alex sent you a workout: Upper A")
        XCTAssertEqual(PartnerCopy.sharedWorkout(shared, from: "Alex"), "Alex shared a workout: Upper A")
        let circle = PartnerRecords.Circle(id: circleID, name: "Gym crew", createdBy: me, createdAt: date(12, 1))
        XCTAssertEqual(PartnerCopy.notice(for: toBen, me: ben, circle: circle, name: { _ in "Alex" })?.body, "Alex sent you a workout: Upper A")
        XCTAssertNil(PartnerCopy.notice(for: toBen, me: eve, circle: circle, name: { _ in "Alex" }))
    }

    func testBrokenSharedWorkoutsAreRefused() {
        let empty = PartnerRecords.SharedWorkout(from: me, title: "x", kind: .gym, exerciseCount: 0, csv: "  \n", createdAt: date(12, 21))
        XCTAssertFalse(empty.isValid)
        let huge = PartnerRecords.SharedWorkout(from: me, title: "x", kind: .gym, exerciseCount: 0,
                                                csv: String(repeating: "a", count: PartnerRecords.SharedWorkout.maxCSVBytes + 1), createdAt: date(12, 21))
        XCTAssertFalse(huge.isValid)
        let toSelf = PartnerRecords.SharedWorkout(from: me, to: me, title: "x", kind: .gym, exerciseCount: 1, csv: csv(), createdAt: date(12, 21))
        XCTAssertFalse(toSelf.isValid)
        let toPlaceholder = PartnerRecords.SharedWorkout(from: me, to: "__defaultOwner__", title: "x", kind: .gym, exerciseCount: 1, csv: csv(),
                                                         createdAt: date(12, 21))
        XCTAssertFalse(toPlaceholder.isValid)
        var named = PartnerRecords.SharedWorkout(from: me, title: "Arschloch", kind: .gym, exerciseCount: 1, csv: csv(), createdAt: date(12, 21))
        XCTAssertEqual(named.shownTitle, "Workout")
        named.title = "Push day"
        XCTAssertEqual(named.shownTitle, "Push day")
    }

    // MARK: In a circle

    func raw<P: PartnerPayload>(_ payload: P, creator: String?) throws -> PartnerRawRecord {
        PartnerRawRecord(recordType: P.recordType.rawValue, recordName: payload.recordName, payload: try PartnerRecords.encode(payload),
                         creator: creator)
    }

    func testCircleContentReadsSessionsAndWorkouts() throws {
        let circle = PartnerRecords.Circle(id: circleID, name: "Gym crew", createdBy: me, createdAt: date(12, 1))
        let mine = PartnerRecords.Member(user: me, displayName: "Ana", joinedAt: date(12, 1))
        let bens = PartnerRecords.Member(user: ben, displayName: "Ben", joinedAt: date(12, 2))
        let benSession = PartnerRecords.Session(user: ben, workoutID: workoutID, day: "2026-12-21", startedAt: date(12, 21, 7),
                                                title: "Legs", kind: .gym, modifiedAt: date(12, 21, 8), setsDone: 12,
                                                exercises: [PartnerExercise(name: "Barbell Squat", setsDone: 4)])
        let older = PartnerRecords.Session(user: ben, workoutID: UUID(), day: "2026-12-20", startedAt: date(12, 20, 7),
                                           title: "Run", kind: .cardio, modifiedAt: date(12, 20, 8))
        var forged = benSession
        forged.workoutID = UUID()
        let toMe = PartnerRecords.SharedWorkout(from: ben, to: me, title: "Upper A", kind: .gym, exerciseCount: 1, csv: csv(),
                                                createdAt: date(12, 21, 9))
        let toAll = PartnerRecords.SharedWorkout(from: ben, title: "Full body", kind: .gym, exerciseCount: 1, csv: csv(),
                                                 createdAt: date(12, 21, 10))
        let toStranger = PartnerRecords.SharedWorkout(from: ben, to: eve, title: "Secret", kind: .gym, exerciseCount: 1, csv: csv(),
                                                      createdAt: date(12, 21, 11))
        let records = [try raw(circle, creator: me), try raw(mine, creator: me), try raw(bens, creator: ben),
                       try raw(benSession, creator: ben), try raw(older, creator: ben), try raw(forged, creator: eve),
                       try raw(toMe, creator: ben), try raw(toAll, creator: ben), try raw(toStranger, creator: ben)]
        let content = PartnerCircleContent.assemble(records, zoneName: circle.zoneName, zoneOwner: me, currentUser: me,
                                                    today: "2026-12-21", now: date(12, 21, 20))
        XCTAssertEqual(content.sessions.map(\.title), ["Run", "Legs"], "oldest first")
        XCTAssertEqual(content.sessions(of: ben).map(\.title), ["Legs", "Run"], "newest first")
        XCTAssertEqual(content.rejected[forged.recordName], .creatorMismatch)
        XCTAssertEqual(content.workouts.map(\.title), ["Upper A", "Full body"], "a workout for someone outside the circle isn't read")
        XCTAssertEqual(content.workouts(for: me).map(\.title), ["Full body", "Upper A"])
        XCTAssertTrue(content.workouts(for: ben).isEmpty, "not the sender's own")

        // 12 weeks later both kinds have expired; each author deletes their own, the owner everything.
        let later = PartnerCircleContent.assemble(records, zoneName: circle.zoneName, zoneOwner: me, currentUser: me,
                                                  today: "2027-03-22", now: date(12, 21, 20).addingTimeInterval(91 * 86_400))
        XCTAssertTrue(later.sessions.isEmpty)
        XCTAssertTrue(later.workouts.isEmpty)
        XCTAssertEqual(later.expired[benSession.recordName], ben)
        XCTAssertEqual(later.expired[toAll.recordName], ben)
        XCTAssertTrue(PartnerRetention.recordNamesToDelete(in: later, user: ben, isZoneOwner: false).contains(toMe.recordName))
        XCTAssertFalse(PartnerRetention.recordNamesToDelete(in: later, user: me, isZoneOwner: false).contains(toMe.recordName))
        XCTAssertTrue(PartnerRetention.recordNamesToDelete(in: later, user: me, isZoneOwner: true).contains(benSession.recordName))
        // Leaving takes Ben's details and sent workouts with him.
        let leaving = PartnerRetention.recordNames(authoredBy: ben, in: content)
        XCTAssertTrue(leaving.contains(benSession.recordName))
        XCTAssertTrue(leaving.contains(toAll.recordName))
        XCTAssertFalse(leaving.contains(mine.recordName))
    }

    func testRetentionListsSessionsAndWorkouts() {
        let old = PartnerRecords.Session(user: me, workoutID: workoutID, day: "2026-09-01", startedAt: date(9, 1), title: "Old",
                                         kind: .gym, modifiedAt: date(9, 1))
        let recent = PartnerRecords.Session(user: me, workoutID: UUID(), day: "2026-12-20", startedAt: date(12, 20), title: "New",
                                            kind: .gym, modifiedAt: date(12, 20))
        let sent = PartnerRecords.SharedWorkout(from: ben, title: "Old one", kind: .gym, exerciseCount: 1, csv: csv(), createdAt: date(9, 1))
        let names = PartnerRetention.recordNamesToDelete(days: [], cheers: [], challenges: [], entries: [], user: me, isZoneOwner: false,
                                                         today: "2026-12-21", now: date(12, 21), sessions: [old, recent], workouts: [sent])
        XCTAssertEqual(names, [old.recordName], "Ben's workout is his (or the owner's) to delete")
        let owner = PartnerRetention.recordNamesToDelete(days: [], cheers: [], challenges: [], entries: [], user: me, isZoneOwner: true,
                                                         today: "2026-12-21", now: date(12, 21), sessions: [old, recent], workouts: [sent])
        XCTAssertEqual(Set(owner), [old.recordName, sent.recordName])
        XCTAssertEqual(PartnerRetention.workoutKeepDays, 84)
    }
}
