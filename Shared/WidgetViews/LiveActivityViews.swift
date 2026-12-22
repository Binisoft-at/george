#if os(iOS) && canImport(ActivityKit)
import AppIntents
import GeorgeCore
import SwiftUI
import WidgetKit

// The Live Activity's Lock Screen card and its small card (Apple Watch Smart Stack, CarPlay), plus
// the pieces the Dynamic Island shares with them. The widget extension draws them for the system;
// the app's widget gallery draws the same views for each state.
//
// Colours have one meaning: teal is a rest, green a running hold or phase, the accent only Start,
// Done and Finish, the workout's own colour its identity.

extension WorkoutActivityAttributes {
    /// The workout's own colour – identity, never an action. Activities from older app versions
    /// have none: a quiet grey then, as a widget's workout without a colour (the action orange stays
    /// for the buttons).
    var tint: Color { WidgetStyle.kind(hex: tintHex) }
}

/// Colours of the countdowns: teal for a rest, green for a running hold or cardio phase.
enum LiveColors {
    /// The bright fill, for rings and tints.
    static func countdown(_ kind: LiveGlance.Countdown.Kind?) -> Color {
        kind == .rest ? WidgetPalette.rest : WidgetPalette.work
    }

    /// The countdown's words and numbers: the darker text tones, readable on the light Lock Screen.
    static func countdownText(_ kind: LiveGlance.Countdown.Kind?) -> Color {
        kind == .rest ? WidgetPalette.restText : WidgetPalette.workText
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

/// The Lock Screen card: the clock line, what's due, the countdown, the workout's progress and the
/// buttons – or, after Finish, the "Workout saved" card.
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
                WidgetKindBadge(symbol: attributes.symbol, size: 40, tintHex: attributes.tintHex)
                VStack(alignment: .leading, spacing: 1) {
                    LiveClockLine(title: attributes.title, state: state)
                    Text(state.allSetsDone ? "All sets done" : state.exercise)
                        .font(.title3.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    let subline = LiveText.subline(state, title: attributes.title)
                    if !subline.isEmpty, !state.allSetsDone {
                        Text(subline)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                Spacer(minLength: 8)
                LiveCountdown(state: state, isStale: isStale, style: .large)
            }
            LiveProgress(state: state, tint: attributes.tint)
            LiveActivityButtons(state: state, isStale: isStale, showsFinish: true)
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
                        .minimumScaleFactor(0.7)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }
}

/// A saved workout's check: done, so the accent.
struct SavedMark: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: size * 0.9, weight: .semibold))
            .foregroundStyle(WidgetStyle.accent)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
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
                    .minimumScaleFactor(0.7)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                if !countdownRuns {
                    // No countdown to read: how far the workout is.
                    ProgressView(value: state.workoutProgress)
                        .tint(attributes.tint)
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
        if runs { return LiveColors.countdownText(state.countdownType) }
        return restIsOver ? WidgetPalette.restText : .secondary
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
            let color = LiveColors.countdownText(state.countdownType)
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
                    .foregroundStyle(WidgetPalette.restText)
            case .large, .expanded:
                VStack(alignment: .trailing, spacing: 0) {
                    Text("REST OVER")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(WidgetPalette.restText)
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

/// The workout's progress as a bar with "6/17", in the workout's own colour (the accent stays for
/// the button below it).
struct LiveProgress: View {
    let state: WorkoutActivityAttributes.ContentState
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            ProgressView(value: state.workoutProgress)
                .tint(tint)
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
/// Screen once every set is done, Finish. (The app's own `LiveActions` hands row actions down in
/// live mode, hence the name.)
struct LiveActivityButtons: View {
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
                        .foregroundStyle(WidgetStyle.onAccent)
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

    /// On the accent fill: its label colour (navy on the dark mode's peach, where the system's white
    /// wouldn't read).
    private var primaryLabel: some View {
        Label(state.primaryLabel, systemImage: state.primarySymbol)
            .font(.headline)
            .foregroundStyle(WidgetStyle.onAccent)
            .padding(.horizontal, 6)
    }
}
#endif
