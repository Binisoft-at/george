import Foundation
import BinisoftKit
import GeorgeCore
#if os(iOS)
import HealthKit
#endif

/// What the fitness score reads from Apple Health (`FitnessScore.HealthData`): cardio fitness (VO2max),
/// height, waist, body fat and body mass with their dates, biological sex, the birth year, the daily
/// recovery signals, the nights' sleep spans and the workouts of other apps.
///
/// Read live and kept in memory only. The values feed the full, on-device score – never the synced
/// store, the exchange files, a partner share or the George-only score. The Mac (no Apple Health)
/// returns `.none`.
extension HealthKitManager {
    /// How far back dated body values and VO2max are read.
    static let fitnessHistoryDays = 730

    /// Everything the score may use from Apple Health right now. Nothing when Health isn't available or
    /// George never asked for access; HRV, resting heart rate and sleep only while the recovery switch
    /// (`CoachPrefs.healthSignals`) is on.
    func fitnessData() async -> FitnessScore.HealthData {
        #if os(iOS)
        guard isAvailable, UserDefaults.standard.bool(forKey: Prefs.healthAsked) else { return .none }
        let calendar = Calendar.current
        let end = Date()
        let start = calendar.date(byAdding: .day, value: -Self.fitnessHistoryDays, to: calendar.startOfDay(for: end)) ?? end
        // Units made inside each read (as `loadSignals` does): nothing non-Sendable is shared between the reads.
        async let vo2 = datedValues(.vo2Max, unit: HKUnit(from: "ml/kg*min"), from: start, to: end)
        async let height = datedValues(.height, unit: .meterUnit(with: .centi), from: start, to: end)
        async let waist = datedValues(.waistCircumference, unit: .meterUnit(with: .centi), from: start, to: end)
        async let fat = datedValues(.bodyFatPercentage, unit: HKUnit.percent(), from: start, to: end)
        async let mass = datedValues(.bodyMass, unit: .gramUnit(with: .kilo), from: start, to: end)
        let usesSignals = CoachPrefs.healthSignals
        let sleepStart = calendar.date(byAdding: .day, value: -21, to: calendar.startOfDay(for: end)) ?? end
        async let sleepSamples = asleepSamples(from: sleepStart, to: end, enabled: usesSignals)
        let (vo2Values, heightValues, waistValues, fatValues, massValues, samples) = await (vo2, height, waist, fat, mass, sleepSamples)
        return FitnessScore.HealthData(
            vo2max: vo2Values,
            heightCm: heightValues,
            waistCm: waistValues,
            // HealthKit's percent unit is a fraction (0.21 = 21 %).
            bodyFatPercent: fatValues.map { FitnessScore.DatedValue(date: $0.date, value: $0.value * 100) },
            bodyMassKg: massValues,
            sex: fitnessSex(),
            birthYear: (try? healthStore.dateOfBirthComponents())?.year,
            signals: usesSignals ? healthSignals : [],
            sleep: FitnessScore.sleepSpans(samples, calendar: calendar),
            workouts: healthWorkouts,
            // Asked for access: other apps' workouts are read (none is a real answer, not missing data).
            readsWorkouts: true
        )
        #else
        return .none
        #endif
    }

    #if os(iOS)
    /// Biological sex from Apple Health – nil when not set, "other" or not allowed.
    private func fitnessSex() -> FitnessScore.Sex? {
        guard let value = try? healthStore.biologicalSex().biologicalSex else { return nil }
        switch value {
        case .female: return .female
        case .male: return .male
        default: return nil
        }
    }

    /// Every sample of a quantity between `start` and `end`, oldest first, in `unit` – at most the newest
    /// 5000 (a scale that weighs several times a day still keeps its latest values).
    private func datedValues(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from start: Date, to end: Date) async -> [FitnessScore.DatedValue] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 5000
        )
        do {
            let samples = try await descriptor.result(for: healthStore)
            return samples.reversed().compactMap { sample in
                let value = sample.quantity.doubleValue(for: unit)
                guard value.isFinite, value > 0 else { return nil }
                return FitnessScore.DatedValue(date: sample.endDate, value: value)
            }
        } catch {
            AppLog.warning("Fitness score, \(id.rawValue): \(error.localizedDescription)", category: "health")
            return []
        }
    }

    /// The asleep samples (all asleep stages) between `start` and `end`, with their source app; none
    /// when not `enabled`.
    private func asleepSamples(from start: Date, to end: Date, enabled: Bool) async -> [FitnessScore.SleepSample] {
        guard enabled else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)],
            limit: nil
        )
        guard let samples = try? await descriptor.result(for: healthStore) else { return [] }
        return samples.compactMap { sample in
            guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value),
                  HKCategoryValueSleepAnalysis.allAsleepValues.contains(value) else { return nil }
            return FitnessScore.SleepSample(start: sample.startDate, end: sample.endDate,
                                            source: sample.sourceRevision.source.bundleIdentifier)
        }
    }
    #endif
}
