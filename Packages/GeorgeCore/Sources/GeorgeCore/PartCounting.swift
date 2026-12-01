import Foundation

// Counting a session in units: a gym unit for a performed strength part, a cardio unit for a
// performed cardio part – from explicit part data only, never from names or sections. A workout
// without parts (all older data) counts one unit of its kind, as before. Also the few ways a set is
// closed without being done (skip, stop) and marking parts as performed afterwards.

/// What happened to a part of a session.
public enum PartOutcome: String, Codable, Sendable {
    /// Every counting set done.
    case completed
    /// Some of it done (or a phase stopped after it ran) – counts, like a workout stopped early.
    case partial
    /// Nothing done, and some of it skipped.
    case skipped
    case notStarted
}

/// One part of a session as the session page, stats and Thalia see it.
public struct PartSummary: Hashable, Sendable {
    public var part: WorkoutPart
    public var outcome: PartOutcome
    /// An alternative or tempo as zone 2 replaced or changed this part, or it was edited by hand.
    public var isAdapted: Bool
    /// The stage, when it differs from the calendar week ("Repeated week 8" – not an adaptation).
    public var repeatedStage: Int?
    /// "Easy aerobic instead of intervals · busy week"; nil when not adapted.
    public var adaptation: String?
    /// The planned prescription (Soll) of this part: its cardio summary or strength line.
    public var plannedSummary: String?
    /// Planned seconds of the part as chosen; seconds of its done and stopped timed sets and phases.
    public var plannedSeconds: Int
    public var doneSeconds: Int
    /// Counting sets (§2.3) done, and in all.
    public var countedDone: Int
    public var countedTotal: Int
    /// Hard phases done, and in all.
    public var hardDone: Int
    public var hardTotal: Int

    public init(part: WorkoutPart, outcome: PartOutcome, isAdapted: Bool = false, repeatedStage: Int? = nil,
                adaptation: String? = nil, plannedSummary: String? = nil, plannedSeconds: Int = 0, doneSeconds: Int = 0,
                countedDone: Int = 0, countedTotal: Int = 0, hardDone: Int = 0, hardTotal: Int = 0) {
        self.part = part
        self.outcome = outcome
        self.isAdapted = isAdapted
        self.repeatedStage = repeatedStage
        self.adaptation = adaptation
        self.plannedSummary = plannedSummary
        self.plannedSeconds = plannedSeconds
        self.doneSeconds = doneSeconds
        self.countedDone = countedDone
        self.countedTotal = countedTotal
        self.hardDone = hardDone
        self.hardTotal = hardTotal
    }

    public var isPerformed: Bool { outcome == .completed || outcome == .partial }

    /// Every hard interval done as planned: completed, not adapted. An adapted easy session counts
    /// as cardio but never as completed intervals.
    public var showsAsCompletedIntervals: Bool {
        !isAdapted && hardTotal > 0 && hardDone == hardTotal && outcome == .completed
    }
}

/// Units of training: gym, cardio, anything else.
public struct UnitCounts: Hashable, Sendable {
    public var gym = 0
    public var cardio = 0
    public var other = 0

    public init(gym: Int = 0, cardio: Int = 0, other: Int = 0) {
        self.gym = gym
        self.cardio = cardio
        self.other = other
    }

    public var total: Int { gym + cardio + other }

    public static func + (lhs: UnitCounts, rhs: UnitCounts) -> UnitCounts {
        UnitCounts(gym: lhs.gym + rhs.gym, cardio: lhs.cardio + rhs.cardio, other: lhs.other + rhs.other)
    }

    public static func += (lhs: inout UnitCounts, rhs: UnitCounts) {
        lhs = lhs + rhs
    }
}

/// Which unit a workout kind counts as when the session has no parts.
public enum UnitCategory: String, Sendable {
    case gym, cardio, other
}

