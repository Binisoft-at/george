import XCTest
@testable import GeorgeCore

/// Competitions in a circle: phases on the viewer's day, standings with ties from the members' own
/// day records, members who don't share a metric, the team challenge, overtaking and the plain
/// English lines. Three made-up members.
final class PartnerChallengeTests: XCTestCase {
    let ana = "_ana", ben = "_ben", kim = "_kim"
    let start = Date(timeIntervalSince1970: 1_797_847_200)   // 2026-12-21 10:00 UTC
    lazy var names = [ana: "Ana", ben: "Ben", kim: "Kim"]

    func challenge(_ metric: PartnerChallenge.Metric, _ window: PartnerChallenge.Window = .week,
                   startDay: String = "2026-12-21") -> PartnerRecords.Challenge {
        PartnerRecords.Challenge(id: UUID(uuidString: "C4A11E00-0000-4000-8000-000000000001")!, metric: metric, window: window,
                                 startDay: startDay, createdBy: ana, createdAt: start)
    }

    func member(_ user: String, sharing: PartnerSharing = .defaults, goal: Int? = 3) -> PartnerRecords.Member {
        PartnerRecords.Member(user: user, displayName: names[user] ?? "?", joinedAt: start, sharing: sharing, weeklyGoal: goal)
    }

    func day(_ user: String, _ key: String, trained: Bool = true, minutes: Int = 45, sets: Int = 12, sessions: Int = 1,
             volume: Double? = nil, goal: Int? = nil, at: Date? = nil) -> PartnerRecords.Day {
        PartnerRecords.Day(user: user, day: key, modifiedAt: at ?? start, workoutDay: trained, sessions: trained ? sessions : 0,
                           minutes: trained ? minutes : 0, hardSets: trained ? sets : 0, volumeKg: volume,
                           goal: goal.map { PartnerGoal(goal: $0, days: 0, weekStart: "2026-12-21", state: .onTrack) })
    }

    func name(_ user: String) -> String { user == ana ? "You" : (names[user] ?? "A partner") }

    var members: [String: PartnerRecords.Member] { [ana: member(ana), ben: member(ben), kim: member(kim)] }

    // MARK: Phases

    func testPhasesOnTheViewersDay() {
        let c = challenge(.workoutDays)
        XCTAssertEqual(PartnerChallenge.phase(of: c, today: "2026-12-19"), .upcoming(daysToStart: 2))
        XCTAssertEqual(PartnerChallenge.phase(of: c, today: "2026-12-21"), .running(day: 1, of: 7))
        XCTAssertEqual(PartnerChallenge.phase(of: c, today: "2026-12-27"), .running(day: 7, of: 7))
        XCTAssertEqual(PartnerChallenge.phase(of: c, today: "2026-12-28"), .wrappingUp, "others may still be on their last day")
        XCTAssertEqual(PartnerChallenge.phase(of: c, today: "2026-12-29"), .finished)
        XCTAssertEqual(PartnerChallenge.phase(of: challenge(.minutes, .fourWeeks), today: "2027-01-03"), .running(day: 14, of: 28))
        XCTAssertTrue(PartnerChallenge.Phase.wrappingUp.counts)
        XCTAssertFalse(PartnerChallenge.Phase.finished.counts)
        let state = { (today: String) in PartnerChallenge.evaluate(c, participants: [], days: [], members: [:], today: today) }
        XCTAssertEqual(state("2026-12-20").dayText, "Starts tomorrow")
        XCTAssertEqual(state("2026-12-18").dayText, "Starts in 3 days")
        XCTAssertEqual(state("2026-12-23").dayText, "Day 3 of 7")
        XCTAssertEqual(state("2026-12-27").dayText, "Last day")
        XCTAssertEqual(state("2026-12-28").dayText, "Final results tomorrow")
        XCTAssertEqual(state("2027-01-10").dayText, "Finished")
    }

