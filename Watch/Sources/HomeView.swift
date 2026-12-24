import SwiftUI
import WidgetKit
import GeorgeCore

struct HomeView: View {
    @Environment(WatchConnector.self) private var connector
    @Environment(WorkoutManager.self) private var workout
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingLive = false
    @State private var didAutoOpen = false
    @State private var countdown: CountdownRequest?
    @State private var shownSummary: ShownSummary?
    /// The last `WatchLaunchRequest.startNext` handled: each request opens one countdown.
    @State private var handledStartNext = 0
    /// Moved past the recording's grace time, so "Starting workout from iPhone…" gives way then.
    @State private var graceCheck = Date()

    var body: some View {
        NavigationStack {
            content
                .overlay { startStripe }
                .navigationTitle("George")
                .navigationDestination(isPresented: $showingLive) {
                    LiveWorkoutView()
                }
                .sheet(item: $countdown) { request in
                    StartCountdownView(target: request.target, holds: request.holds) {
                        countdown = nil
                        connector.requestStart(request.target.command, title: request.target.title)
                    } onCancel: {
                        countdown = nil
                    }
                    .environment(connector)
                }
        }
        // Open the live workout when one starts (here or on the phone) and close it when it ends.
        .onChange(of: connector.live?.sessionID, initial: true) { oldValue, newValue in
            guard newValue != nil else {
                showingLive = false
                return
            }
            shownSummary = nil
            countdown = nil
            if newValue != oldValue || !didAutoOpen {
                didAutoOpen = true
                if newValue == oldValue {
                    // Restored at launch (the initial pass): push once Home is on screen, as a phone update would.
                    // A destination pushed in the first frame keeps the hidden bar's inset, and the pages start ~60 pt low.
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(300))
                        guard connector.live?.sessionID == newValue else { return }
                        showingLive = true
                    }
                } else {
                    showingLive = true
                }
            }
        }
        // The summary of a just-finished workout, once the live pages are gone.
        .onChange(of: connector.finishSummary?.sessionID, initial: true) { _, newValue in
            guard newValue != nil else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                guard let summary = connector.finishSummary, !showingLive, shownSummary == nil, countdown == nil else { return }
                shownSummary = ShownSummary(summary: summary)
            }
        }
        .sheet(item: $shownSummary) { shown in
            FinishSummaryView(summary: shown.summary) {
                shownSummary = nil
            }
            .environment(connector)
            .environment(workout)
            // Closed with Done or swiped away: don't offer it again.
            .onDisappear { connector.dismissFinishSummary(shown.summary.sessionID) }
        }
        // The Start Workout control (and anything else that asks for the next workout).
        .onChange(of: WatchLaunchRequest.shared.startNext, initial: true) { _, value in
            handleStartNext(value)
        }
        // A complication or Smart Stack widget: the running workout, or Home – never a start.
        .onOpenURL { url in
            guard let link = AppLink.parse(url) else { return }
            connector.refresh()
            switch link {
            case .live, .liveFinish:
                guard connector.live != nil else { return }
                shownSummary = nil
                showingLive = true
            case .today, .streak, .template:
                if connector.live == nil { showingLive = false }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { connector.refresh() }
        }
        // Opened from the iPhone's Live Activity in the Smart Stack: straight to the running workout
        // (also when the live pages were closed before). Without one yet, the phone's next live state
        // opens them.
        .onContinueUserActivity(NSUserActivityTypeLiveActivity) { _ in
            connector.refresh()
            guard connector.live != nil else { return }
            shownSummary = nil
            showingLive = true
        }
        .task(id: workout.recordingStartedAt) {
            guard let startedAt = workout.recordingStartedAt else { return }
            let wait = startedAt.addingTimeInterval(WorkoutManager.orphanGrace).timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait + 0.2)) }
            guard !Task.isCancelled else { return }
            graceCheck = Date()
        }
        .task {
            guard !WatchDemoLaunch.isRunning else {
                await WatchDemoLaunch.applyAfterLaunch()
                // "home-countdown": the 3-2-1 for the card's workout, held at 3.
                if WatchDemoLaunch.holdsCountdown, let snapshot = connector.snapshot, let target = StartTarget.next(in: snapshot) {
                    countdown = CountdownRequest(target: target, holds: true)
                }
                return
            }
            await workout.requestAuthorization()
        }
    }

    /// The recording is of a workout the iPhone handed over to a Mac (it goes on until that ends).
    private var isHandedOver: Bool {
        guard let id = workout.sessionID else { return false }
        return WatchRecordingEnd.verdict(for: id, in: connector.snapshot) == .keep
    }

    /// A recording the phone just launched whose workout hasn't arrived yet: no red End row while
    /// it's still within its grace time.
    private var isStartingFromPhone: Bool {
        guard workout.phase.isActive, workout.sessionID == nil, connector.live == nil,
              let startedAt = workout.recordingStartedAt else { return false }
        return max(graceCheck, startedAt).timeIntervalSince(startedAt) < WorkoutManager.orphanGrace
    }

    /// A start on its way, round the screen's edge: the wait for the phone empties toward the
    /// moment it gives up; starting on the phone or from it runs round while it loads.
    @ViewBuilder
    private var startStripe: some View {
        if connector.live == nil {
            if let request = connector.startRequest {
                if request.status == .waitingForPhone {
                    CountdownStripe(endsAt: request.sentAt.addingTimeInterval(WatchConnector.startLifetime),
                                    total: WatchConnector.startLifetime)
                } else {
                    EdgeStripe()
                }
            } else if isStartingFromPhone {
                EdgeStripe()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot = connector.snapshot {
            let startingFromPhone = isStartingFromPhone
            // Nothing new while a workout runs, a start is pending or the phone's is on its way.
            let canStart = connector.live == nil && connector.startRequest == nil && !startingFromPhone
            let next = canStart ? StartTarget.next(in: snapshot) : nil
            List {
                if let live = connector.live {
                    Section {
                        ResumeRow(live: live) { showingLive = true }
                    }
                } else if let request = connector.startRequest {
                    Section {
                        StartRequestRow(request: request, isReachable: connector.isReachable) { connector.cancelStart() }
                    }
                } else if startingFromPhone {
                    Section {
                        StartingFromPhoneRow()
                    }
                } else if workout.phase.isActive {
                    Section {
                        UnmatchedRecordingRow(handedOver: isHandedOver) { workout.end() }
                    }
                }

                if let next {
                    Section {
                        NextWorkoutCard(target: next, restReason: snapshot.restDay.flatMap { $0.isOn(Date()) ? $0.reason : nil }) {
                            presentCountdown(for: next)
                        }
                    }
                }

                if let problem = connector.startProblem, connector.live == nil, connector.startRequest == nil {
                    Section {
                        StartProblemRow(message: problem) { connector.clearStartProblem() }
                    }
                }

                if let streak = snapshot.streak {
                    Section {
                        StreakRow(streak: streak)
                    }
                }

                let planned = snapshot.upcoming.filter { StartTarget.id(session: $0) != next?.id }
                if !planned.isEmpty {
                    Section("Up next") {
                        ForEach(planned) { session in
                            Button {
                                presentCountdown(for: StartTarget(session: session))
                            } label: {
                                WorkoutRow(kind: session.kind, title: session.title,
                                           subtitle: [session.stageLabel, DayLabel.text(for: session.date)].compactMap { $0 }.joined(separator: " · "))
                            }
                            .disabled(!canStart)
                        }
                    }
                }

                let templates = StartTarget.ordered(snapshot.templates).filter { StartTarget.id(template: $0) != next?.id }
                if !templates.isEmpty {
                    Section("Start") {
                        ForEach(templates) { template in
                            Button {
                                presentCountdown(for: StartTarget(template: template))
                            } label: {
                                WorkoutRow(
                                    kind: template.kind,
                                    title: template.name,
                                    subtitle: StartTarget.subtitle(for: template),
                                    isSuggested: template.isSuggested
                                )
                            }
                            .disabled(!canStart)
                        }
                    }
                }

                if snapshot.upcoming.isEmpty && snapshot.templates.isEmpty {
                    Text("Add a program or template in George on your iPhone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if connector.isActivated && !connector.isReachable {
                    Label("iPhone not connected", systemImage: "iphone.slash")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            }
            .containerBackground(background, for: .navigation)
        } else if connector.isActivated && connector.isReachable {
            // The phone is there; its first snapshot is on its way.
            Text("Getting your plan…")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Loading: the stripe runs round the screen's edge.
                .overlay { EdgeStripe() }
        } else {
            // George instead of a phone glyph; the words still say the iPhone is needed.
            ContentUnavailableView {
                Label {
                    Text("Open George on your iPhone")
                } icon: {
                    WatchBuddy(height: 48)
                }
            } description: {
                Text("Your workouts, plan and streak will show up here.")
            }
        }
    }

    /// Black with a faint neutral wash: the card carries the colour.
    private var background: LinearGradient {
        LinearGradient(colors: [Color.white.opacity(0.08), Color.black], startPoint: .top, endPoint: .bottom)
    }

    /// The 3-2-1 before a start (it replaces the old confirmation); a summary still up closes first.
    private func presentCountdown(for target: StartTarget) {
        guard connector.live == nil, connector.startRequest == nil else { return }
        guard shownSummary != nil else {
            countdown = CountdownRequest(target: target, holds: false)
            return
        }
        shownSummary = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard connector.live == nil, connector.startRequest == nil, countdown == nil else { return }
            countdown = CountdownRequest(target: target, holds: false)
        }
    }

    /// One countdown per request: the running workout when there is one, else the card's workout.
    private func handleStartNext(_ value: Int) {
        guard value > handledStartNext else { return }
        handledStartNext = value
        if connector.live != nil {
            shownSummary = nil
            showingLive = true
            return
        }
        guard countdown == nil, let snapshot = connector.snapshot, let target = StartTarget.next(in: snapshot) else { return }
        presentCountdown(for: target)
    }
}

// MARK: - Start targets

/// A workout Home can start: today's planned one, or a template.
private struct StartTarget {
    /// As `WatchStartChoice.id`: "session-<id>" or "template-<id>".
    let id: String
    let title: String
    let kind: WorkoutKind
    /// "6 exercises · ~55 min", "W9 · Today".
    let detail: String
    let isPlannedToday: Bool
    let command: WatchCommand

    init(template: WatchTemplate) {
        id = Self.id(template: template)
        title = template.name
        kind = template.kind
        detail = Self.subtitle(for: template)
        isPlannedToday = false
        command = .startTemplate(template.id)
    }

    init(session: WatchSessionSummary, now: Date = Date()) {
        id = Self.id(session: session)
        title = session.title
        kind = session.kind
        detail = [session.stageLabel, session.kind.displayName, DayLabel.text(for: session.date)].compactMap { $0 }.joined(separator: " · ")
        isPlannedToday = SnapshotTiming.plan(session.date, on: now, calendar: .current) == .today
        command = .startSession(session.id)
    }

    static func id(template: WatchTemplate) -> String { "template-\(template.id.uuidString)" }
    static func id(session: WatchSessionSummary) -> String { "session-\(session.id.uuidString)" }

    /// The card's workout, as `WatchStartResolver` picks the next one: planned today, else the
    /// suggested template, else the first template.
    static func next(in snapshot: WatchSnapshot, now: Date = Date()) -> StartTarget? {
        if let today = snapshot.upcoming.first(where: { SnapshotTiming.plan($0.date, on: now, calendar: .current) == .today }) {
            return StartTarget(session: today, now: now)
        }
        return ordered(snapshot.templates).first.map { StartTarget(template: $0) }
    }

    /// Suggested templates first, otherwise in the phone's order.
    static func ordered(_ templates: [WatchTemplate]) -> [WatchTemplate] {
        templates.filter(\.isSuggested) + templates.filter { !$0.isSuggested }
    }

    /// "W9 · 6 exercises · ~110 min": the week a Start uses (plan templates) first.
    static func subtitle(for template: WatchTemplate) -> String {
        var parts = [template.stageLabel].compactMap { $0 }
        if !template.subtitle.isEmpty { return (parts + [template.subtitle]).joined(separator: " · ") }
        if template.exerciseCount > 0 {
            parts.append("\(template.exerciseCount) exercise\(template.exerciseCount == 1 ? "" : "s")")
        }
        if template.estimatedMinutes > 0 { parts.append("~\(template.estimatedMinutes) min") }
        return parts.joined(separator: " · ")
    }
}

/// A countdown sheet, presented once per request.
private struct CountdownRequest: Identifiable {
    let id = UUID()
    let target: StartTarget
    /// The "home-countdown" demo: held at 3, never starts.
    let holds: Bool
}

/// A just-saved workout's summary, presented once.
private struct ShownSummary: Identifiable {
    let summary: WatchFinishSummary
    var id: UUID { summary.sessionID }
}

// MARK: - Next workout

/// Home's first thing: the workout a plain Start means, on a plain card, with Start (Double Tap).
/// George leads it, small and still; the eyebrow and the wash keep the workout's own colour.
/// On a rest day (the phone's Today says so) the eyebrow says REST DAY in the rest colour, the reason
/// shows, and Start is a plain capsule without Double Tap – it's there, but nothing pushes.
private struct NextWorkoutCard: View {
    let target: StartTarget
    /// Why today is a rest day ("Goal met · 3 of 3 days"); nil on a training day.
    var restReason: String? = nil
    let onStart: () -> Void

    var body: some View {
        let resting = restReason != nil
        let startLabel: String = resting ? "Start \(target.title) anyway" : "Start \(target.title)"
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                WatchBuddy(height: 24)
                Text(resting ? GlanceCopy.restDay : (target.isPlannedToday ? GlanceCopy.plannedToday : GlanceCopy.upNext))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(resting ? Color.rest : target.kind.tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if let restReason {
                Text(restReason)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(target.title)
                .watchFont(.hero, design: .default)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if !target.detail.isEmpty {
                Text(target.detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Button(action: onStart) {
                Label(resting ? "Start Anyway" : "Start", systemImage: "play.fill")
            }
            .buttonStyle(resting
                         ? CapsuleButtonStyle(fill: Color.white.opacity(0.18), foreground: .white)
                         : CapsuleButtonStyle(fill: .brand, foreground: .onBrand))
            .handGestureShortcut(.primaryAction, isEnabled: !resting)
            .accessibilityLabel(Text(startLabel))
            .padding(.top, 2)
        }
        .padding(.vertical, 6)
        .listRowBackground(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient(colors: [target.kind.tint.opacity(0.25), .clear], startPoint: .top, endPoint: .bottom))
                )
        )
    }
}

/// 3-2-1 before the workout starts: a click each second, then the start goes to the phone. Start
/// now skips the wait; Cancel sends nothing. With VoiceOver it waits for Start now.
private struct StartCountdownView: View {
    let target: StartTarget
    /// Held at 3 (the demo screen).
    let holds: Bool
    let onStart: () -> Void
    let onCancel: () -> Void
    @Environment(WatchConnector.self) private var connector
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var remaining = 3
    @State private var didStart = false

    private static let seconds = 3

    /// Said while the phone is away: the start waits for it (and can still be cancelled then).
    private var message: String? {
        guard !connector.isReachable, !WatchDemoLaunch.isRunning else { return nil }
        let minutes = Int(WatchConnector.startLifetime / 60)
        return "Your iPhone isn't connected. The watch waits up to \(minutes) min for it – you can cancel."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 8) {
                    number
                    Text(target.title)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    if let message {
                        Text(message)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button(action: start) {
                        Label("Start now", systemImage: "play.fill")
                    }
                    .buttonStyle(CapsuleButtonStyle(fill: .brand, foreground: .onBrand))
                    .handGestureShortcut(.primaryAction)
                    // Black between the pill's ends and the peach stripe round the edge: full width,
                    // the two ran together into one band.
                    .padding(.horizontal, EdgeStripe.lineWidth + 8)
                }
                .frame(maxWidth: .infinity)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", action: onCancel)
                }
            }
            // Opaque: Home's Start and glow don't shine through the countdown.
            .containerBackground(Color.black, for: .navigation)
            // The three seconds as the stripe round the screen's edge. Reduce Motion: the number
            // alone counts; the stripe stays full.
            .overlay {
                EdgeStripe(remaining: reduceMotion ? 1 : Double(remaining) / Double(Self.seconds), tint: .brand)
                    .animation(reduceMotion ? nil : .linear(duration: 1), value: remaining)
            }
        }
        .task {
            // Gone (Cancel) mid-count: the sleep ends early and nothing starts.
            guard !holds, !voiceOverEnabled else { return }
            while remaining > 0 {
                Haptics.click()
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                remaining -= 1
            }
            start()
        }
    }

    private var number: some View {
        Text("\(max(remaining, 1))")
            .font(.system(size: 64, weight: .bold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.top, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(voiceOverEnabled || holds ? "Ready to start" : "Starting in \(remaining)"))
    }

    /// Once: the countdown's end and Start now can't both send it.
    private func start() {
        guard !didStart else { return }
        didStart = true
        onStart()
    }
}

// MARK: - Start status

/// "Waiting for iPhone…" / "Starting…" with Cancel, so a start never fires unnoticed later. The
/// wait runs round the screen's edge (Home's `startStripe`).
private struct StartRequestRow: View {
    let request: StartRequest
    let isReachable: Bool
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(request.status == .waitingForPhone ? "Waiting for iPhone…" : "Starting on iPhone…")
                        .font(.headline)
                        .lineLimit(2)
                    if let title = request.title {
                        Text(title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            if request.status == .waitingForPhone {
                // A timer the system counts down by itself (no redraw each second), to the request's end.
                let deadline = request.sentAt.addingTimeInterval(WatchConnector.startLifetime)
                let left = Text(timerInterval: request.sentAt...max(request.sentAt, deadline), countsDown: true)
                Group {
                    if isReachable {
                        Text("Sending… gives up in \(left).")
                    } else {
                        Text("Bring your iPhone closer or turn on Bluetooth. Gives up in \(left).")
                    }
                }
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Button("Cancel", role: .cancel, action: onCancel)
        }
        .padding(.vertical, 4)
    }
}

/// The phone launched a recording here and its workout is on the way: no End, it resolves itself.
private struct StartingFromPhoneRow: View {
    var body: some View {
        Text("Starting workout from iPhone…")
            .font(.headline)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
    }
}

private struct StartProblemRow: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Attention is amber: orange is the action colour now.
            Label("Not started", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(Color.attention)
            Text(message)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("OK", action: onDismiss)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Rows

/// The running workout, first on Home: "IN PROGRESS · 24:13" over its name.
private struct ResumeRow: View {
    let live: WatchLiveState
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(live.isPaused ? GlanceCopy.paused : GlanceCopy.inProgress)
                        .font(.caption2.weight(.bold))
                        .lineLimit(1)
                    Text(verbatim: "·")
                        .font(.caption2.weight(.bold))
                    Self.clock(live)
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    Image(systemName: live.isPaused ? "pause.circle.fill" : live.kind.symbol)
                        .font(.title3)
                    Text(live.title)
                        .font(.headline)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                }
            }
            .foregroundStyle(live.kind.onTint)
            .padding(.vertical, 4)
        }
        .accessibilityLabel(Text(live.isPaused ? "Paused: \(live.title). Resume workout" : "In progress: \(live.title). Resume workout"))
        .listRowBackground(
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(live.kind.tint.gradient)
        )
    }

    /// The workout clock as a timer the system advances itself: anchored where it would have
    /// started had it never paused; paused, held at its active time.
    private static func clock(_ live: WatchLiveState) -> Text {
        let start: Date
        let pause: Date?
        if !live.isPaused, let resumedAt = live.resumedAt {
            start = resumedAt.addingTimeInterval(-live.accumulatedSeconds)
            pause = nil
        } else {
            start = live.startedAt
            pause = live.startedAt.addingTimeInterval(live.accumulatedSeconds)
        }
        return Text(timerInterval: start...Date.distantFuture, pauseTime: pause, countsDown: false, showsHours: true)
    }
}

