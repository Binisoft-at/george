import Foundation

// Read-write participants of a zone-wide share can change any record in it (CloudKit has no
// per-record permissions). So George reads a record only if CloudKit says the member it speaks for
// created it – and, when known, also changed it last. A forged or overwritten record is ignored.

public enum PartnerAuthorship {
    /// `CKCurrentUserDefaultName`: how CloudKit names the current user in record and zone ids on
    /// their own device (the owner's records in their own zones, for example).
    public static let currentUserPlaceholder = "__defaultOwner__"

    /// Why a record is not read.
    public enum Rejection: String, Hashable, Sendable {
        /// CloudKit gave no creator.
        case unknownCreator
        /// The payload names no usable user (empty, or CloudKit's placeholder).
        case invalidClaim
        /// Someone other than the member it speaks for created it.
        case creatorMismatch
        /// Someone other than that member changed it last.
        case modifierMismatch
        /// The record's name doesn't match its payload (a copy under another name).
        case recordNameMismatch
        /// A circle record not written by the zone's owner.
        case zoneOwnerMismatch
        /// The payload is not of a known form (`PartnerRecords.decode` failed) or a challenge is invalid.
        case unreadable
        /// The author isn't a member of the circle (no accepted `GMember`, or no longer in the share).
        case notMember
    }

    public enum Verdict: Hashable, Sendable {
        case accepted
        case rejected(Rejection)

        public var isAccepted: Bool { self == .accepted }
    }

    /// A user record name as this device's CloudKit reports it, with the placeholder for "me"
    /// replaced by `currentUser`. Nil for nil or empty.
    public static func normalize(_ name: String?, currentUser: String) -> String? {
        guard let name, !name.isEmpty else { return nil }
        return name == currentUserPlaceholder ? currentUser : name
    }

    /// A record claiming member `claimed` is accepted only if `creator` (`creatorUserRecordID`) is
    /// that member and – when known – `lastModifier` (`lastModifiedUserRecordID`) too.
    public static func verdict(claimed: String, creator: String?, lastModifier: String? = nil, currentUser: String) -> Verdict {
        guard PartnerRecords.Name.isUser(claimed) else { return .rejected(.invalidClaim) }
        guard let creator = normalize(creator, currentUser: currentUser) else { return .rejected(.unknownCreator) }
        guard creator == claimed else { return .rejected(.creatorMismatch) }
        if let modifier = normalize(lastModifier, currentUser: currentUser), modifier != claimed {
            return .rejected(.modifierMismatch)
        }
        return .accepted
    }

    /// The full check of one payload: its name, its author, and for the circle record the zone's
    /// owner (`CKRecordZone.ID.ownerName`) – without it the circle record isn't read, since any member
    /// could delete the owner's and write their own. Challenges must also be valid.
    public static func verdict<P: PartnerPayload>(_ payload: P, recordName: String, creator: String?, lastModifier: String? = nil,
                                                  currentUser: String, zoneOwner: String? = nil) -> Verdict {
        guard payload.recordName == recordName else { return .rejected(.recordNameMismatch) }
        if let day = payload as? PartnerRecords.Day, !BinisoftExchange.isDay(day.day) { return .rejected(.unreadable) }
        if let challenge = payload as? PartnerRecords.Challenge, !challenge.isValid { return .rejected(.unreadable) }
        if let session = payload as? PartnerRecords.Session, !BinisoftExchange.isDay(session.day) { return .rejected(.unreadable) }
        if let workout = payload as? PartnerRecords.SharedWorkout, !workout.isValid { return .rejected(.unreadable) }
        let result = verdict(claimed: payload.author, creator: creator, lastModifier: lastModifier, currentUser: currentUser)
        guard result.isAccepted else { return result }
        if P.recordType == .circle, normalize(zoneOwner, currentUser: currentUser) != payload.author {
            return .rejected(.zoneOwnerMismatch)
        }
        return .accepted
    }
}

/// A record as it came from CloudKit, without CloudKit types: what the app copies out of a `CKRecord`.
public struct PartnerRawRecord: Hashable, Sendable {
    /// `recordType` ("GDay" …).
    public var recordType: String
    /// `recordID.recordName`
    public var recordName: String
    /// The `payload` field.
    public var payload: Data
    /// `creatorUserRecordID?.recordName` and `lastModifiedUserRecordID?.recordName`.
    public var creator: String?
    public var lastModifier: String?

    public init(recordType: String, recordName: String, payload: Data, creator: String?, lastModifier: String? = nil) {
        self.recordType = recordType
        self.recordName = recordName
        self.payload = payload
        self.creator = creator
        self.lastModifier = lastModifier
    }
}

