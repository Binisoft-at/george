import Foundation
import GeorgeCore

/// `-Demo -DemoScreen <name>` (CI screenshots): a demo screen of a running workout shows the made-up
/// workout from `WatchDemo` – no phone link, no recording, no Health prompt. Any other launch, the
/// "home" demo included, runs as always.
@MainActor
enum WatchDemoLaunch {
    /// The demo this launch names, if any.
    static let demo: WatchDemo? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-Demo"), let index = arguments.firstIndex(of: "-DemoScreen"), index + 1 < arguments.count else { return nil }
        return WatchDemo.screen(arguments[index + 1], now: Date())
    }()

    static var isRunning: Bool { demo != nil }

    /// Shows the demo; true when this launch is one.
    static func apply() -> Bool {
        guard let demo else { return false }
        WatchConnector.shared.showDemo(demo.live)
        WorkoutManager.shared.showDemoMetrics(heartRate: demo.heartRate, activeEnergy: demo.activeEnergy)
        return true
    }
}
