import Foundation

// Resolving a plan template for a week: the base blocks, the week versions that cover the week, the
// chosen alternatives, tempo as zone 2, the zone table and skipped parts – plus where a session came
// from (`SessionOrigin`), which week to suggest (`stageChoice`) and editing one version of a
// template with the unchanged editor. Pure functions over `WorkoutContent`; content without a plan
// resolves to a plain session copy, exactly as before.

/// An alternative offered in a week ("Short version", "Easy aerobic instead of intervals"): one
/// entry per alternative id, even when its blocks differ by week.
public struct PlanAlternative: Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// The (part, role) groups it replaces in that week.
    public var slots: [BlockSlot]
    public var note: String?

    public init(id: String, title: String, slots: [BlockSlot], note: String? = nil) {
        self.id = id
        self.title = title
        self.slots = slots
        self.note = note
    }
}

/// Which version of a plan template the editor works on.
public enum VersionKey: Hashable, Sendable {
    /// The base blocks: every week without its own version (and what an older George shows).
    case base
    /// What week n runs: its week versions, the base for the rest.
    case week(Int)
    /// An alternative as it runs in a week (nil: an alternative offered in every week).
    case alternative(id: String, week: Int?)
}

/// One entry of the version picker.
public struct VersionRef: Hashable, Sendable {
    public var key: VersionKey
    /// "Base", "Weeks 9–11", "Short version · week 1".
    public var title: String
    /// What an edit of this version changes: "Strength: weeks 9–11 · Cardio: week 9 only".
    public var scope: String

    public init(key: VersionKey, title: String, scope: String) {
        self.key = key
        self.title = title
        self.scope = scope
    }
}

/// The item fields "Apply to all weeks" copies into every version.
public struct ItemFields: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// Name and exercise identity (exercise id, kind, muscles, picture).
    public static let name = ItemFields(rawValue: 1 << 0)
    public static let notes = ItemFields(rawValue: 1 << 1)
    public static let rest = ItemFields(rawValue: 1 << 2)
    public static let equipment = ItemFields(rawValue: 1 << 3)
    public static let tempo = ItemFields(rawValue: 1 << 4)
    public static let perSide = ItemFields(rawValue: 1 << 5)
    /// The sets' band level or load text (`targetLoad`).
    public static let bandLoad = ItemFields(rawValue: 1 << 6)
    public static let all: ItemFields = [.name, .notes, .rest, .equipment, .tempo, .perSide, .bandLoad]
}

/// The week a template should run when started now (`WorkoutContent.stageChoice`).
public struct StageChoice: Hashable, Sendable {
    /// The default: the stage set, nothing else.
    public var selection: PlanSelection
    public var position: ProgramPosition?
    public var calendarWeek: Int?
    /// The stage of this template's latest performed plan session.
    public var lastStage: Int?
    /// The last performed stage is more than a week behind the calendar.
    public var isBehind: Bool
    /// Behind, or in the review days or after the plan: ask before starting.
    public var needsChoice: Bool
    /// "W9", "W7 · Deload", "W6 · calendar W8", "Review"; nil without a plan.
    public var label: String?

    public init(selection: PlanSelection, position: ProgramPosition? = nil, calendarWeek: Int? = nil, lastStage: Int? = nil,
                isBehind: Bool = false, needsChoice: Bool = false, label: String? = nil) {
        self.selection = selection
        self.position = position
        self.calendarWeek = calendarWeek
        self.lastStage = lastStage
        self.isBehind = isBehind
        self.needsChoice = needsChoice
        self.label = label
    }
}

/// One week of a template on the Plan screen.
public struct WeekOverviewRow: Hashable, Sendable, Identifiable {
    public var id: Int { week }
    public var week: Int
    public var kind: WeekKind
    public var label: String?
    public var dates: DateInterval?
    /// Titles and notes of the week versions used ("Interval benchmark").
    public var versionTitles: [String]
    public var versionNotes: [String]
    /// "8 exercises · 16 sets · RIR 3–4"; nil without strength work.
    public var strengthLine: String?
    /// "8 warm-up · 4 × 4 hard, 3 recovery between · 5 cool-down · 38 min"; nil without phases.
    public var cardioSummary: String?
    public var cardioSeconds: Int
    /// The whole workout of that week (`estimatedSeconds(forWeek:)`).
    public var seconds: Int

    public init(week: Int, kind: WeekKind = .normal, label: String? = nil, dates: DateInterval? = nil, versionTitles: [String] = [],
                versionNotes: [String] = [], strengthLine: String? = nil, cardioSummary: String? = nil, cardioSeconds: Int = 0,
                seconds: Int = 0) {
        self.week = week
        self.kind = kind
        self.label = label
        self.dates = dates
        self.versionTitles = versionTitles
        self.versionNotes = versionNotes
        self.strengthLine = strengthLine
        self.cardioSummary = cardioSummary
        self.cardioSeconds = cardioSeconds
        self.seconds = seconds
    }
}

