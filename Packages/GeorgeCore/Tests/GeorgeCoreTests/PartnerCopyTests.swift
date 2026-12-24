import XCTest
@testable import GeorgeCore

/// Cheers, retention, the news in a partner's day, notification lines and the Monday recap.
final class PartnerCopyTests: XCTestCase {
    let ana = "_ana", ben = "_ben", kim = "_kim"
    let vienna = TimeZone(identifier: "Europe/Vienna")!
    var calendar: Calendar { .training(timeZone: vienna) }
    let t0 = Date(timeIntervalSince1970: 1_797_847_200)   // Monday 2026-12-21 11:00 in Vienna
    let names = ["_ana": "Ana", "_ben": "Ben", "_kim": "Kim"]

    func name(_ user: String) -> String { names[user] ?? "A partner" }

    func day(_ user: String, _ key: String, sessions: Int? = 1, trained: Bool? = true, minutes: Int? = 45, records: Int? = 0,
             goal: PartnerGoal? = nil, highlights: [PartnerHighlight]? = nil) -> PartnerRecords.Day {
        PartnerRecords.Day(user: user, day: key, modifiedAt: t0, workoutDay: trained, sessions: sessions, minutes: minutes,
                           records: records, highlights: highlights, goal: goal)
    }

    func goal(_ goal: Int, _ days: Int, _ state: PartnerGoalState, week: String = "2026-12-21") -> PartnerGoal {
        PartnerGoal(goal: goal, days: days, weekStart: week, state: state)
    }

    func member(_ user: String) -> PartnerRecords.Member {
        PartnerRecords.Member(user: user, displayName: names[user]!, joinedAt: t0)
    }

    // MARK: Cheers

    func testCheerPresets() {
        XCTAssertEqual(PartnerCheer.Kind.allCases.map(\.rawValue), ["highFive", "fire", "letsGo", "nudge"])
        XCTAssertEqual(PartnerCheer.Kind.allCases.map(\.symbol), ["hand.raised.fill", "flame.fill", "bolt.fill", "hand.tap.fill"])
        XCTAssertEqual(PartnerCheer.Kind.allCases.map(\.title), ["High five", "Fire", "Let's go", "Nudge"])
        XCTAssertEqual(PartnerCheer.Kind.highFive.receivedText(from: "Alex"), "High five from Alex")
        XCTAssertEqual(PartnerCheer.Kind.fire.receivedText(from: "Alex"), "Alex says you're on fire")
        XCTAssertEqual(PartnerCheer.Kind.letsGo.receivedText(from: "Alex"), "Alex says let's go")
        XCTAssertEqual(PartnerCheer.Kind.nudge.receivedText(from: "Alex"), "Alex sent you a nudge")
        XCTAssertEqual(PartnerCheer.Kind.highFive.sentText(to: "Sam"), "You sent Sam a high five")
        XCTAssertEqual(PartnerCheer.Kind.nudge.sentText(to: "Sam"), "You nudged Sam")
        XCTAssertEqual(PartnerCopy.cheer(.highFive, from: "Alex"), "High five from Alex")
        let circle = PartnerRecords.Circle(id: UUID(uuidString: "C1C1C1C1-0000-4000-8000-000000000001")!, name: "Gym crew",
                                           createdBy: ana, createdAt: t0)
        let cheer = PartnerRecords.Cheer(from: ben, to: ana, kind: .highFive, sentAt: t0)
        XCTAssertEqual(PartnerCopy.notice(for: cheer, circle: circle, name: name),
                       PartnerNotice(title: "Gym crew", body: "High five from Ben", threadID: circle.zoneName))
        var newer = cheer
        newer.kindRaw = "confetti"
        XCTAssertNil(PartnerCopy.notice(for: newer, circle: circle, name: name), "a kind this version doesn't know isn't shown")
    }