/// One circle as George shows it: only accepted records, only of members, without expired ones.
/// Names come through `PartnerNames` again (a changed or older app may have written anything): a
/// member's name that doesn't pass shows as "A partner", a circle's as "Circle".
public struct PartnerCircleContent: Hashable, Sendable {
    public var circle: PartnerRecords.Circle?
    /// By user record name.
    public var members: [String: PartnerRecords.Member]
    public var days: [PartnerRecords.Day]
    public var challenges: [PartnerRecords.Challenge]
    public var entries: [PartnerRecords.Entry]
    public var cheers: [PartnerRecords.Cheer]
    /// Each member's finished workouts with their details, oldest first.
    public var sessions: [PartnerRecords.Session]
    /// Workouts members sent (to everyone or to one partner), oldest first.
    public var workouts: [PartnerRecords.SharedWorkout]
    /// Record names that were not read, and why (for the App Log, never shown).
    public var rejected: [String: PartnerAuthorship.Rejection]
    /// Accepted records past their time (`PartnerRetention`), left out above: record name → author.
    /// Each member deletes their own, the zone's owner all (`PartnerRetention.recordNamesToDelete(in:…)`).
    public var expired: [String: String]

    public init(circle: PartnerRecords.Circle? = nil, members: [String: PartnerRecords.Member] = [:], days: [PartnerRecords.Day] = [],
                challenges: [PartnerRecords.Challenge] = [], entries: [PartnerRecords.Entry] = [], cheers: [PartnerRecords.Cheer] = [],
                sessions: [PartnerRecords.Session] = [], workouts: [PartnerRecords.SharedWorkout] = [],
                rejected: [String: PartnerAuthorship.Rejection] = [:], expired: [String: String] = [:]) {
        self.circle = circle
        self.members = members
        self.days = days
        self.challenges = challenges
        self.entries = entries
        self.cheers = cheers
        self.sessions = sessions
        self.workouts = workouts
        self.rejected = rejected
        self.expired = expired
    }

