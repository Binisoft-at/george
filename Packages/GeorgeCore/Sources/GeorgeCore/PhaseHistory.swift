import Foundation

/// A session in which an exercise ran as cardio phases (the bike of a cardio part): shown in the
/// exercise's history as the part's summary, since phases have no sets, records or e1RM.
public struct PhaseHistoryPoint: Hashable, Sendable, Identifiable {
    public var sessionID: UUID
    public var date: Date
    /// The part's phases as planned: "8 warm-up · 4 × 4 hard, 3 recovery between · 5 cool-down · 38 min".
    public var summary: String
    /// Seconds of this exercise's phases that were done (a stopped phase with the time it ran).
    public var doneSeconds: Int

    public var id: UUID { sessionID }
}

extension StatsEngine {
    /// The sessions that ran `exerciseKey` as cardio phases, oldest first – only those where one of
    /// its phases was done or stopped.
    public static func phaseHistory(of exerciseKey: String, in sessions: [SessionRecord]) -> [PhaseHistoryPoint] {
        var points: [PhaseHistoryPoint] = []
        for session in sessions.sorted(by: { $0.date < $1.date }) {
            let content = session.content
            var done = 0
            var part: WorkoutPart?
            var found = false
            for b in content.blocks.indices {
                for item in content.blocks[b].items where item.phase != nil && item.exerciseKey == exerciseKey {
                    for set in item.sets where set.isDone || set.outcome == .stopped {
                        found = true
                        part = part ?? content.part(ofBlock: b)
                        done += set.isDone ? set.effectiveSeconds ?? 0 : set.seconds ?? 0
                    }
                }
            }
            guard found, let summary = content.cardioSummary(part: part ?? .cardio) else { continue }
            points.append(PhaseHistoryPoint(sessionID: session.id, date: session.date, summary: summary, doneSeconds: done))
        }
        return points
    }
}
