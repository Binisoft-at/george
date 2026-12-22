import AppIntents
import SwiftUI
import WidgetKit

// The watch's Control Center (and Smart Stack) control. Its button runs `OpenNextWorkoutIntent` in
// the app, which answers with Home's start countdown – never a start without it. The watch app
// reloads the control when its words change (`ComplicationBridge.write`).

/// The control's words: "Workout" while one runs, else the next workout's name, else "George".
struct WatchNextValue: Equatable, Sendable {
    var title: String
    var symbol: String

    static let fallback = WatchNextValue(title: "George", symbol: "figure.strengthtraining.traditional")

    init(title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    init(data: ComplicationData?) {
        if let live = data?.live {
            self.init(title: "Workout", symbol: live.symbol)
        } else if let next = data?.next {
            self.init(title: next.title, symbol: next.symbol)
        } else {
            self.init(title: Self.fallback.title, symbol: Self.fallback.symbol)
        }
    }
}

/// Reads what the watch app wrote for the complications – no work of its own.
struct WatchNextValueProvider: ControlValueProvider {
    var previewValue: WatchNextValue { .fallback }

    func currentValue() async throws -> WatchNextValue {
        WatchNextValue(data: ComplicationBridge.read())
    }
}

/// Start Workout: opens George with the countdown for the next workout, or on the one running.
struct WatchStartControl: ControlWidget {
    static let kind = ComplicationBridge.controlKind

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: WatchNextValueProvider()) { value in
            ControlWidgetButton(action: OpenNextWorkoutIntent()) {
                Label(value.title, systemImage: value.symbol)
            }
        }
        .displayName("Start Workout")
        .description("Opens George with the countdown for your next workout, or the workout that's running.")
    }
}
