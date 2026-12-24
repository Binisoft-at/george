import SwiftUI
import BinisoftKit
import GeorgeCore

/// The coach rules from Settings → Smart Trainer, read once per stored text (every exercise page asks).
@MainActor
final class SmartTrainerRules {
    static let shared = SmartTrainerRules()

    private var text: String?
    private var rules = CoachRules()
    private var workoutKeys: [UUID: String] = [:]

    /// Whether the Smart Trainer is on.
    func isOn(_ store: GeorgeStore) -> Bool { store.settings.extras.smartTrainerEnabled }

    /// Whether the Smart Trainer advises on `item` in the running workout: on, a normal plan week (or
    /// no plan), an exercise done for reps.
    func advises(on item: WorkoutItem, live: LiveWorkoutController, store: GeorgeStore) -> Bool {
        isOn(store) && (live.content.origin?.weekKind.map { $0 == .normal } ?? true) && item.mode == .reps && item.phase == nil
    }

    /// The card shows before the first working set (until "Not today"); the page then opens on it.
    func showsCard(for item: WorkoutItem, live: LiveWorkoutController, store: GeorgeStore) -> Bool {
        advises(on: item, live: live, store: store) && !live.smartTrainerSkipped.contains(item.id)
            && !item.sets.contains { $0.isDone && $0.kind != .warmup }
    }

    /// The rule for `item` in the running workout: the coach's own, else the general one (double
    /// progression in the plan's rep range) – every exercise gets a recommendation.
    func rule(for item: WorkoutItem, live: LiveWorkoutController, store: GeorgeStore) -> (rule: CoachRule, fromCoach: Bool) {
        let extras = store.settings.extras
        let stored = extras.string(SettingsExtras.Key.smartTrainerRules)
        if stored != text {
            rules = extras.coachRules
            text = stored
        }
        if let rule = rules.rule(for: item, workoutKey: workoutKey(live: live, store: store)) { return (rule, true) }
        return (CoachRule(exercise: item.name), false)
    }

    /// The `workout_key` of the running workout's template (the key it is exported with).
    private func workoutKey(live: LiveWorkoutController, store: GeorgeStore) -> String? {
        guard let session = live.session, let templateID = session.templateID else { return nil }
        if let key = workoutKeys[templateID] { return key }
        guard let template = store.template(id: templateID) else { return nil }
        let key = GeorgeStore.workoutKey(of: template, in: store.programPlan(for: template))
        workoutKeys[templateID] = key
        return key
    }
}

extension MuscleAnalytics {
    /// The highest muscular load status among the exercise's main muscles (kept per muscle and day by
    /// the analytics, so every exercise page can ask).
    func highestLoadStatus(for item: WorkoutItem) -> LoadStatus? {
        let order: [LoadStatus] = [.calibrating, .detraining, .peaking, .maintaining, .productive, .fatigued, .overtraining]
        let groups = contributions(for: item).filter { $0.weight >= 1 }.map(\.group)
        let statuses = groups.map { loadSummary(group: $0, days: 1).current.status }
        return statuses.max { (order.firstIndex(of: $0) ?? 0) < (order.firstIndex(of: $1) ?? 0) }
    }
}

/// Before an exercise: the Smart Trainer's recommendation when it's on (it holds back in deload and
/// test weeks, where the plan leads), else the progression chip.
struct ExerciseAdvice: View {
    let item: WorkoutItem
    @Environment(LiveWorkoutController.self) private var live
    @Environment(GeorgeStore.self) private var store

    var body: some View {
        if SmartTrainerRules.shared.advises(on: item, live: live, store: store) {
            SmartTrainerCard(item: item)
        } else {
            ProgressionChip(item: item)
        }
    }
}

/// "Go up: 62.5 kg × 8–12 reps" with what else changes and why, before the first working set.
/// Apply sets the open sets; "Not today" keeps the plan.
struct SmartTrainerCard: View {
    let item: WorkoutItem
    @Environment(LiveWorkoutController.self) private var live
    @Environment(GeorgeStore.self) private var store
    @Environment(MuscleAnalytics.self) private var analytics
    @State private var loadStatus: LoadStatus?
    @State private var showsWhy = false

    var body: some View {
        let resolved = SmartTrainerRules.shared.rule(for: item, live: live, store: store)
        if SmartTrainerRules.shared.showsCard(for: item, live: live, store: store),
           let recommendation = makeRecommendation(rule: resolved.rule) {
            card(recommendation, fromCoach: resolved.fromCoach)
                .padding(.bottom, 14)
                .task(id: item.id) { loadStatus = analytics.highestLoadStatus(for: item) }
        }
    }

