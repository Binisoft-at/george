import Foundation

// The data of a multi-week plan as it is stored: a template's week versions and alternatives
// (`WorkoutContent.plan`), the choice a session was made with (`PlanSelection`) and where a session
// came from (`WorkoutContent.origin`). Plain values, read leniently; resolving a template for a week
// lives in `PlanResolution.swift`.

/// The kind of a program week. An unknown value (a newer George) reads as `.normal`.
public enum WeekKind: String, Codable, CaseIterable, Sendable {
    case normal, deload, test

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = WeekKind(rawValue: raw) ?? .normal
    }

    public var displayName: String {
        switch self {
        case .normal: return "Normal"
        case .deload: return "Deload"
        case .test: return "Test"
        }
    }
}

/// A program week that is not a plain normal week: its kind and an optional label ("Test week").
public struct PlanWeek: Codable, Hashable, Sendable {
    public var week: Int
    public var kind: WeekKind
    public var label: String?

    public init(week: Int, kind: WeekKind = .normal, label: String? = nil) {
        self.week = week
        self.kind = kind
        self.label = label
    }

    enum CodingKeys: String, CodingKey { case week, kind, label }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        week = (try? c.decodeIfPresent(Int.self, forKey: .week)) ?? 0
        kind = (try? c.decodeIfPresent(WeekKind.self, forKey: .kind)) ?? .normal
        label = try? c.decodeIfPresent(String.self, forKey: .label)
    }
}

/// How a session was made from a plan template: the week whose prescription is used and the
/// one-off changes chosen before Start.
public struct PlanSelection: Codable, Hashable, Sendable {
    /// The week whose prescription is used; nil = the base blocks.
    public var stage: Int?
    /// Chosen alternatives (`PlanVariant.alternative` ids), in the order they apply.
    public var alternatives: [String]
    /// "Tempo as Zone 2": tempo phases run as zone 2.
    public var easyTempo: Bool
    /// Parts left out ("cardio only" skips strength).
    public var skipParts: [WorkoutPart]
    /// Why – free text, display only.
    public var reason: String?

    public init(stage: Int? = nil, alternatives: [String] = [], easyTempo: Bool = false, skipParts: [WorkoutPart] = [],
                reason: String? = nil) {
        self.stage = stage
        self.alternatives = alternatives
        self.easyTempo = easyTempo
        self.skipParts = skipParts
        self.reason = reason
    }

    enum CodingKeys: String, CodingKey { case stage, alternatives, easyTempo, skipParts, reason }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stage = try? c.decodeIfPresent(Int.self, forKey: .stage)
        alternatives = (try? c.decodeIfPresent([String].self, forKey: .alternatives)) ?? []
        easyTempo = (try? c.decodeIfPresent(Bool.self, forKey: .easyTempo)) ?? false
        skipParts = ((try? c.decodeIfPresent([String].self, forKey: .skipParts)) ?? []).compactMap(WorkoutPart.init(rawValue:))
        reason = try? c.decodeIfPresent(String.self, forKey: .reason)
    }
}

/// One version of some of a template's blocks: a week version (`alternative == nil`) replaces its
/// slots in the weeks it covers; a variant of an alternative ("short", "easy") replaces them when
/// that alternative is chosen.
public struct PlanVariant: Codable, Hashable, Sendable, Identifiable {
    /// Derived from the data, unique in the template and stable across re-imports: "w1", "w3-6",
    /// "w1/3" for week versions; "short" or "short@w1" for alternatives.
    public var id: String
    /// Nil for a week version, else the alternative's id.
    public var alternative: String?
    /// Week version: an optional title ("Interval benchmark"); alternative: its title.
    public var title: String?
    /// Shown before Start.
    public var note: String?
    /// The weeks covered, sorted. Empty only for an alternative offered in every week.
    public var weeks: [Int]
    /// The (part, role) groups it replaces.
    public var slots: [BlockSlot]
    /// The replacement blocks; each block's slot is one of `slots`.
    public var blocks: [WorkoutBlock]

    public init(id: String, alternative: String? = nil, title: String? = nil, note: String? = nil, weeks: [Int] = [],
                slots: [BlockSlot] = [], blocks: [WorkoutBlock] = []) {
        self.id = id
        self.alternative = alternative
        self.title = title
        self.note = note
        self.weeks = weeks
        self.slots = slots
        self.blocks = blocks
    }

    enum CodingKeys: String, CodingKey { case id, alternative, title, note, weeks, slots, blocks }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        alternative = try? c.decodeIfPresent(String.self, forKey: .alternative)
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        note = try? c.decodeIfPresent(String.self, forKey: .note)
        weeks = (try? c.decodeIfPresent([Int].self, forKey: .weeks)) ?? []
        slots = try c.decodeIfPresent([BlockSlot].self, forKey: .slots) ?? []
        // Blocks are read like the content's own: a shape this build can't read makes the whole
        // workout unreadable (and kept as it is) instead of losing a version on the next save.
        blocks = try c.decodeIfPresent([WorkoutBlock].self, forKey: .blocks) ?? []
    }
}

/// A template's week versions and alternatives (JSON "plan" of a template's content). Sessions never
/// carry it.
public struct TemplatePlan: Codable, Hashable, Sendable {
    public var variants: [PlanVariant]