extension PlanVariant {
    /// The alternative's id; nil for a week version (an empty id counts as none).
    var alternativeID: String? {
        guard let alternative, !alternative.isEmpty else { return nil }
        return alternative
    }
}

// MARK: - Slots

extension WorkoutContent {
    /// Whether the template is split into parts – its base or any of its versions.
    var planUsesParts: Bool {
        hasParts || (plan?.variants.contains { variant in
            variant.blocks.contains { $0.part != nil } || variant.slots.contains { $0.part != nil }
        } ?? false)
    }

    /// The slot a block fills. In a template with parts, a block left without one counts as strength
    /// (as `part(ofBlock:)` does).
    static func slot(of block: WorkoutBlock, parts: Bool) -> BlockSlot {
        BlockSlot(part: parts ? (block.part ?? .strength) : block.part, role: block.role ?? .main)
    }

    static func normalized(_ slot: BlockSlot, parts: Bool) -> BlockSlot {
        BlockSlot(part: parts ? (slot.part ?? .strength) : slot.part, role: slot.role)
    }

    /// The slots a variant replaces: its own list, plus any its blocks fill that the list leaves out.
    static func slots(of variant: PlanVariant, parts: Bool) -> [BlockSlot] {
        var result: [BlockSlot] = []
        for slot in variant.slots.map({ normalized($0, parts: parts) }) + variant.blocks.map({ self.slot(of: $0, parts: parts) })
            where !result.contains(slot) {
            result.append(slot)
        }
        return result
    }

    /// Strength, then cardio, then blocks without a part.
    static func partRank(_ part: WorkoutPart?) -> Int {
        switch part {
        case .strength?: return 0
        case .cardio?: return 1
        case nil: return 2
        }
    }

    static func roleRank(_ role: BlockRole) -> Int {
        switch role {
        case .warmUp: return 0
        case .main: return 1
        case .coolDown: return 2
        }
    }

    /// `blocks` with the blocks of `slot` replaced by `replacement`, keeping the order: the
    /// replacement goes where the first removed block was. A slot that had no blocks goes into its
    /// part by role (before a later role of the same part, else after the part's last block), else
    /// before the first block of a later part, else at the end.
    static func replacing(_ slot: BlockSlot, with replacement: [WorkoutBlock], in blocks: [WorkoutBlock],
                          parts: Bool) -> [WorkoutBlock] {
        let slots = blocks.map { self.slot(of: $0, parts: parts) }
        var result = blocks
        if let first = slots.firstIndex(of: slot) {
            for index in slots.indices.reversed() where slots[index] == slot { result.remove(at: index) }
            result.insert(contentsOf: replacement, at: first)
            return result
        }
        guard !replacement.isEmpty else { return result }
        let samePart = slots.indices.filter { slots[$0].part == slot.part }
        let index: Int
        if let last = samePart.last {
            index = samePart.first { roleRank(slots[$0].role) > roleRank(slot.role) } ?? last + 1
        } else {
            index = slots.firstIndex { partRank($0.part) > partRank(slot.part) } ?? blocks.count
        }
        result.insert(contentsOf: replacement, at: index)
        return result
    }

    /// The slots replaced for a stage and alternatives, in the order they apply, with the index of
    /// the variant that supplies each: the week versions covering `stage` (resolution step 2), then
    /// for each chosen alternative its variant covering the stage, else its every-week variant (step
    /// 3). A later entry for the same slot wins.
    func replacements(stage: Int?, alternatives: [String]) -> [(slot: BlockSlot, variant: Int)] {
        guard let plan else { return [] }
        let parts = planUsesParts
        var result: [(slot: BlockSlot, variant: Int)] = []
        if let stage {
            var replaced = Set<BlockSlot>()
            for (index, variant) in plan.variants.enumerated() where variant.alternativeID == nil && variant.weeks.contains(stage) {
                for slot in Self.slots(of: variant, parts: parts) where !replaced.contains(slot) {
                    replaced.insert(slot)
                    result.append((slot, index))
                }
            }
        }
        var chosen: [String] = []
        for id in alternatives where !chosen.contains(id) { chosen.append(id) }
        for id in chosen {
            let mine = plan.variants.indices.filter { plan.variants[$0].alternativeID == id }
            let slotsByVariant = Dictionary(uniqueKeysWithValues: mine.map { ($0, Self.slots(of: plan.variants[$0], parts: parts)) })
            var seen = Set<BlockSlot>()
            for index in mine {
                for slot in slotsByVariant[index] ?? [] where !seen.contains(slot) {
                    seen.insert(slot)
                    let fills: (Int) -> Bool = { slotsByVariant[$0]?.contains(slot) ?? false }
                    let covering = mine.first { j in fills(j) && stage.map { plan.variants[j].weeks.contains($0) } == true }
                        ?? mine.first { j in fills(j) && plan.variants[j].weeks.isEmpty }
                    if let covering { result.append((slot, covering)) }
                }
            }
        }
        return result
    }