    func testCheersAreLimitedPerDay() {
        let sent = [PartnerRecords.Cheer(from: ana, to: ben, kind: .highFive, sentAt: t0),
                    PartnerRecords.Cheer(from: ana, to: ben, kind: .nudge, sentAt: t0.addingTimeInterval(60)),
                    PartnerRecords.Cheer(from: ana, to: kim, kind: .fire, sentAt: t0),
                    PartnerRecords.Cheer(from: ana, to: ben, kind: .fire, sentAt: t0.addingTimeInterval(-86_400))]
        let now = t0.addingTimeInterval(3600)
        XCTAssertTrue(PartnerCheer.canSend(.fire, from: ana, to: ben, sent: sent, now: now, calendar: calendar))
        XCTAssertFalse(PartnerCheer.canSend(.nudge, from: ana, to: ben, sent: sent, now: now, calendar: calendar), "one nudge a day")
        XCTAssertTrue(PartnerCheer.canSend(.nudge, from: ana, to: kim, sent: sent, now: now, calendar: calendar))
        XCTAssertFalse(PartnerCheer.canSend(.fire, from: ana, to: ana, sent: [], now: now, calendar: calendar), "never to yourself")
        let three = sent + [PartnerRecords.Cheer(from: ana, to: ben, kind: .letsGo, sentAt: t0.addingTimeInterval(120))]
        XCTAssertFalse(PartnerCheer.canSend(.highFive, from: ana, to: ben, sent: three, now: now, calendar: calendar), "three a day")
        XCTAssertTrue(PartnerCheer.canSend(.highFive, from: ana, to: ben, sent: three, now: t0.addingTimeInterval(86_400), calendar: calendar))
        XCTAssertTrue(PartnerCheer.canSend(.highFive, from: ben, to: ana, sent: three, now: now, calendar: calendar), "the other way is separate")
    }

    func testGeorgeSuggestsACheer() {
        let today = "2026-12-24"
        XCTAssertEqual(PartnerCheer.suggestion(for: [day(ben, today, records: 1)], today: today), .fire)
        XCTAssertEqual(PartnerCheer.suggestion(for: [day(ben, "2026-12-23")], today: today), .highFive)
        let quietToday = day(ben, today, sessions: 0, trained: false, goal: goal(4, 2, .tight))
        XCTAssertEqual(PartnerCheer.suggestion(for: [day(ben, "2026-12-21"), quietToday], today: today), .letsGo)
        let onTrack = day(ben, today, sessions: 0, trained: false, goal: goal(3, 1, .onTrack))
        XCTAssertEqual(PartnerCheer.suggestion(for: [day(ben, "2026-12-20"), onTrack], today: today), .nudge, "4 days since the last workout")
        XCTAssertNil(PartnerCheer.suggestion(for: [day(ben, "2026-12-21"), onTrack], today: today), "3 days: nothing yet")
        let resting = day(ben, today, sessions: 0, trained: false, goal: goal(3, 0, .onBreak))
        XCTAssertNil(PartnerCheer.suggestion(for: [day(ben, "2026-12-10"), resting], today: today), "never nudge a break week")
        let out = day(ben, today, sessions: 0, trained: false, goal: goal(5, 1, .outOfReach))
        XCTAssertNil(PartnerCheer.suggestion(for: [day(ben, "2026-12-10"), out], today: today), "don't rub it in")
        XCTAssertNil(PartnerCheer.suggestion(for: [], today: today))
        // Last week's goal says nothing about this week: met last week, nothing for 6 days now.
        let lastSunday = day(ben, "2026-12-20", sessions: 0, trained: false, goal: goal(3, 3, .met, week: "2026-12-14"))
        XCTAssertEqual(PartnerCheer.suggestion(for: [day(ben, "2026-12-18"), lastSunday], today: today), .nudge)
        let lastWeekOut = day(ben, "2026-12-20", sessions: 0, trained: false, goal: goal(5, 1, .notReached, week: "2026-12-14"))
        XCTAssertEqual(PartnerCheer.suggestion(for: [day(ben, "2026-12-18"), lastWeekOut], today: today), .nudge)
        // This week's met goal still means no nudge.
        let metNow = day(ben, "2026-12-22", sessions: 0, trained: false, goal: goal(1, 1, .met))
        XCTAssertNil(PartnerCheer.suggestion(for: [day(ben, "2026-12-15"), metNow], today: today))
    }

    // MARK: Retention

    func testRetention() {
        XCTAssertEqual(PartnerRetention.dayKeepDays, 84)
        XCTAssertEqual(PartnerRetention.cheerKeepDays, 14)
        XCTAssertEqual(PartnerRetention.oldestKeptDay(today: "2026-12-24"), "2026-10-02")
        XCTAssertTrue(PartnerRetention.keepsDay("2026-10-02", today: "2026-12-24"))
        XCTAssertFalse(PartnerRetention.keepsDay("2026-10-01", today: "2026-12-24"))
        XCTAssertFalse(PartnerRetention.keepsDay("garbage", today: "2026-12-24"))
        let old = day(ben, "2026-10-01"), kept = day(ben, "2026-10-02")
        XCTAssertEqual(PartnerRetention.expiredDays([old, kept], today: "2026-12-24"), [old])
        XCTAssertEqual(PartnerRetention.expiredDayRecordNames([old.recordName, kept.recordName, "circle", "member-_ben"], today: "2026-12-24"),
                       [old.recordName])
        let cheer = PartnerRecords.Cheer(from: ana, to: ben, kind: .fire, sentAt: t0)
        XCTAssertFalse(PartnerRetention.isExpired(cheer, now: t0.addingTimeInterval(14 * 86_400)))
        XCTAssertTrue(PartnerRetention.isExpired(cheer, now: t0.addingTimeInterval(14 * 86_400 + 1)))
        let challenge = PartnerRecords.Challenge(metric: .minutes, window: .week, startDay: "2026-09-01", createdBy: ana, createdAt: t0)
        XCTAssertFalse(PartnerRetention.isExpired(challenge, today: "2026-11-30"))   // ended 2026-09-07, 84 days later
        XCTAssertTrue(PartnerRetention.isExpired(challenge, today: "2026-12-01"))
    }

