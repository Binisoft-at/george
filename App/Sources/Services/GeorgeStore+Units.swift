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
        let version = history.version(self)
        var values = caches.units?.version == version ? (caches.units?.values ?? [:]) : [:]
        if let hit = values[interval] { return hit }
        var total = UnitCounts()
        for record in history.records(self) where record.date >= interval.start && record.date < interval.end {
            total += record.units
        }
        if values.count >= 32 { values.removeAll() }
        values[interval] = total
        caches.units = (version: version, values: values)
        return total
    }
}
