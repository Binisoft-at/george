import Foundation
import AppIntents
import SwiftUI
import GeorgeCore

// Siri's workout card and the voice actions that go with it: "How's my workout", "Log a set",
// "Finish my workout". App-only (they read the live controller); the card's buttons reuse the shared
// live intents (Shared/WorkoutIntents.swift).

// MARK: - Status

/// "How's my workout in George": what's due and the rest left, or what's next – said, and shown as
/// the status card.
struct WorkoutStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Workout Status"
    static let description = IntentDescription("Tells you what's due in the running workout, or what's next, and shows it as a card.")
    /// Answers without opening George.
    static let supportedModes: IntentModes = [.background]

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetIntent {
        let line = try GeorgeIntents.statusLine()
        return .result(dialog: "\(line)", snippetIntent: LiveStatusSnippetIntent())
    }
}

/// The status card. The system runs `perform()` again after each of its buttons, so it only reads.
/// `LiveStatusSnippetIntent.reload()` would redraw a card on screen – the controller doesn't call it,
/// as it also brings a hidden card back up and closes other snippets.
struct LiveStatusSnippetIntent: SnippetIntent {
    static let title: LocalizedStringResource = "Workout Status Card"
    static let description = IntentDescription("The running workout, or what's next, as a card.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ShowsSnippetView {
        .result(view: WorkoutStatusCardView(card: GeorgeIntents.statusCard()))
    }
}

// MARK: - Log a set

/// "Log a set in George": the set that's due is done, with the reps and weight said (else as planned).
struct LogSetIntent: WorkoutLiveIntent {
    static let title: LocalizedStringResource = "Log Set"
    static let description = IntentDescription("Logs the set that's due in the running workout, with the reps and weight you did.")

    @Parameter(title: "Reps")
    var reps: Int?

    /// In the unit the person says ("60 kilos", "135 pounds"); kilograms when none is said.
    @Parameter(title: "Weight", defaultUnit: .kilograms, defaultUnitAdjustForLocale: true, supportsNegativeNumbers: false)
    var weight: Measurement<UnitMass>?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$reps) reps with \(\.$weight)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = try GeorgeIntents.logSet(reps: reps, weightKg: weight?.converted(to: .kilograms).value)
        return .result(dialog: "\(message)")
    }
}

// MARK: - Finish

/// "Finish my workout in George": opens the running workout's Finish sheet – saving stays a look and a
/// tap in the app.
struct FinishWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Finish Workout"
    static let description = IntentDescription("Opens the Finish sheet of the running workout in George.")
    static let supportedModes: IntentModes = .foreground(.immediate)

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = try GeorgeIntents.openFinish()
        return .result(dialog: "\(message)")
    }
}

// MARK: - Words and the card's content

@MainActor
extension GeorgeIntents {
    /// The coach's sentence (GeorgeCore `WorkoutStatusLine`): "Bench Press, set 2 of 4: 8 × 60 kg.
    /// Rest 1:30 left." – or "Next up: UPPER, about 55 min." when nothing runs.
    static func statusLine(now: Date = Date()) throws -> String {
        let (live, store) = try liveController()
        let state = live.isActive ? live.liveState() : nil
        let next = state == nil ? nextUp(in: store).map { (title: $0.title, minutes: Optional($0.minutes)) } : nil
        return WorkoutStatusLine.compose(live: state, unit: live.unit, next: next, now: now)
    }

    /// Logs the due set with what was said, and says what's next.
    static func logSet(reps: Int?, weightKg: Double?) throws -> String {
        let (live, _) = try liveController()
        guard live.isActive else { throw GeorgeIntentError.noWorkout }
        // The current set, else the next open one: the current may be closed (skipped, ticked out of
        // order) while others are still open.
        var due = live.currentSet
        if due?.isClosed != false, let next = live.content.nextPendingSet() { due = live.content.set(at: next) }
        guard let set = due, !set.isClosed else {
            return "Every set is done. Finish the workout in George."
        }
        let reps = reps.map { min(999, max(0, $0)) }
        let weightKg = weightKg.map { min(1_000, max(0, $0)) }
        live.perform(.completeSet(id: set.id, reps: reps, weightKg: weightKg), sentAt: .now)
        let logged = setText(live.content.set(id: set.id) ?? set, unit: live.unit)
        let state = live.liveState()
        let line = WorkoutStatusLine.compose(live: state, unit: live.unit, next: nil, now: Date())
        return "Logged \(logged). " + (state?.due == nil ? line : "Next: \(line)")
    }

