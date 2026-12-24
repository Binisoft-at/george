import Foundation

// The six payloads of a circle. Each member writes only their own records (`author`); enum-like
// values are stored as raw strings, so a value a newer app adds never makes a record unreadable.

public extension PartnerRecords {
    /// `GCircle` "circle": the circle itself, written by its creator (the zone's owner).
    struct Circle: PartnerPayload {
        public static let recordType = RecordType.circle
        public var schemaVersion: Int
        public var modifiedAt: Date
        /// The circle's id – also its zone's ("circle-<UUID>").
        public var id: UUID
        /// A preset or a name that passed `PartnerNames.check`.
        public var name: String
        public var createdBy: String
        public var createdAt: Date
        /// The week the circle's recap and challenges think in: 1 Sunday … 7 Saturday (Monday = 2).
        public var firstWeekday: Int

        public init(id: UUID, name: String, createdBy: String, createdAt: Date, firstWeekday: Int = 2,
                    modifiedAt: Date? = nil, schemaVersion: Int = PartnerRecords.schemaVersion) {
            self.schemaVersion = schemaVersion
            self.modifiedAt = modifiedAt ?? createdAt
            self.id = id
            self.name = name
            self.createdBy = createdBy
            self.createdAt = createdAt
            self.firstWeekday = (1...7).contains(firstWeekday) ? firstWeekday : 2
        }

        public var recordName: String { Name.circle }
        public var author: String { createdBy }
        public var zoneName: String { Zone.name(for: id) }

        /// The viewer's calendar with the circle's week (the recap's week, `PartnerRecap.lastWeek`).
        public func calendar(timeZone: TimeZone = .current) -> Calendar {
            .training(firstWeekday: firstWeekday, timeZone: timeZone)
        }
    }

    /// `GMember` "member-<user>": how a member shows in the circle and what they share.
    struct Member: PartnerPayload {
        public static let recordType = RecordType.member
        public var schemaVersion: Int
        public var modifiedAt: Date
        public var user: String
        /// From the profile (`SettingsExtras.profileDisplayName`), filtered by `PartnerNames`.
        public var displayName: String
        public var avatar: ProfileAvatar
        public var joinedAt: Date
        public var sharing: PartnerSharing
        /// Days a week (George's weekly goal); nil when the goal status isn't shared.
        public var weeklyGoal: Int?

        public init(user: String, displayName: String, avatar: ProfileAvatar = .default, joinedAt: Date,
                    sharing: PartnerSharing = .defaults, weeklyGoal: Int? = nil, modifiedAt: Date? = nil,
                    schemaVersion: Int = PartnerRecords.schemaVersion) {
            self.schemaVersion = schemaVersion
            self.modifiedAt = modifiedAt ?? joinedAt
            self.user = user
            self.displayName = displayName
            self.avatar = avatar
            self.joinedAt = joinedAt
            self.sharing = sharing
            self.weeklyGoal = sharing.goalStatus ? weeklyGoal.map { max(0, min(7, $0)) } : nil
        }

        public var recordName: String { Name.member(user) }
        public var author: String { user }
    }

    /// `GDay` "day-<user>-<yyyy-mm-dd>": one day of a member's training, built only from George's own
    /// workouts (`PartnerSummary`). A field is nil when the member doesn't share it.
    struct Day: PartnerPayload {
        public static let recordType = RecordType.day
        public var schemaVersion: Int
        public var modifiedAt: Date
        public var user: String
        /// The day on the member's own calendar ("2026-12-21").
        public var day: String
        /// The day counts as a workout day by George's streak rules (`PartnerSharing.workoutDays`).
        public var workoutDay: Bool?
        /// Finished George workouts (`sessions`).
        public var sessions: Int?
        /// Active minutes of those workouts and the cardio minutes within them (`minutes`).
        public var minutes: Int?
        public var cardioMinutes: Int?
        /// Done working sets of strength work (`hardSets`).
        public var hardSets: Int?
        /// Working volume in kg (`volume`, off unless turned on).
        public var volumeKg: Double?
        /// New personal records that day, one per exercise, and up to three of them (`records`).
        public var records: Int?
        public var highlights: [PartnerHighlight]?
        /// The weekly goal as of that day (`goalStatus`).
        public var goal: PartnerGoal?
        /// The George-only fitness score (strength and consistency from George's own records), 0–100
        /// (`fitnessScore`, off unless turned on). Never the full score, which uses Apple Health.
        public var fitnessScore: Int?

        public init(user: String, day: String, modifiedAt: Date, workoutDay: Bool? = nil, sessions: Int? = nil,
                    minutes: Int? = nil, cardioMinutes: Int? = nil, hardSets: Int? = nil, volumeKg: Double? = nil,
                    records: Int? = nil, highlights: [PartnerHighlight]? = nil, goal: PartnerGoal? = nil,
                    fitnessScore: Int? = nil, schemaVersion: Int = PartnerRecords.schemaVersion) {
            self.schemaVersion = schemaVersion
            self.modifiedAt = modifiedAt
            self.user = user
            self.day = day
            self.workoutDay = workoutDay
            self.sessions = sessions
            self.minutes = minutes
            self.cardioMinutes = cardioMinutes
            self.hardSets = hardSets
            self.volumeKg = volumeKg
            self.records = records
            self.highlights = highlights
            self.goal = goal
            self.fitnessScore = fitnessScore
        }

