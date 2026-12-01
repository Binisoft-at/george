import Foundation
import GeorgeCore

/// Gym and cardio units ("Gym 2 of 3 · Cardio 1 of 3" on Today and in Plan Week, the Stats tiles).
extension GeorgeStore {
    /// The units of the performed workouts dated in `interval` (start included, end not): a part
    /// counts once it was performed, a workout without parts as one of its kind (GeorgeCore
    /// `SessionRecord.units`). Read from the shared history index, so it stays synchronous; kept per
    /// interval until the history's records change (Today and Plan Week ask on every redraw).
    func unitCounts(in interval: DateInterval) -> UnitCounts {
        let history = SessionHistory.shared
        // At launch Today asks before the history is in (`SessionHistory.prewarm` reads it off the main
        // thread): only the interval's workouts are read here, not the whole log.
        guard history.isReady(self) else {
            let sessions = fetchSessions(datedFrom: interval.start).filter { $0.status.isPerformed && $0.date < interval.end }
            return StatsEngine.totals(of: sessions.map { $0.record() }, in: interval).units
        }
        let version = history.version(self)
        var values = caches.units?.version == version ? (caches.units?.values ?? [:]) : [:]
        if let hit = values[interval] { return hit }
        let total = StatsEngine.totals(of: history.records(self), in: interval).units
        if values.count >= 32 { values.removeAll() }
        values[interval] = total
        caches.units = (version: version, values: values)
        return total
    }
}