    func testTitlesAndValues() {
        XCTAssertEqual(PartnerChallenge.title(metric: .workoutDays, window: .week), "Most workout days · 7 days")
        XCTAssertEqual(PartnerChallenge.title(metric: .sets, window: .fourWeeks), "Most hard sets · 4 weeks")
        XCTAssertEqual(PartnerChallenge.Metric.allCases.map(\.rawValue), ["workoutDays", "minutes", "sets", "sessions", "volume", "teamGoal"])
        XCTAssertEqual(PartnerChallenge.Window.week.rawValue, "7d")
        XCTAssertEqual(PartnerChallenge.Window.fourWeeks.days, 28)
        XCTAssertTrue(PartnerChallenge.Metric.volume.isOptIn)
        XCTAssertTrue(PartnerChallenge.Metric.teamGoal.isTeam)
        XCTAssertEqual(PartnerChallenge.Metric.workoutDays.valueText(1), "1 workout day")
        XCTAssertEqual(PartnerChallenge.Metric.workoutDays.valueText(4), "4 workout days")
        XCTAssertEqual(PartnerChallenge.Metric.minutes.valueText(95), "95 min")
        XCTAssertEqual(PartnerChallenge.Metric.sets.valueText(1), "1 hard set")
        XCTAssertEqual(PartnerChallenge.Metric.sessions.valueText(3), "3 workouts")
        XCTAssertEqual(PartnerChallenge.Metric.volume.valueText(12_400), "12.4k kg")
        XCTAssertEqual(PartnerChallenge.Metric.volume.valueText(4_000, unit: .lb), "8818 lb")
    }

    // MARK: Standings

    func testStandingsWithTies() {
        let days = [
            day(ana, "2026-12-21"), day(ana, "2026-12-22"), day(ana, "2026-12-24"),
            day(ben, "2026-12-21"), day(ben, "2026-12-23"), day(ben, "2026-12-25"), day(ben, "2026-12-26", trained: false),
            day(kim, "2026-12-22"),
            // Outside the window and from someone who isn't in.
            day(kim, "2026-12-20"), day(kim, "2026-12-28"), day("_zoe", "2026-12-22"),
        ]
        let state = PartnerChallenge.evaluate(challenge(.workoutDays), participants: [ana, ben, kim], days: days, members: members, today: "2026-12-26")
        XCTAssertEqual(state.standings.map(\.user), [ana, ben, kim], "ties in name order")
        XCTAssertEqual(state.standings.map(\.value), [3, 3, 1])
        XCTAssertEqual(state.standings.map(\.rank), [1, 1, 3], "competition ranking")
        XCTAssertEqual(state.standings.map(\.isTied), [true, true, false])
        XCTAssertEqual(state.leaders.map(\.user), [ana, ben])
        XCTAssertTrue(state.winners.isEmpty, "no winner while it runs")
        XCTAssertEqual(state.progressText(me: ana, name: name), "You're tied for first with 3 workout days")
        XCTAssertEqual(state.progressText(me: kim, name: { $0 == self.kim ? "You" : self.names[$0]! }),
                       "Ana and Ben lead with 3 workout days – you have 1 workout day")
    }

    func testEveryMetricSumsItsOwnNumber() {
        let days = [day(ana, "2026-12-21", minutes: 40, sets: 10, sessions: 2, volume: 5000),
                    day(ana, "2026-12-22", minutes: 30, sets: 8, volume: 4000.4),
                    day(ben, "2026-12-21", minutes: 90, sets: 20, volume: 9000)]
        let both = [ana: member(ana, sharing: PartnerSharing(volume: true)), ben: member(ben, sharing: PartnerSharing(volume: true))]
        func top(_ metric: PartnerChallenge.Metric) -> [Double] {
            PartnerChallenge.evaluate(challenge(metric), participants: [ana, ben], days: days, members: both, today: "2026-12-23")
                .standings.map(\.value)
        }
        XCTAssertEqual(top(.minutes), [90, 70])
        XCTAssertEqual(top(.sets), [20, 18])
        XCTAssertEqual(top(.sessions), [3, 1])
        XCTAssertEqual(top(.volume), [9000, 9000.4].sorted(by: >))
        XCTAssertEqual(top(.workoutDays), [2, 1])
    }

