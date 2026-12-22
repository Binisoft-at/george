import AppIntents
import SwiftUI
import WidgetKit

// Controls for Control Center, the Lock Screen and the Action Button. Their intents run in the app
// (Shared/WorkoutIntents.swift); the app reloads the Start control when its words change
// (WidgetBridge.publish), so it names the next workout.

/// Reads the app's widget snapshot – no work of its own.
struct NextWorkoutControlProvider: ControlValueProvider {
    var previewValue: StartControlLabel { .fallback }

    func currentValue() async throws -> StartControlLabel {
        StartControlLabel(snapshot: WidgetBridge.read())
    }
}

/// Start: opens George and starts the next workout, named on the control ("Start Upper Body", the
/// same as "Start my workout" with Siri), or opens the one running (`StartControlLabel`).
struct StartWorkoutControl: ControlWidget {
    static let kind = WidgetKinds.startControl

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: NextWorkoutControlProvider()) { value in
            ControlWidgetButton(action: StartNextWorkoutIntent()) {
                Label(value.title, systemImage: value.symbol)
            }
        }
        .displayName("Start Workout")
        .description("Starts your next workout in George, or opens the one running.")
    }
}

/// The live workout's big button from anywhere: starts the set that's due, or logs it as done. Runs
/// in the background (a `LiveActivityIntent`).
struct NextSetControl: ControlWidget {
    static let kind = WidgetKinds.nextSetControl

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: SetActionIntent()) {
                Label("Next Set", systemImage: "checkmark.circle.fill")
            } actionLabel: { isActive in
                if isActive { Text("Logging…") }
            }
        }
        .displayName("Next Set")
        .description("Starts the set that's due, or logs it as done.")
    }
}

/// Ends the current rest: the next set is due now.
struct SkipRestControl: ControlWidget {
    static let kind = WidgetKinds.skipRestControl

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: SkipRestIntent()) {
                Label("Skip Rest", systemImage: "forward.end.fill")
            } actionLabel: { isActive in
                if isActive { Text("Skipping…") }
            }
        }
        .displayName("Skip Rest")
        .description("Ends the current rest – the next set is due now.")
    }
}