/// A HealthKit recording with no George workout behind it (e.g. the phone ended it while unreachable),
/// or one for a workout that continues on a Mac (`handedOver`).
private struct UnmatchedRecordingRow: View {
    var handedOver = false
    let onEnd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Recording on watch", systemImage: "heart.fill")
                .font(.headline)
                .foregroundStyle(.red)
            Text(handedOver ? "The workout continues on your Mac. Heart rate and calories are recorded here." : "No workout is running in George on your iPhone.")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Button("End recording", role: .destructive, action: onEnd)
        }
        .padding(.vertical, 4)
    }
}

/// The streak in one compact row: weeks, this week's days as dots, days of the goal, and a shield
/// while a save is left (two lines when one doesn't fit).
private struct StreakRow: View {
    let streak: WatchStreak

    private static let flame = LinearGradient(colors: [Color(red: 1, green: 0.76, blue: 0.24), Color(red: 1, green: 0.42, blue: 0.10)],
                                              startPoint: .top, endPoint: .bottom)

    var body: some View {
        let now = Date()
        let dots = Array(SnapshotTiming.dots(streak.dots, weekStart: streak.weekStart, on: now, calendar: .current).prefix(7))
        let doneDays = SnapshotTiming.doneDays(streak.doneDays, weekStart: streak.weekStart, on: now, calendar: .current)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                weeks
                dotRow(dots)
                count(doneDays)
                shield
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    weeks
                    Spacer(minLength: 4)
                    count(doneDays)
                    shield
                }
                dotRow(dots)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spoken(doneDays: doneDays)))
    }

    private var weeks: some View {
        Label {
            Text("\(streak.weeks) wk")
                .monospacedDigit()
                .lineLimit(1)
        } icon: {
            Image(systemName: "flame.fill")
                .foregroundStyle(Self.flame)
        }
        .font(.system(.footnote, design: .rounded, weight: .bold))
        .fixedSize()
    }

    private func dotRow(_ dots: [Bool]) -> some View {
        HStack(spacing: 3) {
            ForEach(Array(dots.enumerated()), id: \.offset) { item in
                Circle()
                    .fill(item.element ? AnyShapeStyle(Self.flame) : AnyShapeStyle(Color.white.opacity(0.2)))
                    .frame(width: 7, height: 7)
            }
        }
        .fixedSize()
    }

    private func count(_ doneDays: Int) -> some View {
        Text("\(doneDays)/\(streak.goal)")
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .fixedSize()
    }

    @ViewBuilder
    private var shield: some View {
        if streak.credits > 0 {
            Image(systemName: "shield.fill")
                .font(.caption2)
                .foregroundStyle(.cyan)
        }
    }

    private func spoken(doneDays: Int) -> String {
        var text = "\(streak.weeks)-week streak, \(doneDays) of \(streak.goal) days this week"
        if streak.credits > 0 { text += ", \(streak.credits) save\(streak.credits == 1 ? "" : "s") left" }
        return text
    }
}

private struct WorkoutRow: View {
    let kind: WorkoutKind
    let title: String
    let subtitle: String
    var isSuggested = false

    var body: some View {
        HStack(spacing: 10) {
            KindIcon(kind: kind)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.headline)
                    .lineLimit(2)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if isSuggested {
                Image(systemName: "star.fill")
                    .font(.caption2)
                    .foregroundStyle(.yellow)
                    .accessibilityLabel(Text("Suggested"))
            }
        }
        .padding(.vertical, 2)
    }
}