    func testMembersWhoDontShareAMetricHaveNoRank() {
        let days = [day(ana, "2026-12-21", volume: 5000), day(ben, "2026-12-21", volume: 7000)]
        let mixed = [ana: member(ana), ben: member(ben, sharing: PartnerSharing(volume: false))]   // Ben keeps volume private
        let state = PartnerChallenge.evaluate(challenge(.volume), participants: [ana, ben], days: days, members: mixed, today: "2026-12-29")
        XCTAssertEqual(state.standings.map(\.user), [ana, ben])
        XCTAssertEqual(state.standings.map(\.rank), [1, nil])
        XCTAssertEqual(state.standings.map(\.shares), [true, false])
        XCTAssertEqual(state.winners, [ana])
        XCTAssertEqual(state.progressText(me: ben, name: { $0 == self.ben ? "You" : self.names[$0]! }),
                       "Ana won with 5000 kg – you don't share volume")
        XCTAssertEqual(state.progressText(me: ana, name: name), "You finished with 5000 kg", "alone in the ranking")
        // Without member records, sharing is read from the day records.
        let noMembers = PartnerChallenge.evaluate(challenge(.volume), participants: [ana, ben],
                                                  days: [day(ana, "2026-12-21", volume: 5000), day(ben, "2026-12-21")], members: [:], today: "2026-12-29")
        XCTAssertEqual(noMembers.standings.map(\.shares), [true, false])
    }

    func testWinnersOnceFinishedAndNeverWithNothing() {
        let days = [day(ana, "2026-12-21"), day(ben, "2026-12-21"), day(ben, "2026-12-22")]
        let c = challenge(.workoutDays)
        let wrapping = PartnerChallenge.evaluate(c, participants: [ana, ben], days: days, members: members, today: "2026-12-28")
        XCTAssertTrue(wrapping.winners.isEmpty)
        XCTAssertEqual(wrapping.progressText(me: ana, name: name), "Ben leads with 2 workout days – you have 1 workout day")
        let done = PartnerChallenge.evaluate(c, participants: [ana, ben], days: days, members: members, today: "2026-12-29")
        XCTAssertEqual(done.winners, [ben])
        XCTAssertEqual(done.progressText(me: ana, name: name), "Ben won with 2 workout days – you had 1 workout day")
        XCTAssertEqual(done.progressText(me: ben, name: { $0 == self.ben ? "You" : self.names[$0]! }), "You won with 2 workout days")
        let tie = PartnerChallenge.evaluate(c, participants: [ana, ben], days: [day(ana, "2026-12-21"), day(ben, "2026-12-22")],
                                            members: members, today: "2026-12-29")
        XCTAssertEqual(tie.winners, [ana, ben], "a tie has two winners")
        XCTAssertEqual(tie.progressText(me: ana, name: name), "You tied for first with 1 workout day")
        XCTAssertEqual(tie.progressText(me: kim, name: { self.names[$0]! }), "Ana and Ben tied for first with 1 workout day")
        let nothing = PartnerChallenge.evaluate(c, participants: [ana, ben], days: [], members: members, today: "2026-12-29")
        XCTAssertTrue(nothing.winners.isEmpty)
        XCTAssertEqual(nothing.progressText(me: ana, name: name), "Nobody scored this time")
        let running = PartnerChallenge.evaluate(c, participants: [ana, ben], days: [], members: members, today: "2026-12-22")
        XCTAssertEqual(running.progressText(me: ana, name: name), "Nobody has scored yet")
    }

    func testLeadText() {
        let days = [day(ana, "2026-12-21", minutes: 60), day(ben, "2026-12-21", minutes: 45)]
        let state = PartnerChallenge.evaluate(challenge(.minutes), participants: [ana, ben], days: days, members: members, today: "2026-12-22")
        XCTAssertEqual(state.progressText(me: ana, name: name), "You lead with 60 min – 15 min ahead")
        let solo = PartnerChallenge.evaluate(challenge(.minutes), participants: [ana], days: days, members: members, today: "2026-12-22")
        XCTAssertEqual(solo.progressText(me: ana, name: name), "You lead with 60 min")
        let upcoming = PartnerChallenge.evaluate(challenge(.minutes, startDay: "2026-12-28"), participants: [ana, ben], days: days,
                                                 members: members, today: "2026-12-22")
        XCTAssertEqual(upcoming.progressText(me: ana, name: name), "2 are in")
        let empty = PartnerChallenge.evaluate(challenge(.minutes), participants: [], days: days, members: members, today: "2026-12-22")
        XCTAssertEqual(empty.progressText(me: ana, name: name), "Nobody is in yet")
    }

    func testADayCountsOnceWhenSyncedTwice() {
        let first = day(ana, "2026-12-21", minutes: 30, at: start)
        let edited = day(ana, "2026-12-21", minutes: 50, at: start.addingTimeInterval(60))
        let state = PartnerChallenge.evaluate(challenge(.minutes), participants: [ana, ana], days: [first, edited], members: members, today: "2026-12-22")
        XCTAssertEqual(state.standings.map(\.value), [50], "the later copy, once")
    }

