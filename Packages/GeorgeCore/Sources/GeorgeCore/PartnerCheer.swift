import Foundation

// Cheers are presets only – no free text, so there is nothing to moderate. George may suggest one;
// the person always sends it themselves (George never messages anyone on its own).

public enum PartnerCheer {
    public enum Kind: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
        case highFive, fire, letsGo, nudge

        public var id: String { rawValue }

        /// SF Symbol.
        public var symbol: String {
            switch self {
            case .highFive: return "hand.raised.fill"
            case .fire: return "flame.fill"
            case .letsGo: return "bolt.fill"
            case .nudge: return "hand.tap.fill"
            }
        }

        /// The button: "High five", "Fire", "Let's go", "Nudge".
        public var title: String {
            switch self {
            case .highFive: return "High five"
            case .fire: return "Fire"
            case .letsGo: return "Let's go"
            case .nudge: return "Nudge"
            }
        }

        /// The notification and the circle's list: "High five from Alex".
        public func receivedText(from name: String) -> String {
            switch self {
            case .highFive: return "High five from \(name)"
            case .fire: return "\(name) says you're on fire"
            case .letsGo: return "\(name) says let's go"
            case .nudge: return "\(name) sent you a nudge"
            }
        }

        /// After sending: "You sent Sam a high five".
        public func sentText(to name: String) -> String {
            switch self {
            case .highFive: return "You sent \(name) a high five"
            case .fire: return "You sent \(name) some fire"
            case .letsGo: return "You told \(name) let's go"
            case .nudge: return "You nudged \(name)"
            }
        }
    }

    /// Cheers from one member to another a day, so nobody gets flooded.
    public static let perDayToOne = 3
    /// Of those, nudges.
    public static let nudgesPerDayToOne = 1

    /// Whether `from` may send `kind` to `to` today: never to themselves, at most `perDayToOne` a day
    /// (`nudgesPerDayToOne` nudges), counted on the sender's calendar.
    public static func canSend(_ kind: Kind, from: String, to: String, sent: [PartnerRecords.Cheer], now: Date, calendar: Calendar) -> Bool {
        guard from != to, PartnerRecords.Name.isUser(from), PartnerRecords.Name.isUser(to) else { return false }
        let today = PartnerRecords.dayKey(for: now, calendar: calendar)
        let todays = sent.filter { $0.from == from && $0.to == to && PartnerRecords.dayKey(for: $0.sentAt, calendar: calendar) == today }
        guard todays.count < perDayToOne else { return false }
        if kind == .nudge { return todays.filter { $0.kind == .nudge }.count < nudgesPerDayToOne }
        return true
    }

    /// The cheer George offers for a partner, from their day records (any order) as seen on the
    /// viewer's day `today`: fire for a new record today or yesterday, a high five for a workout,
    /// "let's go" when their week has no day to spare, a nudge after 4 or more days without a workout
    /// while the goal is still open. Nothing for a break week, a met goal or a goal out of reach.
    /// Only the goal of the running week counts – last week's "met" says nothing about this one.
    public static func suggestion(for days: [PartnerRecords.Day], today: String) -> Kind? {
        guard let yesterday = BinisoftExchange.day(today, adding: -1) else { return nil }
        let recent = days.filter { $0.day == today || $0.day == yesterday }.sorted { $0.day > $1.day }
        if recent.contains(where: { ($0.records ?? 0) > 0 }) { return .fire }
        if recent.contains(where: { $0.workoutDay == true || ($0.sessions ?? 0) > 0 }) { return .highFive }
        let latestGoal = days.filter { $0.day <= today && $0.goal != nil }.max { $0.day < $1.day }?.goal
        let thisWeeksGoal = latestGoal.flatMap { goal -> PartnerGoal? in
            guard let since = PartnerRecords.days(from: goal.weekStart, to: today), (0..<7).contains(since) else { return nil }
            return goal
        }
        switch thisWeeksGoal?.state {
        case .tight?: return .letsGo
        case .met?, .onBreak?, .outOfReach?, .notReached?: return nil
        case .onTrack?, nil: break
        }
        let lastWorkout = days.filter { $0.day <= today && ($0.workoutDay == true || ($0.sessions ?? 0) > 0) }.map(\.day).max()
        guard let lastWorkout, let since = PartnerRecords.days(from: lastWorkout, to: today) else { return nil }
        return since >= 4 ? .nudge : nil
    }
}

/// How long partner records live. Each member deletes their own expired records; the circle's owner
/// may delete any in their zone. Readers ignore expired ones either way.
public enum PartnerRetention {
    /// Day records: 12 weeks (today and the 83 days before).
    public static let dayWeeks = 12
    public static let dayKeepDays = dayWeeks * 7
    /// Cheers: 14 days after they were sent.
    public static let cheerKeepDays = 14
    /// Challenges and their entries: 12 weeks after the last day.
    public static let challengeKeepDays = 84
    /// Shared workouts: 12 weeks after they were sent, like day records. Workout details (`GSession`)
    /// follow their day, as day records do.
    public static let workoutKeepDays = dayKeepDays

    /// The oldest day record kept on `today` ("2026-12-24" → "2026-10-02").
    public static func oldestKeptDay(today: String) -> String? {
        BinisoftExchange.day(today, adding: -(dayKeepDays - 1))
    }

    public static func keepsDay(_ day: String, today: String) -> Bool {
        guard BinisoftExchange.isDay(day), let oldest = oldestKeptDay(today: today) else { return false }
        return day >= oldest
    }

