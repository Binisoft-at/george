import SwiftUI
import BinisoftKit
import GeorgeCore

/// A planned workout that wasn't done: its name and day, then "Do today", ▶ and "Skip". Side by side
/// when they fit, the actions under the name otherwise (always at the largest text sizes). On This
/// Week's missed day and in the "missed last week" sheet.
struct MissedPlanRow: View {
    let session: WorkoutSession
    /// In a sheet: ▶ closes it first, then starts.
    var startsAfterDismiss = false

    @Environment(GeorgeStore.self) private var store
    @Environment(LiveWorkoutController.self) private var live
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s) {
                    info
                    Spacer(minLength: Space.xxs)
                    actions
                }
                stacked
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            info
            HStack(spacing: Space.xs) { actions }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The name on its own line: next to the actions, one line with the date first cut it off.
    private var info: some View {
        Button {
            router.open(.session(session.id))
        } label: {
            HStack(spacing: Space.s) {
                Image(systemName: "calendar.badge.exclamationmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Tone.cautionText)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.displayName(of: session))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Ink.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the workout")
    }

    /// "Do today" moves the plan to today (the hero then offers Start); ▶ starts it right away.
    @ViewBuilder
    private var actions: some View {
        Button("Do today") { moveToToday() }
            .buttonStyle(.georgeSecondary)
        Button {
            start()
        } label: {
            Label("Start \(store.displayName(of: session)) now", systemImage: "play.fill")
        }
        .buttonStyle(.georgeIcon)
        Button {
            skip()
        } label: {
            // The 44-pt target inside the label: a frame around the button doesn't widen its hit area.
            Text("Skip")
                .font(.subheadline)
                .foregroundStyle(Ink.secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// "Missed · Tue 10.11", "Missed · Tue 10.11 · W5" for a session from a plan.
    private var line: String {
        let date = store.plannedDay(of: session)
        let calendar = store.calendar
        let day = String(format: "%02d.%02d", calendar.component(.day, from: date), calendar.component(.month, from: date))
        let missed = "Missed · \(date.formatted(.dateTime.weekday(.abbreviated))) \(day)"
        guard let label = store.planInfo(for: session)?.stageLabel else { return missed }
        return missed + " · " + label
    }

    private func start() {
        if startsAfterDismiss {
            dismiss()
            router.afterDismiss { live.requestStart(.session(session)) }
        } else {
            live.requestStart(.session(session))
        }
    }

    /// Moves the missed plan to today (same time of day, an automatic title follows the date). Undo
    /// puts it back on its day.
    private func moveToToday() {
        let name = store.displayName(of: session)
        let calendar = store.calendar
        let oldPlanned = session.plannedDate
        let oldTitle = session.title
        let previousDate = session.date
        let day = store.plannedDay(of: session)
        session.plannedDate = calendar.addingDays(calendar.daysBetween(day, Date()), to: day)
        store.retitleIfAuto(session, previousDate: previousDate)
        store.save()
        Haptics.success()
        toasts.show("Moved \(name) to today", symbol: "calendar") {
            session.plannedDate = oldPlanned
            session.title = oldTitle
            store.save()
        }
    }

    private func skip() {
        let name = store.displayName(of: session)
        store.setStatus(.skipped, for: [session])
        Haptics.tap()
        toasts.show("Skipped \(name)", symbol: "forward.fill") {
            session.status = .planned
            store.save()
        }
    }
}