    func testWhoDeletesWhatExpired() {
        let anaOld = day(ana, "2026-09-01"), benOld = day(ben, "2026-09-01"), benNew = day(ben, "2026-12-20")
        let anaCheer = PartnerRecords.Cheer(from: ana, to: ben, kind: .fire, sentAt: t0.addingTimeInterval(-30 * 86_400))
        let benCheer = PartnerRecords.Cheer(from: ben, to: ana, kind: .fire, sentAt: t0.addingTimeInterval(-30 * 86_400))
        let old = PartnerRecords.Challenge(metric: .minutes, window: .week, startDay: "2026-08-01", createdBy: ben, createdAt: t0)
        let entries = [PartnerRecords.Entry(challengeID: old.id, user: ana, joinedAt: t0), PartnerRecords.Entry(challengeID: old.id, user: ben, joinedAt: t0)]
        let mine = PartnerRetention.recordNamesToDelete(days: [anaOld, benOld, benNew], cheers: [anaCheer, benCheer], challenges: [old],
                                                        entries: entries, user: ana, isZoneOwner: false, today: "2026-12-21", now: t0)
        XCTAssertEqual(mine, [anaCheer.recordName, anaOld.recordName, entries[0].recordName].sorted())
        let owner = PartnerRetention.recordNamesToDelete(days: [anaOld, benOld, benNew], cheers: [anaCheer, benCheer], challenges: [old],
                                                         entries: entries, user: ana, isZoneOwner: true, today: "2026-12-21", now: t0)
        XCTAssertEqual(Set(owner), Set([anaOld, benOld].map(\.recordName) + [anaCheer.recordName, benCheer.recordName, old.recordName]
                                        + entries.map(\.recordName)))
        XCTAssertFalse(owner.contains(benNew.recordName))

        // Ben (the creator) already deleted his expired challenge: Ana's entry is orphaned, and goes
        // once it is older than any challenge could still run and be kept.
        let orphan = PartnerRecords.Entry(challengeID: old.id, user: ana, joinedAt: t0.addingTimeInterval(-130 * 86_400))
        let fresh = PartnerRecords.Entry(challengeID: UUID(), user: ana, joinedAt: t0.addingTimeInterval(-3 * 86_400))
        XCTAssertEqual(PartnerRetention.orphanEntryKeepDays, 28 + 84 + 7)
        XCTAssertTrue(PartnerRetention.isOrphaned(orphan, challenges: [], now: t0))
        XCTAssertFalse(PartnerRetention.isOrphaned(fresh, challenges: [], now: t0), "its challenge may not have synced yet")
        XCTAssertFalse(PartnerRetention.isOrphaned(orphan, challenges: [old], now: t0))
        let afterBen = PartnerRetention.recordNamesToDelete(days: [], cheers: [], challenges: [], entries: [orphan, fresh],
                                                            user: ana, isZoneOwner: false, today: "2026-12-21", now: t0)
        XCTAssertEqual(afterBen, [orphan.recordName])
    }

    func testEverythingAMemberWroteForLeaving() {
        let challenge = PartnerRecords.Challenge(metric: .minutes, window: .week, startDay: "2026-12-21", createdBy: ben, createdAt: t0)
        let content = PartnerCircleContent(
            circle: PartnerRecords.Circle(id: UUID(), name: "Gym crew", createdBy: ana, createdAt: t0),
            members: [ana: member(ana), ben: member(ben)],
            days: [day(ana, "2026-12-21"), day(ben, "2026-12-21")],
            challenges: [challenge],
            entries: [PartnerRecords.Entry(challengeID: challenge.id, user: ben, joinedAt: t0)],
            cheers: [PartnerRecords.Cheer(from: ben, to: ana, kind: .highFive, sentAt: t0),
                     PartnerRecords.Cheer(from: ana, to: ben, kind: .highFive, sentAt: t0)])
        let unread = PartnerRecords.Name.day(ben, day: "2026-09-01")   // expired, never read, still Ben's
        let names = PartnerRetention.recordNames(authoredBy: ben, in: content, allNames: [unread, "member-_ana", "circle"])
        XCTAssertEqual(Set(names), Set([PartnerRecords.Name.member(ben), PartnerRecords.Name.day(ben, day: "2026-12-21"), unread,
                                        challenge.recordName, PartnerRecords.Name.entry(challenge: challenge.id, user: ben),
                                        content.cheers[0].recordName]))
        XCTAssertTrue(PartnerRetention.recordNames(authoredBy: ana, in: content).contains("circle"), "the creator's circle record")
    }