    public static func expiredDays(_ days: [PartnerRecords.Day], today: String) -> [PartnerRecords.Day] {
        days.filter { !keepsDay($0.day, today: today) }
    }

    /// Day record names ("day-<user>-<day>") past the 12 weeks; other names are never returned.
    public static func expiredDayRecordNames(_ names: [String], today: String) -> [String] {
        names.filter { name in
            guard case .day(_, let day)? = PartnerRecords.Name.parse(name) else { return false }
            return !keepsDay(day, today: today)
        }.sorted()
    }

    public static func isExpired(_ cheer: PartnerRecords.Cheer, now: Date) -> Bool {
        now.timeIntervalSince(cheer.sentAt) > Double(cheerKeepDays) * 86_400
    }

    public static func expiredCheers(_ cheers: [PartnerRecords.Cheer], now: Date) -> [PartnerRecords.Cheer] {
        cheers.filter { isExpired($0, now: now) }
    }

    public static func isExpired(_ workout: PartnerRecords.SharedWorkout, now: Date) -> Bool {
        now.timeIntervalSince(workout.createdAt) > Double(workoutKeepDays) * 86_400
    }

    public static func isExpired(_ challenge: PartnerRecords.Challenge, today: String) -> Bool {
        guard let since = PartnerRecords.days(from: challenge.endDay, to: today) else { return true }
        return since > challengeKeepDays
    }

    /// An entry whose challenge is gone (its creator already deleted it) once it joined this long ago:
    /// the longest window plus the challenge's 12 weeks, plus a week to start in.
    public static let orphanEntryKeepDays = PartnerChallenge.Window.fourWeeks.days + challengeKeepDays + 7

    /// Whether `entry` belongs to no challenge in `challenges` and is old enough to be past any.
    public static func isOrphaned(_ entry: PartnerRecords.Entry, challenges: [PartnerRecords.Challenge], now: Date) -> Bool {
        !challenges.contains { $0.id == entry.challengeID }
            && now.timeIntervalSince(entry.joinedAt) > Double(orphanEntryKeepDays) * 86_400
    }

    /// What `user` deletes now of an assembled circle (`PartnerCircleContent.expired`): their own
    /// expired records – everyone's when `isZoneOwner`.
    public static func recordNamesToDelete(in content: PartnerCircleContent, user: String, isZoneOwner: Bool) -> [String] {
        content.expired.filter { isZoneOwner || $0.value == user }.map(\.key).sorted()
    }

    /// What `user` deletes now: their own expired days, cheers they sent that expired, their own
    /// expired challenges with every entry of them, and their entries of challenges that are gone –
    /// everyone's expired records when `isZoneOwner`. Pass every decoded record: an assembled
    /// circle's lists leave the expired ones out (use `recordNamesToDelete(in:…)` for those).
    public static func recordNamesToDelete(days: [PartnerRecords.Day], cheers: [PartnerRecords.Cheer],
                                           challenges: [PartnerRecords.Challenge], entries: [PartnerRecords.Entry],
                                           user: String, isZoneOwner: Bool, today: String, now: Date,
                                           sessions: [PartnerRecords.Session] = [],
                                           workouts: [PartnerRecords.SharedWorkout] = []) -> [String] {
        func mine(_ author: String) -> Bool { isZoneOwner || author == user }
        var names = Set<String>()
        for day in expiredDays(days, today: today) where mine(day.user) { names.insert(day.recordName) }
        for session in sessions where !keepsDay(session.day, today: today) && mine(session.user) { names.insert(session.recordName) }
        for workout in workouts where isExpired(workout, now: now) && mine(workout.from) { names.insert(workout.recordName) }
        for cheer in expiredCheers(cheers, now: now) where mine(cheer.from) { names.insert(cheer.recordName) }
        let gone = Set(challenges.filter { isExpired($0, today: today) }.map(\.id))
        for challenge in challenges where gone.contains(challenge.id) && mine(challenge.createdBy) { names.insert(challenge.recordName) }
        for entry in entries where mine(entry.user)
            && (gone.contains(entry.challengeID) || isOrphaned(entry, challenges: challenges, now: now)) {
            names.insert(entry.recordName)
        }
        return names.sorted()
    }

    /// Every record `user` wrote in a circle – what leaving, "Delete partner data" or the owner's
    /// "Remove from circle" deletes. Their member, days and entries are found by name too, so a record
    /// that wasn't read (rejected, expired) goes as well.
    public static func recordNames(authoredBy user: String, in content: PartnerCircleContent, allNames: [String] = []) -> [String] {
        var names = Set(allNames.filter { PartnerRecords.Name.belongs($0, to: user) == true })
        names.formUnion(content.expired.filter { $0.value == user }.map(\.key))
        if let member = content.members[user] { names.insert(member.recordName) }
        names.formUnion(content.days.filter { $0.user == user }.map(\.recordName))
        names.formUnion(content.challenges.filter { $0.createdBy == user }.map(\.recordName))
        names.formUnion(content.entries.filter { $0.user == user }.map(\.recordName))
        names.formUnion(content.cheers.filter { $0.from == user }.map(\.recordName))
        names.formUnion(content.sessions.filter { $0.user == user }.map(\.recordName))
        names.formUnion(content.workouts.filter { $0.from == user }.map(\.recordName))
        if let circle = content.circle, circle.createdBy == user { names.insert(circle.recordName) }
        return names.sorted()
    }
}
