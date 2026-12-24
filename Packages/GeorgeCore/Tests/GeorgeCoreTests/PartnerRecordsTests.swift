import XCTest
@testable import GeorgeCore

/// Partner circles (docs/PLAN-2.0.md §4): record types and names, zones, the JSON payloads, the
/// last-writer-wins merge and the authorship check. Users are made-up CloudKit user record names.
final class PartnerRecordsTests: XCTestCase {
    let ana = "_a1f0000000000000000000000000000a"
    let ben = "_b2f0000000000000000000000000000b"
    let eve = "_e5f0000000000000000000000000000e"
    let circleID = UUID(uuidString: "C1C1C1C1-0000-4000-8000-000000000001")!
    let challengeID = UUID(uuidString: "C4A11E00-0000-4000-8000-000000000002")!
    let cheerID = UUID(uuidString: "C4EE0000-0000-4000-8000-000000000003")!
    /// 2026-12-21 10:00:00.250 UTC
    let t0 = Date(timeIntervalSince1970: 1_797_847_200.25)

    func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

    // MARK: Types and names

    func testRecordTypesMatchTheSchema() {
        XCTAssertEqual(PartnerRecords.RecordType.allCases.map(\.rawValue),
                       ["GCircle", "GMember", "GDay", "GChallenge", "GEntry", "GCheer", "GSession", "GWorkout"])
        XCTAssertEqual(PartnerRecords.Circle.recordType, .circle)
        XCTAssertEqual(PartnerRecords.Member.recordType, .member)
        XCTAssertEqual(PartnerRecords.Day.recordType, .day)
        XCTAssertEqual(PartnerRecords.Challenge.recordType, .challenge)
        XCTAssertEqual(PartnerRecords.Entry.recordType, .entry)
        XCTAssertEqual(PartnerRecords.Cheer.recordType, .cheer)
        XCTAssertEqual(PartnerRecords.schemaVersion, 1)
    }

    func testRecordNamesAreDeterministic() {
        typealias N = PartnerRecords.Name
        XCTAssertEqual(N.circle, "circle")
        XCTAssertEqual(N.member(ana), "member-" + ana)
        XCTAssertEqual(N.day(ana, day: "2026-12-21"), "day-\(ana)-2026-12-21")
        XCTAssertEqual(N.challenge(challengeID), "challenge-C4A11E00-0000-4000-8000-000000000002")
        XCTAssertEqual(N.entry(challenge: challengeID, user: ben), "entry-C4A11E00-0000-4000-8000-000000000002-" + ben)
        XCTAssertEqual(N.cheer(cheerID), "cheer-C4EE0000-0000-4000-8000-000000000003")
        // The payloads name themselves the same way.
        XCTAssertEqual(PartnerRecords.Day(user: ana, day: "2026-12-21", modifiedAt: t0).recordName, N.day(ana, day: "2026-12-21"))
        XCTAssertEqual(PartnerRecords.Entry(challengeID: challengeID, user: ben, joinedAt: t0).recordName,
                       N.entry(challenge: challengeID, user: ben))
    }

    func testRecordNamesParseBack() {
        typealias N = PartnerRecords.Name
        XCTAssertEqual(N.parse("circle"), .circle)
        XCTAssertEqual(N.parse(N.member(ana)), .member(user: ana))
        XCTAssertEqual(N.parse(N.day(ana, day: "2026-12-21")), .day(user: ana, day: "2026-12-21"))
        XCTAssertEqual(N.parse(N.challenge(challengeID)), .challenge(challengeID))
        XCTAssertEqual(N.parse(N.entry(challenge: challengeID, user: ben)), .entry(challenge: challengeID, user: ben))
        XCTAssertEqual(N.parse(N.cheer(cheerID)), .cheer(cheerID))
        XCTAssertEqual(N.parse(N.cheer(cheerID))?.recordType, .cheer)
        // A user name with dashes still reads (users are read from the end or after the UUID).
        let dashed = "_odd-user-name"
        XCTAssertEqual(N.parse(N.day(dashed, day: "2026-01-05")), .day(user: dashed, day: "2026-01-05"))
        XCTAssertEqual(N.parse(N.entry(challenge: challengeID, user: dashed)), .entry(challenge: challengeID, user: dashed))
        // Not George's: the share record, broken days, missing users, the placeholder.
        for name in ["cloudkit.zoneshare", "day-\(ana)-2026-02-30", "day--2026-12-21", "day-2026-12-21", "member-",
                     "member-__defaultOwner__", "challenge-nope", "entry-\(challengeID.uuidString)", "cheer-", "Circle", ""] {
            XCTAssertNil(N.parse(name), name)
        }
    }