    // MARK: Events

    func testFinishedWorkoutsAndRecordsAreNews() {
        let today = "2026-12-21"
        let before = day(ben, today, sessions: 1, records: 0)
        let after = day(ben, today, sessions: 2, records: 1, goal: goal(4, 3, .onTrack),
                        highlights: [PartnerHighlight(exercise: "Barbell Squat", metric: .weight)])
        let events = PartnerEvent.events(old: before, new: after, today: today)
        XCTAssertEqual(events, [.finishedWorkout(user: ben, day: today, count: 1, goal: goal(4, 3, .onTrack)),
                                .newRecords(user: ben, day: today, count: 1, highlight: PartnerHighlight(exercise: "Barbell Squat", metric: .weight))])
        XCTAssertEqual(events.map { PartnerCopy.text(for: $0, name: name) },
                       ["Ben finished a workout – 3 of 4 this week", "Ben set a new record: Barbell Squat – heaviest weight"])
        XCTAssertEqual(events.first?.user, ben)
        // A new record for today with two workouts.
        XCTAssertEqual(PartnerEvent.events(old: nil, new: day(ben, today, sessions: 2), today: today),
                       [.finishedWorkout(user: ben, day: today, count: 2, goal: nil)])
        // A partner a time zone ahead is already on tomorrow.
        XCTAssertEqual(PartnerEvent.events(old: nil, new: day(ben, "2026-12-22"), today: today).count, 1)
    }

    func testOldDaysAndNewlySharedNumbersStayQuiet() {
        let today = "2026-12-21"
        XCTAssertTrue(PartnerEvent.events(old: nil, new: day(ben, "2026-12-10"), today: today).isEmpty, "the first sync of old days")
        XCTAssertTrue(PartnerEvent.events(old: day(ben, today), new: day(ben, today), today: today).isEmpty)
        XCTAssertTrue(PartnerEvent.events(old: day(ben, today, sessions: 2), new: day(ben, today, sessions: 1), today: today).isEmpty,
                      "a deleted workout")
        // Ben just turned on sharing workouts and records: no news.
        let hidden = day(ben, today, sessions: nil, records: nil)
        XCTAssertTrue(PartnerEvent.events(old: hidden, new: day(ben, today, sessions: 1, records: 2), today: today).isEmpty)
        // Only workout days shared: a new workout day is news.
        let daysOnly = day(ben, today, sessions: nil, trained: false, records: nil)
        XCTAssertEqual(PartnerEvent.events(old: daysOnly, new: day(ben, today, sessions: nil, trained: true, records: nil), today: today),
                       [.finishedWorkout(user: ben, day: today, count: 1, goal: nil)])
        XCTAssertTrue(PartnerEvent.events(old: day(kim, today, sessions: 0), new: day(ben, today), today: today).isEmpty, "not the same record")
    }

    // MARK: Lines

