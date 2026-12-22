import SwiftUI
import BinisoftKit
import SwiftData
import GeorgeCore

/// After an update with new tour steps: a card on Today that offers them – never a full-screen
/// tour that pops up by itself (maybe in the middle of the gym).
struct WhatsNewCard: View {
    @Environment(Router.self) private var router
    @State private var dismissed = false

    var body: some View {
        let schedule = TourSchedule()
        let steps = schedule.seenVersion > 0 ? schedule.stepsToOffer(GeorgeTour.catalog) : []
        if !dismissed && !steps.isEmpty {
            HStack(spacing: Space.s) {
                Image(systemName: "sparkles")
                    .font(.title2)
                    .foregroundStyle(Ink.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("What's new in George")
                        .font(.cardTitle)
                    Text("A short tour of what changed – about a minute.")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
                Spacer(minLength: Space.xxs)
                // An accent label, not a fill: the hero's Start stays the one primary.
                Button("Show Me") {
                    dismissed = true
                    router.tour = TourRequest(steps: steps, startAt: nil)
                }
                .buttonStyle(.georgeSecondary(prominent: true))
                Button {
                    TourSchedule().markSeen(GeorgeTour.catalog)
                    withAnimation(.snappy) { dismissed = true }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Ink.secondary)
                        // A small glyph with a full 44-pt hit area.
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            .padding(.vertical, Space.s)
            .padding(.leading, Space.m)
            .padding(.trailing, Space.xxs)
            .surface(Radius.card)
        }
    }
}

/// Streak rescue: the three ready-made routines closest to the rescue length – one tap starts it.
struct RescueSheet: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(ExerciseLibrary.self) private var library
    @Environment(LiveWorkoutController.self) private var live
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let minutes = store.settings.rescueMinutes
        let routines = RoutineLibrary.closest(toMinutes: minutes, count: 3, catalog: library.catalog)
        NavigationStack {
            GroundedList {
                Section {
                    ForEach(routines) { routine in
                        Button {
                            start(routine)
                        } label: {
                            HStack {
                                RoutineRow(routine: routine, content: routine.content(using: library.catalog))
                                Spacer(minLength: 4)
                                // Starts it: the action colour.
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(Color.accentColor)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("About \(minutes) minutes")
                } footer: {
                    Text("A rescue workout counts double, once a week. Any of these is enough – George starts it right away.")
                }
                Section {
                    Button {
                        let program = store.activeProgram
                        dismiss()
                        router.afterDismiss { live.requestStart(.empty(program: program, kind: .mobility, rescue: true)) }
                    } label: {
                        Label("Empty Rescue Workout", systemImage: "plus.square.dashed")
                    }
                } footer: {
                    Text("Add exercises as you go – a short band circuit works too.")
                }
            }
            .groupedList()
            .navigationTitle("Rescue Workout")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .macSheet(width: 520, height: 560)
    }

    private func start(_ routine: Routine) {
        let template = store.templateForRoutine(routine, catalog: library.catalog).template
        store.pendingRescue = (templateID: template.id, at: Date())
        dismiss()
        router.afterDismiss { live.requestStart(.template(template)) }
    }
}