    // MARK: Team

    func testTeamChallengeCountsEveryWeeksGoal() throws {
        let c = challenge(.teamGoal, .fourWeeks)   // 2026-12-21 … 2027-01-17
        var days: [PartnerRecords.Day] = []
        // Ana: goal 2 every week, trains 3 times in weeks 1–4 (extra days don't carry over).
        for week in 0..<4 {
            for offset in [0, 2, 4] { days.append(day(ana, BinisoftExchange.day("2026-12-21", adding: week * 7 + offset)!, goal: 2)) }
        }
        // Ben: goal 3; 3 days in weeks 1–3, only 1 in week 4.
        for week in 0..<4 {
            for offset in (week < 3 ? [0, 1, 2] : [5]) { days.append(day(ben, BinisoftExchange.day("2026-12-21", adding: week * 7 + offset)!, goal: 3)) }
        }
        let running = PartnerChallenge.evaluate(c, participants: [ana, ben], days: days, members: members, today: "2027-01-12")
        let team = try XCTUnwrap(running.team)
        XCTAssertTrue(running.standings.isEmpty)
        XCTAssertEqual(team.members.map(\.user), [ana, ben])
        XCTAssertEqual(team.members.map(\.achieved), [8, 10])
        XCTAssertEqual(team.members.map(\.target), [8, 12])
        XCTAssertEqual(team.members.map(\.hit), [true, false])
        XCTAssertEqual(team.hitCount, 1)
        XCTAssertFalse(team.everyoneHit)
        XCTAssertEqual(team.progress, 18.0 / 20.0, accuracy: 0.0001)
        XCTAssertEqual(running.progressText(me: ana, name: name), "1 of 2 have hit their goal so far")
        let finished = PartnerChallenge.evaluate(c, participants: [ana, ben], days: days, members: members, today: "2027-01-20")
        XCTAssertTrue(finished.winners.isEmpty)
        XCTAssertEqual(finished.progressText(me: ana, name: name), "1 of 2 hit their goal")

        // Ben catches up in week 4: everyone did it.
        days.append(day(ben, "2027-01-11", goal: 3))
        days.append(day(ben, "2027-01-13", goal: 3))
        let success = PartnerChallenge.evaluate(c, participants: [ana, ben], days: days, members: members, today: "2027-01-20")
        XCTAssertEqual(success.team?.everyoneHit, true)
        XCTAssertEqual(success.winners, [ana, ben])
        XCTAssertEqual(success.progressText(me: ana, name: name), "Everyone hit their goal – well done, team")
    }

    func testTeamGoalFallsBackToTheMemberRecordAndNeedsSharing() {
        let c = challenge(.teamGoal)
        let days = [day(ana, "2026-12-21"), day(ana, "2026-12-23"), day(ana, "2026-12-25"), day(kim, "2026-12-21")]
        let people = [ana: member(ana, goal: 3), kim: member(kim, sharing: PartnerSharing(goalStatus: false), goal: nil)]
        let state = PartnerChallenge.evaluate(c, participants: [ana, kim], days: days, members: people, today: "2026-12-26")
        XCTAssertEqual(state.team?.members.map(\.shares), [true, false])
        XCTAssertEqual(state.team?.members.first?.target, 3, "the goal from Ana's member record")
        XCTAssertEqual(state.team?.everyoneHit, true, "Kim doesn't share a goal, so only Ana counts")
        XCTAssertEqual(state.progressText(me: ana, name: name), "Goal hit")
        let nobody = PartnerChallenge.evaluate(c, participants: [kim], days: days, members: people, today: "2026-12-26")
        XCTAssertEqual(nobody.progressText(me: ana, name: name), "Nobody taking part shares their weekly goal")
    }