    /// Resolution steps 1–3: the base blocks with the week versions for `stage` and the chosen
    /// alternatives in place. Ids are kept.
    func composedBlocks(stage: Int?, alternatives: [String]) -> [WorkoutBlock] {
        guard let plan else { return blocks }
        let parts = planUsesParts
        var result = blocks
        for replacement in replacements(stage: stage, alternatives: alternatives) {
            let variant = plan.variants[replacement.variant]
            let new = variant.blocks.filter { Self.slot(of: $0, parts: parts) == replacement.slot }
            result = Self.replacing(replacement.slot, with: new, in: result, parts: parts)
        }
        return result
    }

    /// The slots of the template – base and week versions – in workout order.
    func templateSlots(including extra: [BlockSlot] = []) -> [BlockSlot] {
        let parts = planUsesParts
        var result: [BlockSlot] = []
        var candidates = blocks.map { Self.slot(of: $0, parts: parts) }
        for variant in plan?.variants ?? [] where variant.alternativeID == nil {
            candidates += Self.slots(of: variant, parts: parts)
        }
        for slot in candidates + extra where !result.contains(slot) { result.append(slot) }
        return result.sorted { (Self.partRank($0.part), Self.roleRank($0.role)) < (Self.partRank($1.part), Self.roleRank($1.role)) }
    }

    /// The week version that supplies `slot` in `week`; nil when the base does.
    func weekVersion(for slot: BlockSlot, week: Int) -> Int? {
        replacements(stage: week, alternatives: []).first { $0.slot == slot }?.variant
    }
}

// MARK: - Queries and resolution

extension WorkoutContent {
    /// A template with week versions or alternatives. Always false on sessions.
    public var hasPlan: Bool { !(plan?.variants.isEmpty ?? true) }

    /// The weeks covered by any week version, sorted.
    public var stageWeeks: [Int] {
        let weeks = plan?.variants.filter { $0.alternativeID == nil }.flatMap(\.weeks) ?? []
        return Array(Set(weeks)).sorted()
    }

    /// The alternatives offered in `week` (nil: only those offered in every week), one entry per id,
    /// in plan order.
    public func alternatives(forWeek week: Int?) -> [PlanAlternative] {
        guard let plan else { return [] }
        let parts = planUsesParts
        return alternativeIDs().compactMap { id in
            let all = plan.variants.filter { $0.alternativeID == id }
            let covering = all.filter { variant in variant.weeks.isEmpty || week.map { variant.weeks.contains($0) } == true }
            guard !covering.isEmpty else { return nil }
            let title = (covering + all).lazy.compactMap { Self.nonEmpty($0.title) }.first ?? id
            let note = covering.lazy.compactMap { Self.nonEmpty($0.note) }.first
            var slots: [BlockSlot] = []
            for variant in covering {
                for slot in Self.slots(of: variant, parts: parts) where !slots.contains(slot) { slots.append(slot) }
            }
            return PlanAlternative(id: id, title: title, slots: slots, note: note)
        }
    }

    /// What `week` prescribes (resolution steps 1–2), ids kept: for display and comparison.
    public func prescription(forWeek week: Int?) -> [WorkoutBlock] {
        composedBlocks(stage: week, alternatives: [])
    }

    /// `estimatedSeconds()` of what `week` prescribes.
    public func estimatedSeconds(forWeek week: Int?) -> Int {
        prescription(forWeek: week).reduce(0) { $0 + $1.estimatedSeconds }
    }