extension WorkoutKind {
    /// Gym, band, bodyweight and core count as gym; cardio and HIIT as cardio; the rest as other.
    public var unitCategory: UnitCategory {
        switch self {
        case .gym, .band, .bodyweight, .core: return .gym
        case .cardio, .hiit: return .cardio
        default: return .other
        }
    }
}

extension WorkoutContent {
    /// One summary per part that has something to count (strength, then cardio); [] without parts.
    public func partSummaries() -> [PartSummary] {
        guard hasParts else { return [] }
        return WorkoutPart.allCases.compactMap { part -> PartSummary? in
            let counting = countingSets(of: part)
            guard !counting.isEmpty else { return nil }
            var partSets: [(item: WorkoutItem, set: WorkoutSet)] = []
            for b in blocks.indices where self.part(ofBlock: b) == part {
                for item in blocks[b].items { partSets += item.sets.map { (item, $0) } }
            }
            let outcome = Self.outcome(counting: counting.map { $0.set }, all: partSets.map { $0.set })
            let reasons = adaptation(of: part)
            let hard = partSets.filter { $0.item.phase?.kind == .hard }
            let doneSeconds = partSets.reduce(0) { total, entry in
                let timed = entry.item.phase != nil || entry.item.mode == .time
                if entry.set.isDone, timed { return total + max(0, entry.set.seconds ?? entry.set.targetSeconds ?? 0) }
                if entry.set.outcome == .stopped { return total + max(0, entry.set.seconds ?? 0) }
                return total
            }
            var plannedSummary: String?
            if let planned = origin?.planned, !planned.isEmpty {
                let soll = WorkoutContent(blocks: planned)
                plannedSummary = part == .cardio ? soll.cardioSummary(part: .cardio) : soll.strengthLine()
            }
            return PartSummary(
                part: part, outcome: outcome, isAdapted: !reasons.isEmpty,
                repeatedStage: origin?.isRepeat == true ? origin?.selection.stage : nil,
                adaptation: reasons.isEmpty ? nil : reasons.joined(separator: " · "),
                plannedSummary: plannedSummary, plannedSeconds: plannedSeconds(part: part), doneSeconds: doneSeconds,
                countedDone: counting.filter { $0.set.isDone }.count, countedTotal: counting.count,
                hardDone: hard.filter { $0.set.isDone }.count, hardTotal: hard.count
            )
        }
    }

    /// Units for a session of `sessionKind`: none unless performed; with parts a gym unit for a
    /// performed strength part and a cardio unit for a performed cardio part (a warm-up bike in the
    /// strength part is strength); without parts one unit of the kind's category, as always.
    public func units(sessionKind: WorkoutKind, isPerformed: Bool) -> UnitCounts {
        guard isPerformed else { return UnitCounts() }
        guard hasParts else {
            switch sessionKind.unitCategory {
            case .gym: return UnitCounts(gym: 1)
            case .cardio: return UnitCounts(cardio: 1)
            case .other: return UnitCounts(other: 1)
            }
        }
        var units = UnitCounts()
        for entry in partOutcomes() where entry.outcome == .completed || entry.outcome == .partial {
            switch entry.part {
            case .strength: units.gym = 1
            case .cardio: units.cardio = 1
            }
        }
        return units
    }

    /// Done as planned: with parts every part completed or skipped and at least one completed;
    /// without parts every set done. (Status at Finish: this or no sets → completed, else partial.)
    public func finishedCompletely() -> Bool {
        guard hasParts else { return isComplete }
        let outcomes = partOutcomes().map(\.outcome)
        return outcomes.contains(.completed) && outcomes.allSatisfy { $0 == .completed || $0 == .skipped }
    }

    /// Skips an open set (a cardio phase): closed, never done.
    public mutating func skipSet(id: UUID, at date: Date) {
        updateSet(id: id) { set in
            guard !set.isClosed else { return }
            set.outcome = .skipped
            set.doneAt = date
        }
    }

