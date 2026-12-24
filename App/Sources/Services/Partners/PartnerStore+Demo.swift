#if !os(watchOS)
import Foundation
import GeorgeCore

// The demo circle for `-Demo` screenshots: you, Alex and Sam – made-up names and numbers, nothing
// from iCloud, Apple Health or the network. Built from real payloads through
// `PartnerCircleContent.assemble`, so the screens show what a real circle would.

extension PartnerStore {
    static let demoMe = "_d0000000000000000000000000000001"
    static let demoAlex = "_d0000000000000000000000000000002"
    static let demoSam = "_d0000000000000000000000000000003"
    static let demoCircleID = UUID(uuidString: "C1C1C1C1-DE30-4000-8000-000000000001") ?? UUID()
    /// What the invite screen shows in the demo (not a real share).
    static let demoInviteURL = URL(string: "https://www.icloud.com/share/0aBcDeFgHiJkLmNoPqRsTuVwX#Gym_crew") ?? URL(fileURLWithPath: "/")

    func loadDemo() {
        let calendar = Calendar.training()
        let now = Date()
        // The demo profile (the demo store is in memory only).
        if !hasProfile {
            store.updateSettings { settings in
                var extras = settings.extras
                extras.setProfileDisplayName("Jordan")
                extras.profileAvatar = .symbol("dumbbell.fill", color: "teal")
                settings.extras = extras
            }
        }
        let records = Self.demoRecords(now: now, calendar: calendar, myName: displayName ?? "Jordan", myAvatar: avatar)
        let ref = PartnerZoneRef.own(Self.demoCircleID)
        let today = PartnerRecords.dayKey(for: now, calendar: calendar)
        let content = PartnerCircleContent.assemble(records, zoneName: ref.zoneName, zoneOwner: Self.demoMe, currentUser: Self.demoMe,
                                                    participants: [Self.demoMe, Self.demoAlex, Self.demoSam], today: today, now: now)
        setDemo(me: Self.demoMe, circles: [PartnerCircle(id: Self.demoCircleID, ref: ref, content: content, isOwner: true, pending: 0,
                                                         recordNames: records.map(\.recordName))])
    }

