import SwiftUI
import GeorgeCore

/// Cardio phases on one clock (owner correction 2): a bar with a segment per phase, as long as its
/// time, and the clock table – "0:00–8:00 Warm-up", "8:00–12:00 Hard 1/4" … A tap on a phase ticks it
/// in a workout and opens it in a template.
struct PhaseTimelineView: View {
    let entries: [PhaseTimelineEntry]
    let content: WorkoutContent
    let mode: EditorMode
    /// False for a finished workout until Edit: a tap opens the phase instead of ticking it.
    let checkable: Bool
    let onToggleSet: (UUID) -> Void
    let onOpenItem: (UUID) -> Void

    private var total: Int { entries.last?.end ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            bar
                .frame(height: 14)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(entries) { entry in
                    row(entry)
                }
            }
            Text("Total \(Format.minutes(Double(total)))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Ink.secondary)
        }
        .padding(.vertical, 4)
    }

    private var bar: some View {
        GeometryReader { proxy in
            let spacing: CGFloat = 1
            let usable = max(0, proxy.size.width - spacing * CGFloat(max(0, entries.count - 1)))
            HStack(spacing: spacing) {
                ForEach(entries) { entry in
                    Rectangle()
                        .fill(entry.kind.timelineTint.opacity(state(of: entry) == .open ? 0.55 : 1))
                        .frame(width: total > 0 ? max(2, usable * CGFloat(entry.seconds) / CGFloat(total)) : 0)
                }
            }
            .clipShape(Capsule())
        }
    }

    private func row(_ entry: PhaseTimelineEntry) -> some View {
        let state = state(of: entry)
        return Button {
            if mode.isSession && checkable && state != .skipped {
                onToggleSet(entry.setID)
            } else {
                onOpenItem(entry.itemID)
            }
        } label: {
            HStack(spacing: 8) {
                Text(entry.clock)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Ink.secondary)
                    .frame(minWidth: 84, alignment: .leading)
                Circle()
                    .fill(entry.kind.timelineTint)
                    .frame(width: 8, height: 8)
                Text(entry.label)
                    .font(.subheadline.weight(entry.kind.isHard ? .semibold : .regular))
                    .foregroundStyle(state == .skipped ? Ink.secondary : Ink.primary)
                    .strikethrough(state == .skipped, color: Ink.secondary)
                Spacer(minLength: 4)
                if mode.isSession {
                    stateSymbol(state)
                }
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.label), \(entry.clock)")
        .accessibilityValue(mode.isSession ? state.title : "")
    }

    @ViewBuilder
    private func stateSymbol(_ state: PhaseState) -> some View {
        switch state {
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
        case .skipped:
            Image(systemName: "forward.circle").foregroundStyle(Ink.secondary)
        case .stopped:
            Image(systemName: "stop.circle").foregroundStyle(Tone.cautionText)
        case .open:
            Image(systemName: "circle").foregroundStyle(Color.secondary.opacity(0.5))
        }
    }

    private enum PhaseState {
        case open, done, skipped, stopped

        var title: String {
            switch self {
            case .open: return "Open"
            case .done: return "Done"
            case .skipped: return "Skipped"
            case .stopped: return "Stopped early"
            }
        }
    }

    private func state(of entry: PhaseTimelineEntry) -> PhaseState {
        guard mode.isSession, let set = content.set(id: entry.setID) else { return .open }
        if set.isDone { return .done }
        switch set.outcome {
        case .skipped: return .skipped
        case .stopped: return .stopped
        case nil: return .open
        }
    }
}

extension PhaseKind {
    /// The colour of a phase in the timeline: calm for warm-up, recovery and cool-down, stronger the
    /// harder it gets.
    var timelineTint: Color {
        switch self {
        case .warmUp: return .yellow
        case .easy: return .mint
        case .zone2: return .green
        case .tempo: return .orange
        case .hard: return .red
        case .activeRecovery: return .teal
        case .coolDown: return .blue
        }
    }
}