    func testAMetricFromANewerAppIsNotScored() throws {
        let json = #"{"createdAt":"2026-12-21T10:00:00Z","createdBy":"_ana","endDay":"2026-12-27","id":"C4A11E00-0000-4000-8000-000000000001","#
            + #""metric":"distance","modifiedAt":"2026-12-21T10:00:00Z","schemaVersion":2,"startDay":"2026-12-21","title":"Most distance · 7 days","window":"7d"}"#
        let newer = try PartnerRecords.decode(PartnerRecords.Challenge.self, from: Data(json.utf8))
        let state = PartnerChallenge.evaluate(newer, participants: [ana, ben], days: [day(ana, "2026-12-21"), day(ben, "2026-12-22")],
                                              members: members, today: "2026-12-29")
        XCTAssertTrue(state.standings.isEmpty, "never scored as workout days")
        XCTAssertTrue(state.winners.isEmpty)
        XCTAssertNil(state.team)
        XCTAssertEqual(state.progressText(me: ana, name: name), "Update George to see the standings")
        XCTAssertEqual(newer.title, "Most distance · 7 days")
    }

    func testStandingsCanBeKeptForTheNextSync() throws {
        let state = PartnerChallenge.evaluate(challenge(.minutes), participants: [ana, ben],
                                              days: [day(ana, "2026-12-21", minutes: 60), day(ben, "2026-12-21", minutes: 60)],
                                              members: members, today: "2026-12-22")
        let data = try JSONEncoder().encode(state.standings)
        let kept = try JSONDecoder().decode([PartnerChallenge.Standing].self, from: data)
        XCTAssertEqual(kept, state.standings)
        XCTAssertEqual(kept.map(\.id), [ana, ben])
        XCTAssertEqual(kept.map(\.isTied), [true, true])
        // Ben pulls ahead after the next sync.
        let later = PartnerChallenge.evaluate(challenge(.minutes), participants: [ana, ben],
                                              days: [day(ana, "2026-12-21", minutes: 60), day(ben, "2026-12-21", minutes: 60),
                                                     day(ben, "2026-12-22", minutes: 30)],
                                              members: members, today: "2026-12-22")
        XCTAssertEqual(PartnerChallenge.overtakers(previous: kept, current: later.standings, me: ana), [ben])
        XCTAssertEqual(PartnerChallenge.Standing(user: kim, value: 2, rank: 1).shares, true)
        let team = PartnerChallenge.evaluate(challenge(.teamGoal), participants: [ben, ana], days: [], members: members, today: "2026-12-22")
        XCTAssertEqual(team.team?.members.map(\.id), [ana, ben])
    }

    // MARK: Overtaking

    func testOvertakers() {
        typealias S = PartnerChallenge.Standing
        func s(_ user: String, _ value: Double, shares: Bool = true) -> S { S(user: user, value: value, rank: nil, isTied: false, shares: shares) }
        let before = [s(ana, 3), s(ben, 2), s(kim, 3)]
        let after = [s(ben, 4), s(ana, 3), s(kim, 4)]
        XCTAssertEqual(PartnerChallenge.overtakers(previous: before, current: after, me: ana), [ben, kim], "level before counts as passing")
        XCTAssertEqual(PartnerChallenge.overtakers(previous: after, current: after, me: ana), [], "already ahead is no news")
        XCTAssertEqual(PartnerChallenge.overtakers(previous: [s(ana, 0), s(ben, 0)], current: [s(ana, 0), s(ben, 1)], me: ana), [],
                       "nothing to lose yet")
        XCTAssertEqual(PartnerChallenge.overtakers(previous: [], current: [s(ana, 2), s(ben, 3)], me: ana), [ben], "a newcomer ahead")
        XCTAssertEqual(PartnerChallenge.overtakers(previous: before, current: [s(ana, 3, shares: false), s(ben, 4)], me: ana), [])
    }

    func testEvaluateWithCircleContent() {
        let c = challenge(.sessions)
        let content = PartnerCircleContent(members: members, days: [day(ana, "2026-12-21"), day(ben, "2026-12-21", sessions: 2)],
                                           challenges: [c],
                                           entries: [PartnerRecords.Entry(challengeID: c.id, user: ana, joinedAt: start),
                                                     PartnerRecords.Entry(challengeID: c.id, user: ben, joinedAt: start),
                                                     PartnerRecords.Entry(challengeID: c.id, user: kim, isIn: false, joinedAt: start)])
        XCTAssertEqual(content.participants(in: c.id), [ana, ben], "Kim said I'm out")
        let state = PartnerChallenge.evaluate(c, in: content, today: "2026-12-22")
        XCTAssertEqual(state.standings.map(\.user), [ben, ana])
        XCTAssertEqual(state.standing(of: ben)?.value, 2)
        XCTAssertNil(state.standing(of: kim))
    }
}
