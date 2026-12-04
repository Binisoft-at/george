import Foundation

/// What the exercise progress chart plots.
public enum ProgressMetric: String, CaseIterable, Sendable, Identifiable {
    case oneRepMax, topSet, volume, reps, seconds, band
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .oneRepMax: return "e1RM"
        case .topSet: return "Top set"
        case .volume: return "Volume"
        case .reps: return "Reps"
        case .seconds: return "Longest hold"
        case .band: return "Reps by band"
        }
    }

    /// One line on what the number means.
    public var explanation: String {
        switch self {
        case .oneRepMax: return "Estimated one-rep max of your best set – fair across rep ranges."
        case .topSet: return "Your heaviest set, whatever the reps."
        case .volume: return "Reps × weight of the working sets (both sides for one-arm or one-leg moves)."
        case .reps: return "Total reps of the sessions without added weight."
        case .seconds: return "Your longest hold."
        case .band: return "Reps of the working sets on the band you used – one line per band."
        }
    }
}

/// One session on the exercise progress chart.
public struct ProgressSample: Hashable, Sendable, Identifiable {
    public var id: UUID { sessionID }
    public var sessionID: UUID
    public var date: Date
    /// kg for e1RM, top set and volume; reps; or seconds.
    public var value: Double
    /// Reps of the top set ("80 kg × 5").
    public var reps: Int?
    /// Better than every earlier session (never the first one).
    public var isRecord: Bool
    /// `.band`: the band the reps were done on ("Heavy band") – the chart draws one line per band.
    public var series: String?

    public init(sessionID: UUID, date: Date, value: Double, reps: Int? = nil, isRecord: Bool = false, series: String? = nil) {
        self.sessionID = sessionID
        self.date = date
        self.value = value
        self.reps = reps
        self.isRecord = isRecord
        self.series = series
    }
}

/// Turns an exercise history into chart series that answer "am I getting stronger?": e1RM by default
/// (80 × 3 after 75 × 10 is not progress), sessions without weight as their own reps series, band
/// sessions as reps per band (never kg).
public enum ExerciseProgress {
    static func isWeighted(_ set: WorkoutSet) -> Bool {
        (set.effectiveWeight ?? 0) > 0 && (set.effectiveReps ?? 0) > 0
    }

    /// The metrics a history can show, the default first: band exercises → reps by band; weighted
    /// lifts → e1RM, top set, volume (plus reps when some sessions were done without weight);
    /// bodyweight → reps; holds → seconds.
    public static func metrics(for points: [ExercisePoint], mode: ExerciseMode) -> [ProgressMetric] {
        if mode == .time {
            return points.contains { ($0.bestSeconds ?? 0) > 0 } ? [.seconds] : []
        }
        var result: [ProgressMetric] = []
        if points.contains(where: { $0.usesBand && BandMeasure(sets: $0.sets)?.band != nil }) {
            result.append(.band)
        }
        if points.contains(where: { !$0.usesBand && $0.sets.contains { $0.kind != .warmup && isWeighted($0) } }) {
            result += [.oneRepMax, .topSet, .volume]
        }
        if points.contains(where: { bodyweightReps($0) != nil }) {
            result.append(.reps)
        }
        if result.isEmpty, points.contains(where: { ($0.bestSeconds ?? 0) > 0 }) {
            result.append(.seconds)
        }
        return result
    }

    /// Total reps of a session's working sets when none of them used weight (a band exercise: when
    /// none named a band); nil otherwise.
    public static func bodyweightReps(_ point: ExercisePoint) -> Int? {
        let working = point.sets.filter { $0.kind != .warmup }
        if point.usesBand {
            guard let measure = BandMeasure(sets: working), measure.band == nil else { return nil }
            return measure.reps
        }
        guard !working.contains(where: isWeighted) else { return nil }
        let reps = working.compactMap(\.effectiveReps).reduce(0, +)
        return reps > 0 ? reps : nil
    }

