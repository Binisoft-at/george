import XCTest
@testable import GeorgeCore

/// The profile in `SettingsExtras` (Settings → Profile & Partners): display name, avatar and the
/// sharing choices, stored without touching other keys.
final class PartnerProfileTests: XCTestCase {
    func testNothingSetGivesTheDefaults() {
        let extras = SettingsExtras()
        XCTAssertNil(extras.profileDisplayName)
        XCTAssertFalse(extras.hasPartnerProfile)
        XCTAssertEqual(extras.profileAvatar, .default)
        XCTAssertEqual(extras.profileAvatar, ProfileAvatar(kind: .buddy, name: "classic", color: "ember"))
        XCTAssertEqual(extras.partnerSharing, .defaults)
        XCTAssertNil(extras.partnerMember(user: "_me", joinedAt: Date(), weeklyGoal: 3, modifiedAt: Date()), "partners need a name")
    }

    func testTheDisplayNameGoesThroughTheFilter() throws {
        var extras = SettingsExtras()
        XCTAssertEqual(extras.setProfileDisplayName("  Sam  "), .ok("Sam"))
        XCTAssertEqual(extras.profileDisplayName, "Sam")
        XCTAssertEqual(extras.string(SettingsExtras.Key.profileDisplayName), "Sam")
        XCTAssertTrue(extras.hasPartnerProfile)
        // A rejected name says why and keeps the old one.
        XCTAssertEqual(extras.setProfileDisplayName("Sam\nSmith").problem, .lineBreaks)
        XCTAssertEqual(extras.setProfileDisplayName(String(repeating: "x", count: 31)).problem, .tooLong)
        XCTAssertEqual(extras.profileDisplayName, "Sam")
        // The property setter stores only what the filter takes.
        extras.profileDisplayName = " Alex "
        XCTAssertEqual(extras.profileDisplayName, "Alex")
        extras.profileDisplayName = "Arschloch"
        XCTAssertEqual(extras.profileDisplayName, "Alex", "a rejected name never wipes the old one")
        extras.profileDisplayName = "Sam\nSmith"
        XCTAssertEqual(extras.profileDisplayName, "Alex")
        extras.profileDisplayName = "Kim"
        extras.profileDisplayName = "   "
        XCTAssertNil(extras.string(SettingsExtras.Key.profileDisplayName), "a blank name removes it")
        extras.profileDisplayName = "Kim"
        extras.profileDisplayName = nil
        XCTAssertNil(extras.string(SettingsExtras.Key.profileDisplayName))
        // A name stored by another device that the filter now rejects reads as none.
        extras.set("bad\nname", for: SettingsExtras.Key.profileDisplayName)
        XCTAssertNil(extras.profileDisplayName)
    }

