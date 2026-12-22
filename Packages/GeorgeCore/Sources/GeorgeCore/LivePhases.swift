import Foundation

// Cardio phases in live mode. Consecutive phase blocks of one part run as one pager page and one
// clock: a phase that runs out ticks itself and the next phase of the segment starts at once (no
// rest, no Start tap). While the phone sleeps nothing runs, so on waking up the phases that ended in
// the meantime are ticked at their computed boundaries (`PhaseChain.catchUp`). Skipped and stopped
// phases are closed, never done, and the chain never goes back to them.

/// One page of the live pager.
public enum LiveSegment: Hashable, Sendable {
    /// One block: an exercise, or a superset or circuit.
    case block(Int)
    /// Consecutive blocks of cardio phases in the same part: one page, one chain of phases.
    case phases([Int])

    public var blockIndices: [Int] {
        switch self {
        case .block(let index): return [index]
        case .phases(let indices): return indices
        }
    }

    public var isPhases: Bool {
        if case .phases = self { return true }
        return false
    }
}

extension WorkoutContent {
    /// The live pager's pages in order: one per block, consecutive phase blocks of one part as one.
    /// A workout without phases gets exactly one page per block, as before.
    public func liveSegments() -> [LiveSegment] {
        var segments: [LiveSegment] = []
        for b in blocks.indices {
            guard blocks[b].isPhaseBlock else {
                segments.append(.block(b))
                continue
            }
            if case .phases(let run)? = segments.last, let last = run.last, last == b - 1, part(ofBlock: last) == part(ofBlock: b) {
                segments[segments.count - 1] = .phases(run + [b])
            } else {
                segments.append(.phases([b]))
            }
        }
        return segments
    }

    /// The page block `index` is shown on.
    public func liveSegment(ofBlock index: Int) -> LiveSegment? {
        liveSegments().first { $0.blockIndices.contains(index) }
    }

    /// Every phase of a segment in the order it runs (closed ones too), with clock offsets from the
    /// segment's first phase.
    public func phaseSteps(of segment: LiveSegment) -> [PhaseStep] {
        let indices = Set(segment.blockIndices)
        var offset = 0
        return phaseSteps().filter { indices.contains($0.ref.blockIndex) }.map { step in
            var copy = step
            copy.offset = offset
            offset += step.seconds
            return copy
        }
    }

    /// The phases the finish screen recaps: the cardio part's (every phase in a workout without
    /// parts), once one of them ran – done, or stopped after it ran. Empty when none ran: then there
    /// is nothing to add details to.
    public func finishRecapSteps() -> [PhaseStep] {
        let steps = phaseSteps(in: hasParts ? .cardio : nil)
        let ran = steps.contains { step in
            guard let set = set(id: step.setID) else { return false }
            return set.isDone || (set.outcome == .stopped && (set.seconds ?? 0) > 0)
        }
        return ran ? steps : []
    }

    /// The open phase that runs after the phase at `ref`: the next open set in the planned order of
    /// the same segment, forward only – never back to an earlier one. Nil at the segment's end.
    public func chainedPhase(after ref: SetRef) -> SetRef? {
        guard let segment = liveSegment(ofBlock: ref.blockIndex), segment.isPhases else { return nil }
        let order = executionOrder()
        guard let index = order.firstIndex(of: ref) else { return nil }
        for next in order[(index + 1)...] {
            guard segment.blockIndices.contains(next.blockIndex) else { return nil }
            guard let set = set(at: next), !set.isClosed else { continue }
            return item(at: next)?.phase != nil ? next : nil
        }
        return nil
    }
}

extension WorkoutContent {
    /// The status a finished workout gets: completed when it was done as planned – with parts, every
    /// part completed or skipped and one completed (`finishedCompletely`) – or has no sets at all
    /// ("just track time"); otherwise stopped early.
    public var finishesComplete: Bool { totalSets == 0 || finishedCompletely() }

    /// Something was trained: a set done, or a phase stopped after it ran. A workout ended from
    /// outside with nothing worked goes back to the plan.
    public var hasWorkedSets: Bool {
        completedSets > 0 || allItems.contains { $0.sets.contains { $0.outcome == .stopped && ($0.seconds ?? 0) > 0 } }
    }

    /// The 1-based round of a set in a superset, circuit or interval and the block's round count
    /// ("Round 2 of 4"); nil for straight sets and warm-ups. A set added to one exercise adds a
    /// round, as the board shows it, even when the block has a planned number.
    public func roundPosition(of ref: SetRef) -> (round: Int, count: Int)? {
        guard let index = roundIndex(of: ref), index >= 0 else { return nil }
        let block = blocks[ref.blockIndex]
        return (index + 1, max(block.rounds ?? 0, block.workingRoundCount))
    }

    /// The strength part was closed during the workout (every counting set done or skipped, one of
    /// them live) and the cardio part hasn't begun: live mode asks before the cardio, which never
    /// starts by itself. A part left out when the session was planned ("Cardio only") was closed
    /// without a time, so it doesn't ask then.
    public var awaitsCardio: Bool {
        guard hasParts else { return false }
        let strength = countingSets(of: .strength).map(\.set)
        guard !strength.isEmpty, strength.allSatisfy(\.isClosed), strength.contains(where: { $0.doneAt != nil }) else { return false }
        let cardio = blocks.indices.filter { part(ofBlock: $0) == .cardio }.flatMap { blocks[$0].items.flatMap(\.sets) }
        return !cardio.isEmpty && cardio.allSatisfy { !$0.isClosed && $0.startedAt == nil }
    }
}