    /// The session content for a selection (stage, alternatives, tempo as zone 2, skipped parts):
    /// 1. the base blocks; 2. each slot a week version covers for the stage takes its blocks; 3. each
    /// chosen alternative's variant for the stage (or for every week) replaces its slots; 4. tempo as
    /// zone 2 turns tempo phases into zone 2 phases of the same length (their own guide goes, so the
    /// table's zone 2 guide applies); 5. a session copy (new ids, no actuals, no plan); 6. the zone
    /// table written into every phase; 7. every set of a skipped part is marked skipped; 8. `origin`
    /// with the plain prescription of the calendar week (`programWeek`, else the stage) as planned.
    /// Prefill is the caller's (after this, as for any new session).
    ///
    /// A template without a plan or parts, in a program without a plan (or one with only the import's
    /// keys, `ProgramPlan.shapesSessions`), with nothing chosen, gives exactly `sessionCopy()`: no
    /// origin, so a plain workout stays as it always was.
    public func resolved(_ selection: PlanSelection, programWeek: Int?, plan programPlan: ProgramPlan?) -> WorkoutContent {
        let stage = selection.stage
        let zones = programPlan?.zones ?? []
        var chosen = WorkoutContent(blocks: composedBlocks(stage: stage, alternatives: selection.alternatives))
        if selection.easyTempo { chosen.blocks = Self.tempoAsZone2(chosen.blocks) }
        var session = chosen.sessionCopy().applyingZoneGuides(zones)
        if !selection.skipParts.isEmpty {
            let skipped = Set(selection.skipParts)
            for b in session.blocks.indices {
                guard let part = session.part(ofBlock: b), skipped.contains(part) else { continue }
                for i in session.blocks[b].items.indices {
                    for s in session.blocks[b].items[i].sets.indices {
                        session.blocks[b].items[i].sets[s].isDone = false
                        session.blocks[b].items[i].sets[s].outcome = .skipped
                    }
                }
            }
        }
        let needsOrigin = hasPlan || programPlan?.shapesSessions == true || hasParts || !selection.alternatives.isEmpty
            || selection.easyTempo || !selection.skipParts.isEmpty
        guard needsOrigin else { return session }

        let plannedWeek = programWeek ?? stage
        let planned = WorkoutContent(blocks: composedBlocks(stage: plannedWeek, alternatives: []))
            .sessionCopy().applyingZoneGuides(zones).blocks
        var notes: [String] = []
        if let plan {
            var used: [Int] = []
            for replacement in replacements(stage: stage, alternatives: []) where !used.contains(replacement.variant) {
                used.append(replacement.variant)
            }
            for index in used {
                for text in [plan.variants[index].title, plan.variants[index].note].compactMap(Self.nonEmpty) where !notes.contains(text) {
                    notes.append(text)
                }
            }
        }
        let offered = alternatives(forWeek: stage)
        let titles = selection.alternatives.map { id in
            offered.first { $0.id == id }?.title
                ?? plan?.variants.lazy.filter { $0.alternativeID == id }.compactMap { Self.nonEmpty($0.title) }.first
                ?? id
        }
        session.origin = SessionOrigin(
            programWeek: programWeek, weekCount: programPlan?.weekCount,
            weekKind: stage.flatMap { programPlan?.kind(ofWeek: $0) }, weekLabel: stage.flatMap { programPlan?.label(ofWeek: $0) },
            versionNote: notes.isEmpty ? nil : notes.joined(separator: " · "), selection: selection,
            alternativeTitles: titles, planned: planned
        )
        return session
    }

    /// Tempo phases as zone 2: same items and durations, the zone 2 guide instead of their own.
    static func tempoAsZone2(_ blocks: [WorkoutBlock]) -> [WorkoutBlock] {
        var result = blocks
        for b in result.indices {
            for i in result[b].items.indices where result[b].items[i].phase?.kind == .tempo {
                result[b].items[i].phase = CardioPhase(kind: .zone2)
            }
        }
        return result
    }

    /// The week to suggest (§2.11). Weeks are 1…weekCount (else the template's `stageWeeks`):
    /// - before the start: the lowest week; no calendar: the week after the last performed stage
    ///   (capped), else the lowest;
    /// - in calendar week c: c when it is a deload or test week (those follow the calendar), when
    ///   nothing was done yet or the last stage was c − 1 or later; when behind, the first normal week
    ///   after the last stage (last 5, calendar 8 → 6) – a calendar change alone never moves the
    ///   stage past what was done;
    /// - review days and after the plan: the last stage again, else the highest normal week; ask.
    public func stageChoice(position: ProgramPosition?, plan programPlan: ProgramPlan?, lastStage: Int?) -> StageChoice {
        let weeks: [Int]
        if let count = programPlan?.weekCount, count > 0 {
            weeks = Array(1...count)
        } else {
            weeks = stageWeeks
        }
        func kind(_ week: Int) -> WeekKind { programPlan?.kind(ofWeek: week) ?? .normal }
        let normalWeeks = weeks.filter { kind($0) == .normal }
        var stage: Int?
        var calendarWeek: Int?
        var isBehind = false
        var needsChoice = false
        switch position {
        case .before?:
            stage = weeks.first
        case .week(let current)?:
            calendarWeek = current
            if let lastStage, lastStage < current - 1 {
                isBehind = true
                needsChoice = true
                if kind(current) == .normal {
                    stage = (lastStage + 1...current).first { kind($0) == .normal } ?? current
                } else {
                    stage = current
                }
            } else {
                stage = current
            }
        case .review?, .after?:
            stage = lastStage ?? normalWeeks.last ?? weeks.last
            needsChoice = true
        case nil:
            if let lastStage {
                stage = weeks.last.map { min(lastStage + 1, $0) }
            } else {
                stage = weeks.first
            }
        }
        var label: String?
        if hasPlan || programPlan != nil {
            switch position {
            case .review?: label = "Review"
            case .after?: label = "Plan ended"
            default:
                if let stage {
                    var text = "W\(stage)"
                    if kind(stage) != .normal { text += " · \(kind(stage).displayName)" }
                    if let calendarWeek, calendarWeek != stage { text += " · calendar W\(calendarWeek)" }
                    label = text
                }
            }
        }
        return StageChoice(selection: PlanSelection(stage: stage), position: position, calendarWeek: calendarWeek,
                           lastStage: lastStage, isBehind: isBehind, needsChoice: needsChoice, label: label)
    }

