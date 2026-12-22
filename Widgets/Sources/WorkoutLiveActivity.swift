import ActivityKit
import AppIntents
import GeorgeCore
import SwiftUI
import WidgetKit

/// The running workout on the Lock Screen and in the Dynamic Island: the workout and its clock,
/// what's due now, the rest or hold countdown, and the buttons (Start/Done, +15 s, Skip). The buttons
/// run their intents in the app (LiveActivityIntent), which updates the activity. After Finish it
/// stays for a while as a "Workout saved" card.
///
/// On Apple Watch (Smart Stack) and in CarPlay it's the small card instead; tapping it on the watch
/// opens George there (`WKSupportsLiveActivityLaunchAttributeTypes` in the watch app's Info.plist).
/// No `widgetURL`: iOS opens the app through NSUserActivityTypeLiveActivity, and the watch's launch
/// depends on that too.
///
/// Colours have one meaning: teal is a rest, green a running hold or phase, the accent only Start,
/// Done and Finish, the workout's own colour its identity.
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            let shown = context.state.shown(isStale: context.isStale)
            WorkoutActivityContent(attributes: context.attributes, state: shown.state, isStale: shown.isStale)
                .activitySystemActionForegroundColor(WidgetStyle.accent)
        } dynamicIsland: { context in
            // A cardio phase that ran out while the app slept: the next one, which started by itself.
            let shown = context.state.shown(isStale: context.isStale)
            let state = shown.state
            let isStale = shown.isStale
            let attributes = context.attributes
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    KindBadge(symbol: attributes.symbol, size: 30)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LiveCountdown(state: state, isStale: isStale, style: .expanded)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    LiveExpandedLines(attributes: attributes, state: state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !state.isSaved {
                        LiveActions(state: state, isStale: isStale)
                            .padding(.top, 4)
                    }
                }
            } compactLeading: {
                if state.isSaved {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(WidgetStyle.accent)
                } else {
                    Image(systemName: attributes.symbol)
                        .foregroundStyle(attributes.tint)
                }
            } compactTrailing: {
                LiveCountdown(state: state, isStale: isStale, style: .compact)
            } minimal: {
                LiveMinimal(state: state, attributes: attributes, isStale: isStale)
            }
            .keylineTint(attributes.tint)
        }
        .supplementalActivityFamilies([.small])
    }
}

/// The Lock Screen card on iPhone, the small card on Apple Watch and in CarPlay.
struct WorkoutActivityContent: View {
    @Environment(\.activityFamily) private var family
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        switch family {
        case .small:
            WorkoutSmallView(attributes: attributes, state: state, isStale: isStale)
        default:
            WorkoutLockScreenView(attributes: attributes, state: state, isStale: isStale)
        }
    }
}

extension WorkoutActivityAttributes {
    /// The workout's own colour – identity, never an action. Activities from older app versions
    /// have none and keep the brand blue they always had.
    var tint: Color { WidgetPalette.tint(hex: tintHex, fallback: WidgetStyle.accent) }
}

/// Colours of the countdowns: teal for a rest, green for a running hold or cardio phase.
enum LiveColors {
    static func countdown(_ kind: LiveGlance.Countdown.Kind?) -> Color {
        kind == .rest ? WidgetPalette.rest : WidgetPalette.work
    }
}

/// Lines shared by the Lock Screen and the Dynamic Island.
enum LiveText {
    /// "Set 2 of 4 · 8 × 60 kg", "Next: Active recovery 3:00" during a cardio phase, or the workout's
    /// progress once everything is done.
    static func subline(_ state: WorkoutActivityAttributes.ContentState, title: String) -> String {
        if state.allSetsDone { return "\(title) · \(state.completedSets) of \(state.totalSets) sets" }
        if state.caption != nil { return state.nextLine ?? state.setLine }
        return [state.setPosition, state.setLine].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// "UPPER · 12:04" with the workout clock running, or "PAUSED · 24:13".
struct LiveClockLine: View {
    let title: String
    let state: WorkoutActivityAttributes.ContentState
    var font: Font = .caption.weight(.bold)

    var body: some View {
        line
            .font(font)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .lineLimit(1)
    }

    private var line: Text {
        let name = title.uppercased()
        if state.isPaused {
            let paused = state.clockSeconds.map { "\(GlanceCopy.paused) · \(Format.clock($0))" } ?? GlanceCopy.paused
            return Text(verbatim: paused)
        }
        if let start = state.clockStart {
            return Text("\(name) · \(start, style: .timer)")
        }
        return Text(verbatim: name)
    }
}

// MARK: - Lock Screen

struct WorkoutLockScreenView: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        if state.isSaved {
            saved
        } else {
            live
        }
    }

