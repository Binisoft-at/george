import SwiftUI
import WatchKit
import Accessibility
import GeorgeCore

/// The live pages side by side, as in the Workout app: the controls left, the workout in the middle
/// (metrics and exercises, paged with the Digital Crown), Now Playing right.
private enum LivePane: Hashable {
    case controls, workout, nowPlaying

    init(_ demo: WatchDemoPane) {
        switch demo {
        case .controls: self = .controls
        case .workout: self = .workout
        case .nowPlaying: self = .nowPlaying
        }
    }
}

/// The running workout.
struct LiveWorkoutView: View {
    private enum Page: Hashable {
        case metrics, exercises
    }

    @Environment(WatchConnector.self) private var connector
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    /// The workout unless a demo screen of the controls or Now Playing opens beside it.
    @State private var pane = LivePane(WatchDemoLaunch.initialPane)
    @State private var page: Page = .metrics
    /// The end sheet (effort, Save) – opened by Finish after the last set and by End on the controls page.
    @State private var showingEnd = false
    @State private var pendingFinish: PendingFinish?
    /// Where content starts below the navigation bar (back button, title), on screen.
    @State private var contentTop: CGFloat = 0

    var body: some View {
        if let live = connector.live {
            let unit = connector.snapshot?.unit ?? .kg
            ZStack {
                // Fills the area below the navigation bar: its top is where the pages' content belongs.
                Color.clear
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY.rounded() } action: { contentTop = $0 }
                TabView(selection: $pane) {
                    ControlsPage(live: live, onEnd: { showingEnd = true }, onDone: showWorkout)
                        .belowNavigationBar(ExpNav.variant == "v2" ? 0 : contentTop)
                        .tag(LivePane.controls)
                    TabView(selection: $page) {
                        MetricsPage(live: live, unit: unit) {
                            showingEnd = true
                        }
                        .tag(Page.metrics)
                        ExercisesPage(live: live, unit: unit) {
                            showingEnd = true
                        }
                        .tag(Page.exercises)
                    }
                    .tabViewStyle(.verticalPage)
                    .belowNavigationBar(ExpNav.variant == "v0" ? contentTop : 0)
                    .environment(\.expNavTop, ExpNav.variant == "v1" ? contentTop : 0)
                    .tag(LivePane.workout)
                    NowPlayingView()
                        .tag(LivePane.nowPlaying)
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
            }
            .overlay(alignment: .bottomLeading) {
                Text("\(ExpNav.variant) ct\(Int(contentTop))").font(.system(size: 9)).foregroundStyle(.red).allowsHitTesting(false)
            }
            .toolbar(ExpNav.variant == "v2" ? .hidden : .automatic, for: .navigationBar)
            .navigationTitle(live.title)
            .sheet(isPresented: $showingEnd, onDismiss: commitFinish) {
                EndWorkoutSheet(live: live) { effort in
                    pendingFinish = PendingFinish(effort: effort)
                }
            }
            // Wrist down: Always On shows the dimmed Metrics page, never the controls or the
            // Exercises list (as in the Workout app).
            .onChange(of: isLuminanceReduced) { _, reduced in
                if reduced {
                    if pane != .workout { pane = .workout }
                    if page != .metrics { page = .metrics }
                }
            }
            .onChange(of: connector.lastLogged?.setID) { _, setID in
                guard setID != nil else { return }
                AccessibilityNotification.Announcement("Set logged. Undo available.").post()
            }
            // The largest sizes would push the set and the timers off the small screens.
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        } else {
            ContentUnavailableView("No workout running", systemImage: "figure.cooldown")
        }
    }

    /// After Pause, Resume or Water Lock: back to the workout.
    private func showWorkout() {
        withAnimation { pane = .workout }
    }

    /// The finish command goes out once the sheet is gone, so the pages are not torn down under it.
    private func commitFinish() {
        guard let finish = pendingFinish else { return }
        pendingFinish = nil
        connector.perform(.finish(effort: finish.effort))
    }
}

// MARK: - Below the navigation bar

/// The horizontal pager lays its pages out full-screen, so their top rows would sit under the back
/// button and the title. A page adds the top inset it lacks: the gap between where content belongs
/// (`top`, measured outside the pager) and where the page starts – none where it already starts there.
private struct BelowNavigationBar: ViewModifier {
    let top: CGFloat
    @State private var pageTop: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.top, max(0, top - pageTop))
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY.rounded() } action: { pageTop = $0 }
            .overlay(alignment: .bottomTrailing) {
                Text("t\(Int(top)) p\(Int(pageTop))").font(.system(size: 9)).foregroundStyle(.yellow).allowsHitTesting(false)
            }
    }
}

enum ExpNav {
    static let variant = UserDefaults.standard.string(forKey: "NavVariant") ?? "v0"
}

private struct ExpNavTopKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
extension EnvironmentValues {
    var expNavTop: CGFloat {
        get { self[ExpNavTopKey.self] }
        set { self[ExpNavTopKey.self] = newValue }
    }
}

private extension View {
    func belowNavigationBar(_ top: CGFloat) -> some View {
        modifier(BelowNavigationBar(top: top))
    }
}

// MARK: - Timeline

/// Redraws a live page only when the clock alone changes it: a rest or hold ends, a hold switches
/// sides, a cardio phase starts or ends, the planned rest runs over. The seconds in between tick in
/// timer texts and in small per-second timelines around the rings and the pace line.
private struct LiveMoments<Content: View>: View {
    let live: WatchLiveState
    let content: (Date) -> Content
    @State private var cache = LiveMomentsCache()

    init(live: WatchLiveState, @ViewBuilder content: @escaping (Date) -> Content) {
        self.live = live
        self.content = content
    }

    var body: some View {
        TimelineView(.explicit(cache.entries(for: live))) { context in
            content(context.date)
        }
    }
}