    public init(variants: [PlanVariant] = []) {
        self.variants = variants
    }

    enum CodingKeys: String, CodingKey { case variants }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        variants = try c.decodeIfPresent([PlanVariant].self, forKey: .variants) ?? []
    }
}

/// Where a session made from a plan template came from (JSON "origin" of a session's content): the
/// planned prescription of its calendar week (Soll), the choice it was made with, and the week's
/// facts at the time – kept apart from the session's own blocks (chosen variant + what was done).
public struct SessionOrigin: Codable, Hashable, Sendable {
    /// The calendar week the session was planned for (moving it doesn't change this).
    public var programWeek: Int?
    /// The plan's week count then, so "Week 9 of 12" reads the same after a re-import.
    public var weekCount: Int?
    /// Kind and label of the stage week at creation.
    public var weekKind: WeekKind?
    public var weekLabel: String?
    /// Titles/notes of the week versions used ("Interval benchmark").
    public var versionNote: String?
    public var selection: PlanSelection
    public var alternativeTitles: [String]
    /// Soll: the calendar week's full prescription (targets only, zone guides applied); the stage's
    /// when there is no calendar week.
    public var planned: [WorkoutBlock]
    /// The first planned day, set the first time the session is moved.
    public var originalDate: Date?
    /// The planned session was edited by hand before Start.
    public var userEdited: Bool?
    /// The parts whose prescription that edit changed; [] when it changed loads or notes only, nil
    /// for a workout without parts whose prescription changed (`recordingHandEdit`).
    public var editedParts: [WorkoutPart]?
    /// The stage differs from the calendar week (a repeat is not an adaptation).
    public var isRepeat: Bool
    /// A repeat, an alternative, tempo as zone 2, a skipped part or a hand edit.
    public var isAdjusted: Bool

    /// `isRepeat` and `isAdjusted` follow from the other values unless given.
    public init(programWeek: Int? = nil, weekCount: Int? = nil, weekKind: WeekKind? = nil, weekLabel: String? = nil,
                versionNote: String? = nil, selection: PlanSelection = PlanSelection(), alternativeTitles: [String] = [],
                planned: [WorkoutBlock] = [], originalDate: Date? = nil, userEdited: Bool? = nil,
                editedParts: [WorkoutPart]? = nil, isRepeat: Bool? = nil, isAdjusted: Bool? = nil) {
        self.programWeek = programWeek
        self.weekCount = weekCount
        self.weekKind = weekKind
        self.weekLabel = weekLabel
        self.versionNote = versionNote
        self.selection = selection
        self.alternativeTitles = alternativeTitles
        self.planned = planned
        self.originalDate = originalDate
        self.userEdited = userEdited
        self.editedParts = editedParts
        self.isRepeat = false
        self.isAdjusted = false
        updateFlags()
        if let isRepeat { self.isRepeat = isRepeat }
        if let isAdjusted { self.isAdjusted = isAdjusted }
    }

    /// Sets `isRepeat` and `isAdjusted` from the selection, the calendar week and the hand edits – call
    /// it after changing any of them. An edit of loads only (`changedByHand` false) isn't an adjustment.
    public mutating func updateFlags() {
        if let stage = selection.stage, let programWeek {
            isRepeat = stage != programWeek
        } else {
            isRepeat = false
        }
        isAdjusted = isRepeat || !selection.alternatives.isEmpty || selection.easyTempo || !selection.skipParts.isEmpty
            || changedByHand
    }

    enum CodingKeys: String, CodingKey {
        case programWeek, weekCount, weekKind, weekLabel, versionNote, selection, alternativeTitles, planned
        case originalDate, userEdited, editedParts, isRepeat, isAdjusted
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        programWeek = try? c.decodeIfPresent(Int.self, forKey: .programWeek)
        weekCount = try? c.decodeIfPresent(Int.self, forKey: .weekCount)
        weekKind = try? c.decodeIfPresent(WeekKind.self, forKey: .weekKind)
        weekLabel = try? c.decodeIfPresent(String.self, forKey: .weekLabel)
        versionNote = try? c.decodeIfPresent(String.self, forKey: .versionNote)
        selection = (try? c.decodeIfPresent(PlanSelection.self, forKey: .selection)) ?? PlanSelection()
        alternativeTitles = (try? c.decodeIfPresent([String].self, forKey: .alternativeTitles)) ?? []
        // The planned blocks are history: a shape this build can't read keeps the workout as it is.
        planned = try c.decodeIfPresent([WorkoutBlock].self, forKey: .planned) ?? []
        originalDate = try? c.decodeIfPresent(Date.self, forKey: .originalDate)
        userEdited = try? c.decodeIfPresent(Bool.self, forKey: .userEdited)
        editedParts = (try? c.decodeIfPresent([String].self, forKey: .editedParts))?.compactMap(WorkoutPart.init(rawValue:))
        isRepeat = false
        isAdjusted = false
        updateFlags()
        if let stored = try? c.decodeIfPresent(Bool.self, forKey: .isRepeat) { isRepeat = stored }
        if let stored = try? c.decodeIfPresent(Bool.self, forKey: .isAdjusted) { isAdjusted = stored }
    }
}