    /// Brings the running workout up with its Finish sheet.
    static func openFinish() throws -> String {
        let (live, _) = try liveController()
        guard live.isActive else { throw GeorgeIntentError.noWorkout }
        live.isPresented = true
        live.finishRequest = true
        return "Check your workout, then save it."
    }

    /// "8 × 60 kg", "8 reps", "45 seconds" – what was logged.
    private static func setText(_ set: WorkoutSet, unit: WeightUnit) -> String {
        if let reps = set.reps, let kg = set.weight, kg > 0 { return "\(reps) × \(Format.weight(kg, unit: unit))" }
        if let reps = set.reps { return reps == 1 ? "1 rep" : "\(reps) reps" }
        if let seconds = set.seconds, seconds > 0 { return CoachScript.duration(seconds) }
        return "the set"
    }

    /// What a Start would begin (the same as "Start my workout"), for the words and the card.
    static func nextUp(in store: GeorgeStore) -> (title: String, minutes: Int, exercises: Int, symbol: String, tintHex: String, isToday: Bool)? {
        guard let next = store.nextWorkout() else { return nil }
        switch next {
        case .planned(let session):
            let minutes = Int((WorkoutPace.plannedSeconds(of: session.content, defaultRest: store.settings.defaultRestSeconds) / 60).rounded())
            let isToday = store.calendar.isDate(store.plannedDay(of: session), inSameDayAs: Date())
            return (next.title, minutes, session.exerciseCount, session.kind.symbol, session.displayColorHex, isToday)
        case .template(let template):
            return (next.title, template.estimatedMinutes, template.exerciseCount, template.kind.symbol, template.displayColorHex, false)
        }
    }

    /// The card's content, read without changing anything (the snippet intent runs it again and again).
    static func statusCard(now: Date = Date()) -> WorkoutStatusCard {
        if let live, live.isActive, let state = live.liveState() {
            let glance = LiveGlance.make(state, now: now)
            let tintHex = state.colorHex ?? state.kind.colorHex
            let progress = (done: glance.completedSets, total: glance.totalSets)
            if glance.allSetsDone {
                return WorkoutStatusCard(symbol: state.kind.symbol, tintHex: tintHex, eyebrow: GlanceCopy.allSetsDone, title: state.title,
                                         line: "\(glance.completedSets) of \(glance.totalSets) sets", progress: progress, primary: .finish)
            }
            let position = glance.setCount > 1 ? "Set \(glance.setNumber) of \(glance.setCount)" : ""
            let line = glance.caption != nil ? (glance.nextLine ?? glance.setLine)
                : [position, glance.setLine].filter { !$0.isEmpty }.joined(separator: " · ")
            return WorkoutStatusCard(
                symbol: state.kind.symbol, tintHex: tintHex, eyebrow: glance.eyebrow, title: glance.exercise, line: line,
                countdown: glance.isPaused ? nil : glance.countdown.map { (range: $0.range, isRest: $0.kind == .rest) },
                progress: progress, primary: glance.isPaused ? .resume : .nextSet
            )
        }
        if let store, let next = nextUp(in: store) {
            var facts: [String] = []
            if next.minutes > 0 { facts.append("~\(next.minutes) min") }
            if next.exercises > 0 { facts.append("\(next.exercises) exercise\(next.exercises == 1 ? "" : "s")") }
            return WorkoutStatusCard(symbol: next.symbol, tintHex: next.tintHex, eyebrow: next.isToday ? GlanceCopy.plannedToday : GlanceCopy.upNext,
                                     title: next.title, line: facts.joined(separator: " · "), primary: .start)
        }
        return WorkoutStatusCard(symbol: "figure.strengthtraining.traditional", tintHex: nil, eyebrow: GlanceCopy.upNext,
                                 title: "Nothing planned", line: "Start an empty workout", primary: .start)
    }
}

