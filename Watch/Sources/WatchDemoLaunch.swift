import Foundation
import GeorgeCore

/// `-Demo -DemoScreen <name>` (the manual "Watch screens" workflow): a demo screen of a running workout shows the made-up
/// workout from `WatchDemo` – no phone link, no recording, no Health prompt. It arrives as from the
/// phone, just after launch; "live-launch" is there before the first frame, as a watch relaunched
/// mid-workout restores it from its cache. Any other launch, the "home" demo included, runs as always.
@MainActor
enum WatchDemoLaunch {
    /// The demo this launch names, if any.
    static let demo: WatchDemo? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-Demo"), let index = arguments.firstIndex(of: "-DemoScreen"), index + 1 < arguments.count else { return nil }
        return WatchDemo.screen(arguments[index + 1], now: Date())
    }()

    static var isRunning: Bool { demo != nil }

    /// At launch (the app's init): shows a "live-launch" demo now. True for every demo launch, so the
    /// phone link stays off.
    static func applyAtLaunch() -> Bool {
        guard let demo else { return false }
        if demo.isRestoredAtLaunch { show(demo) }
        return true
    }

    /// Once the home screen is up: every other demo, a moment later, as the phone's update would come.
    static func applyAfterLaunch() async {
        guard let demo, !demo.isRestoredAtLaunch else { return }
        try? await Task.sleep(for: .seconds(1))
        show(demo)
    }

    private static func show(_ demo: WatchDemo) {
        WatchConnector.shared.showDemo(demo.snapshot(at: Date()))
        WorkoutManager.shared.showDemoMetrics(heartRate: demo.heartRate, activeEnergy: demo.activeEnergy)
    }
}