    private func card(_ recommendation: SmartRecommendation, fromCoach: Bool) -> some View {
        let applied = isApplied(recommendation)
        let changes = recommendation.changes(unit: live.unit)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Eyebrow(text: "Smart Trainer", symbol: "list.bullet.clipboard")
                Spacer(minLength: 8)
                if !fromCoach {
                    Text("General rule")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Ink.secondary)
                        .help("Your AI's rules don't cover this exercise yet: double progression in the plan's rep range.")
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: symbol(for: recommendation.verdict))
                    .font(.title3)
                    .foregroundStyle(tint(for: recommendation.verdict))
                    .accessibilityHidden(true)
                Text(recommendation.headline(unit: live.unit))
                    .font(.title3.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !changes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(changes, id: \.self) { line in
                        // Not applied yet: an arrow, never the check that means "done".
                        Label(line, systemImage: "arrow.right")
                            .labelStyle(SmartLineStyle())
                    }
                }
                .font(.subheadline)
            }
            if let reason = recommendation.reasons.first {
                Text(reason)
                    .font(.callout)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if showsWhy {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(recommendation.reasons.dropFirst()), id: \.self) { reason in
                        Text(reason)
                    }
                    if let note = recommendation.note, !note.isEmpty {
                        Label(note, systemImage: "quote.bubble")
                    }
                }
                .font(.caption)
                .foregroundStyle(Ink.secondary)
            }
            HStack(spacing: 10) {
                if applied {
                    Label("Applied", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Tone.goodText)
                } else {
                    Button {
                        apply(recommendation)
                    } label: {
                        Text("Apply").font(.subheadline.weight(.semibold))
                    }
                    // An accent label, not a fill: the coach bar holds the page's one primary.
                    .buttonStyle(.georgeSecondary(prominent: true))
                    Button("Not today") {
                        live.smartTrainerSkipped.insert(item.id)
                        Haptics.tap()
                    }
                    .font(.subheadline)
                    .buttonStyle(.plain)
                    .foregroundStyle(Ink.secondary)
                }
                Spacer(minLength: 0)
                if recommendation.reasons.count > 1 || recommendation.note?.isEmpty == false {
                    Button(showsWhy ? "Less" : "Why") {
                        withAnimation(.snappy) { showsWhy.toggle() }
                    }
                    .font(.subheadline)
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(padding: 14)
        .accessibilityElement(children: .contain)
    }

    private func makeRecommendation(rule: CoachRule) -> SmartRecommendation? {
        let history = PreviousPerformanceCache.shared.history(for: item.exerciseKey, store: store)
        let day = TrainingDay(intensity: live.intensity, loadStatus: loadStatus, weekKind: live.content.origin?.weekKind)
        return SmartTrainer.recommend(rule: rule, item: item, history: history, day: day,
                                      defaultIncrementKg: live.unit.toKilograms(live.unit.increment),
                                      usesBand: item.usesBand(workoutKind: live.session?.kind), unit: live.unit)
    }

    /// The sets already look as recommended.
    private func isApplied(_ recommendation: SmartRecommendation) -> Bool {
        var copy = item
        copy.applySmart(recommendation)
        return copy == item
    }

    private func apply(_ recommendation: SmartRecommendation) {
        live.edit { content in
            content.updateItem(id: item.id) { $0.applySmart(recommendation) }
        }
        Haptics.success()
    }

    private func symbol(for verdict: SmartRecommendation.Verdict) -> String {
        switch verdict {
        case .start: return "scope"
        case .progress: return "arrow.up.circle.fill"
        case .addReps: return "plus.circle.fill"
        case .hold: return "equal.circle.fill"
        case .lighten: return "arrow.down.circle.fill"
        case .deload: return "arrow.uturn.down.circle.fill"
        case .easeOff: return "leaf.circle.fill"
        }
    }

    private func tint(for verdict: SmartRecommendation.Verdict) -> Color {
        switch verdict {
        case .progress, .addReps, .start: return Color.accentColor
        case .hold: return Ink.secondary
        case .lighten, .deload, .easeOff: return Tone.cautionText
        }
    }
}

/// A small quiet arrow before each change line.
private struct SmartLineStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            configuration.icon
                .font(.caption.weight(.bold))
                .foregroundStyle(Ink.secondary)
                .accessibilityHidden(true)
            configuration.title
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
