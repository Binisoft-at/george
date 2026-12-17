import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The running workout on the Lock Screen and in the Dynamic Island: what's due now, set n of m,
/// the rest or hold countdown, and the buttons (Start/Done, +15 s, Skip rest). The buttons run
/// their intents in the app (LiveActivityIntent), which updates the activity.
///
/// On Apple Watch (Smart Stack) and in CarPlay it's the small card instead; tapping it on the watch
/// opens George there (`WKSupportsLiveActivityLaunchAttributeTypes` in the watch app's Info.plist).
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
                    VStack(alignment: .leading, spacing: 4) {
                        KindBadge(symbol: attributes.symbol, size: 30)
                        if !state.allSetsDone, state.setCount > 0 {
                            Text("\(state.setNumber)/\(state.setCount)")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LiveCountdown(state: state, isStale: isStale, style: .expanded)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(state.allSetsDone ? "All sets done" : state.exercise)
                            .font(.headline)
                            .lineLimit(1)
                        Text(LiveText.subline(state, title: attributes.title))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    LiveActions(state: state, isStale: isStale)
                        .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: attributes.symbol)
                    .foregroundStyle(WidgetStyle.accent)
            } compactTrailing: {
                LiveCountdown(state: state, isStale: isStale, style: .compact)
            } minimal: {
                LiveMinimal(state: state, symbol: attributes.symbol, isStale: isStale)
            }
            .keylineTint(WidgetStyle.accent)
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

// MARK: - Lock Screen

struct WorkoutLockScreenView: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                KindBadge(symbol: attributes.symbol, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(attributes.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(state.allSetsDone ? "All sets done" : state.exercise)
                        .font(.headline)
                        .lineLimit(1)
                    let subline = LiveText.subline(state, title: attributes.title)
                    if !subline.isEmpty, !state.allSetsDone {
                        Text(subline)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                LiveCountdown(state: state, isStale: isStale, style: .large)
            }
            LiveProgress(state: state, isStale: isStale)
            LiveActions(state: state, isStale: isStale)
        }
        .padding(16)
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
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Image(systemName: state.isPaused ? "pause.fill" : attributes.symbol)
                        .foregroundStyle(WidgetStyle.accent)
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
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SmallCountdown(state: state, isStale: isStale)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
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
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            value
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(WidgetStyle.accent)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var value: some View {
        if let countdown = state.countdown, !isStale, !state.isPaused {
            Text(timerInterval: countdown.interval, countsDown: true)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 60, alignment: .trailing)
        } else if isStale, state.restEndsAt != nil, !state.isPaused {
            Text("Go")
        } else {
            Text("\(state.completedSets)/\(state.totalSets)")
        }
    }

    /// "Rest", "Hold", "Side 1 of 2", "Sets" – none for a cardio phase, whose name is on the left.
    private var label: String? {
        if let countdown = state.countdown, !isStale, !state.isPaused {
            if countdown.isRest { return "Rest" }
            return state.caption == nil ? state.holdCaption : nil
        }
        if isStale, state.restEndsAt != nil, !state.isPaused { return "Rest over" }
        return "Sets"
    }
}

/// The rest or hold countdown, "Paused", "Go", or the sets done.
struct LiveCountdown: View {
    enum Style { case large, expanded, compact }

    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool
    let style: Style

    var body: some View {
        if state.isPaused {
            switch style {
            case .compact:
                Image(systemName: "pause.fill").foregroundStyle(WidgetStyle.accent)
            case .large, .expanded:
                Label("Paused", systemImage: "pause.fill")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
        } else if let countdown = state.countdown, !isStale {
            switch style {
            case .compact:
                Text(timerInterval: countdown.interval, countsDown: true)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 46)
                    .foregroundStyle(WidgetStyle.accent)
            case .large, .expanded:
                VStack(alignment: .trailing, spacing: 0) {
                    Text(countdown.isRest ? "Rest" : state.holdCaption)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(timerInterval: countdown.interval, countsDown: true)
                        .font(style == .large ? .title.weight(.semibold) : .title2.weight(.semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: style == .large ? 96 : 76, alignment: .trailing)
                        .foregroundStyle(WidgetStyle.accent)
                }
            }
        } else if isStale, state.restEndsAt != nil {
            // The rest ran out before the app could update: the set is due.
            switch style {
            case .compact:
                Text("Go").font(.headline).foregroundStyle(WidgetStyle.accent)
            case .large, .expanded:
                VStack(alignment: .trailing, spacing: 0) {
                    Text("Rest over")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("Go")
                        .font(style == .large ? .title.weight(.bold) : .title2.weight(.bold))
                        .foregroundStyle(WidgetStyle.accent)
                }
            }
        } else {
            switch style {
            case .compact:
                Text("\(state.completedSets)/\(state.totalSets)")
                    .monospacedDigit()
                    .foregroundStyle(WidgetStyle.accent)
            case .large, .expanded:
                VStack(alignment: .trailing, spacing: 0) {
                    Text("Sets")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("\(state.completedSets)/\(state.totalSets)")
                        .font(style == .large ? .title.weight(.semibold) : .title2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(WidgetStyle.accent)
                }
            }
        }
    }
}

/// The countdown as a draining bar, otherwise the workout's progress.
struct LiveProgress: View {
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let countdown = state.countdown, !isStale, !state.isPaused {
                ProgressView(timerInterval: countdown.interval, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            } else {
                ProgressView(value: state.workoutProgress)
            }
            Text("\(state.completedSets) of \(state.totalSets) sets done")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .tint(WidgetStyle.accent)
    }
}

/// +15 s and Skip while resting, and the big Start/Done button.
struct LiveActions: View {
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        HStack(spacing: 8) {
            if state.isResting, !state.isPaused, !isStale {
                Button(intent: AddRestIntent(seconds: 15)) {
                    Label("15 s", systemImage: "plus")
                }
                .accessibilityLabel("Add 15 seconds of rest")
                Button(intent: SkipRestIntent()) {
                    Label("Skip", systemImage: "forward.end.fill")
                }
                .accessibilityLabel("Skip rest")
            }
            Spacer(minLength: 0)
            if state.isPaused {
                // Paused: the big button resumes – it never logs a set.
                Button(intent: ResumeWorkoutIntent()) {
                    Label(state.primaryLabel, systemImage: state.primarySymbol)
                        .font(.headline)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(WidgetStyle.accent)
                .accessibilityLabel("Resume the workout")
            } else if !state.allSetsDone {
                Button(intent: SetActionIntent()) {
                    Label(state.primaryLabel, systemImage: state.primarySymbol)
                        .font(.headline)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(WidgetStyle.accent)
            } else {
                Text("Finish in George")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.bordered)
        .tint(WidgetStyle.accent)
        .labelStyle(.titleAndIcon)
    }
}

/// The smallest Dynamic Island: a draining ring while a countdown runs, else the kind's symbol.
struct LiveMinimal: View {
    let state: WorkoutActivityAttributes.ContentState
    let symbol: String
    let isStale: Bool

    var body: some View {
        if let countdown = state.countdown, !isStale, !state.isPaused {
            ProgressView(timerInterval: countdown.interval, countsDown: true) {
                EmptyView()
            } currentValueLabel: {
                Image(systemName: countdown.isRest ? "timer" : "stopwatch")
                    .font(.system(size: 9, weight: .bold))
            }
            .progressViewStyle(.circular)
            .tint(WidgetStyle.accent)
        } else {
            Image(systemName: state.isPaused ? "pause.fill" : symbol)
                .foregroundStyle(WidgetStyle.accent)
        }
    }
}