/// The moments of the live state, kept from one pass to the next (the same array): the watch hands
/// the schedule to Always On, and a new schedule on every pass loops the page at full CPU.
private final class LiveMomentsCache {
    private var source: WatchLiveState?
    private var dates: [Date] = []

    func entries(for live: WatchLiveState) -> [Date] {
        guard live != source else { return dates }
        source = live
        let fresh = Self.moments(of: live)
        if fresh != dates { dates = fresh }
        return dates
    }

    /// The clock's anchor first (always past: the page renders the latest past moment), then every
    /// later moment. Paused: the anchor alone – nothing runs.
    static func moments(of live: WatchLiveState) -> [Date] {
        let anchor = live.clockAnchor.start
        guard !live.isPaused else { return [anchor] }
        var moments: [Date] = []
        if let restEndsAt = live.restEndsAt { moments.append(restEndsAt) }
        if let holdEndsAt = live.holdEndsAt { moments.append(holdEndsAt) }
        // A moment after the switch, so side 2 is what that moment computes.
        if let holdSwitchAt = live.holdSwitchAt { moments.append(holdSwitchAt.addingTimeInterval(0.05)) }
        if let schedule = live.phaseSchedule, schedule.pausedRemaining == nil {
            for phase in schedule.phases {
                moments.append(phase.startsAt)
                moments.append(phase.endsAt)
            }
        }
        // The "rest over" eyebrow, from its first whole second.
        if live.restEndsAt == nil, live.setStartedAt == nil, let lastSetEndedAt = live.lastSetEndedAt,
           let plannedRestSeconds = live.plannedRestSeconds {
            moments.append(lastSetEndedAt.addingTimeInterval(TimeInterval(plannedRestSeconds) + 1))
        }
        return [anchor] + Set(moments.filter { $0 > anchor }).sorted()
    }
}

private extension WatchLiveState {
    /// Where the workout clock would have started had it never paused; paused, the clock held at
    /// its active time on the workout's start. Never "now", which would move with every pass.
    var clockAnchor: (start: Date, pause: Date?) {
        if !isPaused, let resumedAt { return (resumedAt.addingTimeInterval(-accumulatedSeconds), nil) }
        return (startedAt, startedAt.addingTimeInterval(accumulatedSeconds))
    }

    /// The workout clock as a timer the system advances by itself, with no redraw each second.
    var clockText: Text {
        let anchor = clockAnchor
        return Text(timerInterval: anchor.start...Date.distantFuture, pauseTime: anchor.pause, countsDown: false, showsHours: true)
    }

    /// The set log sheet for the set that's due.
    var dueTarget: SetLogTarget? {
        guard let due else { return nil }
        return SetLogTarget(exerciseName: due.exercise.name, workoutSet: due.set, number: due.number, setCount: due.of,
                            isCurrent: due.set.id == currentSetID, usesBand: due.exercise.usesBand == true)
    }

    /// The set log sheet for a set already logged (no "Can't finish?").
    func loggedTarget(_ setID: UUID) -> SetLogTarget? {
        guard let location = position(of: setID) else { return nil }
        let exercise = exercises[location.exerciseIndex]
        return SetLogTarget(exerciseName: exercise.name, workoutSet: exercise.sets[location.setIndex], number: location.setIndex + 1,
                            setCount: exercise.sets.count, isCurrent: false, usesBand: exercise.usesBand == true)
    }

    /// Sets neither done nor skipped.
    var openSetCount: Int {
        exercises.reduce(0) { count, exercise in count + exercise.sets.filter { !$0.isClosed }.count }
    }
}

private extension WatchSet {
    /// Reps or a weight to change (holds and distances have nothing to edit here).
    var editsRepsOrWeight: Bool {
        isTimed != true && (reps != nil || targetReps != nil || weightKg != nil)
    }
}

private extension Color {
    /// Always On: colours at 0.7, so the dimmed screen stays calm.
    func alwaysOn(_ isLuminanceReduced: Bool) -> Color {
        isLuminanceReduced ? opacity(0.7) : self
    }
}

/// How VoiceOver reads a set: "Bench Press, set 2 of 4, 8 × 60 kilograms".
private enum SpokenSet {
    static func line(exercise: String, number: Int, of count: Int, label: String) -> String {
        let position = "\(exercise), set \(number) of \(count)"
        return label.isEmpty ? position : "\(position), \(spoken(label))"
    }

    static func spoken(_ label: String) -> String {
        label.replacingOccurrences(of: " kg", with: " kilograms").replacingOccurrences(of: " lb", with: " pounds")
    }

    /// "Set 2 of 4 · Last 8 × 57.5 kg" under the set.
    static func setLine(number: Int, of count: Int, lastTime: String?) -> String {
        let position = "Set \(number) of \(count)"
        guard let lastTime, !lastTime.isEmpty else { return position }
        return "\(position) · \(lastTime)"
    }
}

// MARK: - Metrics

