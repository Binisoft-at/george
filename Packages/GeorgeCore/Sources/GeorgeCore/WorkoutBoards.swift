import Foundation

// Shapes for presenting long and structured workouts (owner correction 2): a superset or circuit as a
// board of rounds × exercises, a run of cardio phases as a timeline with clock times, and the slots a
// plan version owns, so the editor never moves a block into another version.

/// A superset/circuit laid out as rounds (rows) × exercises (columns).
public struct RoundBoard: Hashable, Sendable {
    public struct Row: Hashable, Sendable, Identifiable {
        /// -1 for the warm-up lead-in, else the 0-based round.
        public var round: Int
        /// Per exercise, in block order: the indices of the sets done in this round (a set and the
        /// drop sets that follow it); empty when the exercise has no set in this round.
        public var cells: [[Int]]

        public var id: Int { round }
        /// "Warm-up", "Round 2".
        public var title: String { round < 0 ? "Warm-up" : "Round \(round + 1)" }
    }

    public var rows: [Row]
}

extension WorkoutBlock {
    /// The block as a round board, in the order the rounds are done (`roundSlots`); nil for straight
    /// sets and a group of one exercise.
    public func roundBoard() -> RoundBoard? {
        guard style.isGrouped, items.count > 1 else { return nil }
        var cellsByRound: [Int: [[Int]]] = [:]
        for slot in roundSlots() {
            var cells = cellsByRound[slot.round] ?? Array(repeating: [], count: items.count)
            cells[slot.itemIndex].append(slot.setIndex)
            cellsByRound[slot.round] = cells
        }
        return RoundBoard(rows: cellsByRound.keys.sorted().map { RoundBoard.Row(round: $0, cells: cellsByRound[$0] ?? []) })
    }
}

/// One phase of a timeline: what runs when ("8:00–12:00 Hard 1/4").
public struct PhaseTimelineEntry: Hashable, Sendable, Identifiable {
    public var setID: UUID
    public var itemID: UUID
    public var kind: PhaseKind
    /// The phase title ("Hard").
    public var title: String
    /// Seconds from the start of the timeline.
    public var start: Int
    public var end: Int
    /// 1-based round and the round count, for phases in a grouped block.
    public var round: Int?
    public var roundCount: Int?

    public var id: UUID { setID }
    public var seconds: Int { end - start }
    /// "8:00–12:00".
    public var clock: String { "\(Format.clock(start))–\(Format.clock(end))" }
    /// "Hard 2/4", "Warm-up".
    public var label: String {
        guard let round, let roundCount, roundCount > 1 else { return title }
        return "\(title) \(round)/\(roundCount)"
    }
}

extension WorkoutContent {
    /// The phases of the given blocks in the order they run, timed from 0 (the editor's timeline: a
    /// proportional bar and "0:00–8:00 Warm-up …"). Exercises in those blocks are left out.
    public func phaseTimeline(blockIndices: [Int]) -> [PhaseTimelineEntry] {
        let ids = Set(blockIndices.filter { blocks.indices.contains($0) }.map { blocks[$0].id })
        var start = 0
        return phaseSteps().filter { ids.contains($0.blockID) }.compactMap { step in
            guard let item = item(at: step.ref) else { return nil }
            defer { start += step.seconds }
            return PhaseTimelineEntry(setID: step.setID, itemID: item.id, kind: step.kind, title: step.title,
                                      start: start, end: start + step.seconds, round: step.round, roundCount: step.roundCount)
        }
    }

    /// The slots (part, role) whose blocks an edit of `version` writes into that version itself – the
    /// only ones the block menu offers, since a block moved to any other slot would land in the base
    /// (`applyingEdit`) and change other weeks. Nil for the base and for content without a plan: any
    /// slot.
    public func slotsOwned(by version: VersionKey) -> [BlockSlot]? {
        guard hasPlan else { return nil }
        let owned: [(slot: BlockSlot, variant: Int)]
        switch version {
        case .base: return nil
        case .week(let week): owned = replacements(stage: week, alternatives: [])
        case .alternative(let id, let week): owned = replacements(stage: week, alternatives: [id])
        }
        var slots: [BlockSlot] = []
        for entry in owned where !slots.contains(entry.slot) { slots.append(entry.slot) }
        return slots
    }
}
