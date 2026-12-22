import SwiftUI
import GeorgeCore

/// The set whose label was tapped on the metrics page.
struct SetLogTarget: Identifiable {
    let exerciseName: String
    let workoutSet: WatchSet
    let number: Int
    let setCount: Int
    /// The plan's current set (only then "Can't finish?" is offered).
    let isCurrent: Bool
    /// A band exercise (the phone's `usesBand`): its load is a band level, never a lighter weight.
    var usesBand = false

    var id: UUID { workoutSet.id }
}

/// Weights on the unit's grid (2.5 kg / 5 lb), shown in the user's unit.
enum WeightStep {
    /// kg in the display unit, rounded to 0.01 (so 61.235 kg reads as 135 lb).
    static func display(_ kg: Double, unit: WeightUnit) -> Double {
        (unit.fromKilograms(kg) * 100).rounded() / 100
    }

    /// The next grid weight above `value`.
    static func up(from value: Double, unit: WeightUnit) -> Double {
        (steps(value, unit.increment).rounded(.down) + 1) * unit.increment
    }

    /// `count` grid steps below `value` (60 → 57.5 → 55 kg), never below zero.
    static func down(from value: Double, by count: Int, unit: WeightUnit) -> Double {
        max(0, (steps(value, unit.increment).rounded(.up) - Double(count)) * unit.increment)
    }

    /// The grid weight nearest `value` (the Digital Crown's stops), never below zero.
    static func nearest(_ value: Double, unit: WeightUnit) -> Double {
        max(0, steps(value, unit.increment).rounded() * unit.increment)
    }

    /// `value / step`, snapped to a whole number when it is only off by rounding noise.
    private static func steps(_ value: Double, _ step: Double) -> Double {
        let raw = value / step
        let whole = raw.rounded()
        return abs(raw - whole) < 0.001 ? whole : raw
    }
}