/// The glance page: what runs now big under the clock, heart rate and kcal – the rest countdown, a
/// hold's ring, a cardio phase's heart rate, or the set that's due.
private struct MetricsPage: View {
    let live: WatchLiveState
    let unit: WeightUnit
    let onFinish: () -> Void
    @Environment(WatchConnector.self) private var connector
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.expNavTop) private var navTop
    @State private var logging: SetLogTarget?

    var body: some View {
        LiveMoments(live: live) { date in
            ScrollView {
                content(at: date)
                    .padding(.bottom, LiveActionBar.clearance)
            }
            .scrollBounceBehavior(.basedOnSize)
            .belowNavigationBar(navTop)
            .toolbar {
                LiveActionBar(live: live, date: date, usesDoubleTap: true, onEdit: editDue, onFinish: onFinish)
            }
            .toolbarVisibility(isLuminanceReduced ? .hidden : .automatic, for: .bottomBar)
        }
        .foregroundStyle(Color.white.opacity(isLuminanceReduced ? 0.75 : 1))
        .background {
            if isLuminanceReduced { Color.black.ignoresSafeArea() }
        }
        .containerBackground(live.kind.pageBackground, for: .tabView)
        .sheet(item: $logging) { target in
            SetLogSheet(target: target, unit: unit, kind: live.kind)
                .environment(connector)
        }
    }

    private func editDue() {
        logging = live.dueTarget
    }

    private func content(at date: Date) -> some View {
        let hero = Hero(live: live, at: date)
        return VStack(alignment: .leading, spacing: 4) {
            if !isLuminanceReduced {
                LinkStatusChip()
            }
            TopMetricsRow(live: live, showsHeartRate: !hero.showsHeartRateBig(live))
            if !isLuminanceReduced, let logged = connector.lastLogged {
                // Edit only where there's something to change (not for a hold).
                let editable = live.loggedTarget(logged.setID).flatMap { $0.workoutSet.editsRepsOrWeight ? $0 : nil }
                LoggedBanner(logged: logged, onEdit: editable.map { target in { logging = target } })
                    .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .top).combined(with: .opacity))
            }
            switch hero {
            case .rest(let endsAt):
                RestHero(live: live, endsAt: endsAt)
            case .phase(let schedule):
                PhaseHero(live: live, schedule: schedule, date: date)
            case .hold:
                HoldHero(live: live, date: date)
            case .working:
                WorkingHero(live: live, date: date) { logging = $0 }
            }
            LivePrompts(live: live)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.default, value: connector.lastLogged?.setID)
    }
}

/// What the metrics page shows big.
private enum Hero {
    case rest(endsAt: Date)
    case phase(WatchPhaseSchedule)
    case hold
    case working

    /// A rest only while running (the phone ends it on Pause), then a cardio phase, a hold, the set.
    init(live: WatchLiveState, at date: Date) {
        if !live.isPaused, let endsAt = live.restEndsAt, endsAt > date {
            self = .rest(endsAt: endsAt)
        } else if let schedule = live.phaseSchedule {
            self = .phase(schedule)
        } else if live.holdRemaining(at: date) != nil {
            self = .hold
        } else {
            self = .working
        }
    }

    /// The heart rate is the hero itself (cardio), so the top row leaves it out.
    func showsHeartRateBig(_ live: WatchLiveState) -> Bool {
        switch self {
        case .phase: true
        case .hold: live.due?.exercise.isPhase == true
        case .rest, .working: false
        }
    }
}

/// Waiting for or doing a set: the set big (tap to log what you did), its place and last time,
/// and how the pace goes. Paused: dimmed under a yellow eyebrow.
private struct WorkingHero: View {
    let live: WatchLiveState
    let date: Date
    let onLog: (SetLogTarget) -> Void
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if live.isPaused {
                Eyebrow(text: GlanceCopy.paused, tint: Color.yellow.alwaysOn(isLuminanceReduced))
            } else if let waiting = live.waitingDelta(at: date), waiting > 0 {
                RestOverEyebrow(live: live)
            }
            if let due = live.due {
                VStack(alignment: .leading, spacing: 0) {
                    Text(due.exercise.name)
                        .font(.headline)
                        .lineLimit(2)
                        .accessibilityHidden(true)
                    Button {
                        if let target = live.dueTarget { onLog(target) }
                    } label: {
                        Text(due.set.label.isEmpty ? "Set \(due.number)" : due.set.label)
                            .watchFont(.hero)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(SpokenSet.line(exercise: due.exercise.name, number: due.number, of: due.of, label: due.set.label)))
                    .accessibilityHint(Text("Log the reps and weight you did"))
                    Text(SpokenSet.setLine(number: due.number, of: due.of, lastTime: live.dueLastTime))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityLabel(Text(SpokenSet.spoken(live.dueLastTime ?? "")))
                        .accessibilityHidden(live.dueLastTime?.isEmpty ?? true)
                }
                .opacity(live.isPaused ? 0.6 : 1)
            } else {
                Label("All sets done", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(Color.brand.alwaysOn(isLuminanceReduced))
            }
            PaceLine(live: live)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "REST OVER +0:23": waiting longer than the planned rest – orange, red after a minute.
private struct RestOverEyebrow: View {
    let live: WatchLiveState
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        if let lastSetEndedAt = live.lastSetEndedAt, let plannedRestSeconds = live.plannedRestSeconds {
            let overAt = lastSetEndedAt.addingTimeInterval(TimeInterval(plannedRestSeconds))
            // Ticks on the moment the rest ran over: a fixed anchor, never "now".
            TimelineView(.periodic(from: overAt, by: 1)) { context in
                let over = max(0, context.date.timeIntervalSince(overAt))
                Eyebrow(text: GlanceCopy.restOver(seconds: Int(over)), tint: (over > 60 ? Color.red : Color.orange).alwaysOn(isLuminanceReduced))
            }
            .accessibilityAddTraits(.updatesFrequently)
        }
    }
}

/// Resting: the countdown the biggest thing on the page, then the set that comes next – all above
/// the bar, even on the smallest watch at a large text size.
private struct RestHero: View {
    let live: WatchLiveState
    let endsAt: Date
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @ScaledMetric(relativeTo: .title2) private var setSize: CGFloat = 24

