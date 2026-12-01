import Foundation

// Band exercises are compared by band and reps, never by weight (owner correction 1): on the named
// scale a heavier band beats more reps on a lighter one; colours and custom bands have no order, so
// only sets on the same band compare. Kilograms typed on a band exercise never make an e1RM, a top
// set or a volume.

extension WorkoutSet {
    /// The band this set used (the actual one, else the planned one) on a band exercise. Text that is
    /// no named level or colour is a band of its own ("#3", "mini band"); nil without load text.
    public var bandLevel: BandLevel? {
        guard let text = effectiveLoad?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return BandLevel.parse(text) ?? BandLevel(label: text, scale: .custom)
    }
}

extension BandLevel {
    /// What compares with what: the whole named scale, or one colour or custom label.
    var comparisonGroup: String {
        switch scale {
        case .named: return "named"
        case .colour, .custom: return "\(scale.rawValue):\(label.lowercased())"
        }
    }

    /// Whether two bands are the same for comparisons (colours and custom labels ignore case).
    func isSameBand(as other: BandLevel) -> Bool {
        comparisonGroup == other.comparisonGroup && rank == other.rank
    }
}

/// One session of a band exercise as it is compared: the top band and the reps of the working sets
/// on it. `band` is nil when no set named a band (then it compares by reps, like bodyweight).
public struct BandMeasure: Hashable, Sendable {
    public var band: BandLevel?
    public var reps: Int

    public init(band: BandLevel?, reps: Int) {
        self.band = band
        self.reps = reps
    }

    /// From the done working sets: on the named scale the heaviest band used, else the band with the
    /// most reps; the reps are the total done on that band. Nil without reps.
    public init?(sets: [WorkoutSet]) {
        let done = sets.filter { $0.isDone && $0.kind != .warmup && ($0.effectiveReps ?? 0) > 0 }
        let banded = done.filter { $0.bandLevel != nil }
        guard !banded.isEmpty else {
            let total = done.compactMap(\.effectiveReps).reduce(0, +)
            guard total > 0 else { return nil }
            self.init(band: nil, reps: total)
            return
        }
        func reps(on band: BandLevel) -> Int {
            banded.filter { $0.bandLevel.map { $0.isSameBand(as: band) } == true }.compactMap(\.effectiveReps).reduce(0, +)
        }
        let bands = banded.compactMap(\.bandLevel)
        let top = bands.filter { $0.scale == .named }.max { ($0.rank ?? 0) < ($1.rank ?? 0) }
            ?? bands.max { reps(on: $0) < reps(on: $1) }
        guard let top else { return nil }
        self.init(band: top, reps: reps(on: top))
    }

    /// Whether `other` is on a band this one can be compared with (both without a band, both on the
    /// named scale, or the same colour or custom band).
    public func isComparable(with other: BandMeasure) -> Bool {
        switch (band, other.band) {
        case (nil, nil): return true
        case let (lhs?, rhs?): return lhs.comparisonGroup == rhs.comparisonGroup
        default: return false
        }
    }

    /// Up, same or down from `before`; nil when the two can't be compared. On the named scale the band
    /// decides first, then the reps.
    public func direction(from before: BandMeasure) -> ExerciseComparison.Direction? {
        guard isComparable(with: before) else { return nil }
        let rankNow = band?.rank ?? 0
        let rankBefore = before.band?.rank ?? 0
        if rankNow != rankBefore { return rankNow > rankBefore ? .up : .down }
        if reps == before.reps { return .same }
        return reps > before.reps ? .up : .down
    }
}

extension StatsEngine {
    /// A record value that orders by band first: rank × 1 000 + reps on the named scale, the reps
    /// otherwise (colours and custom bands get a record each, see `PersonalRecord.id`).
    static func bandRecordValue(band: BandLevel, reps: Int) -> Double {
        Double((band.scale == .named ? (band.rank ?? 0) * 1000 : 0) + reps)
    }
}
