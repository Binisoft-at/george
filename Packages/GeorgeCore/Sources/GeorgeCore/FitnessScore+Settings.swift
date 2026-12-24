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