    func testNotificationLines() {
        XCTAssertEqual(PartnerCopy.finishedWorkout(name: "Sam", goal: goal(4, 3, .onTrack)), "Sam finished a workout – 3 of 4 this week")
        XCTAssertEqual(PartnerCopy.finishedWorkout(name: "Sam", goal: goal(4, 4, .met)), "Sam finished a workout – weekly goal met")
        XCTAssertEqual(PartnerCopy.finishedWorkout(name: "Sam", goal: goal(3, 1, .onBreak)), "Sam finished a workout")
        XCTAssertEqual(PartnerCopy.finishedWorkout(name: "Sam", count: 2), "Sam finished 2 workouts")
        XCTAssertEqual(PartnerCopy.newRecords(name: "Sam", count: 3), "Sam set 3 new records")
        XCTAssertEqual(PartnerCopy.newRecords(name: "Sam", count: 1), "Sam set a new record")
        XCTAssertEqual(PartnerCopy.overtaken(in: "Most workout days · 7 days", by: ["Alex"]),
                       "You were overtaken in Most workout days · 7 days – Alex is ahead")
        XCTAssertEqual(PartnerCopy.overtaken(in: "Most minutes · 4 weeks", by: ["Alex", "Kim"]),
                       "You were overtaken in Most minutes · 4 weeks – Alex and Kim are ahead")
        XCTAssertEqual(PartnerCopy.challengeStarted(by: "Alex", title: "Most workouts · 7 days"), "Alex started Most workouts · 7 days – are you in?")
        XCTAssertEqual(PartnerCopy.list([]), "")
        XCTAssertEqual(PartnerCopy.list(["A", "B", "C"]), "A, B and C")
        XCTAssertEqual(PartnerNotice.category, "george.partner")

        let circle = PartnerRecords.Circle(id: UUID(uuidString: "C1C1C1C1-0000-4000-8000-000000000001")!, name: "Gym crew", createdBy: ana, createdAt: t0)
        let notice = PartnerCopy.notice(for: .newRecords(user: ben, day: "2026-12-21", count: 2, highlight: nil), circle: circle, name: name)
        XCTAssertEqual(notice, PartnerNotice(title: "Gym crew", body: "Ben set 2 new records", threadID: circle.zoneName))

        let challenge = PartnerRecords.Challenge(metric: .workoutDays, window: .week, startDay: "2026-12-14", createdBy: ana, createdAt: t0)
        let state = PartnerChallenge.evaluate(challenge, participants: [ana, ben], days: [day(ben, "2026-12-15")],
                                              members: [ana: member(ana), ben: member(ben)], today: "2026-12-22")
        XCTAssertEqual(PartnerCopy.challengeFinished(state, me: ana, name: { $0 == self.ana ? "You" : self.name($0) }),
                       "Most workout days · 7 days is over – Ben won with 1 workout day")

        let body = PartnerCopy.reportBody(circleName: "Gym crew", memberName: "Ben", now: t0, timeZone: vienna)
        XCTAssertTrue(body.hasPrefix("Circle: Gym crew\nMember: Ben\nDate: 2026-12-21\n"))
        XCTAssertFalse(PartnerCopy.reportSubject.isEmpty)
    }

    // MARK: Recap

    func testMondayRecap() throws {
        let members = [ana: member(ana), ben: member(ben), kim: member(kim)]
        var days: [PartnerRecords.Day] = []
        for key in ["2026-12-14", "2026-12-16", "2026-12-18", "2026-12-20"] { days.append(day(ana, key, goal: goal(4, 0, .onTrack, week: "2026-12-14"))) }
        days[3].goal = goal(4, 4, .met, week: "2026-12-14")
        for key in ["2026-12-15", "2026-12-17", "2026-12-19"] { days.append(day(ben, key, sessions: 2, goal: goal(4, 0, .onTrack, week: "2026-12-14"))) }
        days.append(day(kim, "2026-12-16", minutes: nil, goal: nil))
        days.append(day(kim, "2026-12-21"))   // this week: not in the recap
        let recap = try XCTUnwrap(PartnerRecap.lastWeek(days: days, members: members, me: ana, now: t0, calendar: calendar))
        XCTAssertEqual(recap.weekStart, "2026-12-14")
        XCTAssertEqual(recap.lines.map(\.user), [ana, ben, kim], "you first, then by workout days")
        XCTAssertEqual(recap.workoutsTogether, 4 + 6 + 1)
        XCTAssertEqual(recap.minutesTogether, 45 * 7)
        XCTAssertEqual(PartnerRecap.title(circleName: "Gym crew"), "Last week in Gym crew")
        XCTAssertEqual(recap.body(name: { $0 == self.ana ? "You" : self.name($0) }),
                       "You: 4 of 4 days, goal met · Ben: 3 of 4 days · Kim: 1 day. 11 workouts together.")
        XCTAssertNil(PartnerRecap.lastWeek(days: [], members: members, me: ana, now: t0, calendar: calendar))
        XCTAssertNil(PartnerRecap.week(starting: "2026-12-14", days: [day("_zoe", "2026-12-15")], members: members, me: ana),
                     "only members")
    }

    func testRecapDelivery() {
        let monday9 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 9))!
        XCTAssertEqual(PartnerRecap.nextDelivery(after: calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 8))!,
                                                 calendar: calendar), monday9)
        XCTAssertEqual(PartnerRecap.nextDelivery(after: monday9, calendar: calendar), calendar.addingWeeks(1, to: monday9))
        XCTAssertEqual(PartnerRecap.nextDelivery(after: calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 12))!,
                                                 calendar: calendar), calendar.addingWeeks(1, to: monday9))
    }
}