    func testNamesSayWhoseRecordItIs() {
        typealias N = PartnerRecords.Name
        XCTAssertEqual(N.belongs(N.member(ana), to: ana), true)
        XCTAssertEqual(N.belongs(N.day(ana, day: "2026-12-21"), to: ben), false)
        XCTAssertEqual(N.belongs(N.entry(challenge: challengeID, user: ben), to: ben), true)
        XCTAssertNil(N.belongs(N.circle, to: ana), "the circle names no user")
        XCTAssertNil(N.belongs(N.cheer(cheerID), to: ana))
        XCTAssertNil(N.belongs(N.challenge(challengeID), to: ana))
    }

    func testZonesAreCircleZonesOnly() {
        let zone = PartnerRecords.Zone.name(for: circleID)
        XCTAssertEqual(zone, "circle-C1C1C1C1-0000-4000-8000-000000000001")
        XCTAssertEqual(PartnerRecords.Zone.circleID(fromZoneName: zone), circleID)
        XCTAssertTrue(PartnerRecords.Zone.isCircleZone(zone))
        XCTAssertFalse(PartnerRecords.Zone.isCircleZone("com.apple.coredata.cloudkit.zone"), "never SwiftData's zone")
        XCTAssertFalse(PartnerRecords.Zone.isCircleZone("_defaultZone"))
        XCTAssertFalse(PartnerRecords.Zone.isCircleZone("circle-"))
    }

    func testDayKeysFollowEachMembersOwnCalendar() {
        let vienna = Calendar.training(timeZone: TimeZone(identifier: "Europe/Vienna")!)
        let newYork = Calendar.training(timeZone: TimeZone(identifier: "America/New_York")!)
        // 2026-12-21 23:30 in Vienna is still the afternoon of the 21st in New York …
        let late = Date(timeIntervalSince1970: 1_797_892_200)
        XCTAssertEqual(PartnerRecords.dayKey(for: late, calendar: vienna), "2026-12-21")
        XCTAssertEqual(PartnerRecords.dayKey(for: late, calendar: newYork), "2026-12-21")
        // … and 00:30 the next day in Vienna is the 22nd there, the 21st in New York.
        let past = late.addingTimeInterval(3600)
        XCTAssertEqual(PartnerRecords.dayKey(for: past, calendar: vienna), "2026-12-22")
        XCTAssertEqual(PartnerRecords.dayKey(for: past, calendar: newYork), "2026-12-21")
        let start = PartnerRecords.date(fromDayKey: "2026-12-22", calendar: vienna)
        XCTAssertEqual(start.map { PartnerRecords.dayKey(for: $0, calendar: vienna) }, "2026-12-22")
        XCTAssertEqual(start, vienna.startOfDay(for: past))
        XCTAssertNil(PartnerRecords.date(fromDayKey: "2026-13-01", calendar: vienna))
        XCTAssertEqual(PartnerRecords.days(from: "2026-12-28", to: "2027-01-04"), 7)
        XCTAssertEqual(PartnerRecords.days(from: "2027-01-04", to: "2026-12-28"), -7)
        XCTAssertNil(PartnerRecords.days(from: "x", to: "2026-12-28"))
    }

    // MARK: JSON

    func samples() -> (PartnerRecords.Circle, PartnerRecords.Member, PartnerRecords.Day, PartnerRecords.Challenge,
                       PartnerRecords.Entry, PartnerRecords.Cheer) {
        let circle = PartnerRecords.Circle(id: circleID, name: "Gym crew", createdBy: ana, createdAt: t0)
        let member = PartnerRecords.Member(user: ben, displayName: "Ben", avatar: .symbol("figure.run", color: "teal"),
                                           joinedAt: at(60), sharing: PartnerSharing(volume: true), weeklyGoal: 4)
        let day = PartnerRecords.Day(user: ben, day: "2026-12-21", modifiedAt: at(120), workoutDay: true, sessions: 1, minutes: 52,
                                     cardioMinutes: 12, hardSets: 18, volumeKg: 8450, records: 1,
                                     highlights: [PartnerHighlight(exercise: "Barbell Squat", metric: .weight)],
                                     goal: PartnerGoal(goal: 4, days: 2, weekStart: "2026-12-21", state: .onTrack), fitnessScore: nil)
        let challenge = PartnerRecords.Challenge(id: challengeID, metric: .workoutDays, window: .week, startDay: "2026-12-21",
                                                 createdBy: ana, createdAt: at(30))
        let entry = PartnerRecords.Entry(challengeID: challengeID, user: ben, joinedAt: at(90))
        let cheer = PartnerRecords.Cheer(id: cheerID, from: ana, to: ben, kind: .highFive, sentAt: at(200), day: "2026-12-21")
        return (circle, member, day, challenge, entry, cheer)
    }

