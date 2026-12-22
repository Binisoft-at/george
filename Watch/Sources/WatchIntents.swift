import AppIntents
import Foundation
import HealthKit
import GeorgeCore

// The watch app's own App Intents: the Apple Watch Ultra Action button (start a workout, then Next
// Set; Action + side button pause and resume) and Siri on the watch. They live in the app, never in
// an extension, as the Action button requires.

// MARK: - Workouts

/// A workout the watch can start: one of `WatchStartResolver`'s choices from the phone's last
/// snapshot, or "Next workout", which picks today's planned one (else the suggested template) when it
/// runs – the Action button's default, so a press always starts what Home's card shows.
struct WatchWorkoutEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Workout"
    static let defaultQuery = WatchWorkoutQuery()

    /// A `WatchStartChoice` id ("session-<id>", "template-<id>") or `nextID`.
    var id: String
    var title: String
    var subtitle: String
    var symbol: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)",
                              image: DisplayRepresentation.Image(systemName: symbol, isTemplate: true))
    }

    static let nextID = "next"

    static let next = WatchWorkoutEntity(id: nextID, title: "Next workout", subtitle: "Today's plan or the suggested workout",
                                         symbol: "figure.strengthtraining.traditional")

    init(id: String, title: String, subtitle: String, symbol: String) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
    }

    init(_ choice: WatchStartChoice) {
        self.init(id: choice.id, title: choice.title, subtitle: choice.subtitle, symbol: choice.kind.symbol)
    }

    /// "Next workout", then each workout the phone's last snapshot offers to start (read from the
    /// cache on disk, so any thread can ask).
    static func all() -> [WatchWorkoutEntity] {
        [next] + choices().map { WatchWorkoutEntity($0) }
    }

    /// What `id` starts now: "Next workout" resolves to the next choice, else the first template.
    static func choice(for id: String) -> WatchStartChoice? {
        let startable = choices()
        guard id == nextID else { return startable.first { $0.id == id } }
        return startable.first(where: \.isNext) ?? startable.first { $0.id.hasPrefix("template-") } ?? startable.first
    }

    private static func choices() -> [WatchStartChoice] {
        WatchStartResolver.choices(snapshot: WatchConnector.cachedSnapshot()).filter { $0.command != nil }
    }
}

struct WatchWorkoutQuery: EntityQuery {
    init() {}

    func entities(for identifiers: [String]) async throws -> [WatchWorkoutEntity] {
        let all = WatchWorkoutEntity.all()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    func suggestedEntities() async throws -> [WatchWorkoutEntity] {
        WatchWorkoutEntity.all()
    }
}

// MARK: - Action button

/// The Action button's first press (and "Start a workout in George"): starts the HealthKit recording
/// at once, as the system expects within 30 seconds, then asks the phone for the George workout. A
/// start the phone never answers throws that recording away (`WatchConnector.requestStart`).
struct StartGeorgeWorkoutIntent: StartWorkoutIntent {
    static let title: LocalizedStringResource = "Start Workout"
    static let description = IntentDescription("Starts your next George workout: today's planned one or the suggested template.")

    @Parameter(title: "Workout")
    var workoutStyle: WatchWorkoutEntity

    init() {
        workoutStyle = .next
    }

    /// The workouts Settings > Action Button offers under First Press.
    static var suggestedWorkouts: [StartGeorgeWorkoutIntent] {
        WatchWorkoutEntity.all().map { entity in
            var intent = StartGeorgeWorkoutIntent()
            intent.workoutStyle = entity
            return intent
        }
    }

    var displayRepresentation: DisplayRepresentation {
        workoutStyle.displayRepresentation
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let connector = WatchConnector.shared
        let manager = WorkoutManager.shared
        // A workout already running or starting: the app opens on it, nothing new starts.
        guard connector.live == nil, connector.startRequest == nil, !manager.phase.isActive,
              let choice = WatchWorkoutEntity.choice(for: workoutStyle.id), let command = choice.command else {
            return .result()
        }
        manager.start(configuration: choice.kind.healthConfiguration(), sessionID: nil, title: choice.title)
        connector.requestStart(command, title: choice.title, recordsHere: true)
        guard connector.startRequest != nil else {
            // Not sent after all: no recording without its workout.
            manager.discardUnmatchedRecording()
            return .result()
        }
        // HealthKit starts the session right after its (already granted) authorization: wait a
        // moment for it, but never long – a first-time Health prompt only shows once this returns.
        var waited = 0
        while manager.phase == .starting, waited < 25 {
            try? await Task.sleep(for: .milliseconds(200))
            waited += 1
        }
        // The next press is Next Set.
        return .result(actionButtonIntent: WatchPrimaryActionIntent())
    }
}

/// The Action button during a workout (and "Next set in George"): Resume while paused, Start while
/// the set waits for it, otherwise Done for the set that's due – as the live pages' primary. With
/// every set done it only clicks: Finish asks for the effort on the watch.
struct WatchPrimaryActionIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Set"
    static let description = IntentDescription("Starts the set that's waiting or logs the set that's due as planned.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        WatchConnector.shared.performPrimaryAction()
        return .result()
    }
}

/// Action button + side button during a workout.
struct GeorgePauseIntent: PauseWorkoutIntent {
    static let title: LocalizedStringResource = "Pause Workout"

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        // George's workout pauses on the phone too; a recording without one pauses here only.
        if WatchConnector.shared.live != nil {
            WatchConnector.shared.perform(.pause)
        } else {
            WorkoutManager.shared.pause()
        }
        return .result()
    }
}

/// Action button + side button while paused.
struct GeorgeResumeIntent: ResumeWorkoutIntent {
    static let title: LocalizedStringResource = "Resume Workout"

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        if WatchConnector.shared.live != nil {
            WatchConnector.shared.perform(.resume)
        } else {
            WorkoutManager.shared.resume()
        }
        return .result()
    }
}

/// Sets the Action button's next press during a workout.
enum WatchActionButton {
    /// Called when a new George workout arrives, also one started on the phone: the Action button
    /// then does Next Set (a workout started by its own press already set that).
    static func donateNextSet() async {
        guard !WatchDemoLaunch.isRunning else { return }
        _ = try? await StartGeorgeWorkoutIntent().donate(result: .result(actionButtonIntent: WatchPrimaryActionIntent()))
    }
}

// MARK: - Siri

/// Siri on the watch (English only, as on the phone).
struct GeorgeWatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartGeorgeWorkoutIntent(),
            phrases: [
                "Start a workout in \(.applicationName)",
                "Start my workout in \(.applicationName)",
            ],
            shortTitle: "Start Workout",
            systemImageName: "figure.strengthtraining.traditional"
        )
        AppShortcut(
            intent: WatchPrimaryActionIntent(),
            phrases: [
                "Next set in \(.applicationName)",
            ],
            shortTitle: "Next Set",
            systemImageName: "checkmark.circle"
        )
    }
}