/// What the status card shows: the glance anatomy of the Live Activity (badge, eyebrow, the hero line,
/// the set) plus the one primary action of the state.
struct WorkoutStatusCard {
    enum Primary {
        /// The live workout's big button (start the due set, or log it).
        case nextSet
        case resume
        /// Every set is done: the Finish sheet.
        case finish
        /// Nothing runs: "Start my workout".
        case start
    }

    var symbol: String
    var tintHex: String?
    var eyebrow: String
    /// The exercise that's due, or the workout's name.
    var title: String
    var line: String
    /// A running rest (teal) or hold or cardio phase (green).
    var countdown: (range: ClosedRange<Date>, isRest: Bool)? = nil
    var progress: (done: Int, total: Int)? = nil
    var primary: Primary

    var isResting: Bool { countdown?.isRest == true }
}

// MARK: - The card

/// The status card: a plain card, the workout's colour only on its badge, the action orange (the
/// accent, its label in `Tone.onAccent`) only on the one primary button. +15 s and Skip join while a
/// rest runs.
struct WorkoutStatusCardView: View {
    let card: WorkoutStatusCard

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                badge
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.eyebrow.uppercased())
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(card.title)
                        .font(.title3.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if !card.line.isEmpty {
                        Text(card.line)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                Spacer(minLength: 8)
                if let countdown = card.countdown {
                    Text(timerInterval: countdown.range, countsDown: true)
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 84, alignment: .trailing)
                        .foregroundStyle(countdown.isRest ? Tone.restText : Tone.workText)
                }
            }
            if let progress = card.progress, progress.total > 0 {
                HStack(spacing: 8) {
                    ProgressView(value: Double(min(progress.done, progress.total)), total: Double(progress.total))
                        .tint(card.tintHex.map { Color(hex: $0) } ?? .secondary)
                    Text("\(progress.done)/\(progress.total)")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(progress.done) of \(progress.total) sets done")
            }
            buttons
        }
        .padding(16)
    }

    private var badge: some View {
        Image(systemName: card.symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background((card.tintHex.map { Color(hex: $0) } ?? .gray).gradient, in: Circle())
            .accessibilityHidden(true)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            if card.isResting {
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
            primaryButton
                .buttonStyle(.borderedProminent)
                .tint(Tone.accent)
        }
        .labelStyle(.titleAndIcon)
    }

    @ViewBuilder
    private var primaryButton: some View {
        switch card.primary {
        case .nextSet:
            Button(intent: SetActionIntent()) { Label("Next Set", systemImage: "checkmark").onAccentLabel() }
        case .resume:
            Button(intent: SetActionIntent()) { Label("Resume", systemImage: "play.fill").onAccentLabel() }
                .accessibilityLabel("Resume the workout")
        case .finish:
            Button(intent: FinishWorkoutIntent()) { Label("Finish", systemImage: "flag.checkered").onAccentLabel() }
        case .start:
            Button(intent: StartNextWorkoutIntent()) { Label("Start", systemImage: "play.fill").onAccentLabel() }
        }
    }
}

#Preview("Status card") {
    VStack(spacing: 16) {
        WorkoutStatusCardView(card: WorkoutStatusCard(
            symbol: WorkoutKind.gym.symbol, tintHex: WorkoutKind.gym.colorHex, eyebrow: GlanceCopy.rest, title: "Bench Press",
            line: "Set 3 of 4 · 8 × 60 kg", countdown: (range: Date.now...Date.now.addingTimeInterval(90), isRest: true),
            progress: (done: 6, total: 17), primary: .nextSet
        ))
        WorkoutStatusCardView(card: WorkoutStatusCard(
            symbol: WorkoutKind.gym.symbol, tintHex: WorkoutKind.gym.colorHex, eyebrow: GlanceCopy.upNext, title: "Upper Body",
            line: "~55 min · 6 exercises", primary: .start
        ))
    }
    .padding()
}