    /// Reads a zone's records. `zoneName` must be a circle zone (else nothing is read) and the circle
    /// record's id must match it;
    /// `zoneOwner` is the zone's owner as CloudKit names it; `participants`, when given, are the users
    /// still in the share (`CKShare.participants`) – records of anyone else are dropped. Days older than
    /// `PartnerRetention.dayKeepDays` (workout details too), cheers older than
    /// `PartnerRetention.cheerKeepDays`, shared workouts older than `PartnerRetention.workoutKeepDays`,
    /// challenges 12 weeks past their end with their entries, and orphaned entries are left out and go
    /// to `expired`. Workout titles and exercise names are filtered again (`PartnerNames`).
    public static func assemble(_ records: [PartnerRawRecord], zoneName: String, zoneOwner: String?, currentUser: String,
                                participants: Set<String>? = nil, today: String, now: Date) -> PartnerCircleContent {
        var content = PartnerCircleContent()
        // Only circle zones are George's (never SwiftData's own zone).
        guard let zoneCircle = PartnerRecords.Zone.circleID(fromZoneName: zoneName) else { return content }
        var days: [PartnerRecords.Day] = []
        var challenges: [PartnerRecords.Challenge] = []
        var entries: [PartnerRecords.Entry] = []
        var cheers: [PartnerRecords.Cheer] = []
        var sessions: [PartnerRecords.Session] = []
        var workouts: [PartnerRecords.SharedWorkout] = []

        func read<P: PartnerPayload>(_ type: P.Type, _ record: PartnerRawRecord) -> P? {
            guard let payload = try? PartnerRecords.decode(type, from: record.payload) else {
                content.rejected[record.recordName] = .unreadable
                return nil
            }
            let verdict = PartnerAuthorship.verdict(payload, recordName: record.recordName, creator: record.creator,
                                                    lastModifier: record.lastModifier, currentUser: currentUser, zoneOwner: zoneOwner)
            if case .rejected(let why) = verdict {
                content.rejected[record.recordName] = why
                return nil
            }
            return payload
        }

        for record in records.sorted(by: { $0.recordName < $1.recordName }) {
            guard let type = PartnerRecords.RecordType(rawValue: record.recordType) else { continue }
            switch type {
            case .circle:
                guard var circle = read(PartnerRecords.Circle.self, record) else { continue }
                guard circle.id == zoneCircle else {
                    content.rejected[record.recordName] = .recordNameMismatch
                    continue
                }
                circle.name = PartnerNames.shown(circle.name, fallback: PartnerNames.circleFallback)
                content.circle = circle
            case .member:
                guard var member = read(PartnerRecords.Member.self, record) else { continue }
                member.displayName = PartnerNames.shown(member.displayName, fallback: PartnerNames.memberFallback)
                content.members[member.user] = member
            case .day:
                if let day = read(PartnerRecords.Day.self, record) { days.append(PartnerSummary.shown(day)) }
            case .challenge:
                if let challenge = read(PartnerRecords.Challenge.self, record) { challenges.append(challenge) }
            case .entry:
                if let entry = read(PartnerRecords.Entry.self, record) { entries.append(entry) }
            case .cheer:
                if let cheer = read(PartnerRecords.Cheer.self, record) { cheers.append(cheer) }
            case .session:
                if let session = read(PartnerRecords.Session.self, record) { sessions.append(PartnerSummary.shown(session)) }
            case .workout:
                if let workout = read(PartnerRecords.SharedWorkout.self, record) { workouts.append(workout) }
            }
        }

        // Past their time: left out, and listed for deleting (by their authors, or the zone's owner) –
        // whoever wrote them, members or not.
        let endedIDs = Set(challenges.filter { PartnerRetention.isExpired($0, today: today) }.map(\.id))
        for day in days where !PartnerRetention.keepsDay(day.day, today: today) { content.expired[day.recordName] = day.user }
        for cheer in cheers where PartnerRetention.isExpired(cheer, now: now) { content.expired[cheer.recordName] = cheer.from }
        for challenge in challenges where endedIDs.contains(challenge.id) { content.expired[challenge.recordName] = challenge.createdBy }
        for entry in entries where endedIDs.contains(entry.challengeID) || PartnerRetention.isOrphaned(entry, challenges: challenges, now: now) {
            content.expired[entry.recordName] = entry.user
        }
        for session in sessions where !PartnerRetention.keepsDay(session.day, today: today) { content.expired[session.recordName] = session.user }
        for workout in workouts where PartnerRetention.isExpired(workout, now: now) { content.expired[workout.recordName] = workout.from }

        // Members still in the share; everything else must come from one of them.
        if let participants {
            let named = Set(participants.compactMap { PartnerAuthorship.normalize($0, currentUser: currentUser) })
            let allowed = named.union([currentUser]).union(content.circle.map { [$0.createdBy] } ?? [])
            for (user, member) in content.members where !allowed.contains(user) {
                content.members[user] = nil
                content.rejected[member.recordName] = .notMember
            }
        }
        var notMembers: [String] = []
        func isMember(_ user: String, _ name: String) -> Bool {
            if content.members[user] != nil { return true }
            notMembers.append(name)
            return false
        }
        let live = { (name: String) in content.expired[name] == nil }
        let keptDays = days.filter { live($0.recordName) && isMember($0.user, $0.recordName) }
        let keptChallenges = challenges.filter { live($0.recordName) && isMember($0.createdBy, $0.recordName) }
        let keptEntries = entries.filter { live($0.recordName) && isMember($0.user, $0.recordName) }
        let keptCheers = cheers.filter { live($0.recordName) && isMember($0.from, $0.recordName) && content.members[$0.to] != nil && $0.from != $0.to }
        let keptSessions = sessions.filter { live($0.recordName) && isMember($0.user, $0.recordName) }
        let keptWorkouts = workouts.filter { workout in
            live(workout.recordName) && isMember(workout.from, workout.recordName) && (workout.to.map { content.members[$0] != nil } ?? true)
        }
        for name in notMembers { content.rejected[name] = .notMember }
        content.days = keptDays.sorted { ($0.day, $0.user) < ($1.day, $1.user) }
        content.challenges = keptChallenges.sorted { ($0.startDay, $0.id.uuidString) < ($1.startDay, $1.id.uuidString) }
        content.entries = keptEntries.sorted { ($0.challengeID.uuidString, $0.user) < ($1.challengeID.uuidString, $1.user) }
        content.cheers = keptCheers.sorted { ($0.sentAt, $0.id.uuidString) < ($1.sentAt, $1.id.uuidString) }
        content.sessions = keptSessions.sorted { ($0.startedAt, $0.workoutID.uuidString) < ($1.startedAt, $1.workoutID.uuidString) }
        content.workouts = keptWorkouts.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
        return content
    }

    /// The display name of `user` ("You" for `me`); "A partner" for someone without a member record.
    public func name(of user: String, me: String) -> String {
        if user == me { return "You" }
        return members[user]?.displayName ?? PartnerNames.memberFallback
    }

    /// `user`'s finished workouts, newest first.
    public func sessions(of user: String) -> [PartnerRecords.Session] {
        sessions.filter { $0.user == user }.sorted { $0.startedAt > $1.startedAt }
    }

    /// The workouts `user` was sent (to everyone or to them), newest first – never their own.
    public func workouts(for user: String) -> [PartnerRecords.SharedWorkout] {
        workouts.filter { $0.isFor(user) }.sorted { $0.createdAt > $1.createdAt }
    }

    /// Users who said "I'm in" to `challenge`, members only.
    public func participants(in challenge: UUID) -> [String] {
        entries.filter { $0.challengeID == challenge && $0.isIn && members[$0.user] != nil }.map(\.user).sorted()
    }
}
