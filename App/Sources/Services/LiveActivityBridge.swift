import Foundation
import BinisoftKit
import GeorgeCore
#if os(iOS) && canImport(ActivityKit)
import ActivityKit
#endif

/// Mirrors the running workout to the Lock Screen / Dynamic Island (Live Activity) and keeps the
/// Home Screen widgets current. The controller calls `start`, `update` and `end` with the same
/// state it sends to the watch.
///
/// Countdowns and the workout clock are dates the system animates by itself, so the activity is only
/// updated when its content really changes (a set logged, a rest started or extended, pause/resume).
@MainActor
final class LiveActivityBridge {
    static let shared = LiveActivityBridge()

    /// Screenshot and demo runs never touch the Lock Screen or the widgets.
    private let isEnabled = !LaunchOptions.current.isDemo
    /// The session the widgets were last refreshed for (nil: none running).
    private var widgetSessionID: UUID?
    private var widgetRefresh: Task<Void, Never>?

    #if os(iOS) && canImport(ActivityKit)
    private var activity: Activity<WorkoutActivityAttributes>?
    private var lastContent: WorkoutActivityAttributes.ContentState?
    /// Updates run one after the other, so an older state never overtakes a newer one.
    private var updateChain: Task<Void, Never>?
    /// The user swiped the activity away: don't bring it back for this workout.
    private var dismissedSessionID: UUID?
    /// Requests fail while the app is in the background (e.g. a start from the watch); retry later.
    private var lastFailedRequest: Date?
    /// Activities ending as a "Workout saved" card. Ends are queued, so such a card may still read
    /// as active for a moment – the cleanup after Finish must not take it away.
    private var savedCardIDs: Set<String> = []
    /// How long the "Workout saved" card stays on the Lock Screen.
    private static let savedCardTime: TimeInterval = 15 * 60
    #endif

    func start(_ state: WatchLiveState?) {
        guard isEnabled, let state else { return }
        #if os(iOS) && canImport(ActivityKit)
        lastFailedRequest = nil
        // A new workout: the last one's "Workout saved" card goes now, even if the new card can't
        // start yet (the app is in the background).
        endSavedCards()
        show(state)
        #endif
        widgetSessionID = state.sessionID
        refreshWidgetsSoon()
    }

    func update(_ state: WatchLiveState?) {
        guard isEnabled, let state else { return }
        #if os(iOS) && canImport(ActivityKit)
        show(state)
        #endif
        if widgetSessionID != state.sessionID {
            widgetSessionID = state.sessionID
            refreshWidgetsSoon()
        }
    }

    /// Ends the workout's activity at once (discarded, handed over, let go).
    func end(_ state: WatchLiveState?) {
        end(state, summary: nil)
    }

    /// Ends the workout's activity. With a summary ("52 min · 18 sets · 2 records") it stays on the Lock
    /// Screen as a "Workout saved" card for 15 minutes; without one it goes at once.
    func end(_ state: WatchLiveState?, summary: String?) {
        guard isEnabled else { return }
        #if os(iOS) && canImport(ActivityKit)
        if let state, let summary {
            endAllActivities(savingAs: Self.savedContent(for: state, summary: summary), sessionID: state.sessionID)
        } else {
            endAllActivities()
        }
        dismissedSessionID = nil
        lastFailedRequest = nil
        #endif
        widgetSessionID = nil
        refreshWidgetsSoon()
    }

    /// Back in the foreground with a workout running: an activity that couldn't start in the
    /// background (a start from the watch) or that ended by itself is asked for again now.
    func ensureActivity(_ state: WatchLiveState?) {
        #if os(iOS) && canImport(ActivityKit)
        guard isEnabled, let state else { return }
        if let activity, activity.attributes.sessionID == state.sessionID, isRunning(activity) { return }
        lastFailedRequest = nil
        show(state)
        #endif
    }