    /// A planned session that may be rebuilt from its template (re-import, a new stage): made from
    /// a plan (`origin`), not edited by hand, and no set done, skipped, stopped or logged – apart from
    /// the parts its own selection left out. Status and start time are the store's to check.
    public var isUntouchedPlan: Bool {
        guard let origin, origin.userEdited != true else { return false }
        let skipped = Set(origin.selection.skipParts)
        for b in blocks.indices {
            let leftOut = part(ofBlock: b).map { skipped.contains($0) } ?? false
            for item in blocks[b].items {
                for set in item.sets {
                    if set.isDone || set.hasActuals { return false }
                    if let outcome = set.outcome, !(leftOut && outcome == .skipped) { return false }
                }
            }
        }
        return true
    }

    static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

// MARK: - Editing one version

extension WorkoutContent {
    /// The versions of a plan template, for the editor's version picker: the base (only when some
    /// week uses it), each group of weeks that runs the same versions, and each alternative (per
    /// group of weeks where it differs). `weekCount` is the program's; without it, the weeks the
    /// template covers.
    public func editableVersions(weekCount: Int?) -> [VersionRef] {
        let weeks: [Int]
        if let weekCount, weekCount > 0 {
            weeks = Array(1...weekCount)
        } else {
            weeks = stageWeeks
        }
        let slots = templateSlots()
        var refs: [VersionRef] = []
        let usesBase = weeks.isEmpty || !hasPlan
            || weeks.contains { week in slots.contains { weekVersion(for: $0, week: week) == nil } }
        if usesBase {
            refs.append(VersionRef(key: .base, title: "Base", scope: scope(for: .base, weeks: weeks)))
        }
        guard let plan, hasPlan else { return refs }

        // Weeks with their own versions, grouped by the versions they run.
        var groups: [(signature: [Int], weeks: [Int])] = []
        for week in weeks {
            let signature = slots.map { weekVersion(for: $0, week: week) ?? -1 }
            guard signature.contains(where: { $0 >= 0 }) else { continue }
            if let index = groups.firstIndex(where: { $0.signature == signature }) {
                groups[index].weeks.append(week)
            } else {
                groups.append((signature, [week]))
            }
        }
        for group in groups {
            guard let first = group.weeks.first else { continue }
            let titles = Set(group.signature.filter { $0 >= 0 }).sorted().compactMap { Self.nonEmpty(plan.variants[$0].title) }
            var title = Self.capitalized(PlanResolution.weeksText(group.weeks, only: false))
            if !titles.isEmpty { title += " · " + titles.joined(separator: ", ") }
            refs.append(VersionRef(key: .week(first), title: title, scope: scope(for: .week(first), weeks: weeks)))
        }

        // Alternatives, grouped by the variants they use per week.
        for alternative in alternativeIDs() {
            let mine = plan.variants.indices.filter { plan.variants[$0].alternativeID == alternative }
            let own = Set(mine.flatMap { plan.variants[$0].weeks })
            let title = mine.lazy.compactMap { Self.nonEmpty(plan.variants[$0].title) }.first ?? alternative
            if own.isEmpty {
                let key = VersionKey.alternative(id: alternative, week: nil)
                refs.append(VersionRef(key: key, title: title, scope: scope(for: key, weeks: weeks)))
                continue
            }
            var altGroups: [(signature: [Int], weeks: [Int])] = []
            for week in Array(Set(weeks).union(own)).sorted() {
                let signature = replacements(stage: week, alternatives: [alternative])
                    .filter { plan.variants[$0.variant].alternativeID == alternative }.map(\.variant)
                guard !signature.isEmpty else { continue }
                if let index = altGroups.firstIndex(where: { $0.signature == signature }) {
                    altGroups[index].weeks.append(week)
                } else {
                    altGroups.append((signature, [week]))
                }
            }
            for group in altGroups {
                guard let first = group.weeks.first else { continue }
                let key = VersionKey.alternative(id: alternative, week: first)
                refs.append(VersionRef(key: key, title: title + " · " + PlanResolution.weeksText(group.weeks, only: false),
                                       scope: scope(for: key, weeks: weeks)))
            }
        }
        return refs
    }

    /// What `version` shows in the editor: its blocks as they run (the base; a week's prescription;
    /// a week's prescription with the alternative in place). Ids kept, no plan, no origin.
    public func editingCopy(for version: VersionKey) -> WorkoutContent {
        switch version {
        case .base: return WorkoutContent(blocks: blocks)
        case .week(let week): return WorkoutContent(blocks: composedBlocks(stage: week, alternatives: []))
        case .alternative(let id, let week): return WorkoutContent(blocks: composedBlocks(stage: week, alternatives: [id]))
        }
    }

