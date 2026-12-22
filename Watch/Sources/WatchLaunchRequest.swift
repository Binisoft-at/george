import Foundation
import AppIntents
import Observation

// "Start Next Workout" from the watch's Control Center, a Smart Stack control or the Action button.
// Compiled into the watch app and its widget extension (the control's button), so it never touches
// WatchConnector: it only asks, and Home answers with the start countdown.

/// Opens George with the countdown for the next workout; nothing starts without it.
struct OpenNextWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Next Workout"
    static let description = IntentDescription("Opens George with the countdown for today's planned workout, or the next one of your program.")
    static let supportedModes: IntentModes = .foreground

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        WatchLaunchRequest.shared.startNext += 1
        return .result()
    }
}

/// Requests made from outside the app (`OpenNextWorkoutIntent`), observed by Home: each new
/// `startNext` value asks for the next workout's countdown once.
@MainActor
@Observable
final class WatchLaunchRequest {
    static let shared = WatchLaunchRequest()

    var startNext = 0

    private init() {}
}
