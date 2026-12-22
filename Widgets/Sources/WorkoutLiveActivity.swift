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
/// Done and Finish, the workout's own colour its identity. The Lock Screen and small cards and their
/// pieces live in Shared/WidgetViews/LiveActivityViews.swift (the app's widget gallery draws them).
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
                    WidgetKindBadge(symbol: attributes.symbol, size: 30, tintHex: attributes.tintHex)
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
                        LiveActivityButtons(state: state, isStale: isStale)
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
    WorkoutActivityAttributes.ContentState.paused
    WorkoutActivityAttributes.ContentState.saved
}

#Preview("Compact", as: .dynamicIsland(.compact), using: WorkoutActivityAttributes.preview) {
    WorkoutLiveActivity()
} contentStates: {
    WorkoutActivityAttributes.ContentState.resting
    WorkoutActivityAttributes.ContentState.working
    WorkoutActivityAttributes.ContentState.saved
}

#Preview("Minimal", as: .dynamicIsland(.minimal), using: WorkoutActivityAttributes.preview) {
    WorkoutLiveActivity()
} contentStates: {
    WorkoutActivityAttributes.ContentState.resting
    WorkoutActivityAttributes.ContentState.working
}

#Preview("Small") {
    VStack(spacing: 12) {
        WorkoutSmallView(attributes: .preview, state: .resting, isStale: false)
        WorkoutSmallView(attributes: .preview, state: .working, isStale: false)
        WorkoutSmallView(attributes: .preview, state: .paused, isStale: false)
        WorkoutSmallView(attributes: .preview, state: .saved, isStale: false)
    }
    .frame(width: 180)
    .padding()
    .background(.black)
    .environment(\.colorScheme, .dark)
}