    func roundTrip<P: PartnerPayload>(_ payload: P, file: StaticString = #filePath, line: UInt = #line) throws {
        let data = try PartnerRecords.encode(payload)
        let back = try PartnerRecords.decode(P.self, from: data)
        XCTAssertEqual(back, payload, file: file, line: line)
        XCTAssertEqual(try PartnerRecords.encode(back), data, "same content, same bytes", file: file, line: line)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(object?["schemaVersion"] as? Int, 1, file: file, line: line)
        XCTAssertNotNil(object?["modifiedAt"] as? String, file: file, line: line)
    }

    func testEveryPayloadRoundTrips() throws {
        let (circle, member, day, challenge, entry, cheer) = samples()
        try roundTrip(circle)
        try roundTrip(member)
        try roundTrip(day)
        try roundTrip(challenge)
        try roundTrip(entry)
        try roundTrip(cheer)
    }

    func testJSONHasSortedKeysAndUTCMilliseconds() throws {
        let (circle, _, _, challenge, _, cheer) = samples()
        let text = String(decoding: try PartnerRecords.encode(circle), as: UTF8.self)
        XCTAssertEqual(text, #"{"createdAt":"2026-12-21T10:00:00.250Z","createdBy":"\#(ana)","firstWeekday":2,"#
                       + #""id":"C1C1C1C1-0000-4000-8000-000000000001","modifiedAt":"2026-12-21T10:00:00.250Z","name":"Gym crew","schemaVersion":1}"#)
        // Enum-like values are raw strings under short keys.
        let challengeText = String(decoding: try PartnerRecords.encode(challenge), as: UTF8.self)
        XCTAssertTrue(challengeText.contains(#""metric":"workoutDays""#))
        XCTAssertTrue(challengeText.contains(#""window":"7d""#))
        XCTAssertTrue(challengeText.contains(#""endDay":"2026-12-27""#))
        XCTAssertTrue(challengeText.contains(#""title":"Most workout days · 7 days""#))
        XCTAssertTrue(String(decoding: try PartnerRecords.encode(cheer), as: UTF8.self).contains(#""kind":"highFive""#))
        // Sub-millisecond parts are dropped, so a round trip compares equal.
        var odd = circle
        odd.modifiedAt = t0.addingTimeInterval(0.0004)
        XCTAssertEqual(try PartnerRecords.decode(PartnerRecords.Circle.self, from: PartnerRecords.encode(odd)).modifiedAt, PartnerRecords.normalized(t0))
    }

    func testNewerAppsPayloadsStillRead() throws {
        // A newer app adds fields, a schema version and a metric this version doesn't know.
        let json = #"{"createdAt":"2026-12-21T10:00:30.250Z","createdBy":"\#(ana)","endDay":"2026-12-27","id":"\#(challengeID.uuidString)","#
            + #""metric":"distance","modifiedAt":"2026-12-21T10:00:30.250Z","schemaVersion":2,"startDay":"2026-12-21","#
            + #""title":"Most distance · 7 days","window":"7d","unit":"km"}"#
        let challenge = try PartnerRecords.decode(PartnerRecords.Challenge.self, from: Data(json.utf8))
        XCTAssertEqual(challenge.schemaVersion, 2)
        XCTAssertNil(challenge.metric, "unknown metric reads as nil, not as an error")
        XCTAssertEqual(challenge.title, "Most distance · 7 days", "the stored title can still be shown")
        XCTAssertFalse(challenge.isValid)

        // A stored title never stands in for a known metric's, and odd text never shows.
        var forged = PartnerRecords.Challenge(id: challengeID, metric: .minutes, window: .week, startDay: "2026-12-21",
                                              createdBy: ana, createdAt: t0)
        forged.storedTitle = "Ben is a loser"
        XCTAssertEqual(forged.title, "Most minutes · 7 days")
        XCTAssertTrue(String(decoding: try PartnerRecords.encode(forged), as: UTF8.self).contains(#""title":"Ben is a loser""#),
                      "stored as it came")
        var odd = challenge
        odd.metricRaw = "distance"
        odd.storedTitle = "Line one\nline two"
        XCTAssertEqual(odd.title, "Challenge")
        odd.storedTitle = "Scheiße · 7 days"
        XCTAssertEqual(odd.title, "Challenge")

        let cheer = #"{"from":"\#(ana)","id":"\#(cheerID.uuidString)","kind":"confetti","modifiedAt":"2026-12-21T10:00:00Z","#
            + #""schemaVersion":1,"sentAt":"2026-12-21T10:00:00Z","to":"\#(ben)"}"#
        XCTAssertNil(try PartnerRecords.decode(PartnerRecords.Cheer.self, from: Data(cheer.utf8)).kind)

        // An avatar or sharing choices a newer app wrote read as the defaults where unknown.
        let member = #"{"avatar":{"kind":"photo","name":"x","color":"neon"},"displayName":"Ben","joinedAt":"2026-12-21T10:00:00Z","#
            + #""modifiedAt":"2026-12-21T10:00:00Z","schemaVersion":1,"sharing":{"minutes":false,"heartRate":true},"user":"\#(ben)"}"#
        let decoded = try PartnerRecords.decode(PartnerRecords.Member.self, from: Data(member.utf8))
        XCTAssertEqual(decoded.avatar, .default)
        XCTAssertFalse(decoded.sharing.minutes)
        XCTAssertTrue(decoded.sharing.workoutDays)
        XCTAssertTrue(decoded.sharing.volume)
        XCTAssertTrue(decoded.sharing.workoutDetails)
        XCTAssertNil(decoded.weeklyGoal)
    }

    func testBrokenPayloadsAreRefused() {
        XCTAssertThrowsError(try PartnerRecords.decode(PartnerRecords.Day.self, from: Data("nope".utf8))) {
            XCTAssertEqual($0 as? PartnerRecords.CodingFailure, .unreadable)
        }
        let missing = #"{"day":"2026-12-21","schemaVersion":1,"user":"\#(ana)"}"#
        XCTAssertThrowsError(try PartnerRecords.decode(PartnerRecords.Day.self, from: Data(missing.utf8)), "no modifiedAt")
        let zero = #"{"day":"2026-12-21","modifiedAt":"2026-12-21T10:00:00Z","schemaVersion":0,"user":"\#(ana)"}"#
        XCTAssertThrowsError(try PartnerRecords.decode(PartnerRecords.Day.self, from: Data(zero.utf8))) {
            XCTAssertEqual($0 as? PartnerRecords.CodingFailure, .badSchemaVersion)
        }
        let badDate = #"{"day":"2026-12-21","modifiedAt":"yesterday","schemaVersion":1,"user":"\#(ana)"}"#
        XCTAssertThrowsError(try PartnerRecords.decode(PartnerRecords.Day.self, from: Data(badDate.utf8)))
    }

    func testChallengeWindowsAndValidity() {
        let week = PartnerRecords.Challenge(id: challengeID, metric: .minutes, window: .week, startDay: "2026-12-28", createdBy: ana, createdAt: t0)
        XCTAssertEqual(week.endDay, "2027-01-03", "seven days, across the year")
        XCTAssertTrue(week.isValid)
        let month = PartnerRecords.Challenge(id: challengeID, metric: .teamGoal, window: .fourWeeks, startDay: "2026-12-21", createdBy: ana, createdAt: t0)
        XCTAssertEqual(month.endDay, "2027-01-17")
        XCTAssertEqual(month.title, "Everyone hits their goal · 4 weeks")
        var stretched = week
        stretched.endDay = "2027-01-10"
        XCTAssertFalse(stretched.isValid, "a window longer than its kind is ignored")
    }

    func testMemberKeepsTheGoalOnlyWhenShared() {
        let shared = PartnerRecords.Member(user: ben, displayName: "Ben", joinedAt: t0, weeklyGoal: 9)
        XCTAssertEqual(shared.weeklyGoal, 7, "clamped to a week")
        let hidden = PartnerRecords.Member(user: ben, displayName: "Ben", joinedAt: t0, sharing: PartnerSharing(goalStatus: false), weeklyGoal: 4)
        XCTAssertNil(hidden.weeklyGoal)
        XCTAssertEqual(PartnerRecords.Circle(id: circleID, name: "x", createdBy: ana, createdAt: t0, firstWeekday: 9).firstWeekday, 2)
    }

    // MARK: Merge

    func testLastWriterWinsByModifiedAt() {
        let (_, _, day, _, _, _) = samples()
        var older = day
        older.minutes = 30
        older.modifiedAt = at(0)
        var newer = day
        newer.minutes = 60
        newer.modifiedAt = at(5)
        XCTAssertEqual(PartnerRecords.merge(local: older, remote: newer), newer)
        XCTAssertEqual(PartnerRecords.merge(local: newer, remote: older), newer)
        XCTAssertTrue(PartnerRecords.prefersLocal(newer, over: older), "the newer local one is sent again")
        XCTAssertFalse(PartnerRecords.prefersLocal(older, over: newer))
        XCTAssertEqual(PartnerRecords.merge(local: nil, remote: older), older)
        XCTAssertEqual(PartnerRecords.merge(local: newer, remote: nil), newer)
        XCTAssertNil(PartnerRecords.merge(local: PartnerRecords.Day?.none, remote: nil))
    }

    func testSameTimeTiesBreakTheSameWayEverywhere() {
        let (_, _, day, _, _, _) = samples()
        var a = day
        a.minutes = 30
        var b = day
        b.minutes = 60
        let one = PartnerRecords.merge(local: a, remote: b)
        let other = PartnerRecords.merge(local: b, remote: a)
        XCTAssertEqual(one, other, "both devices keep the same record")
        XCTAssertFalse(PartnerRecords.prefersLocal(a, over: a), "the same record is never sent again")
    }

    func testSameContentIgnoresModifiedAt() {
        let (_, _, day, _, _, _) = samples()
        var later = day
        later.modifiedAt = at(999)
        XCTAssertTrue(PartnerRecords.sameContent(day, later))
        later.sessions = 2
        XCTAssertFalse(PartnerRecords.sameContent(day, later))
    }

    // MARK: Authorship

    func testThePlaceholderIsTheCurrentUser() {
        XCTAssertEqual(PartnerAuthorship.currentUserPlaceholder, "__defaultOwner__")
        XCTAssertEqual(PartnerAuthorship.normalize("__defaultOwner__", currentUser: ana), ana)
        XCTAssertEqual(PartnerAuthorship.normalize(ben, currentUser: ana), ben)
        XCTAssertNil(PartnerAuthorship.normalize("", currentUser: ana))
        XCTAssertNil(PartnerAuthorship.normalize(nil, currentUser: ana))
    }

    func testARecordIsReadOnlyFromTheMemberItClaims() {
        let (_, _, day, _, _, _) = samples()   // Ben's day
        let name = day.recordName
        XCTAssertEqual(PartnerAuthorship.verdict(day, recordName: name, creator: ben, currentUser: ana), .accepted)
        XCTAssertEqual(PartnerAuthorship.verdict(day, recordName: name, creator: ben, lastModifier: ben, currentUser: ana), .accepted)
        // Ben's own device names him with the placeholder.
        XCTAssertEqual(PartnerAuthorship.verdict(day, recordName: name, creator: "__defaultOwner__", lastModifier: "__defaultOwner__",
                                                 currentUser: ben), .accepted)
        // On anyone else's device the placeholder is them, not Ben.
        XCTAssertEqual(PartnerAuthorship.verdict(day, recordName: name, creator: "__defaultOwner__", currentUser: ana), .rejected(.creatorMismatch))
        // Eve writes a day claiming to be Ben …
        XCTAssertEqual(PartnerAuthorship.verdict(day, recordName: name, creator: eve, currentUser: ana), .rejected(.creatorMismatch))
        // … or overwrites Ben's real one (the creator stays Ben).
        XCTAssertEqual(PartnerAuthorship.verdict(day, recordName: name, creator: ben, lastModifier: eve, currentUser: ana),
                       .rejected(.modifierMismatch))
        XCTAssertEqual(PartnerAuthorship.verdict(day, recordName: name, creator: nil, currentUser: ana), .rejected(.unknownCreator))
        // A copy under another member's name.
        XCTAssertEqual(PartnerAuthorship.verdict(day, recordName: PartnerRecords.Name.day(eve, day: day.day), creator: ben, currentUser: ana),
                       .rejected(.recordNameMismatch))
    }

    func testClaimsOfThePlaceholderOrNobodyAreRefused() {
        let forged = PartnerRecords.Day(user: "__defaultOwner__", day: "2026-12-21", modifiedAt: t0)
        XCTAssertEqual(PartnerAuthorship.verdict(forged, recordName: forged.recordName, creator: eve, currentUser: ana), .rejected(.invalidClaim))
        XCTAssertEqual(PartnerAuthorship.verdict(claimed: "", creator: eve, currentUser: ana), .rejected(.invalidClaim))
        let badDay = PartnerRecords.Day(user: ben, day: "2026-02-30", modifiedAt: t0)
        XCTAssertEqual(PartnerAuthorship.verdict(badDay, recordName: badDay.recordName, creator: ben, currentUser: ana), .rejected(.unreadable))
    }

    func testTheCircleRecordComesFromTheZonesOwner() {
        let (circle, _, _, challenge, _, cheer) = samples()   // Ana's circle
        XCTAssertEqual(PartnerAuthorship.verdict(circle, recordName: "circle", creator: ana, currentUser: ben, zoneOwner: ana), .accepted)
        // On Ana's device her zone's owner is the placeholder.
        XCTAssertEqual(PartnerAuthorship.verdict(circle, recordName: "circle", creator: "__defaultOwner__", currentUser: ana,
                                                 zoneOwner: "__defaultOwner__"), .accepted)
        var claimed = circle
        claimed.createdBy = ben
        XCTAssertEqual(PartnerAuthorship.verdict(claimed, recordName: "circle", creator: ben, currentUser: ana, zoneOwner: ana),
                       .rejected(.zoneOwnerMismatch))
        // Without the zone's owner a circle record can't be told from a member's replacement.
        XCTAssertEqual(PartnerAuthorship.verdict(claimed, recordName: "circle", creator: ben, currentUser: ana),
                       .rejected(.zoneOwnerMismatch))
        XCTAssertEqual(PartnerAuthorship.verdict(circle, recordName: "circle", creator: ana, currentUser: ben, zoneOwner: ""),
                       .rejected(.zoneOwnerMismatch))
        // Challenges and cheers: their creator and sender.
        XCTAssertEqual(PartnerAuthorship.verdict(challenge, recordName: challenge.recordName, creator: ana, currentUser: ben), .accepted)
        XCTAssertEqual(PartnerAuthorship.verdict(challenge, recordName: challenge.recordName, creator: ben, currentUser: ben),
                       .rejected(.creatorMismatch))
        XCTAssertEqual(PartnerAuthorship.verdict(cheer, recordName: cheer.recordName, creator: ana, currentUser: ben), .accepted)
        XCTAssertEqual(PartnerAuthorship.verdict(cheer, recordName: cheer.recordName, creator: ben, currentUser: ben), .rejected(.creatorMismatch))
    }

    // MARK: Assembling a circle

    func raw<P: PartnerPayload>(_ payload: P, name: String? = nil, creator: String?, modifier: String? = nil) throws -> PartnerRawRecord {
        PartnerRawRecord(recordType: P.recordType.rawValue, recordName: name ?? payload.recordName,
                         payload: try PartnerRecords.encode(payload), creator: creator, lastModifier: modifier)
    }

    func testAssembleKeepsOnlyAcceptedRecordsOfMembers() throws {
        let (circle, benMember, benDay, challenge, entry, cheer) = samples()
        let anaMember = PartnerRecords.Member(user: ana, displayName: "Ana", joinedAt: t0)
        let eveDay = PartnerRecords.Day(user: eve, day: "2026-12-21", modifiedAt: t0, sessions: 9)
        var forgedBen = benDay
        forgedBen.day = "2026-12-22"
        forgedBen.sessions = 7
        let records = [
            try raw(circle, creator: "__defaultOwner__"),
            try raw(anaMember, creator: "__defaultOwner__"),
            try raw(benMember, creator: ben),
            try raw(benDay, creator: ben, modifier: ben),
            try raw(forgedBen, creator: eve),            // Eve pretends to be Ben
            try raw(eveDay, creator: eve),               // Eve has no member record
            try raw(challenge, creator: "__defaultOwner__"),
            try raw(entry, creator: ben),
            try raw(cheer, creator: "__defaultOwner__"),
            PartnerRawRecord(recordType: "GDay", recordName: "day-\(ben)-2026-12-23", payload: Data("{".utf8), creator: ben),
            PartnerRawRecord(recordType: "cloudkit.share", recordName: "cloudkit.zoneshare", payload: Data(), creator: ana),
        ]
        let content = PartnerCircleContent.assemble(records, zoneName: circle.zoneName, zoneOwner: "__defaultOwner__", currentUser: ana,
                                                    today: "2026-12-21", now: at(300))
        XCTAssertEqual(content.circle, circle)
        XCTAssertEqual(Set(content.members.keys), [ana, ben])
        XCTAssertEqual(content.days, [benDay])
        XCTAssertEqual(content.challenges, [challenge])
        XCTAssertEqual(content.entries, [entry])
        XCTAssertEqual(content.cheers, [cheer])
        XCTAssertEqual(content.rejected[forgedBen.recordName], .creatorMismatch)
        XCTAssertEqual(content.rejected[eveDay.recordName], .notMember)
        XCTAssertEqual(content.rejected["day-\(ben)-2026-12-23"], .unreadable)
        XCTAssertNil(content.rejected["cloudkit.zoneshare"], "the share record isn't George's to judge")
        XCTAssertEqual(content.participants(in: challengeID), [ben])
        XCTAssertEqual(content.name(of: ana, me: ana), "You")
        XCTAssertEqual(content.name(of: ben, me: ana), "Ben")
        XCTAssertEqual(content.name(of: eve, me: ana), "A partner")
    }

    func testAssembleFiltersNamesFromOtherDevices() throws {
        var circle = PartnerRecords.Circle(id: circleID, name: "Gym crew", createdBy: ana, createdAt: t0)
        circle.name = "Gym\ncrew"
        var anaMember = PartnerRecords.Member(user: ana, displayName: "Ana", joinedAt: t0)
        anaMember.displayName = "  Ana   Lee "
        var eveMember = PartnerRecords.Member(user: eve, displayName: "Eve", joinedAt: t0)
        eveMember.displayName = "Arschloch"
        let records = [try raw(circle, creator: ana), try raw(anaMember, creator: ana), try raw(eveMember, creator: eve)]
        let content = PartnerCircleContent.assemble(records, zoneName: circle.zoneName, zoneOwner: ana, currentUser: ben,
                                                    today: "2026-12-21", now: at(300))
        XCTAssertEqual(content.circle?.name, "Circle")
        XCTAssertEqual(content.members[ana]?.displayName, "Ana Lee", "trimmed and folded as the filter stores it")
        XCTAssertEqual(content.members[eve]?.displayName, "A partner", "kept as a member, but not with that name")
        XCTAssertEqual(content.name(of: eve, me: ben), "A partner")
        XCTAssertEqual(PartnerCopy.notice(for: .newRecords(user: ana, day: "2026-12-21", count: 2, highlight: nil), circle: circle,
                                          name: { content.name(of: $0, me: self.ben) }).title, "Circle")
    }

    func testAssembleRetiresOldChallengesAndTheirEntries() throws {
        let (circle, benMember, _, _, _, _) = samples()
        let anaMember = PartnerRecords.Member(user: ana, displayName: "Ana", joinedAt: t0)
        let old = PartnerRecords.Challenge(metric: .minutes, window: .week, startDay: "2026-08-03", createdBy: ana, createdAt: t0)
        let current = PartnerRecords.Challenge(metric: .sessions, window: .week, startDay: "2026-12-21", createdBy: ben, createdAt: t0)
        let oldEntry = PartnerRecords.Entry(challengeID: old.id, user: ben, joinedAt: t0)
        let entry = PartnerRecords.Entry(challengeID: current.id, user: ben, joinedAt: t0)
        // An entry of a challenge its creator already deleted, from long ago.
        let orphan = PartnerRecords.Entry(challengeID: UUID(), user: ben, joinedAt: t0.addingTimeInterval(-200 * 86_400))
        let records = [try raw(circle, creator: ana), try raw(anaMember, creator: ana), try raw(benMember, creator: ben),
                       try raw(old, creator: ana), try raw(current, creator: ben), try raw(oldEntry, creator: ben),
                       try raw(entry, creator: ben), try raw(orphan, creator: ben)]
        let content = PartnerCircleContent.assemble(records, zoneName: circle.zoneName, zoneOwner: ana, currentUser: ana,
                                                    today: "2026-12-21", now: at(300))
        XCTAssertEqual(content.challenges, [current])
        XCTAssertEqual(content.entries, [entry])
        XCTAssertEqual(content.expired, [old.recordName: ana, oldEntry.recordName: ben, orphan.recordName: ben])
        XCTAssertEqual(PartnerRetention.recordNamesToDelete(in: content, user: ben, isZoneOwner: false),
                       [oldEntry.recordName, orphan.recordName].sorted())
    }

    func testTheCircleNamesItsCalendar() {
        let circle = PartnerRecords.Circle(id: circleID, name: "Gym crew", createdBy: ana, createdAt: t0, firstWeekday: 1)
        let calendar = circle.calendar(timeZone: TimeZone(identifier: "Europe/Vienna")!)
        XCTAssertEqual(calendar.firstWeekday, 1)
        XCTAssertEqual(calendar.timeZone.identifier, "Europe/Vienna")
        // Monday 2026-12-21: the week started on Sunday the 20th.
        XCTAssertEqual(PartnerRecords.dayKey(for: calendar.weekStart(for: t0), calendar: calendar), "2026-12-20")
    }

    func testAssembleDropsRemovedMembersAndOldRecords() throws {
        let (circle, benMember, benDay, _, _, cheer) = samples()
        let anaMember = PartnerRecords.Member(user: ana, displayName: "Ana", joinedAt: t0)
        let records = [try raw(circle, creator: ana), try raw(anaMember, creator: ana), try raw(benMember, creator: ben),
                       try raw(benDay, creator: ben), try raw(cheer, creator: ana)]
        // Ben was removed from the share: his records go, and cheers to him too.
        let removed = PartnerCircleContent.assemble(records, zoneName: circle.zoneName, zoneOwner: ana, currentUser: ana,
                                                    participants: [ana], today: "2026-12-21", now: at(300))
        XCTAssertEqual(Set(removed.members.keys), [ana])
        XCTAssertTrue(removed.days.isEmpty)
        XCTAssertTrue(removed.cheers.isEmpty)
        XCTAssertEqual(removed.rejected[benMember.recordName], .notMember)
        // 12 weeks later Ben's day has expired, two weeks later the cheer.
        let later = PartnerCircleContent.assemble(records, zoneName: circle.zoneName, zoneOwner: ana, currentUser: ana,
                                                  today: "2027-03-15", now: at(15 * 86_400))
        XCTAssertTrue(later.days.isEmpty)
        XCTAssertTrue(later.cheers.isEmpty)
        XCTAssertEqual(later.members.count, 2)
        // … and they are listed for deleting: each author their own, the zone's owner everything.
        XCTAssertEqual(later.expired, [benDay.recordName: ben, cheer.recordName: ana])
        XCTAssertEqual(PartnerRetention.recordNamesToDelete(in: later, user: ana, isZoneOwner: false), [cheer.recordName])
        XCTAssertEqual(PartnerRetention.recordNamesToDelete(in: later, user: ben, isZoneOwner: false), [benDay.recordName])
        XCTAssertEqual(PartnerRetention.recordNamesToDelete(in: later, user: ana, isZoneOwner: true), [benDay.recordName, cheer.recordName].sorted())
        XCTAssertTrue(PartnerRetention.recordNames(authoredBy: ben, in: later).contains(benDay.recordName), "leaving takes expired ones too")
        let fresh = PartnerCircleContent.assemble(records, zoneName: circle.zoneName, zoneOwner: ana, currentUser: ana,
                                                  today: "2026-12-21", now: at(300))
        XCTAssertTrue(fresh.expired.isEmpty)
        // A circle record in someone else's zone is not this circle.
        let elsewhere = PartnerCircleContent.assemble(records, zoneName: PartnerRecords.Zone.name(for: UUID()), zoneOwner: ana,
                                                      currentUser: ana, today: "2026-12-21", now: at(300))
        XCTAssertNil(elsewhere.circle)
        XCTAssertEqual(elsewhere.rejected["circle"], .recordNameMismatch)
        // SwiftData's zone (or any other) is never read as a circle.
        XCTAssertEqual(PartnerCircleContent.assemble(records, zoneName: "com.apple.coredata.cloudkit.zone", zoneOwner: ana,
                                                     currentUser: ana, today: "2026-12-21", now: at(300)), PartnerCircleContent())
        // The share lists the owner with the placeholder on the owner's device.
        let placeholder = PartnerCircleContent.assemble(records, zoneName: circle.zoneName, zoneOwner: ana, currentUser: ana,
                                                        participants: ["__defaultOwner__", ben], today: "2026-12-21", now: at(300))
        XCTAssertEqual(Set(placeholder.members.keys), [ana, ben])
        // A cheer to oneself is not read.
        let selfCheer = PartnerRecords.Cheer(from: ana, to: ana, kind: .fire, sentAt: at(250))
        let withSelf = PartnerCircleContent.assemble(records + [try raw(selfCheer, creator: ana)], zoneName: circle.zoneName, zoneOwner: ana,
                                                     currentUser: ana, today: "2026-12-21", now: at(300))
        XCTAssertEqual(withSelf.cheers, [cheer])
    }
}