    func testTheAvatarRoundTripsAndUnknownValuesFallBack() throws {
        var extras = SettingsExtras()
        extras.profileAvatar = .symbol("figure.run", color: "teal")
        let back = SettingsExtras(data: try XCTUnwrap(extras.encoded()))
        XCTAssertEqual(back.profileAvatar, .symbol("figure.run", color: "teal"))
        XCTAssertEqual(back[SettingsExtras.Key.profileAvatar], .object(["kind": .string("symbol"), "name": .string("figure.run"),
                                                                        "color": .string("teal")]))
        XCTAssertEqual(ProfileAvatar.symbol("not.a.listed.symbol").name, ProfileAvatar.symbols[0])
        XCTAssertEqual(ProfileAvatar.buddy("unknown", color: "neon"), .default)
        XCTAssertEqual(ProfileAvatar(kind: .symbol, name: "flame.fill", color: "rose").color, "rose")
        extras[SettingsExtras.Key.profileAvatar] = .object(["kind": .string("photo"), "name": .string("me.jpg")])
        XCTAssertEqual(extras.profileAvatar, .default, "no photos; an unknown kind reads as the default")
        extras[SettingsExtras.Key.profileAvatar] = .string("garbage")
        XCTAssertEqual(extras.profileAvatar, .default)
        XCTAssertTrue(ProfileAvatar.symbols.allSatisfy { !$0.isEmpty && !$0.contains(" ") })
        XCTAssertEqual(Set(ProfileAvatar.colors).count, ProfileAvatar.colors.count)
        let json = String(decoding: try JSONEncoder().encode(ProfileAvatar.default), as: UTF8.self)
        XCTAssertTrue(json.contains(#""kind":"buddy""#))
    }

    func testSharingChoicesUseOneKeyEach() throws {
        var extras = SettingsExtras()
        extras.set(true, for: "partners.share.later")   // a newer app's choice
        var sharing = PartnerSharing.defaults
        sharing.minutes = false
        sharing.volume = false
        extras.partnerSharing = sharing
        XCTAssertEqual(extras.bool(SettingsExtras.Key.partnerShareMinutes), false)
        XCTAssertEqual(extras.bool(SettingsExtras.Key.partnerShareVolume), false)
        XCTAssertEqual(extras.bool(SettingsExtras.Key.partnerShareWorkoutDetails), true)
        XCTAssertEqual(extras.bool("partners.share.later"), true, "unknown keys survive")
        let back = SettingsExtras(data: try XCTUnwrap(extras.encoded()))
        XCTAssertEqual(back.partnerSharing, sharing)
        // A single stored choice; the rest stay at their defaults.
        var one = SettingsExtras()
        one.set(false, for: SettingsExtras.Key.partnerShareFitnessScore)
        XCTAssertFalse(one.partnerSharing.fitnessScore)
        XCTAssertTrue(one.partnerSharing.workoutDays)
        XCTAssertTrue(one.partnerSharing.volume)
        XCTAssertTrue(one.partnerSharing.workoutDetails)
        XCTAssertEqual(Set(PartnerSharing.Choice.allCases.map(SettingsExtras.key(for:))).count, 9)
        XCTAssertTrue(PartnerSharing.Choice.allCases.allSatisfy { SettingsExtras.key(for: $0).hasPrefix("partners.share.") })
    }

    func testDeletingPartnerDataKeepsEverythingElse() {
        var extras = SettingsExtras()
        extras.set(false, for: SettingsExtras.Key.thaliaDeliver)
        extras.smartTrainerEnabled = true
        extras.setProfileDisplayName("Sam")
        extras.profileAvatar = .symbol("bolt.fill")
        extras.partnerSharing = PartnerSharing(volume: false)
        let cleared = extras.removingPartnerProfile()
        XCTAssertNil(cleared.profileDisplayName)
        XCTAssertNil(cleared[SettingsExtras.Key.profileAvatar])
        XCTAssertNil(cleared.bool(SettingsExtras.Key.partnerShareVolume))
        XCTAssertEqual(cleared.partnerSharing, .defaults)
        XCTAssertEqual(cleared.bool(SettingsExtras.Key.thaliaDeliver), false)
        XCTAssertTrue(cleared.smartTrainerEnabled)
        XCTAssertEqual(extras.profileDisplayName, "Sam", "a copy – the original is unchanged")
    }

    func testTheMemberRecordComesFromTheProfile() throws {
        var extras = SettingsExtras()
        extras.setProfileDisplayName("Sam")
        extras.profileAvatar = .symbol("dumbbell.fill", color: "blue")
        extras.partnerSharing = PartnerSharing(goalStatus: false)
        let joined = Date(timeIntervalSince1970: 1_797_847_200)
        let member = try XCTUnwrap(extras.partnerMember(user: "_me", joinedAt: joined, weeklyGoal: 4, modifiedAt: joined.addingTimeInterval(5)))
        XCTAssertEqual(member.displayName, "Sam")
        XCTAssertEqual(member.avatar, .symbol("dumbbell.fill", color: "blue"))
        XCTAssertFalse(member.sharing.goalStatus)
        XCTAssertNil(member.weeklyGoal, "the goal isn't shared")
        XCTAssertEqual(member.recordName, "member-_me")
        XCTAssertEqual(member.modifiedAt, joined.addingTimeInterval(5))
    }

    func testOldSharingJSONReadsWithDefaults() throws {
        let decoded = try JSONDecoder().decode(PartnerSharing.self, from: Data(#"{"workoutDays":false}"#.utf8))
        XCTAssertFalse(decoded.workoutDays)
        XCTAssertTrue(decoded.minutes)
        XCTAssertTrue(decoded.fitnessScore, "missing choices read as on")
        XCTAssertTrue(decoded.workoutDetails)
        XCTAssertEqual(try JSONDecoder().decode(PartnerSharing.self, from: Data("{}".utf8)), .defaults)
        // A 2.0 beta's choices without workout details: the details are on.
        let older = try JSONDecoder().decode(PartnerSharing.self, from: Data(#"{"volume":false,"fitnessScore":false}"#.utf8))
        XCTAssertFalse(older.volume)
        XCTAssertFalse(older.fitnessScore)
        XCTAssertTrue(older.workoutDetails)
    }
}