    var body: some View {
        let range = restRange
        let tint = Color.rest.alwaysOn(isLuminanceReduced)
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(GlanceCopy.rest)
                    .font(.caption2.weight(.bold))
                Text(timerInterval: range, countsDown: true)
                    .watchFont(.rest)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(tint)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Rest"))
            .accessibilityValue(Text("\(Text(timerInterval: range, countsDown: true)) left"))
            .accessibilityAddTraits(.updatesFrequently)
            ProgressView(timerInterval: range, countsDown: true) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(tint)
            .accessibilityHidden(true)
            if let due = live.due {
                VStack(alignment: .leading, spacing: 0) {
                    Text(due.exercise.name)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(due.set.label.isEmpty ? "Set \(due.number)" : due.set.label)
                        .font(.system(size: setSize * WatchType.screenFactor, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(SpokenSet.setLine(number: due.number, of: due.of, lastTime: live.dueLastTime))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Up next: \(SpokenSet.line(exercise: due.exercise.name, number: due.number, of: due.of, label: due.set.label))"))
                .accessibilityValue(Text(SpokenSet.spoken(live.dueLastTime ?? "")))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// From the rest's start to its end, from the live state alone (never "now": a range that moves
    /// with every pass would loop the page). Without the phone's total (with any +15 in it), the
    /// rest started when the last set ended – a start still to come would hold the timer.
    private var restRange: ClosedRange<Date> {
        let since: TimeInterval? = live.lastSetEndedAt.map { endsAt.timeIntervalSince($0) }
        let total: TimeInterval = live.restTotalSeconds.map { TimeInterval($0) } ?? since ?? TimeInterval(live.plannedRestSeconds ?? 60)
        return endsAt.addingTimeInterval(-max(1, total))...endsAt
    }
}

/// A running hold: a small green ring with the seconds left beside the exercise. "30 s each side":
/// the ring counts down the side that's running (the wrist buzzes at the switch). A cardio phase
/// running without the phone's schedule shows the heart rate big.
private struct HoldHero: View {
    let live: WatchLiveState
    let date: Date
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        let side = live.holdSide(at: date)
        let isPhase = live.due?.exercise.isPhase == true
        let tint = Color.work.alwaysOn(isLuminanceReduced)
        VStack(alignment: .leading, spacing: 4) {
            if isPhase {
                HeartRateHero(guide: nil)
            }
            if let endsAt = side?.end ?? live.holdEndsAt {
                TimerRow {
                    TickingRing(endsAt: endsAt, total: side?.seconds ?? Double(live.timedSetSeconds ?? 0), tint: .work,
                                fontSize: 28, size: 70)
                } lines: {
                    if let side {
                        Eyebrow(text: GlanceCopy.side(side.number, of: side.count), tint: tint)
                    } else if !isPhase {
                        Eyebrow(text: GlanceCopy.hold, tint: tint)
                    }
                    if let due = live.due {
                        Text(due.exercise.name)
                            .font(.headline)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                        Text("Set \(due.number) of \(due.of)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A run of cardio phases: the heart rate big (against the phase's guide when the phone sends it)
/// and a small ring with the phase now, its guide and what comes next – from the phone's schedule
/// and the clock, so it moves on while the phone sleeps (the wrist buzzes at each new phase).
private struct PhaseHero: View {
    let live: WatchLiveState
    let schedule: WatchPhaseSchedule
    let date: Date
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        let phase = schedule.current(at: date)
        VStack(alignment: .leading, spacing: 4) {
            if live.isPaused {
                Eyebrow(text: GlanceCopy.paused, tint: Color.yellow.alwaysOn(isLuminanceReduced))
            }
            HeartRateHero(guide: phase?.heartRate)
            if let phase {
                let detail = phase.detailWithoutHeartRate
                TimerRow {
                    if let paused = schedule.pausedRemaining {
                        CountdownRing(remaining: Double(paused), total: phase.seconds, tint: Color.work.alwaysOn(isLuminanceReduced),
                                      caption: "", lineWidth: 5, fontSize: 17)
                            .frame(width: 58, height: 58)
                    } else {
                        TickingRing(endsAt: phase.endsAt, total: phase.seconds, tint: .work)
                    }
                } lines: {
                    Text(phase.caption)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                    }
                    if let next = schedule.next(after: phase) {
                        Text("Next: \(next.title) \(Format.clock(Int(next.seconds.rounded())))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .opacity(live.isPaused ? 0.6 : 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Clock, heart rate and active energy in one row: the clock and the heart rate at the same size,
/// so the heart rate reads at a glance on every page. Pages that show the heart rate big leave it
/// out. Narrow (large text): the energy goes first, then the icons.
private struct TopMetricsRow: View {
    let live: WatchLiveState
    var showsHeartRate = true

    var body: some View {
        ViewThatFits(in: .horizontal) {
            MetricsLine(live: live, showsHeartRate: showsHeartRate, showsEnergy: true, showsIcons: true)
            MetricsLine(live: live, showsHeartRate: showsHeartRate, showsEnergy: false, showsIcons: true)
            MetricsLine(live: live, showsHeartRate: showsHeartRate, showsEnergy: false, showsIcons: false)
                .minimumScaleFactor(0.7)
        }
        .lineLimit(1)
        // Clear of the Digital Crown's scroll indicator on pages that scroll.
        .padding(.trailing, 8)
    }

    static func whole(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(Int(value.rounded()))
    }
}

private struct MetricsLine: View {
    let live: WatchLiveState
    let showsHeartRate: Bool
    let showsEnergy: Bool
    let showsIcons: Bool
    @Environment(WorkoutManager.self) private var workout
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            WorkoutClock(live: live, showsPauseIcon: showsIcons)
            Spacer(minLength: 2)
            if showsHeartRate {
                // "--" once the reading is stale (off the wrist), never a number that stopped.
                let value = TopMetricsRow.whole(workout.currentHeartRate)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    if showsIcons {
                        Image(systemName: "heart.fill")
                            .font(.footnote)
                            .foregroundStyle(Color.red.alwaysOn(isLuminanceReduced))
                    }
                    Text(value)
                        .watchFont(.metric, weight: .semibold)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Heart rate \(value)"))
            }
            if showsEnergy {
                CompactMetric(symbol: "bolt.heart.fill", tint: Color.orange.alwaysOn(isLuminanceReduced),
                              value: TopMetricsRow.whole(workout.activeEnergy), label: "Active kilocalories")
            }
        }
    }
}

/// The workout clock: a timer text the system advances itself; Always On at minutes, "42 min".
private struct WorkoutClock: View {
    let live: WatchLiveState
    var showsPauseIcon = true
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        let anchor = live.clockAnchor
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            if live.isPaused, showsPauseIcon {
                Image(systemName: "pause.fill")
                    .font(.caption2)
            }
            // Once a minute on the clock's own anchor (stable between passes), for Always On's minutes.
            TimelineView(.periodic(from: anchor.start, by: 60)) { context in
                if context.cadence >= .minutes {
                    Text(Format.minutes(live.elapsed(at: context.date)))
                } else {
                    live.clockText
                }
            }
            .watchFont(.metric, weight: .semibold)
        }
        .foregroundStyle(Color.yellow.alwaysOn(isLuminanceReduced))
        .opacity(live.isPaused ? 0.7 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Workout time"))
        .accessibilityValue(live.isPaused ? Text("\(live.clockText), paused") : live.clockText)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

private struct CompactMetric: View {
    let symbol: String
    let tint: Color
    let value: String
    let label: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Image(systemName: symbol)
                .font(.caption2)
                .foregroundStyle(tint)
            Text(value)
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(label) \(value)"))
    }
}

/// The live heart rate as the page's hero (cardio). With the phase's guide it turns green inside the
/// guide, cyan below and orange above, and says so under the number.
private struct HeartRateHero: View {
    let guide: IntensityRange?
    @Environment(WorkoutManager.self) private var workout
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        let bpm = workout.currentHeartRate
        let value = TopMetricsRow.whole(bpm)
        let position = bpm.flatMap { reading in guide.map { $0.position(of: reading) } }
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.red.alwaysOn(isLuminanceReduced))
                Text(value)
                    .watchFont(.heartHero, weight: .semibold)
                    .foregroundStyle((position?.tint ?? .white).alwaysOn(isLuminanceReduced))
                Text("BPM")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            if let guide {
                Text(LiveHeartRate.guideLine(guide, position: position))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(position.map { AnyShapeStyle($0.tint.alwaysOn(isLuminanceReduced)) } ?? AnyShapeStyle(.secondary))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(LiveHeartRate.spoken(bpm: bpm.map { Int($0.rounded()) }, guide: guide, position: position)))
    }
}

private extension RangePosition {
    var tint: Color {
        switch self {
        case .below: .cyan
        case .within: .green
        case .above: .orange
        }
    }
}

/// A small countdown ring beside its lines (a hold's, a phase's); stacked at the accessibility
/// text sizes, where the lines would have no room beside it.
private struct TimerRow<Ring: View, Lines: View>: View {
    @ViewBuilder let ring: Ring
    @ViewBuilder let lines: Lines
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            ring
            VStack(alignment: .leading, spacing: 0) {
                lines
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A countdown ring that ticks each second, just after each whole second of its countdown (its
/// anchor is fixed by its own end, a day back, so the schedule never changes between passes).
private struct TickingRing: View {
    let endsAt: Date
    let total: Double
    let tint: Color
    var fontSize: CGFloat = 17
    var size: CGFloat = 58
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        TimelineView(.periodic(from: endsAt.addingTimeInterval(-86_400 + 0.05), by: 1)) { context in
            CountdownRing(remaining: max(0, endsAt.timeIntervalSince(context.date)), total: total,
                          tint: tint.alwaysOn(isLuminanceReduced), caption: "", lineWidth: 5, fontSize: fontSize)
        }
        .frame(width: size, height: size)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// The small tinted label over a hero ("REST", "PAUSED", "SIDE 1 OF 2").
private struct Eyebrow: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// "Rest 1:30 · +0:23" while waiting, "Set 0:41" or "0:20 left" while working, and how far behind
/// the plan the workout runs. Ticks each second only while it counts.
private struct PaceLine: View {
    let live: WatchLiveState
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        Group {
            if let countsFrom {
                // On the counted moment's own seconds: a fixed anchor, never "now".
                TimelineView(.periodic(from: countsFrom, by: 1)) { context in
                    line(at: context.date)
                }
            } else {
                line(at: nil)
            }
        }
        .font(.caption2.weight(.semibold))
        .monospacedDigit()
    }

    /// A running set's start, or the last set's end while waiting for the next one.
    private var countsFrom: Date? {
        guard !live.isPaused else { return nil }
        if let setStartedAt = live.setStartedAt { return setStartedAt }
        guard live.restEndsAt == nil, live.plannedRestSeconds != nil else { return nil }
        return live.lastSetEndedAt
    }

    private func line(at date: Date?) -> some View {
        HStack(spacing: 4) {
            if let date, let started = live.setStartedAt {
                if let target = live.timedSetSeconds {
                    let left = max(0, Double(target) - date.timeIntervalSince(started))
                    Text("\(Format.clock(Int(left.rounded(.up)))) left")
                        .foregroundStyle(tone(.green))
                } else {
                    Text("Set \(Format.clock(Int(date.timeIntervalSince(started))))")
                        .foregroundStyle(tone(.green))
                }
            } else if let date, let waiting = live.waitingDelta(at: date), let planned = live.plannedRestSeconds {
                Text("Rest \(Format.clock(planned)) · \(WorkoutPace.signed(waiting))")
                    .foregroundStyle(tone(waiting > 60 ? .red : (waiting > 0 ? .orange : .green)))
            }
            if let behind = live.behindSeconds, abs(behind) >= 10 {
                Text("· \(WorkoutPace.deltaText(behind))")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
    }

    /// Always On: secondary, never a colour that calls for attention with the wrist down.
    private func tone(_ color: Color) -> AnyShapeStyle {
        isLuminanceReduced ? AnyShapeStyle(.secondary) : AnyShapeStyle(color)
    }
}

/// The set the watch just logged, for a few seconds: Undo, or Edit what was done.
private struct LoggedBanner: View {
    let logged: LoggedSet
    /// Nil when the set has no reps or weight to change.
    let onEdit: (() -> Void)?
    @Environment(WatchConnector.self) private var connector

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "checkmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Color.brand)
                    .accessibilityHidden(true)
                Text("\(logged.exercise) · \(logged.label)")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityLabel(Text("Logged: \(logged.exercise), \(SpokenSet.spoken(logged.label))"))
            }
            HStack(spacing: 6) {
                Button("Undo") { connector.undoLastLogged() }
                    .buttonStyle(ChipButtonStyle())
                    .accessibilityHint(Text("Marks the set not done"))
                if let onEdit {
                    Button("Edit", action: onEdit)
                        .buttonStyle(ChipButtonStyle())
                        .accessibilityHint(Text("Change the reps or weight"))
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.1))
        )
    }
}

/// The phone link, when it matters: away (taps go out once it's back), or not yet confirmed (the
/// pages show the watch's cache).
private struct LinkStatusChip: View {
    @Environment(WatchConnector.self) private var connector

    var body: some View {
        if connector.isActivated, !connector.isReachable {
            Label("iPhone away · syncs later", systemImage: "iphone.slash")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.orange)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("iPhone not connected. Changes sync when it's back."))
        } else if !connector.isLiveConfirmed {
            HStack(spacing: 4) {
                ProgressView()
                    .frame(width: 14, height: 14)
                Text("Waiting for iPhone…")
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Exercises

/// An open set of another exercise the user tapped: do it now, or log it as done.
private struct SteerTarget {
    let setID: UUID
    let exerciseName: String
    let index: String
    let label: String
}

private struct ExercisesPage: View {
    let live: WatchLiveState
    let unit: WeightUnit
    let onFinish: () -> Void
    @Environment(WatchConnector.self) private var connector
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @State private var steering: SteerTarget?
    /// A done set that was tapped: edit it or mark it not done (never unticked by a stray tap).
    @State private var reviewing: SetLogTarget?
    @State private var logging: SetLogTarget?
    /// Finished exercises opened again (they show as one line).
    @State private var expanded: Set<UUID> = []
    @Environment(\.expNavTop) private var navTop

    var body: some View {
        LiveMoments(live: live) { date in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(ExerciseBlock.blocks(from: live.exercises)) { block in
                            if let section = block.sectionTitle {
                                Text(section.uppercased())
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 4)
                            }
                            ExerciseBlockView(block: block, currentSetID: live.currentSetID, kind: live.kind, expanded: expanded) { exercise in
                                toggle(exercise)
                            } onTap: { exercise, workoutSet in
                                tap(workoutSet, of: exercise)
                            }
                        }
                    }
                    .padding(.bottom, LiveActionBar.clearance)
                }
                .onAppear { scrollToCurrentSet(proxy, animated: false) }
                .onChange(of: live.currentSetID) { _, _ in
                    scrollToCurrentSet(proxy, animated: true)
                }
                .belowNavigationBar(navTop)
            }
            .toolbar {
                LiveActionBar(live: live, date: date, onEdit: { logging = live.dueTarget }, onFinish: onFinish)
            }
            .toolbarVisibility(isLuminanceReduced ? .hidden : .automatic, for: .bottomBar)
        }
        .containerBackground(live.kind.pageBackground, for: .tabView)
        .confirmationDialog(
            steering?.exerciseName ?? "",
            isPresented: isSteering,
            titleVisibility: .visible,
            presenting: steering
        ) { target in
            Button("Do this now") { connector.perform(.makeCurrent(setID: target.setID)) }
            Button("Log as done") { connector.perform(.completeSet(id: target.setID, reps: nil, weightKg: nil)) }
            Button("Cancel", role: .cancel) {}
        } message: { target in
            Text(target.label.isEmpty ? "Set \(target.index)" : "Set \(target.index) · \(target.label)")
        }
        .confirmationDialog(
            reviewing?.exerciseName ?? "",
            isPresented: isReviewing,
            titleVisibility: .visible,
            presenting: reviewing
        ) { target in
            if target.workoutSet.editsRepsOrWeight {
                Button("Edit reps/weight") { logging = target }
            }
            Button("Mark not done") { connector.perform(.markNotDone(target.workoutSet.id, phone: connector.snapshot)) }
            Button("Cancel", role: .cancel) {}
        } message: { target in
            let done = target.workoutSet
            Text(done.label.isEmpty ? "Set \(done.index) · done" : "Set \(done.index) · \(done.label) · done")
        }
        .sheet(item: $logging) { target in
            SetLogSheet(target: target, unit: unit, kind: live.kind)
                .environment(connector)
        }
    }

    private var isSteering: Binding<Bool> {
        Binding(
            get: { steering != nil },
            set: { isPresented in
                if !isPresented { steering = nil }
            }
        )
    }

    private var isReviewing: Binding<Bool> {
        Binding(
            get: { reviewing != nil },
            set: { isPresented in
                if !isPresented { reviewing = nil }
            }
        )
    }

    private func toggle(_ exercise: WatchExercise) {
        withAnimation {
            if expanded.contains(exercise.id) {
                expanded.remove(exercise.id)
            } else {
                expanded.insert(exercise.id)
            }
        }
    }

    /// Open sets of the exercise that's due are logged (by id); open sets of another exercise ask
    /// whether to do them now or log them; a done set asks before anything changes.
    private func tap(_ workoutSet: WatchSet, of exercise: WatchExercise) {
        if workoutSet.isDone {
            let number = (exercise.sets.firstIndex(where: { $0.id == workoutSet.id }) ?? 0) + 1
            reviewing = SetLogTarget(exerciseName: exercise.name, workoutSet: workoutSet, number: number,
                                     setCount: exercise.sets.count, isCurrent: false)
        } else if let due = live.due, due.exercise.id != exercise.id {
            steering = SteerTarget(setID: workoutSet.id, exerciseName: exercise.name, index: workoutSet.index, label: workoutSet.label)
        } else {
            connector.perform(.completeSet(id: workoutSet.id, reps: nil, weightKg: nil))
        }
    }

    private func scrollToCurrentSet(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let id = live.currentSetID else { return }
        if animated {
            withAnimation { proxy.scrollTo(id, anchor: .center) }
        } else {
            proxy.scrollTo(id, anchor: .center)
        }
    }
}

/// Consecutive exercises sharing a group label (superset, circuit, ...) shown as one card.
private struct ExerciseBlock: Identifiable {
    let id: UUID
    let groupLabel: String?
    /// Section heading to show above this block when the section changes ("Warm-up", ...).
    let sectionTitle: String?
    var exercises: [WatchExercise]

    static func blocks(from exercises: [WatchExercise]) -> [ExerciseBlock] {
        var blocks: [ExerciseBlock] = []
        var currentSection: String? = nil
        for exercise in exercises {
            if let label = exercise.groupLabel, let last = blocks.last, last.groupLabel == label {
                blocks[blocks.count - 1].exercises.append(exercise)
                continue
            }
            var sectionTitle: String? = nil
            if let section = exercise.section?.trimmingCharacters(in: .whitespacesAndNewlines),
               !section.isEmpty, section != currentSection {
                sectionTitle = section
                currentSection = section
            }
            blocks.append(ExerciseBlock(id: exercise.id, groupLabel: exercise.groupLabel, sectionTitle: sectionTitle, exercises: [exercise]))
        }
        return blocks
    }
}

private struct ExerciseBlockView: View {
    let block: ExerciseBlock
    let currentSetID: UUID?
    let kind: WorkoutKind
    let expanded: Set<UUID>
    let onToggle: (WatchExercise) -> Void
    let onTap: (WatchExercise, WatchSet) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let label = block.groupLabel {
                Label(label, systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(kind.tint)
            }
            ForEach(Array(block.exercises.enumerated()), id: \.element.id) { index, exercise in
                if index > 0 {
                    Divider()
                }
                if exercise.isComplete, !expanded.contains(exercise.id) {
                    FinishedExerciseRow(exercise: exercise) {
                        onToggle(exercise)
                    }
                } else {
                    ExerciseSetsView(exercise: exercise, currentSetID: currentSetID) {
                        onToggle(exercise)
                    } onTap: { workoutSet in
                        onTap(exercise, workoutSet)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.1))
        )
    }
}

/// A finished exercise in one line, "✓ Bench Press · 4/4"; a tap shows its sets.
private struct FinishedExerciseRow: View {
    let exercise: WatchExercise
    let onExpand: () -> Void

    var body: some View {
        let done = exercise.sets.filter(\.isDone).count
        Button(action: onExpand) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.brand)
                Text("\(exercise.name) · \(done)/\(exercise.sets.count)")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(exercise.name), done, \(done) of \(exercise.sets.count) sets"))
        .accessibilityHint(Text("Shows the sets"))
    }
}

private struct ExerciseSetsView: View {
    let exercise: WatchExercise
    let currentSetID: UUID?
    /// A finished exercise folds back into its one line.
    let onCollapse: () -> Void
    let onTap: (WatchSet) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if exercise.isComplete {
                Button(action: onCollapse) {
                    header
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Hides the sets"))
            } else {
                header
            }
            if !exercise.detail.isEmpty {
                Text(exercise.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let notes = exercise.notes, !notes.isEmpty {
                Text(notes)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            ForEach(exercise.sets) { workoutSet in
                SetPill(workoutSet: workoutSet, isCurrent: workoutSet.id == currentSetID) {
                    onTap(workoutSet)
                }
                .id(workoutSet.id)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(exercise.name)
                .font(.headline)
                .lineLimit(2)
            Spacer(minLength: 0)
            if exercise.isComplete {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.brand)
                    .accessibilityLabel(Text("Done"))
            }
        }
    }
}

private struct SetPill: View {
    let workoutSet: WatchSet
    let isCurrent: Bool
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Button(action: action) {
                HStack(spacing: 6) {
                    Image(systemName: symbol)
                    Text(workoutSet.index)
                        .font(.footnote.weight(.bold))
                        .monospacedDigit()
                    Text(workoutSet.label)
                        .font(.footnote)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Capsule().fill(fill))
                .overlay(Capsule().strokeBorder(isCurrent ? Color.white.opacity(0.85) : Color.clear, lineWidth: 2))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(spokenLabel))
            .accessibilityValue(Text(isCurrent ? "\(status), current" : status))
            if let bestLine {
                // The full line when it fits on one line, else "Best 60 kg" (the pill above has the
                // reps), as in the phone's narrow cells: a small watch doesn't get two lines per set.
                ViewThatFits(in: .horizontal) {
                    bestLabel(bestLine, lines: 1)
                    bestLabel(Self.shortBest(bestLine), lines: 1)
                    // Never the weight cut off: it wraps.
                    bestLabel(Self.shortBest(bestLine), lines: 2)
                }
                .padding(.horizontal, 10)
                // Read with the set it belongs to, not as a stop of its own.
                .accessibilityHidden(true)
            }
        }
    }

    /// "Best for 8 reps: 60 kg" under an open working set (the phone writes it; nil from older phones).
    private var bestLine: String? {
        guard !workoutSet.isClosed, let best = workoutSet.best, !best.isEmpty else { return nil }
        return best
    }

    private func bestLabel(_ text: String, lines: Int) -> some View {
        Label(text, systemImage: "trophy")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
            .lineLimit(lines)
            .minimumScaleFactor(0.8)
    }

    /// "Best 60 kg" from "Best for 8 reps: 60 kg" ("Best 60 kg × 10" from "… 60 kg × 10"); the
    /// line as it is when it has no ": ".
    private static func shortBest(_ line: String) -> String {
        guard let colon = line.range(of: ": ") else { return line }
        return "Best " + String(line[colon.upperBound...])
    }

    private var spokenLabel: String {
        let set = "Set \(workoutSet.index), \(SpokenSet.spoken(workoutSet.label))"
        guard let bestLine else { return set }
        return "\(set). \(SpokenSet.spoken(bestLine))"
    }

    private var status: String {
        if workoutSet.isDone { return "Done" }
        switch workoutSet.outcome {
        case nil: return "Not done"
        case "stopped"?: return "Stopped"
        default: return "Skipped"
        }
    }

    /// Done, a cardio phase stopped or skipped, or open.
    private var symbol: String {
        if workoutSet.isDone { return "checkmark.circle.fill" }
        switch workoutSet.outcome {
        case nil: return "circle"
        case "stopped"?: return "stop.circle"
        default: return "forward.circle"
        }
    }

    /// Done in the brand colour; the current set outlined.
    private var fill: Color {
        if workoutSet.isDone { return Color.brand }
        return isCurrent ? Color.white.opacity(0.22) : Color.white.opacity(0.14)
    }
}

// MARK: - Controls

private struct ControlsPage: View {
    let live: WatchLiveState
    /// Opens the end sheet (it belongs to the whole live view, so Finish can open it too).
    let onEnd: () -> Void
    /// Back to the workout after Pause, Resume or Water Lock.
    let onDone: () -> Void
    @Environment(WatchConnector.self) private var connector
    @Environment(WorkoutManager.self) private var workout
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @State private var confirmingDiscard = false

    var body: some View {
        let isMuted = live.voiceMuted == true
        let canMove = live.hasOpenSet
        // Water Lock only where the watch can swim and while it records (the system needs a workout).
        let offersWaterLock = WKInterfaceDevice.current().waterResistanceRating == .wr50 && workout.phase.isActive
        ScrollView {
            VStack(spacing: 8) {
                if !isLuminanceReduced {
                    LinkStatusChip()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 8) {
                    ControlButton(title: "End", systemImage: "xmark", tint: .red) {
                        onEnd()
                    }
                    ControlButton(
                        title: live.isPaused ? "Resume" : "Pause",
                        systemImage: live.isPaused ? "play.fill" : "pause.fill",
                        tint: .yellow
                    ) {
                        connector.perform(live.isPaused ? .resume : .pause)
                        onDone()
                    }
                }
                HStack(spacing: 8) {
                    ControlButton(
                        title: isMuted ? "Unmute voice" : "Mute voice",
                        systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                        tint: isMuted ? .orange : .mint
                    ) {
                        connector.perform(.toggleVoiceMute)
                    }
                    .accessibilityValue(Text(isMuted ? "Voice muted" : "Voice on"))
                    if offersWaterLock {
                        ControlButton(title: "Water Lock", systemImage: "drop.fill", tint: .cyan) {
                            WKInterfaceDevice.current().enableWaterLock()
                            onDone()
                        }
                    }
                }
                HStack(spacing: 8) {
                    ControlButton(title: "Back", systemImage: "backward.end.fill", tint: .cyan) {
                        connector.perform(.moveThread(-1))
                    }
                    .disabled(!canMove)
                    .opacity(canMove ? 1 : 0.4)
                    ControlButton(title: "Skip exercise", systemImage: "forward.end.fill", tint: .cyan) {
                        connector.perform(.moveThread(1))
                    }
                    .disabled(!canMove)
                    .opacity(canMove ? 1 : 0.4)
                }
                Button(role: .destructive) {
                    confirmingDiscard = true
                } label: {
                    Label("Discard workout", systemImage: "trash")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                recordingStatus
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .confirmationDialog("Discard workout?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) {
                connector.perform(.discard)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Nothing from this workout will be saved.")
        }
        .containerBackground(live.kind.pageBackground, for: .tabView)
    }

    @ViewBuilder
    private var recordingStatus: some View {
        switch workout.phase {
        case .running, .paused:
            Label("Recording to Health", systemImage: "heart.fill")
        case .starting:
            Label("Starting Health recording", systemImage: "heart")
        case .ending:
            Label("Saving to Health", systemImage: "heart")
        case .idle:
            Label("Not recording to Health", systemImage: "heart.slash")
        }
    }
}

private struct PendingFinish {
    let effort: Int?
}

private struct ControlButton: View {
    let title: String
    let systemImage: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            Button(action: action) {
                Image(systemName: systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(tint.opacity(0.22))
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(title))
            // The button already says it.
            Text(title)
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityHidden(true)
        }
    }
}

/// Confirms ending the workout and asks for effort (1–10) with a Digital Crown wheel. With sets
/// still open it says so: "End early?".
private struct EndWorkoutSheet: View {
    let live: WatchLiveState
    let onEnd: (Int?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var effort: Int

    /// The wheel starts at the kind's usual effort (a calm yoga flow isn't "somewhat hard"), as on the phone.
    init(live: WatchLiveState, onEnd: @escaping (Int?) -> Void) {
        self.live = live
        self.onEnd = onEnd
        _effort = State(initialValue: live.kind.defaultEffort)
    }

    var body: some View {
        let open = live.openSetCount
        NavigationStack {
            VStack(spacing: 6) {
                VStack(spacing: 0) {
                    Text("\(live.completedSets) of \(live.totalSets) sets · \(live.clockText)")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if open > 0 {
                        Text(open == 1 ? "1 set still open" : "\(open) sets still open")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }

                Picker("Effort", selection: $effort) {
                    ForEach(EffortScale.range, id: \.self) { value in
                        Text("\(value)")
                            .font(.title2.weight(.semibold))
                            .tag(value)
                    }
                }
                .pickerStyle(.wheel)
                .labelsHidden()

                Text("Effort · \(EffortScale.label(for: effort))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Button("Save") { end(with: effort) }
                    .buttonStyle(CapsuleButtonStyle(fill: .brand, foreground: .white))
                    .handGestureShortcut(.primaryAction)
                Button("Save without rating") { end(with: nil) }
                    .buttonStyle(CapsuleButtonStyle(fill: Color.white.opacity(0.18), foreground: .white))
            }
            .navigationTitle(open > 0 ? "End early?" : "End workout")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func end(with value: Int?) {
        onEnd(value)
        dismiss()
    }
}