    /// One sample per session that has the metric, oldest first, with records marked.
    public static func samples(_ points: [ExercisePoint], metric: ProgressMetric) -> [ProgressSample] {
        if metric == .band { return bandSamples(points) }
        var result: [ProgressSample] = []
        var best = -Double.infinity
        for point in points.sorted(by: { $0.date < $1.date }) {
            guard let measured = value(of: point, metric: metric), measured.value > 0 else { continue }
            let isRecord = !result.isEmpty && measured.value > best + 0.0001
            best = max(best, measured.value)
            result.append(ProgressSample(sessionID: point.sessionID, date: point.date, value: measured.value,
                                         reps: measured.reps, isRecord: isRecord))
        }
        return result
    }

    static func value(of point: ExercisePoint, metric: ProgressMetric) -> (value: Double, reps: Int?)? {
        let weighted = point.usesBand ? [] : point.sets.filter { $0.kind != .warmup && isWeighted($0) }
        switch metric {
        case .oneRepMax:
            let best = weighted.map { StatsEngine.oneRepMax(weight: $0.effectiveWeight ?? 0, reps: $0.effectiveReps ?? 0) }.max()
            return best.map { (value: $0, reps: nil) }
        case .topSet:
            let top = weighted.max { lhs, rhs in
                ((lhs.effectiveWeight ?? 0), (lhs.effectiveReps ?? 0)) < ((rhs.effectiveWeight ?? 0), (rhs.effectiveReps ?? 0))
            }
            guard let top else { return nil }
            return (value: top.effectiveWeight ?? 0, reps: top.effectiveReps)
        case .volume:
            // The point's working volume (× 2 for each-side moves) – the finish screen's number.
            return point.volume > 0 ? (value: point.volume, reps: nil) : nil
        case .reps:
            return bodyweightReps(point).map { (value: Double($0), reps: nil) }
        case .seconds:
            return point.bestSeconds.map { (value: Double($0), reps: nil) }
        case .band:
            return BandMeasure(sets: point.sets).flatMap { $0.band == nil ? nil : (value: Double($0.reps), reps: $0.reps) }
        }
    }

    /// The best of a series (the chart's "Best"): the highest value – for bands the strongest session
    /// that compares with the latest one, so a heavier named band beats more reps on a lighter one and
    /// colours or custom bands only count against the same band.
    public static func best(of samples: [ProgressSample], metric: ProgressMetric) -> ProgressSample? {
        guard metric == .band else { return samples.max { $0.value < $1.value } }
        func measure(_ sample: ProgressSample) -> BandMeasure {
            let band = sample.series.map { BandLevel.parse($0) ?? BandLevel(label: $0, scale: .custom) }
            return BandMeasure(band: band, reps: sample.reps ?? Int(sample.value))
        }
        guard let latest = samples.last.map(measure) else { return nil }
        return samples.filter { measure($0).isComparable(with: latest) }
            .max { measure($1).direction(from: measure($0)) == .up }
    }

    /// Band sessions: the reps on the session's top band (`BandMeasure`), labelled by that band. A
    /// record beats every earlier session it can be compared with – a heavier named band, or more
    /// reps on the same band.
    static func bandSamples(_ points: [ExercisePoint]) -> [ProgressSample] {
        var result: [ProgressSample] = []
        var earlier: [BandMeasure] = []
        for point in points.sorted(by: { $0.date < $1.date }) where point.usesBand {
            guard let measure = BandMeasure(sets: point.sets), let band = measure.band else { continue }
            let comparable = earlier.filter { measure.isComparable(with: $0) }
            let isRecord = !comparable.isEmpty && comparable.allSatisfy { measure.direction(from: $0) == .up }
            earlier.append(measure)
            result.append(ProgressSample(sessionID: point.sessionID, date: point.date, value: Double(measure.reps),
                                         reps: measure.reps, isRecord: isRecord, series: band.text))
        }
        return result
    }
}