    /// The template with an edited `editingCopy(for: version)` written back: each slot's blocks go to
    /// the variant that supplies that slot in this version (the alternative's, else the week's), else
    /// to the base; a block added in a slot no variant supplies goes to the base.
    public func applyingEdit(_ edited: WorkoutContent, for version: VersionKey) -> WorkoutContent {
        var result = self
        let stage: Int?
        let alternatives: [String]
        switch version {
        case .base:
            result.blocks = edited.blocks
            return result
        case .week(let week):
            stage = week
            alternatives = []
        case .alternative(let id, let week):
            stage = week
            alternatives = [id]
        }
        guard hasPlan, var plan = result.plan else {
            result.blocks = edited.blocks
            return result
        }
        let parts = planUsesParts || edited.hasParts
        var supplier: [BlockSlot: Int] = [:]
        for replacement in replacements(stage: stage, alternatives: alternatives) { supplier[replacement.slot] = replacement.variant }
        var slots: [BlockSlot] = []
        let before = composedBlocks(stage: stage, alternatives: alternatives)
        for slot in (before + edited.blocks).map({ Self.slot(of: $0, parts: parts) }) where !slots.contains(slot) {
            slots.append(slot)
        }
        for slot in slots {
            let new = edited.blocks.filter { Self.slot(of: $0, parts: parts) == slot }
            if let index = supplier[slot] {
                plan.variants[index].blocks = Self.replacing(slot, with: new, in: plan.variants[index].blocks, parts: parts)
            } else {
                result.blocks = Self.replacing(slot, with: new, in: result.blocks, parts: parts)
            }
        }
        result.plan = plan
        return result
    }

    /// "Apply to all weeks": `fields` of `new` copied into the same exercise in the base and every
    /// variant – the same slot as `old`, matched by `old.exerciseKey` (the n-th occurrence in a slot
    /// with the n-th).
    public func applyingToAllVersions(from old: WorkoutItem, to new: WorkoutItem, fields: ItemFields) -> WorkoutContent {
        let parts = planUsesParts
        let key = old.exerciseKey
        func find(in blocks: [WorkoutBlock]) -> (slot: BlockSlot, occurrence: Int)? {
            var counts: [BlockSlot: Int] = [:]
            for block in blocks {
                let slot = Self.slot(of: block, parts: parts)
                for item in block.items where item.exerciseKey == key {
                    if item.id == old.id { return (slot, counts[slot, default: 0]) }
                    counts[slot, default: 0] += 1
                }
            }
            return nil
        }
        // Not found (a copy with other ids): the first occurrence in every slot.
        let place = find(in: blocks) ?? plan?.variants.lazy.compactMap { find(in: $0.blocks) }.first
        func apply(_ blocks: inout [WorkoutBlock]) {
            var counts: [BlockSlot: Int] = [:]
            for b in blocks.indices {
                let slot = Self.slot(of: blocks[b], parts: parts)
                if let place, place.slot != slot { continue }
                for i in blocks[b].items.indices where blocks[b].items[i].exerciseKey == key {
                    let n = counts[slot, default: 0]
                    counts[slot] = n + 1
                    if n == (place?.occurrence ?? 0) { blocks[b].items[i].take(fields, from: new) }
                }
            }
        }
        var result = self
        apply(&result.blocks)
        if var plan = result.plan {
            for v in plan.variants.indices { apply(&plan.variants[v].blocks) }
            result.plan = plan
        }
        return result
    }

    /// What an edit of `version` changes, per slot: "Strength: weeks 9–11 · Cardio: week 9 only".
    func scope(for version: VersionKey, weeks: [Int]) -> String {
        let stage: Int?
        let alternatives: [String]
        switch version {
        case .base: stage = nil; alternatives = []
        case .week(let week): stage = week; alternatives = []
        case .alternative(let id, let week): stage = week; alternatives = [id]
        }
        var supplier: [BlockSlot: Int] = [:]
        if version != .base {
            for replacement in replacements(stage: stage, alternatives: alternatives) { supplier[replacement.slot] = replacement.variant }
        }
        let slots = templateSlots(including: Array(supplier.keys))
        return slots.map { slot -> String in
            let name = Self.slotName(slot)
            if let index = supplier[slot], let variant = plan?.variants[index] {
                if variant.alternativeID != nil, variant.weeks.isEmpty { return "\(name): every week" }
                return "\(name): " + PlanResolution.weeksText(variant.weeks, only: true)
            }
            let baseWeeks = weeks.filter { weekVersion(for: slot, week: $0) == nil }
            if weeks.isEmpty || baseWeeks.count == weeks.count { return "\(name): all weeks" }
            if baseWeeks.isEmpty { return "\(name): no week (older George only)" }
            return "\(name): " + PlanResolution.weeksText(baseWeeks, only: true)
        }.joined(separator: " · ")
    }