    /// Every record of the demo circle with its author as creator – counted back from today, so the
    /// screens look the same on any weekday.
    static func demoRecords(now: Date, calendar: Calendar, myName: String, myAvatar: ProfileAvatar) -> [PartnerRawRecord] {
        let today = calendar.startOfDay(for: now)
        func day(_ ago: Int) -> Date { calendar.addingDays(-ago, to: today) }
        func key(_ ago: Int) -> String { PartnerRecords.dayKey(for: day(ago), calendar: calendar) }
        func at(_ ago: Int, _ hour: Int) -> Date { day(ago).addingTimeInterval(Double(hour) * 3600) }
        func weekKey(_ ago: Int) -> String { PartnerRecords.dayKey(for: calendar.weekStart(for: day(ago)), calendar: calendar) }
        let joined = calendar.addingDays(-30, to: today)

        var raw: [PartnerRawRecord] = []
        func add<P: PartnerPayload>(_ payload: P) {
            guard let data = try? PartnerRecords.encode(payload) else { return }
            raw.append(PartnerRawRecord(recordType: P.recordType.rawValue, recordName: payload.recordName, payload: data,
                                        creator: payload.author, lastModifier: payload.author))
        }

        add(PartnerRecords.Circle(id: demoCircleID, name: "Gym crew", createdBy: demoMe, createdAt: joined,
                                  firstWeekday: calendar.firstWeekday))
        add(PartnerRecords.Member(user: demoMe, displayName: myName, avatar: myAvatar, joinedAt: joined, weeklyGoal: 3, modifiedAt: joined))
        add(PartnerRecords.Member(user: demoAlex, displayName: "Alex", avatar: .symbol("figure.run", color: "blue"),
                                  joinedAt: joined, weeklyGoal: 3, modifiedAt: joined))
        add(PartnerRecords.Member(user: demoSam, displayName: "Sam", avatar: .buddy(color: "violet"),
                                  joinedAt: joined, weeklyGoal: 4, modifiedAt: joined))

        // Who trained when (made-up), oldest first; goals count within each week. Your days are the
        // local demo's last four (DemoData: 8, 5, 3 and 2 days ago, 65, 45, 55 and 65 min, a goal of 3):
        // 8 days ago can share a week with 2 days ago, so the circle, Today and the feed's title count
        // the same days on every weekday.
        let goals = [demoMe: 3, demoAlex: 3, demoSam: 4]
        let plan: [(user: String, ago: Int, minutes: Int, sets: Int, volume: Double)] = [
            (demoMe, 8, 65, 13, 1_980),
            (demoSam, 5, 30, 10, 3_100), (demoMe, 5, 45, 15, 7_200), (demoAlex, 4, 38, 0, 0),
            (demoMe, 3, 55, 18, 8_450), (demoAlex, 3, 47, 16, 7_400), (demoMe, 2, 65, 13, 1_980),
            (demoAlex, 2, 44, 0, 0), (demoSam, 1, 55, 21, 10_400), (demoAlex, 0, 61, 20, 9_900),
        ]
        var done: [String: Int] = [:]
        for item in plan {
            let week = weekKey(item.ago)
            done[item.user + week, default: 0] += 1
            let count = done[item.user + week, default: 0]
            let goal = goals[item.user] ?? 3
            let isRecordDay = item.user == demoAlex && item.ago == 0
            add(PartnerRecords.Day(user: item.user, day: key(item.ago), modifiedAt: at(item.ago, 19), workoutDay: true, sessions: 1,
                                   minutes: item.minutes, cardioMinutes: item.sets == 0 ? item.minutes : 0, hardSets: item.sets,
                                   volumeKg: item.volume, records: isRecordDay ? 1 : 0,
                                   highlights: isRecordDay ? [PartnerHighlight(exercise: "Bench Press", metric: .weight)] : [],
                                   goal: PartnerGoal(goal: goal, days: count, weekStart: week, state: count >= goal ? .met : .onTrack),
                                   fitnessScore: item.user == demoSam ? 64 : nil))
        }

        // A challenge in its fourth day, everyone in.
        let challenge = PartnerRecords.Challenge(id: UUID(uuidString: "C4A11E00-DE30-4000-8000-000000000001") ?? UUID(),
                                                 metric: .workoutDays, window: .week, startDay: key(3), createdBy: demoAlex,
                                                 createdAt: at(3, 8))
        add(challenge)
        for user in [demoMe, demoAlex, demoSam] {
            add(PartnerRecords.Entry(challengeID: challenge.id, user: user, joinedAt: at(3, 9)))
        }

        // Cheers.
        add(PartnerRecords.Cheer(id: UUID(uuidString: "C4EE0000-DE30-4000-8000-000000000001") ?? UUID(), from: demoAlex, to: demoMe,
                                 kind: .highFive, sentAt: at(3, 20), day: key(3)))
        add(PartnerRecords.Cheer(id: UUID(uuidString: "C4EE0000-DE30-4000-8000-000000000002") ?? UUID(), from: demoSam, to: demoMe,
                                 kind: .fire, sentAt: at(2, 21), day: key(2)))
        add(PartnerRecords.Cheer(id: UUID(uuidString: "C4EE0000-DE30-4000-8000-000000000003") ?? UUID(), from: demoMe, to: demoSam,
                                 kind: .letsGo, sentAt: at(1, 21), day: key(1)))

        // The workout feed: recent workouts with their details. Yours is the local demo's last workout,
        // the sample program's FULL day two days ago, under the name George gave it ("W52: 2 FULL - 22.12").
        let myWeek = weekKey(2)
        let myIndex = plan.filter { $0.user == demoMe && $0.ago >= 2 && weekKey($0.ago) == myWeek }.count
        let myTitle = SessionNamer(calendar: calendar).title(templateName: "FULL", date: day(2), indexInWeek: myIndex)
        let feed: [(user: String, ago: Int, title: String, kind: WorkoutKind, minutes: Int, effort: Int?, exercises: [PartnerExercise])] = [
            (demoAlex, 2, "Easy run", .cardio, 44, nil, []),
            (demoSam, 1, "Legs & core", .gym, 55, 7, [
                PartnerExercise(name: "Barbell Squat", setsDone: 5, best: PartnerBestSet(weightKg: 90, reps: 5), volumeKg: 2_250),
                PartnerExercise(name: "Romanian Deadlift", setsDone: 3, best: PartnerBestSet(weightKg: 70, reps: 8), volumeKg: 1_680),
                PartnerExercise(name: "Band pull-apart", setsDone: 3, best: PartnerBestSet(reps: 15, band: "Medium band")),
            ]),
            (demoMe, 2, myTitle, .gym, 65, 8, [
                PartnerExercise(name: "Deadlift", setsDone: 3, best: PartnerBestSet(weightKg: 100, reps: 5), volumeKg: 1_500),
                PartnerExercise(name: "Pullups", setsDone: 3, best: PartnerBestSet(reps: 8)),
                PartnerExercise(name: "Pushups", setsDone: 3, best: PartnerBestSet(reps: 15)),
                PartnerExercise(name: "Kettlebell Swing", setsDone: 2, best: PartnerBestSet(weightKg: 16, reps: 15), volumeKg: 480),
                PartnerExercise(name: "Russian Twist", setsDone: 2, best: PartnerBestSet(reps: 20)),
            ]),
            (demoAlex, 0, "Upper A", .gym, 61, 8, [
                PartnerExercise(name: "Bench Press", setsDone: 4, best: PartnerBestSet(weightKg: 82.5, reps: 5), volumeKg: 1_650),
                PartnerExercise(name: "Barbell Row", setsDone: 4, best: PartnerBestSet(weightKg: 70, reps: 8), volumeKg: 2_240),
                PartnerExercise(name: "Pull-Up", setsDone: 3, best: PartnerBestSet(reps: 9)),
                PartnerExercise(name: "Plank", setsDone: 2, best: PartnerBestSet(seconds: 75)),
            ]),
        ]
        for (index, item) in feed.enumerated() {
            let sets = item.exercises.reduce(0) { $0 + $1.setsDone }
            add(PartnerRecords.Session(user: item.user, workoutID: UUID(uuidString: "5E550000-DE30-4000-8000-00000000000\(index)") ?? UUID(),
                                       day: key(item.ago), startedAt: at(item.ago, item.ago == 0 ? 7 : 18), title: item.title,
                                       kind: item.kind, modifiedAt: at(item.ago, 19), durationSeconds: item.minutes * 60, setsDone: sets,
                                       hardSets: item.kind == .cardio ? 0 : sets,
                                       volumeKg: item.exercises.compactMap(\.volumeKg).reduce(0, +), effort: item.effort,
                                       exercises: item.exercises,
                                       records: item.user == demoAlex && item.ago == 0
                                           ? [PartnerHighlight(exercise: "Bench Press", metric: .weight)] : []))
        }

        // A workout Alex sent to the circle.
        let squat = WorkoutItem(exerciseID: nil, name: "Goblet Squat",
                                sets: (0..<3).map { _ in WorkoutSet(targetReps: "10", targetWeight: 20) })
        let press = WorkoutItem(exerciseID: nil, name: "Push-Up", sets: (0..<3).map { _ in WorkoutSet(targetReps: "12") })
        let csv = ProgramCSV.export(programName: "Quick strength",
                                    workouts: [ProgramCSV.ExportWorkout(name: "Quick strength", subtitle: "", kind: .gym, order: 1,
                                                                        scheduleDays: [], notes: "",
                                                                        content: WorkoutContent(blocks: [WorkoutBlock(items: [squat, press])]))])
        add(PartnerRecords.SharedWorkout(id: UUID(uuidString: "0000BEEF-DE30-4000-8000-000000000001") ?? UUID(), from: demoAlex,
                                         title: "Quick strength", kind: .gym, exerciseCount: 2, csv: csv, createdAt: at(1, 12)))
        return raw
    }
}
#endif