/// Running cardio phases on the clock: what ended while the app slept, and what comes next.
public enum PhaseChain {
    /// Phases are not caught up after this long: the workout was left running, not done.
    public static let catchUpLimit: TimeInterval = 6 * 60 * 60

    /// A phase that ran its full time: done at its computed end.
    public struct Tick: Hashable, Sendable {
        public var setID: UUID
        public var startedAt: Date
        public var doneAt: Date
        public var seconds: Int

        public init(setID: UUID, startedAt: Date, doneAt: Date, seconds: Int) {
            self.setID = setID
            self.startedAt = startedAt
            self.doneAt = doneAt
            self.seconds = seconds
        }
    }

    /// The phase running at a moment.
    public struct Running: Hashable, Sendable {
        public var setID: UUID
        public var startedAt: Date
        public var endsAt: Date

        public init(setID: UUID, startedAt: Date, endsAt: Date) {
            self.setID = setID
            self.startedAt = startedAt
            self.endsAt = endsAt
        }
    }

    /// One phase of the remaining segment with clock times (the watch, the phase notifications).
    public struct Scheduled: Hashable, Sendable {
        public var setID: UUID
        public var kind: PhaseKind
        public var title: String
        public var round: Int?
        public var roundCount: Int?
        public var startsAt: Date
        public var endsAt: Date

        public var seconds: Int { Int(endsAt.timeIntervalSince(startsAt).rounded()) }
    }

    /// The planned seconds of a phase set; nil when it has none (it can't run on a clock).
    public static func seconds(of set: WorkoutSet) -> Int? {
        guard let seconds = set.targetSeconds ?? set.seconds, seconds > 0 else { return nil }
        return seconds
    }

    /// The phases of the running segment that ended by `now` – the running one (ending at `endsAt`)
    /// and each one chained after it, ticked at its computed boundaries – and the phase running now
    /// (nil when the segment is over). Nothing while paused, when the running set isn't an open
    /// phase, or when more than `catchUpLimit` passed since it ended. Never crosses the segment's end.
    public static func catchUp(_ content: WorkoutContent, runningSetID: UUID, endsAt: Date, now: Date,
                               isPaused: Bool = false) -> (ticks: [Tick], current: Running?) {
        guard !isPaused, let ref = content.locate(setID: runningSetID), content.item(at: ref)?.phase != nil,
              let set = content.set(at: ref), !set.isClosed else { return ([], nil) }
        let length = seconds(of: set) ?? 0
        let startedAt = set.startedAt ?? endsAt.addingTimeInterval(-Double(length))
        guard endsAt <= now else { return ([], Running(setID: set.id, startedAt: startedAt, endsAt: endsAt)) }
        guard now.timeIntervalSince(endsAt) <= catchUpLimit else { return ([], nil) }
        var ticks = [Tick(setID: set.id, startedAt: startedAt, doneAt: endsAt, seconds: length)]
        var copy = content
        apply(ticks, to: &copy)
        var cursor = ref
        var boundary = endsAt
        while let next = copy.chainedPhase(after: cursor), let nextSet = copy.set(at: next), let nextLength = seconds(of: nextSet) {
            let end = boundary.addingTimeInterval(Double(nextLength))
            if end > now { return (ticks, Running(setID: nextSet.id, startedAt: boundary, endsAt: end)) }
            let tick = Tick(setID: nextSet.id, startedAt: boundary, doneAt: end, seconds: nextLength)
            ticks.append(tick)
            apply([tick], to: &copy)
            cursor = next
            boundary = end
        }
        return (ticks, nil)
    }

    /// Ticks the phases: done at their ends, started at their starts, with the seconds they ran.
    public static func apply(_ ticks: [Tick], to content: inout WorkoutContent) {
        for tick in ticks {
            content.updateSet(id: tick.setID) { set in
                guard !set.isDone else { return }
                set.isDone = true
                set.outcome = nil
                set.startedAt = tick.startedAt
                set.doneAt = tick.doneAt
                set.seconds = tick.seconds
            }
        }
    }

    /// The running phase (ending at `endsAt`) and every open phase chained after it in its segment,
    /// back to back with clock times; at most `limit` entries. Empty when the set isn't an open phase.
    public static func schedule(_ content: WorkoutContent, runningSetID: UUID, endsAt: Date, limit: Int = 12) -> [Scheduled] {
        guard limit > 0, let ref = content.locate(setID: runningSetID), let segment = content.liveSegment(ofBlock: ref.blockIndex),
              content.item(at: ref)?.phase != nil, let set = content.set(at: ref), !set.isClosed else { return [] }
        let steps = Dictionary(content.phaseSteps(of: segment).map { ($0.setID, $0) }, uniquingKeysWith: { first, _ in first })
        func entry(_ id: UUID, from start: Date, to end: Date) -> Scheduled? {
            guard let step = steps[id] else { return nil }
            return Scheduled(setID: id, kind: step.kind, title: step.title, round: step.round, roundCount: step.roundCount,
                             startsAt: start, endsAt: end)
        }
        let length = seconds(of: set) ?? 0
        guard let first = entry(set.id, from: endsAt.addingTimeInterval(-Double(length)), to: endsAt) else { return [] }
        var result = [first]
        var cursor = ref
        var boundary = endsAt
        while result.count < limit, let next = content.chainedPhase(after: cursor), let nextSet = content.set(at: next),
              let nextLength = seconds(of: nextSet) {
            let end = boundary.addingTimeInterval(Double(nextLength))
            guard let scheduled = entry(nextSet.id, from: boundary, to: end) else { break }
            result.append(scheduled)
            cursor = next
            boundary = end
        }
        return result
    }
}