    func alternativeIDs() -> [String] {
        var ids: [String] = []
        for variant in plan?.variants ?? [] {
            if let id = variant.alternativeID, !ids.contains(id) { ids.append(id) }
        }
        return ids
    }

    /// "Strength", "Strength warm-up", "Cardio", "Workout" (no parts).
    static func slotName(_ slot: BlockSlot) -> String {
        let base = slot.part?.displayName ?? (slot.role == .main ? "Workout" : slot.role.displayName)
        guard slot.part != nil, slot.role != .main else { return base }
        return base + " " + slot.role.displayName.lowercased()
    }

    static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}

extension WorkoutItem {
    /// "Apply to all weeks": copies `fields` from `other`. Band levels pair set by set (the last one
    /// for extra sets).
    mutating func take(_ fields: ItemFields, from other: WorkoutItem) {
        if fields.contains(.name) {
            name = other.name
            exerciseID = other.exerciseID
            kind = other.kind
            muscles = other.muscles
            imageURL = other.imageURL
        }
        if fields.contains(.notes) { notes = other.notes }
        if fields.contains(.rest) { restSeconds = other.restSeconds }
        if fields.contains(.equipment) { equipment = other.equipment }
        if fields.contains(.tempo) { tempo = other.tempo }
        if fields.contains(.perSide) { perSide = other.perSide }
        if fields.contains(.bandLoad), let last = other.sets.indices.last {
            for s in sets.indices { sets[s].targetLoad = other.sets[min(s, last)].targetLoad }
        }
    }
}

// MARK: - Overview and lookups

extension WorkoutContent {
    /// One row per week (1…weekCount, else the template's `stageWeeks`) with what it prescribes.
    public func weekOverview(plan programPlan: ProgramPlan?) -> [WeekOverviewRow] {
        let weeks: [Int]
        if let count = programPlan?.weekCount, count > 0 {
            weeks = Array(1...count)
        } else {
            weeks = stageWeeks
        }
        return weeks.map { week in
            let content = WorkoutContent(blocks: prescription(forWeek: week))
            var titles: [String] = []
            var notes: [String] = []
            var used: [Int] = []
            for replacement in replacements(stage: week, alternatives: []) where !used.contains(replacement.variant) {
                used.append(replacement.variant)
            }
            for index in used {
                if let title = Self.nonEmpty(plan?.variants[index].title), !titles.contains(title) { titles.append(title) }
                if let note = Self.nonEmpty(plan?.variants[index].note), !notes.contains(note) { notes.append(note) }
            }
            return WeekOverviewRow(
                week: week, kind: programPlan?.kind(ofWeek: week) ?? .normal, label: programPlan?.label(ofWeek: week),
                dates: programPlan?.dates(ofWeek: week), versionTitles: titles, versionNotes: notes,
                strengthLine: content.strengthLine(), cardioSummary: content.cardioSummary(),
                cardioSeconds: content.cardioSeconds, seconds: content.estimatedSeconds()
            )
        }
    }

    /// "8 exercises · 16 sets · RIR 3–4": the main strength work (blocks of the strength part with
    /// the main role; every main block without parts), warm-up sets and cardio phases left out.
    func strengthLine() -> String? {
        var exercises = 0
        var sets = 0
        var low: Int?
        var high: Int?
        for b in blocks.indices {
            if hasParts, part(ofBlock: b) != .strength { continue }
            guard (blocks[b].role ?? .main) == .main else { continue }
            for item in blocks[b].items where item.isExerciseItem {
                let working = item.sets.filter { $0.kind != .warmup }
                exercises += 1
                sets += working.count
                for set in working {
                    guard let rir = set.targetRIR.flatMap({ RIRRange($0) }) else { continue }
                    low = min(low ?? rir.low, rir.low)
                    high = max(high ?? rir.high, rir.high)
                }
            }
        }
        guard exercises > 0 else { return nil }
        var text = "\(exercises) exercise\(exercises == 1 ? "" : "s") · \(sets) set\(sets == 1 ? "" : "s")"
        if let low, let high { text += " · " + RIRRange(low: low, high: high).text }
        return text
    }

    /// Planned seconds of the cardio part; without parts, of all phases.
    var cardioSeconds: Int {
        hasParts ? plannedSeconds(part: .cardio) : phaseSteps().reduce(0) { $0 + $1.seconds }
    }

