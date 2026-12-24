import Foundation

// The score's synced settings (in `SyncedSettings.extrasData`, no schema change). Neither is a Health
// value: whether a weight was typed, and the body-part switch.

extension SettingsExtras.Key {
    /// The person typed their body weight in George – so `bodyMassKg` isn't the 75 kg default.
    public static let bodyMassTyped = "bodyMass.typed"
    /// The fitness score includes the body part (default on).
    public static let fitnessIncludesBody = "fitness.includeBody"
}

extension SettingsExtras {
    /// Whether the body weight in George was typed; nil when George never recorded it (before 2.0 –
    /// `FitnessScore.BodyMass.fromSettings` then counts any value but 75 kg as typed). Set it to true
    /// whenever the person types a weight in Settings; nil removes the key.
    public var bodyMassTyped: Bool? {
        get { bool(Key.bodyMassTyped) }
        set {
            if let newValue { self.set(newValue, for: Key.bodyMassTyped) } else { remove(Key.bodyMassTyped) }
        }
    }

    /// "Include body measurements" in the fitness score; on unless switched off.
    public var fitnessIncludesBody: Bool {
        get { bool(Key.fitnessIncludesBody) ?? true }
        set { self.set(newValue, for: Key.fitnessIncludesBody) }
    }
}

// George 2.0 (owner decisions 2026-12-24): an optional sex for the score's tables ("Not set" by default) and body
// values typed in George – height, waist and body fat. These are George data and sync with the settings, but they
// count only in the full score on this device: the George-only score (exchange, partners) stays strength and
// consistency, and `Inputs.forGeorgeOnly()` leaves them out.

extension SettingsExtras.Key {
    /// The sex for the score's tables: "female" or "male"; absent = not set.
    public static let fitnessSex = "fitness.sex"
    /// Body values typed in George, with when they were typed (seconds since the reference date).
    public static let bodyHeightCm = "body.heightCm"
    public static let bodyHeightCmAt = "body.heightCm.at"
    public static let bodyWaistCm = "body.waistCm"
    public static let bodyWaistCmAt = "body.waistCm.at"
    public static let bodyFatPercent = "body.fatPercent"
    public static let bodyFatPercentAt = "body.fatPercent.at"
}

extension FitnessScore {
    /// A body value the person can type in George.
    public enum BodyField: String, CaseIterable, Identifiable, Sendable {
        case height, waist, bodyFat

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .height: return "Height"
            case .waist: return "Waist"
            case .bodyFat: return "Body fat"
            }
        }

        public var unit: String {
            switch self {
            case .height, .waist: return "cm"
            case .bodyFat: return "%"
            }
        }

        /// The values the score takes (the same ranges as its body part).
        public var validRange: ClosedRange<Double> {
            switch self {
            case .height: return 100...250
            case .waist: return 40...200
            case .bodyFat: return 3...70
            }
        }

        var key: String {
            switch self {
            case .height: return SettingsExtras.Key.bodyHeightCm
            case .waist: return SettingsExtras.Key.bodyWaistCm
            case .bodyFat: return SettingsExtras.Key.bodyFatPercent
            }
        }

        var dateKey: String {
            switch self {
            case .height: return SettingsExtras.Key.bodyHeightCmAt
            case .waist: return SettingsExtras.Key.bodyWaistCmAt
            case .bodyFat: return SettingsExtras.Key.bodyFatPercentAt
            }
        }
    }

    /// A typed body value and when it was typed.
    public struct TypedBodyValue: Equatable, Sendable {
        public var value: Double
        public var date: Date?

        public init(value: Double, date: Date? = nil) {
            self.value = value
            self.date = date
        }

        /// Whole days from when it was typed to `day` (0 the same day); nil when the date isn't known or is later.
        public func daysAgo(asOf day: Date, calendar: Calendar) -> Int? {
            guard let date else { return nil }
            let days = calendar.daysBetween(date, day)
            return days >= 0 ? days : nil
        }

        /// As a score input (origin `.george`); nil when it was typed after `day`.
        public func reading(asOf day: Date, calendar: Calendar) -> Sourced<Reading>? {
            if let date, calendar.startOfDay(for: date) > calendar.startOfDay(for: day) { return nil }
            return .george(Reading(value, daysAgo: daysAgo(asOf: day, calendar: calendar)))
        }
    }
}

extension SettingsExtras {
    /// The sex for the score's tables; nil = not set. Setting nil removes the key.
    public var fitnessSex: FitnessScore.Sex? {
        get { string(Key.fitnessSex).flatMap { FitnessScore.Sex(rawValue: $0.lowercased()) } }
        set {
            if let newValue { self.set(newValue.rawValue, for: Key.fitnessSex) } else { remove(Key.fitnessSex) }
        }
    }

    /// The typed value of `field`; nil when none was typed or the stored one is out of range.
    public func typedBody(_ field: FitnessScore.BodyField) -> FitnessScore.TypedBodyValue? {
        guard let value = number(field.key), value.isFinite, field.validRange.contains(value) else { return nil }
        return FitnessScore.TypedBodyValue(value: value, date: number(field.dateKey).map { Date(timeIntervalSinceReferenceDate: $0) })
    }

    /// Types `value` for `field` at `date`; nil removes it. A value outside the field's range is refused (false).
    @discardableResult
    public mutating func setTypedBody(_ field: FitnessScore.BodyField, _ value: Double?, at date: Date = Date()) -> Bool {
        guard let value else {
            remove(field.key)
            remove(field.dateKey)
            return true
        }
        guard value.isFinite, field.validRange.contains(value) else { return false }
        self.set((value * 10).rounded() / 10, for: field.key)
        self.set(date.timeIntervalSinceReferenceDate, for: field.dateKey)
        return true
    }

    /// Whether anything for the body inputs sheet is set (sex or a typed value).
    public var hasTypedBodyInputs: Bool {
        fitnessSex != nil || FitnessScore.BodyField.allCases.contains { typedBody($0) != nil }
    }
}

extension FitnessScore.Inputs {
    /// The George-only score's inputs: no Apple Health or Hera values, and no typed height, waist or body fat (those
    /// count only in the full score on this device). The body weight stays as George has it (typed or default).
    public func forGeorgeOnly() -> FitnessScore.Inputs {
        var copy = withoutHealthData()
        copy.heightCm = nil
        copy.waistCm = nil
        copy.bodyFatPercent = nil
        return copy
    }
}
