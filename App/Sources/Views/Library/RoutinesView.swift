import SwiftUI
import BinisoftKit
import GeorgeCore

/// Programs → Stretch & Yoga Routines: ready-made routines to add as a template (then start, edit or
/// share them like any template).
struct RoutinesView: View {
    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        list
            .groupedList()
            .navigationTitle("Stretch & Yoga")
    }

    /// A list like the others: the chosen routine shows next to it (Mac, iPad), pushed on iPhone.
    private var list: some View {
        NavList { section }
    }

    private var section: some View {
        Section {
            ForEach(RoutineLibrary.all) { routine in
                link(to: routine)
            }
        } footer: {
            Text("Start a routine right away, or add it to your templates (program “Stretch & Yoga”) to change holds and moves, plan it or share it as a PDF or George file. To build your own: + → New Template, then add stretches from the Exercise Library.")
        }
    }

    private func link(to routine: Routine) -> some View {
        let row = RoutineRow(routine: routine, content: routine.content(using: library.catalog))
        return DetailLink(.routine(routine.id)) { row }
    }
}

struct RoutineRow: View {
    let routine: Routine
    let content: WorkoutContent

    var body: some View {
        HStack(spacing: Space.s) {
            IconTile(symbol: routine.symbol, tint: routine.kind.color, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(routine.name).font(.headline)
                // What it is, then its size: every row keeps the same three-line rhythm.
                Text(routine.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("\(content.allItems.count) moves · \(Format.minutes(Double(content.estimatedSeconds())))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, Space.xxs)
    }
}

struct RoutineDetailView: View {
    let routine: Routine
    @Environment(GeorgeStore.self) private var store
    @Environment(ExerciseLibrary.self) private var library
    @Environment(LiveWorkoutController.self) private var live
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        let content = routine.content(using: library.catalog)
        GroundedList {
            Section {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Label(routine.subtitle, systemImage: routine.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(routine.kind.color)
                    Text("\(content.allItems.count) moves · about \(Format.minutes(Double(content.estimatedSeconds())))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, Space.xxs)
            }
            Section("Moves") {
                ForEach(content.allItems) { item in
                    // Each move unfolds to its steps – learn the routine before starting it.
                    DisclosureGroup {
                        if let exercise = library.exercise(for: item) {
                            ForEach(Array(exercise.steps.enumerated()), id: \.offset) { index, step in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text("\(index + 1)").font(.caption.weight(.bold)).foregroundStyle(routine.kind.color)
                                    Text(step).font(.callout)
                                }
                            }
                            ForEach(exercise.references, id: \.url) { reference in
                                if let url = URL(string: reference.url) {
                                    Link(destination: url) {
                                        Label("How-to with photos · \(reference.site)", systemImage: "photo.on.rectangle.angled")
                                            .font(.subheadline)
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            ExerciseThumb(urls: library.imageURLs(for: item), symbol: (item.kind ?? routine.kind).symbol, tint: routine.kind.color, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).font(.subheadline.weight(.semibold))
                                Text(item.prescription(unit: store.unit)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Section {
                Button {
                    let template = add(content)
                    store.requestStart(template, live: live, toasts: toasts)
                } label: {
                    Label("Start Now", systemImage: "play.fill")
                }
                Button {
                    let template = add(content)
                    router.open(.template(template.id))
                } label: {
                    Label("Add to My Templates", systemImage: "square.and.arrow.down")
                }
            } footer: {
                Text("Added to the program “Stretch & Yoga” (created if needed). From the template you can share it as a PDF or George file.")
            }
        }
        .groupedList()
        .navigationTitle(routine.name)
        .inlineTitle()
    }

    /// The routine's template in "Stretch & Yoga" (reused when it was added before).
    private func add(_ content: WorkoutContent) -> WorkoutTemplate {
        let result = store.templateForRoutine(routine, catalog: library.catalog)
        if result.created { toasts.show("Added “\(routine.name)”") }
        return result.template
    }
}
