import Foundation

// The profile partners see (Settings → Profile & Partners): a display name, an avatar and what is
// shared. It syncs across the person's own devices in `SettingsExtras` – no schema change – and is
// copied into each circle's `GMember`. No photos, so no pictures to moderate.

/// A buddy figure or a symbol from a fixed list, on a colour tile. Stored as raw strings; a value an
/// older app doesn't know reads as the default.
public struct ProfileAvatar: Codable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Hashable, Sendable {
        /// George's figure (`GeorgeBuddy`), never recoloured – the colour is the tile behind it.
        case buddy
        /// An SF Symbol from `symbols`.
        case symbol
    }

    public var kind: Kind
    /// A buddy variant (`buddyVariants`) or a symbol name (`symbols`).
    public var name: String
    /// A colour token (`colors`) the app maps to its palette.
    public var color: String

    public static let buddyVariants = ["classic"]
    public static let symbols = [
        "figure.strengthtraining.traditional", "dumbbell.fill", "figure.run", "figure.outdoor.cycle", "figure.pool.swim",
        "figure.yoga", "figure.hiking", "figure.boxing", "bolt.fill", "flame.fill", "star.fill", "mountain.2.fill",
        "leaf.fill", "trophy.fill",
    ]
    public static let colors = ["ember", "gold", "green", "teal", "blue", "violet", "rose", "slate"]

    /// George on the ember tile.
    public static let `default` = ProfileAvatar(kind: .buddy, name: "classic", color: "ember")

    /// Unknown names and colours fall back to the kind's first name and to "ember".
    public init(kind: Kind, name: String, color: String) {
        self.kind = kind
        let names = kind == .buddy ? Self.buddyVariants : Self.symbols
        self.name = names.contains(name) ? name : names[0]
        self.color = Self.colors.contains(color) ? color : Self.colors[0]
    }

    public static func buddy(_ variant: String = "classic", color: String = "ember") -> ProfileAvatar {
        ProfileAvatar(kind: .buddy, name: variant, color: color)
    }

    public static func symbol(_ name: String, color: String = "ember") -> ProfileAvatar {
        ProfileAvatar(kind: .symbol, name: name, color: color)
    }

    enum CodingKeys: String, CodingKey { case kind, name, color }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let kind = Kind(rawValue: (try? c.decode(String.self, forKey: .kind)) ?? "") else {
            self = .default
            return
        }
        self.init(kind: kind, name: (try? c.decode(String.self, forKey: .name)) ?? "",
                  color: (try? c.decode(String.self, forKey: .color)) ?? "")
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind.rawValue, forKey: .kind)
        try c.encode(name, forKey: .name)
        try c.encode(color, forKey: .color)
    }

    /// As stored in `SettingsExtras` (a JSON object).
    var extrasValue: SettingsExtras.Value {
        .object(["kind": .string(kind.rawValue), "name": .string(name), "color": .string(color)])
    }

    init?(extrasValue: SettingsExtras.Value?) {
        guard case .object(let object)? = extrasValue, case .string(let kindRaw)? = object["kind"],
              let kind = Kind(rawValue: kindRaw) else { return nil }
        var name = ""
        var color = ""
        if case .string(let value)? = object["name"] { name = value }
        if case .string(let value)? = object["color"] { color = value }
        self.init(kind: kind, name: name, color: color)
    }
}

public extension SettingsExtras.Key {
    /// Settings → Profile & Partners: the name partners see (`PartnerNames.check`).
    static let profileDisplayName = "profile.displayName"
    /// The avatar (`ProfileAvatar`, a JSON object).
    static let profileAvatar = "profile.avatar"
    /// What you share (`PartnerSharing`), one key per choice so a newer app's choices survive a save.
    static let partnerShareWorkoutDays = "partners.share.workoutDays"
    static let partnerShareMinutes = "partners.share.minutes"
    static let partnerShareSessions = "partners.share.sessions"
    static let partnerShareHardSets = "partners.share.hardSets"
    static let partnerShareGoalStatus = "partners.share.goalStatus"
    static let partnerShareRecords = "partners.share.records"
    static let partnerShareVolume = "partners.share.volume"
    static let partnerShareFitnessScore = "partners.share.fitnessScore"
    static let partnerShareWorkoutDetails = "partners.share.workoutDetails"
}

public extension SettingsExtras {
    /// The key of each sharing choice.
    static func key(for choice: PartnerSharing.Choice) -> String {
        switch choice {
        case .workoutDays: return Key.partnerShareWorkoutDays
        case .minutes: return Key.partnerShareMinutes
        case .sessions: return Key.partnerShareSessions
        case .hardSets: return Key.partnerShareHardSets
        case .goalStatus: return Key.partnerShareGoalStatus
        case .records: return Key.partnerShareRecords
        case .volume: return Key.partnerShareVolume
        case .fitnessScore: return Key.partnerShareFitnessScore
        case .workoutDetails: return Key.partnerShareWorkoutDetails
        }
    }

    /// The name partners see; nil when none is set or the stored one no longer passes the filter.
    /// Setting runs `PartnerNames.check`: nil or a blank name removes the name; a name the filter
    /// rejects is not stored and the old one stays (as with `setProfileDisplayName`, which says why).
    var profileDisplayName: String? {
        get { string(Key.profileDisplayName).flatMap { PartnerNames.check($0).name } }
        set {
            guard let raw = newValue, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                remove(Key.profileDisplayName)
                return
            }
            if let name = PartnerNames.check(raw).name { self.set(name, for: Key.profileDisplayName) }
        }
    }

    /// Stores the name when the filter takes it and says why when it doesn't (the old name stays).
    @discardableResult
    mutating func setProfileDisplayName(_ raw: String) -> PartnerNames.Result {
        let result = PartnerNames.check(raw)
        if let name = result.name { self.set(name, for: Key.profileDisplayName) }
        return result
    }

    /// The avatar; George on the ember tile until one is picked.
    var profileAvatar: ProfileAvatar {
        get { ProfileAvatar(extrasValue: self[Key.profileAvatar]) ?? .default }
        set { self[Key.profileAvatar] = newValue.extrasValue }
    }

    /// What you share; `PartnerSharing.defaults` for every choice never set.
    var partnerSharing: PartnerSharing {
        get {
            var sharing = PartnerSharing.defaults
            for choice in PartnerSharing.Choice.allCases {
                if let value = bool(Self.key(for: choice)) { sharing[choice] = value }
            }
            return sharing
        }
        set {
            for choice in PartnerSharing.Choice.allCases { self.set(newValue[choice], for: Self.key(for: choice)) }
        }
    }

    /// A name is set – partners need one before inviting or joining.
    var hasPartnerProfile: Bool { profileDisplayName != nil }

    /// The extras with name, avatar and sharing choices removed ("Delete partner data"); every other
    /// key stays.
    func removingPartnerProfile() -> SettingsExtras {
        var copy = self
        copy.remove(Key.profileDisplayName)
        copy.remove(Key.profileAvatar)
        for choice in PartnerSharing.Choice.allCases { copy.remove(Self.key(for: choice)) }
        return copy
    }

    /// The member record for a circle from the profile; nil without a display name.
    func partnerMember(user: String, joinedAt: Date, weeklyGoal: Int?, modifiedAt: Date) -> PartnerRecords.Member? {
        guard let name = profileDisplayName else { return nil }
        return PartnerRecords.Member(user: user, displayName: name, avatar: profileAvatar, joinedAt: joinedAt,
                                     sharing: partnerSharing, weeklyGoal: weeklyGoal, modifiedAt: modifiedAt)
    }
}