    /// Called with each fresh app snapshot (WidgetBridge.write): with no workout running, an
    /// activity left over from an earlier run (app killed mid-workout) goes away. A "Workout saved"
    /// card stays until its own time.
    func reconcile(hasLiveWorkout: Bool) {
        guard isEnabled, !hasLiveWorkout else { return }
        #if os(iOS) && canImport(ActivityKit)
        if activity != nil || Activity<WorkoutActivityAttributes>.activities.contains(where: { !isSavedCard($0) }) {
            endAllActivities()
        }
        #endif
    }

    // MARK: Widgets

    /// The controller just wrote a snapshot built after everything so far (`syncWatch` at the end of
    /// Start and detach): a refresh asked for before it isn't needed – the snapshot isn't built twice.
    func widgetsWritten() {
        widgetRefresh?.cancel()
        widgetRefresh = nil
    }

    /// Rebuilds the widget snapshot once the current change has settled (after `end`, the
    /// controller first detaches and saves – the snapshot must see that). When the controller writes
    /// one itself in the same turn (`widgetsWritten`), that one is used.
    private func refreshWidgetsSoon() {
        widgetRefresh?.cancel()
        widgetRefresh = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, let live = GeorgeIntents.live else { return }
            WidgetBridge.write(snapshot: live.makeSnapshot())
        }
    }

    // MARK: Live Activity

    #if os(iOS) && canImport(ActivityKit)
    private func show(_ state: WatchLiveState) {
        let content = Self.content(for: state)
        if let activity, activity.attributes.sessionID == state.sessionID, isRunning(activity) {
            guard content != lastContent else { return }
            lastContent = content
            #if DEBUG
            AppLog.debug("Live Activity updated (\(content.eyebrow ?? "-"), \(content.completedSets)/\(content.totalSets))", category: "live-activity")
            #endif
            enqueue { await activity.update(ActivityContent(state: content, staleDate: content.staleDate)) }
            return
        }
        if let activity, activity.attributes.sessionID == state.sessionID, activity.activityState == .dismissed {
            dismissedSessionID = state.sessionID
        }
        activity = nil
        lastContent = nil
        guard dismissedSessionID != state.sessionID else { return }

        // Relaunched mid-workout: take the activity that's already on the Lock Screen.
        let existing = Activity<WorkoutActivityAttributes>.activities
        if let match = existing.first(where: { $0.attributes.sessionID == state.sessionID && isRunning($0) && !isSavedCard($0) }) {
            activity = match
            lastContent = content
            enqueue { await match.update(ActivityContent(state: content, staleDate: content.staleDate)) }
        }
        // Leftovers of an earlier run go; a "Workout saved" card keeps its time until a new card starts.
        let others = existing.filter { $0.id != activity?.id && !isSavedCard($0) }
        if !others.isEmpty {
            enqueue {
                for other in others { await other.end(nil, dismissalPolicy: .immediate) }
            }
        }
        guard activity == nil else { return }

        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if let lastFailedRequest, Date().timeIntervalSince(lastFailedRequest) < 30 { return }
        let attributes = WorkoutActivityAttributes(sessionID: state.sessionID, title: state.title, symbol: state.kind.symbol,
                                                   tintHex: state.colorHex ?? state.kind.colorHex)
        do {
            activity = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: content, staleDate: content.staleDate),
                pushType: nil
            )
            lastContent = content
            lastFailedRequest = nil
            AppLog.info("Live Activity started", category: "live-activity")
            // The new card takes the place of a "Workout saved" card still showing.
            endSavedCards()
        } catch {
            lastFailedRequest = Date()
            AppLog.notice("Live Activity not started: \(error.localizedDescription)", category: "live-activity")
        }
    }

    /// Ends every activity at once – except "Workout saved" cards, which keep their own time. With
    /// `saved`, the workout's own activity becomes such a card.
    private func endAllActivities(savingAs saved: WorkoutActivityAttributes.ContentState? = nil, sessionID: UUID? = nil) {
        let all = Activity<WorkoutActivityAttributes>.activities.filter { !isSavedCard($0) }
        activity = nil
        lastContent = nil
        guard !all.isEmpty else { return }
        let cardID = saved == nil ? nil : all.first(where: { $0.attributes.sessionID == sessionID })?.id
        if let cardID { savedCardIDs.insert(cardID) }
        let dismissal = ActivityUIDismissalPolicy.after(Date().addingTimeInterval(Self.savedCardTime))
        enqueue {
            for item in all {
                if let saved, item.id == cardID {
                    await item.end(ActivityContent(state: saved, staleDate: nil), dismissalPolicy: dismissal)
                } else {
                    await item.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
    }

    /// Takes "Workout saved" cards (and other ended activities still showing) off the Lock Screen.
    private func endSavedCards() {
        let cards = Activity<WorkoutActivityAttributes>.activities.filter { $0.id != activity?.id && isSavedCard($0) }
        savedCardIDs.removeAll()
        guard !cards.isEmpty else { return }
        enqueue {
            for card in cards { await card.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private func isRunning(_ activity: Activity<WorkoutActivityAttributes>) -> Bool {
        activity.activityState == .active || activity.activityState == .stale
    }

    /// Ended already (a "Workout saved" card until its dismissal time) or ending as one.
    private func isSavedCard(_ activity: Activity<WorkoutActivityAttributes>) -> Bool {
        activity.activityState == .ended || savedCardIDs.contains(activity.id)
    }

    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = updateChain
        updateChain = Task { @MainActor in
            await previous?.value
            await work()
        }
    }

    /// The watch state as the Lock Screen shows it: GeorgeCore's `LiveGlance`, the same words and
    /// countdowns as the watch and its complication. `now` only picks the running cardio phase and
    /// hold side; the workout clock is a start date (or the paused seconds), so the content stays
    /// the same – and nothing is sent – until the workout really changes.
    static func content(for state: WatchLiveState, now: Date = Date()) -> WorkoutActivityAttributes.ContentState {
        let glance = LiveGlance.make(state, now: now)
        let countdown = glance.countdown
        let rest = countdown?.kind == .rest ? countdown : nil
        let hold = countdown?.kind == .rest ? nil : countdown
        return WorkoutActivityAttributes.ContentState(
            exercise: glance.exercise,
            setLine: glance.setLine,
            setNumber: glance.setNumber,
            setCount: glance.setCount,
            completedSets: glance.completedSets,
            totalSets: glance.totalSets,
            restStartedAt: rest?.start,
            restEndsAt: rest?.end,
            holdStartedAt: hold?.start,
            holdEndsAt: hold?.end,
            isPaused: glance.isPaused,
            primaryIsStart: glance.primaryIsStart,
            holdSide: glance.holdSide,
            caption: glance.caption,
            nextLine: glance.nextLine,
            nextCaption: glance.nextCaption,
            nextStartsAt: glance.nextStartsAt,
            nextEndsAt: glance.nextEndsAt,
            lineAfterNext: glance.lineAfterNext,
            clockStart: state.isPaused ? nil : state.resumedAt.map { $0.addingTimeInterval(-state.accumulatedSeconds) },
            clockSeconds: state.isPaused ? Int(max(0, state.accumulatedSeconds.isFinite ? state.accumulatedSeconds : 0)) : nil,
            summary: nil,
            eyebrow: glance.eyebrow,
            countdownKind: countdown?.kind.rawValue
        )
    }

    /// The last card of a saved workout: no exercise, no countdown, no buttons – "Workout saved"
    /// and the summary.
    static func savedContent(for state: WatchLiveState, summary: String) -> WorkoutActivityAttributes.ContentState {
        WorkoutActivityAttributes.ContentState(
            exercise: "",
            setLine: "",
            setNumber: 0,
            setCount: 0,
            completedSets: state.completedSets,
            totalSets: state.totalSets,
            restStartedAt: nil,
            restEndsAt: nil,
            holdStartedAt: nil,
            holdEndsAt: nil,
            isPaused: false,
            primaryIsStart: false,
            summary: summary
        )
    }
    #endif
}
