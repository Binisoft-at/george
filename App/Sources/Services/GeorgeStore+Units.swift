import Foundation
import GeorgeCore

/// Gym and cardio units ("Gym 2 of 3 · Cardio 1 of 3" on Today and in Plan Week, the Stats tiles).
extension GeorgeStore {
    /// The units of the performed workouts dated in `interval` (start included, end not): a part
    /// counts once it was performed, a workout without parts as one of its kind (GeorgeCore
    /// `SessionRecord.units`). Read from the shared history index, so it stays synchronous.
    func unitCounts(in interval: DateInterval) -> UnitCounts {
        var total = UnitCounts()
        for record in SessionHistory.shared.records(self) where record.date >= interval.start && record.date < interval.end {
            total = total + record.units
        }
        return total
    }
}
