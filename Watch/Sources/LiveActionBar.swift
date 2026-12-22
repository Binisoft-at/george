import SwiftUI
import GeorgeCore

/// The live pages' floating bottom bar (Liquid Glass, as floating controls are): Edit leading, the
/// page's one primary action in the brand colour in the centre, and +15 while resting or Skip while
/// a cardio phase runs trailing.
struct LiveActionBar: ToolbarContent {
    let live: WatchLiveState
    /// The moment the page shows (its timeline's date): whether a rest or a phase runs.
    let date: Date
    /// Double Tap presses the primary – on the metrics page only, so one control owns the gesture.
    var usesDoubleTap = false
    /// Opens the set log sheet for the set that's due.
    let onEdit: () -> Void
    /// Opens the end sheet (Finish once every set is done).
    let onFinish: () -> Void

    /// Bottom padding for a page's scrolling content, so its last line scrolls clear of the bar.
    static let clearance: CGFloat = 40

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .bottomBar) {
            LiveEditButton(isEnabled: live.due != nil, action: onEdit)
            LivePrimaryButton(live: live, usesDoubleTap: usesDoubleTap, onFinish: onFinish)
            LiveTrailingButton(live: live, date: date)
        }
    }
}

private struct LiveEditButton: View {
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Edit reps and weight", systemImage: "square.and.pencil")
                .labelStyle(.iconOnly)
        }
        .disabled(!isEnabled)
        .accessibilityLabel(Text("Edit reps and weight"))
    }
}

/// Resume while paused, Start while a set waits and the Start button is on, Finish once no set is
/// open, otherwise Done for the set that's due.
private struct LivePrimaryButton: View {
    let live: WatchLiveState
    let usesDoubleTap: Bool
    let onFinish: () -> Void
    @Environment(WatchConnector.self) private var connector

    private enum Action {
        case resume, start, finish, done
    }

    private var action: Action {
        if live.isPaused { return .resume }
        if live.primaryIsStart { return .start }
        if !live.hasOpenSet { return .finish }
        return .done
    }

    var body: some View {
        let next = action
        Button {
            perform(next)
        } label: {
            Label(Self.title(next), systemImage: Self.symbol(next))
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .buttonStyle(.glassProminent)
        .tint(Color.brand)
        .handGestureShortcut(.primaryAction, isEnabled: usesDoubleTap)
        .accessibilityLabel(Text(Self.spoken(next)))
    }

    private func perform(_ tapped: Action) {
        switch tapped {
        case .resume:
            // Paused: carries on – never logs a set or starts one.
            connector.perform(.resume)
        case .start:
            connector.perform(.startSet)
        case .finish:
            onFinish()
        case .done:
            // The set shown, by id: a reflex tap after the phone already logged it (end of a hold)
            // changes nothing, and it never logs whatever set the phone has moved on to.
            guard let due = live.due else { return }
            connector.perform(.completeSet(id: due.set.id, reps: nil, weightKg: nil))
        }
    }

    private static func title(_ action: Action) -> String {
        switch action {
        case .resume: "Resume"
        case .start: "Start"
        case .finish: "Finish"
        case .done: "Done"
        }
    }

    private static func symbol(_ action: Action) -> String {
        switch action {
        case .resume, .start: "play.fill"
        case .finish: "flag.checkered"
        case .done: "checkmark"
        }
    }

    private static func spoken(_ action: Action) -> String {
        switch action {
        case .resume: "Resume workout"
        case .start: "Start set"
        case .finish: "Finish workout"
        case .done: "Done set"
        }
    }
}

/// +15 while resting, Skip while a cardio phase runs (for a phone that reads it), otherwise an
/// empty slot of the same size, so the primary stays in the centre.
private struct LiveTrailingButton: View {
    let live: WatchLiveState
    let date: Date
    @Environment(WatchConnector.self) private var connector

    private var isResting: Bool {
        !live.isPaused && live.restRemaining(at: date) != nil
    }

    private var phaseRuns: Bool {
        guard !live.isPaused, let schedule = live.phaseSchedule else { return false }
        return schedule.pausedRemaining == nil && !schedule.phases.isEmpty
    }

    var body: some View {
        if isResting {
            Button {
                connector.perform(.addRest(15))
            } label: {
                Text(verbatim: "+15")
                    .monospacedDigit()
            }
            .accessibilityLabel(Text("Add 15 seconds of rest"))
        } else if phaseRuns, connector.snapshot?.readsSkipSet == true {
            Button {
                // The phase shown, by id (as Done): never one the clock moved on to since.
                guard let phase = live.phaseSchedule?.current(at: date) else { return }
                connector.perform(.skipSet(phase.setID))
            } label: {
                Label("Skip phase", systemImage: "forward.end.fill")
                    .labelStyle(.iconOnly)
            }
            .accessibilityLabel(Text("Skip phase"))
        } else {
            Color.clear
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
        }
    }
}