    private var live: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                KindBadge(symbol: attributes.symbol, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    LiveClockLine(title: attributes.title, state: state)
                    Text(state.allSetsDone ? "All sets done" : state.exercise)
                        .font(.title3.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    let subline = LiveText.subline(state, title: attributes.title)
                    if !subline.isEmpty, !state.allSetsDone {
                        Text(subline)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 8)
                LiveCountdown(state: state, isStale: isStale, style: .large)
            }
            LiveProgress(state: state)
            LiveActions(state: state, isStale: isStale, showsFinish: true)
        }
        .padding(16)
    }

    private var saved: some View {
        HStack(alignment: .center, spacing: 12) {
            SavedMark(size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: attributes.title.uppercased())
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("Workout saved")
                    .font(.title3.bold())
                    .lineLimit(1)
                if let summary = state.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }
}

/// A saved workout's check: done, so the accent.
private struct SavedMark: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: size * 0.9, weight: .semibold))
            .foregroundStyle(WidgetStyle.accent)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - Dynamic Island

/// The expanded island's middle: the clock line, what's due and the set – or the saved workout.
private struct LiveExpandedLines: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        VStack(spacing: 2) {
            if state.isSaved {
                Text("Workout saved")
                    .font(.headline)
                    .lineLimit(1)
                Text(state.summary ?? attributes.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                LiveClockLine(title: attributes.title, state: state, font: .caption2.weight(.bold))
                Text(state.allSetsDone ? "All sets done" : state.exercise)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(LiveText.subline(state, title: attributes.title))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }
}

// MARK: - Apple Watch (Smart Stack) and CarPlay

/// The small card, about 150–200 × 70–80 pt on the watch: where you are, what's due, and the
/// countdown, big enough to read at a glance. No buttons – a tap opens George on the watch, which
/// logs the set (in CarPlay buttons wouldn't work anyway).
struct WorkoutSmallView: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        if state.isSaved {
            saved
        } else {
            live
        }
    }

    private var live: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Image(systemName: state.isPaused ? "pause.fill" : attributes.symbol)
                        .foregroundStyle(state.isPaused ? Color.secondary : attributes.tint)
                    Text(position)
                        .foregroundStyle(.secondary)
                }
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                Text(state.allSetsDone ? "All sets done" : state.exercise)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                if !countdownRuns {
                    // No countdown to read: how far the workout is.
                    ProgressView(value: state.workoutProgress)
                        .tint(WidgetStyle.accent)
                        .frame(height: 3)
                        .padding(.top, 3)
                        .accessibilityLabel("\(state.completedSets) of \(state.totalSets) sets done")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SmallCountdown(state: state, isStale: isStale)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private var saved: some View {
        HStack(alignment: .center, spacing: 6) {
            SavedMark(size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(attributes.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("Workout saved")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let summary = state.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private var countdownRuns: Bool {
        state.countdown != nil && !isStale && !state.isPaused
    }

    /// "Set 2 of 4", the cardio phase ("Hard 2/4"), or the workout's name.
    private var position: String {
        if state.allSetsDone { return attributes.title }
        if state.isPaused { return "Paused" }
        if let caption = state.caption { return caption }
        return state.setPosition.isEmpty ? attributes.title : state.setPosition
    }

    /// "8 × 60 kg", "Next: Active recovery 3:00" in a cardio phase, or the sets done at the end.
    private var detail: String {
        if state.allSetsDone { return "\(state.completedSets) of \(state.totalSets) sets" }
        if state.caption != nil, let next = state.nextLine { return next }
        return state.setLine
    }
}

/// The small card's trailing number: the rest or hold countdown, "Go" once a rest ran out, else
/// the sets done.
private struct SmallCountdown: View {
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            if let label {
                Text(label)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(color)
                    .lineLimit(1)
            }
            value
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
        }
    }

    private var runs: Bool { state.countdown != nil && !isStale && !state.isPaused }

    private var restIsOver: Bool { isStale && state.restEndsAt != nil && !state.isPaused }

    private var color: Color {
        if runs { return LiveColors.countdown(state.countdownType) }
        return restIsOver ? WidgetPalette.rest : .secondary
    }

    @ViewBuilder
    private var value: some View {
        if let countdown = state.countdown, runs {
            Text(timerInterval: countdown.interval, countsDown: true)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 60, alignment: .trailing)
        } else if restIsOver {
            Text("Go")
        } else {
            Text("\(state.completedSets)/\(state.totalSets)")
        }
    }

    /// "REST", "HOLD", "SIDE 1 OF 2", "SETS" – none for a cardio phase, whose name is on the left.
    private var label: String? {
        if runs {
            return state.countdownType == .phase ? nil : state.countdownCaption
        }
        if restIsOver { return "REST OVER" }
        return "SETS"
    }
}

// MARK: - Shared pieces

/// The rest or hold countdown (teal or green), "Go" once a rest ran out, the sets.
struct LiveCountdown: View {
    enum Style { case large, expanded, compact }

    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool
    let style: Style

    var body: some View {
        if state.isSaved {
            if style == .compact {
                Text("Saved")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        } else if let countdown = state.countdown, !isStale, !state.isPaused {
            let color = LiveColors.countdown(state.countdownType)
            switch style {
            case .compact:
                Text(timerInterval: countdown.interval, countsDown: true)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 44, alignment: .trailing)
                    .foregroundStyle(color)
            case .large, .expanded:
                VStack(alignment: .trailing, spacing: 0) {
                    Text(state.countdownCaption)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(timerInterval: countdown.interval, countsDown: true)
                        .font(.system(size: style == .large ? 40 : 28, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(width: style == .large ? 96 : 76, alignment: .trailing)
                        .foregroundStyle(color)
                }
            }
        } else if isStale, state.restEndsAt != nil, !state.isPaused {
            // The rest ran out before the app could update: the set is due.
            switch style {
            case .compact:
                Text("Go")
                    .font(.headline)
                    .foregroundStyle(WidgetPalette.rest)
            case .large, .expanded:
                VStack(alignment: .trailing, spacing: 0) {
                    Text("REST OVER")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(WidgetPalette.rest)
                    Text("Go")
                        .font(.system(size: style == .large ? 40 : 28, weight: .bold, design: .rounded))
                        .lineLimit(1)
                }
                .frame(width: style == .large ? 96 : 76, alignment: .trailing)
            }
        } else if state.isPaused {
            // The clock line says "PAUSED"; the island has only this corner for it.
            if style != .large {
                Image(systemName: "pause.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Paused")
            }
        } else {
            switch style {
            case .compact:
                Text(compactPosition)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            case .expanded:
                VStack(alignment: .trailing, spacing: 0) {
                    Text("SETS")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text("\(state.completedSets)/\(state.totalSets)")
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
            case .large:
                // The progress bar below shows the sets; the title keeps the width.
                EmptyView()
            }
        }
    }

    /// "2/4" within the exercise, else the workout's sets.
    private var compactPosition: String {
        state.setCount > 0 ? "\(state.setNumber)/\(state.setCount)" : "\(state.completedSets)/\(state.totalSets)"
    }
}

/// The workout's progress as a bar with "6/17".
struct LiveProgress: View {
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 8) {
            ProgressView(value: state.workoutProgress)
                .tint(WidgetStyle.accent)
            Text("\(state.completedSets)/\(state.totalSets)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(state.completedSets) of \(state.totalSets) sets done")
    }
}

/// +15 s and Skip while resting, and the one accent button: Start, Done, Resume – or, on the Lock
/// Screen once every set is done, Finish.
struct LiveActions: View {
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool
    /// Only the Lock Screen offers Finish; the island and the watch say where to finish.
    var showsFinish = false

    var body: some View {
        HStack(spacing: 8) {
            if state.isResting, !state.isPaused, !isStale {
                Button(intent: AddRestIntent(seconds: 15)) {
                    Label("15 s", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .tint(Color.secondary)
                .accessibilityLabel("Add 15 seconds of rest")
                Button(intent: SkipRestIntent()) {
                    Label("Skip", systemImage: "forward.end.fill")
                }
                .buttonStyle(.bordered)
                .tint(Color.secondary)
                .accessibilityLabel("Skip rest")
            }
            Spacer(minLength: 0)
            if state.isPaused {
                // Paused: the big button resumes – it never logs a set.
                Button(intent: ResumeWorkoutIntent()) {
                    primaryLabel
                }
                .buttonStyle(.borderedProminent)
                .tint(WidgetStyle.accent)
                .accessibilityLabel("Resume the workout")
            } else if !state.allSetsDone {
                Button(intent: SetActionIntent()) {
                    primaryLabel
                }
                .buttonStyle(.borderedProminent)
                .tint(WidgetStyle.accent)
            } else if showsFinish {
                // Opens the Finish sheet; a tap anywhere else opens live mode.
                Link(destination: AppLink.liveFinish.url) {
                    Label("Finish", systemImage: "flag.checkered")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(WidgetStyle.accent, in: Capsule())
                }
                .accessibilityLabel("Finish the workout")
            } else {
                Text("Finish in George")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .labelStyle(.titleAndIcon)
    }

    private var primaryLabel: some View {
        Label(state.primaryLabel, systemImage: state.primarySymbol)
            .font(.headline)
            .padding(.horizontal, 6)
    }
}

/// The smallest Dynamic Island: always a ring – the countdown draining (teal or green), else the
/// workout's sets filling up.
struct LiveMinimal: View {
    let state: WorkoutActivityAttributes.ContentState
    let attributes: WorkoutActivityAttributes
    let isStale: Bool

    var body: some View {
        if state.isSaved {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(WidgetStyle.accent)
        } else if let countdown = state.countdown, !isStale, !state.isPaused {
            let kind = state.countdownType
            ProgressView(timerInterval: countdown.interval, countsDown: true) {
                EmptyView()
            } currentValueLabel: {
                Image(systemName: kind == .rest ? "timer" : (kind == .phase ? "figure.run" : "stopwatch"))
                    .font(.system(size: 9, weight: .bold))
            }
            .progressViewStyle(.circular)
            .tint(LiveColors.countdown(kind))
        } else {
            ProgressView(value: state.workoutProgress) {
                EmptyView()
            } currentValueLabel: {
                Image(systemName: state.isPaused ? "pause.fill" : attributes.symbol)
                    .font(.system(size: 9, weight: .bold))
            }
            .progressViewStyle(.circular)
            .tint(attributes.tint)
        }
    }
}

// MARK: - Previews

#Preview("Lock", as: .content, using: WorkoutActivityAttributes.preview) {
    WorkoutLiveActivity()
} contentStates: {
    WorkoutActivityAttributes.ContentState.working
    WorkoutActivityAttributes.ContentState.resting
    WorkoutActivityAttributes.ContentState.holding
    WorkoutActivityAttributes.ContentState.paused
    WorkoutActivityAttributes.ContentState.allDone
    WorkoutActivityAttributes.ContentState.saved
}

#Preview("Island", as: .dynamicIsland(.expanded), using: WorkoutActivityAttributes.preview) {
    WorkoutLiveActivity()
} contentStates: {
    WorkoutActivityAttributes.ContentState.resting
    WorkoutActivityAttributes.ContentState.holding
    WorkoutActivityAttributes.ContentState.working
}

#Preview("Small") {
    VStack(spacing: 12) {
        WorkoutSmallView(attributes: .preview, state: .resting, isStale: false)
        WorkoutSmallView(attributes: .preview, state: .working, isStale: false)
        WorkoutSmallView(attributes: .preview, state: .saved, isStale: false)
    }
    .frame(width: 180)
    .padding()
    .background(.black)
    .environment(\.colorScheme, .dark)
}
