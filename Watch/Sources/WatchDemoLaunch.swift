import Foundation
import GeorgeCore

/// `-Demo -DemoScreen <name>` (the manual "Watch screens" workflow): a demo screen of a running workout shows the made-up
/// workout from `WatchDemo` – no phone link, no recording, no Health prompt. It arrives as from the
/// phone, just after launch; "live-launch" is there before the first frame, as a watch relaunched
/// mid-workout restores it from its cache. Any other launch, the "home" demo included, runs as always.
enum WatchDemoLaunch {
    /// The demo screen this launch names and its demo, if any.
    private static let launch: (name: String, demo: WatchDemo)? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-Demo"), let index = arguments.firstIndex(of: "-DemoScreen"), index + 1 < arguments.count else { return nil }
        let name = arguments[index + 1]
        guard let demo = WatchDemo.screen(name, now: Date()) else { return nil }
        return (name, demo)
    }()

    /// The demo this launch names, if any.
    static var demo: WatchDemo? { launch?.demo }

    static var isRunning: Bool { launch != nil }

    /// The live page the pages open on: the controls or Now Playing for their demos, else the workout.
    static var initialPane: WatchDemoPane {
        guard let launch else { return .workout }
        return WatchDemo.pane(for: launch.name)
    }

    /// At launch (the app's init): shows a "live-launch" demo now. True for every demo launch, so the
    /// phone link stays off.
    @MainActor
    static func applyAtLaunch() -> Bool {
        guard let demo else { return false }
        if demo.isRestoredAtLaunch { show(demo) }
        return true
    }

    /// Once the home screen is up: every other demo, a moment later, as the phone's update would come.
    @MainActor
    static func applyAfterLaunch() async {
        guard let demo, !demo.isRestoredAtLaunch else { return }
        try? await Task.sleep(for: .seconds(1))
        show(demo)
    }

    @MainActor
    private static func show(_ demo: WatchDemo) {
        let snapshot = demo.snapshot(at: Date())
        WatchConnector.shared.showDemo(snapshot)
        WorkoutManager.shared.showDemoMetrics(heartRate: demo.heartRate, activeEnergy: demo.activeEnergy)
        // "live-logged": the banner with Undo, as right after the Done that started its rest.
        if let name = launch?.name, let logged = WatchDemo.loggedSet(for: name) {
            WatchConnector.shared.showDemoLogged(LoggedSet(setID: logged.setID, exercise: logged.exercise, label: logged.label,
                                                           wasCurrent: true, restEndsAt: snapshot.live?.restEndsAt))
        }
    }
}