    /// Stops a running phase: closed, not done, with the seconds it ran.
    public mutating func stopSet(id: UUID, elapsedSeconds: Int, at date: Date) {
        updateSet(id: id) { set in
            guard !set.isDone else { return }
            set.outcome = .stopped
            set.seconds = max(0, elapsedSeconds)
            set.doneAt = date
        }
    }

    /// Skips every open set of a part ("Finish strength now", "Skip cardio").
    public mutating func skipOpenSets(in part: WorkoutPart, at date: Date) {
        for b in blocks.indices where self.part(ofBlock: b) == part {
            for i in blocks[b].items.indices {
                for s in blocks[b].items[i].sets.indices where !blocks[b].items[i].sets[s].isClosed {
                    blocks[b].items[i].sets[s].outcome = .skipped
                    blocks[b].items[i].sets[s].doneAt = date
                }
            }
        }
    }

    /// "Mark as done" afterwards: every set of `parts` ticked with its planned values, the open sets
    /// of the other parts skipped. Without parts every set is ticked.
    public mutating func markPerformed(parts: Set<WorkoutPart>, at date: Date) {
        let usesParts = hasParts
        for b in blocks.indices {
            let ticks = !usesParts || part(ofBlock: b).map { parts.contains($0) } == true
            for i in blocks[b].items.indices {
                for s in blocks[b].items[i].sets.indices {
                    var set = blocks[b].items[i].sets[s]
                    if ticks {
                        guard !set.isDone else { continue }
                        set.isDone = true
                        set.outcome = nil
                        set.doneAt = date
                        if set.reps == nil { set.reps = set.targetRepsValue }
                        if set.weight == nil { set.weight = set.targetWeight }
                        if set.seconds == nil { set.seconds = set.targetSeconds }
                        if set.meters == nil { set.meters = set.targetMeters }
                    } else if !set.isClosed {
                        set.outcome = .skipped
                        set.doneAt = date
                    } else {
                        continue
                    }
                    blocks[b].items[i].sets[s] = set
                }
            }
        }
    }

    // MARK: Helpers

    /// The outcome of each part that has something to count, strength first – what units and the
    /// finish status need, without the display details of `partSummaries()`.
    func partOutcomes() -> [(part: WorkoutPart, outcome: PartOutcome)] {
        guard hasParts else { return [] }
        return WorkoutPart.allCases.compactMap { part -> (part: WorkoutPart, outcome: PartOutcome)? in
            let counting = countingSets(of: part)
            guard !counting.isEmpty else { return nil }
            let all = blocks.indices.filter { self.part(ofBlock: $0) == part }.flatMap { blocks[$0].items.flatMap(\.sets) }
            return (part, Self.outcome(counting: counting.map { $0.set }, all: all))
        }
    }

    /// The sets a part is judged on (§2.3). Strength: the non-warm-up sets of its main blocks (a
    /// block left without a part counts as strength). Cardio: the sets of its exercises and of its
    /// main phases (not warm-up or cool-down) – all of its sets when there are none.
    func countingSets(of part: WorkoutPart) -> [(item: WorkoutItem, set: WorkoutSet)] {
        var counting: [(item: WorkoutItem, set: WorkoutSet)] = []
        var all: [(item: WorkoutItem, set: WorkoutSet)] = []
        for b in blocks.indices where self.part(ofBlock: b) == part {
            let main = (blocks[b].role ?? .main) == .main
            for item in blocks[b].items {
                for set in item.sets {
                    all.append((item, set))
                    switch part {
                    case .strength:
                        if main && set.kind != .warmup { counting.append((item, set)) }
                    case .cardio:
                        if item.phase.map({ $0.kind.countsAsMain }) ?? true { counting.append((item, set)) }
                    }
                }
            }
        }
        return part == .cardio && counting.isEmpty ? all : counting
    }