/// Log what was really done: reps on a wheel, the weight with − / + or the Digital Crown (tap the
/// number to give it the Crown), then Done. "Can't finish?" counts the reps done and continues
/// lighter (a drop set on the phone).
struct SetLogSheet: View {
    let target: SetLogTarget
    let unit: WeightUnit
    let kind: WorkoutKind
    @Environment(WatchConnector.self) private var connector
    @Environment(\.dismiss) private var dismiss
    @State private var reps: Int
    /// In `unit`.
    @State private var weight: Double
    /// The Crown's value for the weight, kept equal to `weight` (snapped to the unit's grid).
    @State private var crownWeight: Double
    /// Which column the Digital Crown turns.
    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case reps, weight
    }

    private let initialReps: Int
    private let initialWeight: Double

    init(target: SetLogTarget, unit: WeightUnit, kind: WorkoutKind) {
        self.target = target
        self.unit = unit
        self.kind = kind
        let startReps = max(0, target.workoutSet.reps ?? target.workoutSet.targetReps ?? 8)
        let startWeight = WeightStep.display(target.workoutSet.weightKg ?? 0, unit: unit)
        initialReps = startReps
        initialWeight = startWeight
        _reps = State(initialValue: startReps)
        _weight = State(initialValue: startWeight)
        _crownWeight = State(initialValue: startWeight)
    }

    private var tracksReps: Bool {
        target.workoutSet.isTimed != true && (target.workoutSet.reps != nil || target.workoutSet.targetReps != nil)
    }

    private var tracksWeight: Bool { target.workoutSet.weightKg != nil }

    private var repRange: ClosedRange<Int> { 0...max(50, initialReps + 10) }

    /// The Crown's top: 300 kg (in the unit), or twice the planned weight for anything heavier.
    private var maxWeight: Double { max(unit.fromKilograms(300), initialWeight * 2) }

    /// "Set 2 of 4 · planned 8 × 60": the plan beside the number while the set is open.
    private var header: String {
        let position = "Set \(target.number) of \(target.setCount)"
        guard !target.workoutSet.isDone else { return position }
        let plannedReps = tracksReps ? (target.workoutSet.targetReps ?? target.workoutSet.reps) : nil
        let plannedWeight = tracksWeight && initialWeight > 0 ? Format.number(initialWeight) : nil
        let planned: String?
        switch (plannedReps, plannedWeight) {
        case let (count?, load?): planned = "\(count) × \(load)"
        case let (count?, nil): planned = "\(count) reps"
        case let (nil, load?): planned = "\(load) \(unit.rawValue)"
        case (nil, nil): planned = nil
        }
        return [position, planned.map { "planned \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// "Last 8 × 57.5 kg", for the set that's due.
    private var lastTime: String? {
        guard target.isCurrent, let text = connector.live?.dueLastTime, !text.isEmpty else { return nil }
        return text
    }

    /// One and two steps lighter than the weight on the stepper.
    private var lighterWeights: [Double] {
        [1, 2].map { WeightStep.down(from: weight, by: $0, unit: unit) }.filter { $0 > 0 && $0 < weight }
    }

    private var canLowerWeight: Bool {
        target.isCurrent && !target.usesBand && tracksReps && tracksWeight && !lighterWeights.isEmpty
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 6) {
                VStack(spacing: 0) {
                    Text(header)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    if let lastTime {
                        Text(lastTime)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if tracksReps || tracksWeight {
                    HStack(spacing: 6) {
                        if tracksReps { repsWheel }
                        if tracksWeight { weightStepper }
                    }
                    // The brand border marks the column the Crown turns, not the system's green ring.
                    .focusEffectDisabled()
                    .frame(maxHeight: .infinity)
                    // The wheel gives up height first: the header, Done and "Can't finish?" stay
                    // on screen on the smallest watch at the largest text size.
                    .layoutPriority(-1)
                } else {
                    Text(target.workoutSet.label)
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxHeight: .infinity)
                        .layoutPriority(-1)
                }
                Button(action: log) {
                    Label("Done", systemImage: "checkmark")
                }
                .buttonStyle(CapsuleButtonStyle(fill: .brand, foreground: .onBrand))
                .handGestureShortcut(.primaryAction)
                if canLowerWeight {
                    NavigationLink {
                        LowerWeightView(reps: reps, weights: lighterWeights, unit: unit, kind: kind, onLower: lower)
                    } label: {
                        // An option in the action colour's words (no fill: Done is the one primary).
                        Text("Can't finish? Lower the weight")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.brand)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle(target.exerciseName)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        // The Crown turns the weight from the number, kept on the unit's grid both ways.
        .onChange(of: crownWeight) { _, newValue in
            let snapped = WeightStep.nearest(newValue, unit: unit)
            if abs(snapped - weight) > 0.001 { weight = snapped }
        }
        .onChange(of: weight) { _, newValue in
            if abs(crownWeight - newValue) > 0.001 { crownWeight = newValue }
        }
        .onAppear {
            // The Crown starts on the reps wheel, or on the weight when there are no reps.
            guard focus == nil else { return }
            if tracksReps {
                focus = .reps
            } else if tracksWeight {
                focus = .weight
            }
        }
    }

    private var repsWheel: some View {
        VStack(spacing: 0) {
            Picker("Reps", selection: $reps) {
                ForEach(repRange, id: \.self) { value in
                    Text("\(value)")
                        .font(.title2.weight(.semibold))
                        .tag(value)
                }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            .focused($focus, equals: .reps)
            Text("reps")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .overlay { focusBorder(focus == .reps) }
    }

    private var weightStepper: some View {
        VStack(spacing: 2) {
            stepButton(systemImage: "plus", label: "More weight") {
                setWeight(WeightStep.up(from: weight, unit: unit))
            }
            // The number, not the column, takes the Crown: the − / + buttons stay plain taps.
            Text(Format.number(weight))
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .focusable()
                .focused($focus, equals: .weight)
                .digitalCrownRotation($crownWeight, from: 0, through: maxWeight, by: unit.increment, sensitivity: .low,
                                      isContinuous: false, isHapticFeedbackEnabled: true)
            Text(unit.rawValue)
                .font(.caption2)
                .foregroundStyle(.secondary)
            stepButton(systemImage: "minus", label: "Less weight") {
                setWeight(WeightStep.down(from: weight, by: 1, unit: unit))
            }
        }
        .frame(maxWidth: .infinity)
        .overlay { focusBorder(focus == .weight) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Weight \(Format.number(weight)) \(unit.rawValue)"))
    }

    /// The column the Crown turns.
    private func focusBorder(_ isFocused: Bool) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .stroke(Color.brand, lineWidth: 2)
            .opacity(isFocused ? 1 : 0)
            .allowsHitTesting(false)
    }

    /// − / +: the stepper and the Crown move together.
    private func setWeight(_ value: Double) {
        weight = value
        crownWeight = value
    }

    private func stepButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.bold))
                .frame(minHeight: 36)
        }
        .buttonStyle(ChipButtonStyle())
        .accessibilityLabel(Text(label))
    }

    /// Sends what was done; an untouched weight stays nil so the planned kg is kept exactly.
    private func log() {
        let loggedReps = tracksReps ? reps : nil
        let weightChanged = tracksWeight && abs(weight - initialWeight) > 0.001
        connector.perform(.completeSet(id: target.workoutSet.id, reps: loggedReps, weightKg: weightChanged ? unit.toKilograms(weight) : nil))
        dismiss()
    }

    private func lower(to newWeight: Double) {
        connector.perform(.dropWeight(setID: target.workoutSet.id, repsDone: reps, newWeightKg: unit.toKilograms(newWeight)))
        dismiss()
    }
}

/// "Can't finish?": the reps done count, then on with a lighter weight.
private struct LowerWeightView: View {
    let reps: Int
    let weights: [Double]
    let unit: WeightUnit
    let kind: WorkoutKind
    let onLower: (Double) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text("\(reps) reps done. Go on with:")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                // One step lighter is the one filled choice; two steps is there, quieter.
                ForEach(Array(weights.enumerated()), id: \.offset) { index, weight in
                    Button {
                        onLower(weight)
                    } label: {
                        Text("\(Format.number(weight)) \(unit.rawValue)")
                    }
                    .buttonStyle(index == 0 ? CapsuleButtonStyle(fill: .brand, foreground: .onBrand)
                                            : CapsuleButtonStyle(fill: Color.white.opacity(0.18), foreground: .white))
                }
                Text("Change the reps on the previous screen.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .navigationTitle("Lower weight")
    }
}
