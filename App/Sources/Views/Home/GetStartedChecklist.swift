import SwiftUI
import BinisoftKit
import GeorgeCore

/// The first-run checklist: a program, a weekly goal, Apple Health and the first workout. It takes
/// the hero's place while there is nothing to start; once a program is there the hero returns and
/// the checklist follows it until the first workout is done – or it is dismissed.
struct GetStartedChecklist: View {
    /// In place of the hero: no dismiss (it's how to begin).
    var isHero = false

    @Environment(GeorgeStore.self) private var store
    @Environment(HealthKitManager.self) private var health
    @Environment(LiveWorkoutController.self) private var live
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @AppStorage(Prefs.healthAsked) private var healthAsked = false
    @AppStorage(ChecklistPrefs.dismissed) private var dismissed = false
    @State private var showGoal = false

    var body: some View {
        // Saved changes move the revision (a program added, the goal set, a workout done).
        let _ = store.revision
        let state = store.gettingStarted()
        let list = steps(state)
        let doneCount = list.filter(\.done).count
        // The first step not done yet leads (an accent label – never a second accent fill).
        let next = list.first { !$0.done }?.id
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .center, spacing: Space.xs) {
                Eyebrow(text: "Getting started · \(doneCount) of \(list.count)", symbol: "sparkles")
                Spacer(minLength: Space.xs)
                if !isHero {
                    Button {
                        withAnimation(.snappy) { dismissed = true }
                    } label: {
                        Label("Dismiss", systemImage: "xmark")
                    }
                    .buttonStyle(.georgeIcon)
                }
            }
            if isHero {
                Text("Set up George")
                    .font(.heroTitle)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(list) { step in
                    row(step, isNext: step.id == next)
                }
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .heroSurface(tint: .secondary, symbol: "sparkles")
        .sheet(isPresented: $showGoal) {
            WeeklyGoalSheet()
        }
    }

    // MARK: Steps

    private enum StepID: Hashable {
        case program, goal, health, workout
    }

    private struct Step: Identifiable {
        let id: StepID
        let title: String
        let detail: String
        let done: Bool
    }

    private func steps(_ state: GeorgeStore.GettingStarted) -> [Step] {
        var steps = [
            Step(id: .program, title: "Choose a program", detail: state.programName ?? "A sample, a CSV or your own",
                 done: state.hasProgram),
            Step(id: .goal, title: "Set your weekly goal",
                 detail: state.goalSet ? "\(state.goal) day\(state.goal == 1 ? "" : "s") a week" : "How many days a week you train",
                 done: state.goalSet),
        ]
        // Apple Health is on iPhone only (never on the Mac).
        if health.isAvailable {
            steps.append(Step(id: .health, title: "Connect Apple Health", detail: "Workouts, heart rate and recovery",
                              done: healthAsked || health.isAuthorizedToShare))
        }
        steps.append(Step(id: .workout, title: "Do your first workout", detail: "It starts your streak", done: state.hasPerformed))
        return steps
    }

    private func row(_ step: Step, isNext: Bool) -> some View {
        HStack(spacing: Space.s) {
            HStack(spacing: Space.s) {
                checkCircle(step.done)
                VStack(alignment: .leading, spacing: 1) {
                    Text(step.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(step.done ? Color.secondary : Color.primary)
                        .strikethrough(step.done, color: .secondary)
                    Text(step.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: Space.xs)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(step.done ? "Done" : "Not done")
            if !step.done {
                action(for: step.id, isNext: isNext)
            }
        }
        .frame(minHeight: 44)
    }

    /// Done: an accent check (the accent marks "done"); to do: an empty ring.
    private func checkCircle(_ done: Bool) -> some View {
        ZStack {
            if done {
                Circle().fill(Color.accentColor)
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Circle().strokeBorder(Color.secondary.opacity(0.45), lineWidth: 1.5)
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func action(for id: StepID, isNext: Bool) -> some View {
        switch id {
        case .program:
            Menu {
                ForEach(GeorgeStore.SampleProgram.allCases) { sample in
                    Button {
                        if let program = store.loadSampleProgram(sample) {
                            toasts.show("Added \u{201C}\(program.name)\u{201D}", symbol: "wand.and.stars")
                        }
                    } label: {
                        Label {
                            Text(sample.title)
                            Text(sample.detail)
                        } icon: {
                            Image(systemName: sample.symbol)
                        }
                    }
                }
                Section {
                    Button {
                        router.showImport = true
                    } label: {
                        Label("Import CSV…", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        router.showNewProgram = true
                    } label: {
                        Label("New Program…", systemImage: "folder.badge.plus")
                    }
                }
            } label: {
                // `.georgeSecondary`'s capsule drawn here: a menu's label doesn't take a custom button
                // style on every platform (the Mac draws a pop-up button), a plain one it does.
                Text("Choose")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isNext ? Color.accentColor : Color.primary)
                    .lineLimit(1)
                    .padding(.horizontal, Space.m)
                    .padding(.vertical, Space.xs)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(isNext ? Color.accentColor.opacity(0.14) : Ground.raised))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
                    .contentShape(Capsule())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel("Choose a program")
        case .goal:
            Button("Set") { showGoal = true }
                .buttonStyle(.georgeSecondary(prominent: isNext))
                .accessibilityLabel("Set your weekly goal")
        case .health:
            Button("Connect") {
                Task {
                    await health.requestAuthorization()
                    healthAsked = true
                }
            }
            .buttonStyle(.georgeSecondary(prominent: isNext))
            .accessibilityLabel("Connect Apple Health")
        case .workout:
            Button("Start") { startFirstWorkout() }
                .buttonStyle(.georgeSecondary(prominent: isNext))
                .accessibilityLabel("Start your first workout")
        }
    }

    /// Today's plan or the program's next template – without one, Create.
    private func startFirstWorkout() {
        switch store.nextWorkout() {
        case .planned(let session):
            live.requestStart(.session(session))
        case .template(let template):
            store.requestStart(template, live: live, toasts: toasts)
        case nil:
            router.showCreate = true
        }
    }
}

enum ChecklistPrefs {
    /// Set once the checklist below the hero was dismissed (this device only).
    static let dismissed = "today.checklistDismissed"
}

/// The weekly goal (and the streak's rules) from the checklist. Done keeps the goal shown as the
/// chosen one, also when it wasn't changed.
private struct WeeklyGoalSheet: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GroundedForm {
                StreakSettingsSection()
            }
            .navigationTitle("Weekly Goal")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        confirmGoal()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .macSheet(width: 520, height: 560)
    }

    /// The first goal judges the whole history, as Welcome's does.
    private func confirmGoal() {
        guard store.settings.goalHistory.isEmpty else { return }
        store.updateSettings { settings in
            settings.goalHistory = [GoalChange(effectiveFrom: .distantPast, daysPerWeek: settings.weeklyGoal)]
        }
    }
}