    /// All counting sets done → completed; some worked (done, or stopped after running) → partial;
    /// none worked and some set of the part closed without being done → skipped; else not started.
    static func outcome(counting: [WorkoutSet], all: [WorkoutSet]) -> PartOutcome {
        if !counting.isEmpty && counting.allSatisfy(\.isDone) { return .completed }
        if counting.contains(where: { $0.isDone || ($0.outcome == .stopped && ($0.seconds ?? 0) > 0) }) { return .partial }
        if all.contains(where: { !$0.isDone && $0.outcome != nil }) { return .skipped }
        return .notStarted
    }

    /// Why a part (nil: the whole workout without parts) counts as adapted, as display words: the
    /// chosen alternatives' titles, "Tempo as Zone 2", "Edited by hand", then the reason; [] when it
    /// isn't. A session doesn't store which slots an alternative replaced, so a part counts as
    /// replaced when an alternative was chosen and the part's structure differs from the planned
    /// prescription (a part edited by hand reads as edited).
    func adaptation(of part: WorkoutPart?) -> [String] {
        guard let origin else { return [] }
        let selection = origin.selection
        let indices = blocks.indices.filter { self.part(ofBlock: $0) == part }
        // Without parts, a hand edit of loads only (`editedParts == []`) leaves the plan as it was.
        let byHand = part.map { origin.editedParts?.contains($0) == true } ?? origin.changedByHand
        var reasons: [String] = []
        // A hand edit already explains a difference from the plan.
        if !selection.alternatives.isEmpty && !byHand {
            // Compared with tempo already as zone 2, so that change alone isn't taken for an alternative.
            let soll = WorkoutContent(blocks: selection.easyTempo ? Self.tempoAsZone2(origin.planned) : origin.planned)
            let sollIndices = soll.blocks.indices.filter { soll.part(ofBlock: $0) == part }
            if indices.map({ blocks[$0].adaptationSignature }) != sollIndices.map({ soll.blocks[$0].adaptationSignature }) {
                reasons += origin.alternativeTitles.isEmpty ? selection.alternatives : origin.alternativeTitles
            }
        }
        if selection.easyTempo, indices.contains(where: { blocks[$0].items.contains { $0.phase != nil } }) {
            reasons.append("Tempo as Zone 2")
        }
        if byHand { reasons.append("Edited by hand") }
        if !reasons.isEmpty, let reason = Self.nonEmpty(selection.reason) { reasons.append(reason) }
        return reasons
    }

    /// Whether `part` (nil: the whole workout without parts; any part in a workout with parts) was
    /// adapted – see `adaptation(of:)`.
    func isAdapted(part: WorkoutPart?) -> Bool {
        if part == nil && hasParts { return WorkoutPart.allCases.contains { !adaptation(of: $0).isEmpty } }
        return !adaptation(of: part).isEmpty
    }
}

extension WorkoutBlock {
    /// The block's shape for telling an alternative from the plan: exercises or phase kinds, set
    /// counts and kinds, RIR targets and phase times. Leaves out what changes while a workout is
    /// logged (targets that follow typed numbers, loads, sets added live).
    var adaptationSignature: String {
        var parts = [style.rawValue, rounds.map(String.init) ?? "-", roundRest?.rawValue ?? "-", (role ?? .main).rawValue]
        for item in items {
            var fields = [item.phase?.kind.rawValue ?? item.exerciseKey, item.mode.rawValue]
            for set in item.sets where set.addedLive != true {
                fields.append(set.kind.rawValue + "/" + (set.targetRIR ?? "-") + "/" + (item.phase == nil ? "-" : String(set.targetSeconds ?? 0)))
            }
            parts.append(fields.joined(separator: ","))
        }
        return parts.joined(separator: "|")
    }
}

extension SessionRecord {
    /// The units this performed session counts (`WorkoutContent.units(sessionKind:isPerformed:)`).
    public var units: UnitCounts {
        content.units(sessionKind: kind, isPerformed: true)
    }
}
