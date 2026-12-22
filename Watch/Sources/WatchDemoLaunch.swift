import Foundation
import GeorgeCore

/// `-Demo -DemoScreen <name>` (the "Watch screens" workflow and the CI screenshots): a demo screen
/// shows the made-up workout from `WatchDemo` – no phone link, no recording, no Health prompt. It
/// arrives as from the phone, just after launch; "live-launch" is there before the first frame, as a
/// watch relaunched mid-workout restores it from its cache. "home" is Home with the demo plan and
/// streak; "home-countdown" adds the 3-2-1 held at 3, "finish-local" the watch's own finish summary.
/// Any other launch runs as always.
enum WatchDemoLaunch {
    /// The demo screen this launch names and its demo, if any.
    private static let launch: (name: String, demo: WatchDemo)? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-Demo"), let index = arguments.firstIndex(of: "-DemoScreen"), index + 1 < arguments.count else { return nil }
        let name = arguments[index + 1]
        // "home": the countdown demo's Home (its plan and streak) with nothing presented.
        guard let demo = WatchDemo.screen(name == "home" ? "home-countdown" : name, now: Date()) else { return nil }
        return (name, demo)
    }()

    /// The demo this launch names, if any.
    static var demo: WatchDemo? { launch?.demo }

    static var isRunning: Bool { launch != nil }

    /// "home-countdown": Home presents the countdown for its card's workout, held at 3 (never starts).
    static var holdsCountdown: Bool { launch?.name == "home-countdown" }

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
        // "finish-local": the summary the watch makes at a Finish there, already in Apple Health.
        if let summary = demo.localFinish(at: Date()) {
            WatchConnector.shared.showDemoFinish(summary)
            WorkoutManager.shared.showDemoSave(.saved(healthWorkoutID: UUID()), sessionID: summary.sessionID)
        }
    }
}
