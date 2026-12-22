import AppIntents
import GeorgeCore
import SwiftUI
import WidgetKit

/// George's widget extension: Home and Lock Screen widgets (they read the small snapshot the app
/// writes to the shared App Group, see WidgetBridge), the running workout's Live Activity, and the
/// controls for Control Center, the Lock Screen and the Action Button (WorkoutControls.swift).
///
/// The widgets' views live in Shared/WidgetViews, which the iPhone app compiles too for its widget
/// gallery; this target keeps the configurations, the timelines and the previews.
@main
struct GeorgeWidgetBundle: WidgetBundle {
    var body: some Widget {
        NextWorkoutWidget()
        StreakWidget()
        WorkoutShortcutWidget()
        WorkoutLiveActivity()
        StartWorkoutControl()
        NextSetControl()
        SkipRestControl()
    }
}