        public var recordName: String { Name.day(user, day: day) }
        public var author: String { user }
    }

    /// `GChallenge` "challenge-<UUID>": any member may start one; only its creator changes it.
    struct Challenge: PartnerPayload {
        public static let recordType = RecordType.challenge
        public var schemaVersion: Int
        public var modifiedAt: Date
        public var id: UUID
        /// `PartnerChallenge.Metric` raw value ("workoutDays" …).
        public var metricRaw: String
        /// `PartnerChallenge.Window` raw value ("7d", "4w").
        public var windowRaw: String
        /// First and last day, on each member's own calendar.
        public var startDay: String
        public var endDay: String
        /// The preset title as the creator's app stored it ("Most workout days · 7 days"). It is text
        /// from someone else's device, so it is never shown as it is – see `title`.
        public var storedTitle: String
        public var createdBy: String
        public var createdAt: Date

        enum CodingKeys: String, CodingKey {
            case schemaVersion, modifiedAt, id, startDay, endDay, createdBy, createdAt
            case metricRaw = "metric", windowRaw = "window", storedTitle = "title"
        }

        public init(id: UUID = UUID(), metric: PartnerChallenge.Metric, window: PartnerChallenge.Window, startDay: String,
                    createdBy: String, createdAt: Date, modifiedAt: Date? = nil, schemaVersion: Int = PartnerRecords.schemaVersion) {
            self.schemaVersion = schemaVersion
            self.modifiedAt = modifiedAt ?? createdAt
            self.id = id
            metricRaw = metric.rawValue
            windowRaw = window.rawValue
            self.startDay = startDay
            endDay = BinisoftExchange.day(startDay, adding: window.days - 1) ?? startDay
            storedTitle = PartnerChallenge.title(metric: metric, window: window)
            self.createdBy = createdBy
            self.createdAt = createdAt
        }

        public var metric: PartnerChallenge.Metric? { PartnerChallenge.Metric(rawValue: metricRaw) }
        public var window: PartnerChallenge.Window? { PartnerChallenge.Window(rawValue: windowRaw) }

        /// The title to show: made from the metric and window ("Most workout days · 7 days"), so a
        /// changed record can't put its own words in front of the circle. For a metric a newer app
        /// added, the stored title when it passes the name filter (one line, 60 characters), else
        /// "Challenge". (`PartnerAuthorship` doesn't read such challenges in the first place.)
        public var title: String {
            if let metric, let window { return PartnerChallenge.title(metric: metric, window: window) }
            return PartnerNames.check(storedTitle, maxLength: 60).name ?? "Challenge"
        }
        /// Known metric and window, real days, and the window's length from start to end.
        public var isValid: Bool {
            guard metric != nil, let window, let length = PartnerRecords.days(from: startDay, to: endDay) else { return false }
            return length == window.days - 1
        }

        public var recordName: String { Name.challenge(id) }
        public var author: String { createdBy }
    }

    /// `GEntry` "entry-<challenge>-<user>": "I'm in". Scores come from the member's `GDay`s, so nobody
    /// can claim more than their own data.
    struct Entry: PartnerPayload {
        public static let recordType = RecordType.entry
        public var schemaVersion: Int
        public var modifiedAt: Date
        public var challengeID: UUID
        public var user: String
        /// False after "I'm out" (the record stays, so the choice syncs to the member's other devices).
        public var isIn: Bool
        public var joinedAt: Date

        public init(challengeID: UUID, user: String, isIn: Bool = true, joinedAt: Date, modifiedAt: Date? = nil,
                    schemaVersion: Int = PartnerRecords.schemaVersion) {
            self.schemaVersion = schemaVersion
            self.modifiedAt = modifiedAt ?? joinedAt
            self.challengeID = challengeID
            self.user = user
            self.isIn = isIn
            self.joinedAt = joinedAt
        }

        public var recordName: String { Name.entry(challenge: challengeID, user: user) }
        public var author: String { user }
    }

    /// `GCheer` "cheer-<UUID>": a preset cheer from one member to another. No free text. Deleted after
    /// `PartnerRetention.cheerKeepDays`.
    struct Cheer: PartnerPayload {
        public static let recordType = RecordType.cheer
        public var schemaVersion: Int
        public var modifiedAt: Date
        public var id: UUID
        public var from: String
        public var to: String
        /// `PartnerCheer.Kind` raw value ("highFive" …).
        public var kindRaw: String
        public var sentAt: Date
        /// The recipient's day it answers ("2026-12-21"), if any.
        public var day: String?

        enum CodingKeys: String, CodingKey {
            case schemaVersion, modifiedAt, id, from, to, sentAt, day
            case kindRaw = "kind"
        }

        public init(id: UUID = UUID(), from: String, to: String, kind: PartnerCheer.Kind, sentAt: Date, day: String? = nil,
                    modifiedAt: Date? = nil, schemaVersion: Int = PartnerRecords.schemaVersion) {
            self.schemaVersion = schemaVersion
            self.modifiedAt = modifiedAt ?? sentAt
            self.id = id
            self.from = from
            self.to = to
            kindRaw = kind.rawValue
            self.sentAt = sentAt
            self.day = day
        }

        /// Nil for a kind a newer app added – not shown.
        public var kind: PartnerCheer.Kind? { PartnerCheer.Kind(rawValue: kindRaw) }

        public var recordName: String { Name.cheer(id) }
        public var author: String { from }
    }
}