    /// The exercise's normal rep range: the union of its working sets' target reps in the base and in
    /// every week version not wholly inside `excludingWeeks` (deload and test weeks). So a reduced
    /// first week ("2 × 8") doesn't set the top of a "8–10" range.
    public func normalRepRange(of exerciseKey: String, excludingWeeks: Set<Int>) -> ClosedRange<Int>? {
        var sources = [blocks]
        for variant in plan?.variants ?? [] where variant.alternativeID == nil {
            if !variant.weeks.isEmpty && variant.weeks.allSatisfy({ excludingWeeks.contains($0) }) { continue }
            sources.append(variant.blocks)
        }
        var low: Int?
        var high: Int?
        for blocks in sources {
            for item in blocks.flatMap(\.items) where item.isExerciseItem && item.exerciseKey == exerciseKey {
                for set in item.sets where set.countsAsPlannedWorkingSet {
                    guard let range = set.targetRepsRange else { continue }
                    low = min(low ?? range.lowerBound, range.lowerBound)
                    high = max(high ?? range.upperBound, range.upperBound)
                }
            }
        }
        guard let low, let high else { return nil }
        return low...high
    }

    /// Names for search: the workout's own, then those only a plan version has (once each).
    public var searchableExerciseNames: [String] {
        var names = allItems.map(\.name)
        guard let plan, !plan.variants.isEmpty else { return names }
        var seen = Set(names.map { $0.lowercased() })
        for item in plan.variants.flatMap({ $0.blocks.flatMap(\.items) }) where seen.insert(item.name.lowercased()).inserted {
            names.append(item.name)
        }
        return names
    }

    /// The prescription of a part (nil: every block) without ids or actuals: blocks, exercises, set
    /// kinds and targets, phases and their guides. Loads (target weight, band) are left out – plans
    /// leave them open and prefill fills them, so typing one is not a change of plan. Sets added
    /// during a workout don't count.
    public func prescriptionSignature(part: WorkoutPart? = nil) -> [String] {
        blocks.indices.compactMap { b in
            if let part, self.part(ofBlock: b) != part { return nil }
            let block = blocks[b]
            var line = [block.style.rawValue, "r" + Self.text(block.rounds), "rr" + Self.text(block.restAfterRoundSeconds),
                        "cap" + Self.text(block.timeCapSeconds), block.roundRest?.rawValue ?? "-",
                        (block.part?.rawValue ?? "-") + "/" + (block.role ?? .main).rawValue].joined(separator: "|")
            for item in block.items {
                var fields = [item.exerciseKey, item.mode.rawValue, item.perSide ? "each" : "-", "rest" + Self.text(item.restSeconds),
                              item.tempo ?? "-"]
                if let phase = item.phase {
                    fields += [phase.kind.rawValue, phase.zone ?? "-", phase.rpe?.text ?? "-", phase.heartRate?.text ?? "-"]
                }
                for set in item.sets where set.addedLive != true {
                    fields.append([set.kind.rawValue, set.targetReps ?? "-", Self.text(set.targetSeconds),
                                   set.targetMeters.map(Format.number) ?? "-", set.targetRPE.map(Format.number) ?? "-",
                                   set.targetRIR ?? "-"].joined(separator: ","))
                }
                line += " ; " + fields.joined(separator: "|")
            }
            return line
        }
    }

    private static func text(_ value: Int?) -> String {
        value.map(String.init) ?? "-"
    }
}

// MARK: - Refreshing planned sessions

/// Rebuilding planned sessions from their template, and plan wording shared by the screens.
public enum PlanResolution {
    /// A set of weeks in words: "week 9 only" (or "week 9" without `only`), "weeks 9–11",
    /// "weeks 1, 3–4".
    public static func weeksText(_ weeks: [Int], only: Bool) -> String {
        let sorted = Array(Set(weeks)).sorted()
        guard let first = sorted.first else { return "no week" }
        if sorted.count == 1 { return only ? "week \(first) only" : "week \(first)" }
        var runs: [String] = []
        var start = first
        var previous = first
        for week in sorted.dropFirst() {
            if week == previous + 1 {
                previous = week
                continue
            }
            runs.append(start == previous ? "\(start)" : "\(start)–\(previous)")
            start = week
            previous = week
        }
        runs.append(start == previous ? "\(start)" : "\(start)–\(previous)")
        return "weeks " + runs.joined(separator: ", ")
    }

    /// A planned session rebuilt for (possibly new) template data or a new selection: the same
    /// selection unless one is given, the same calendar week unless one is given, `originalDate`
    /// kept, prefill applied again (exercise items only). Nil when the session is not untouched
    /// (`isUntouchedPlan`) and `force` is false.
    public static func refreshed(session: WorkoutContent, template: WorkoutContent, selection: PlanSelection? = nil,
                                 programWeek: Int?, plan: ProgramPlan?, force: Bool = false,
                                 prefill: (WorkoutItem) -> [WorkoutSet]?) -> WorkoutContent? {
        guard force || session.isUntouchedPlan else { return nil }
        let chosen = selection ?? session.origin?.selection ?? PlanSelection()
        var result = template.resolved(chosen, programWeek: programWeek ?? session.origin?.programWeek, plan: plan)
        result.applyPrevious { $0.isExerciseItem ? prefill($0) : nil }
        if let original = session.origin?.originalDate { result.origin?.originalDate = original }
        return result
    }
}
