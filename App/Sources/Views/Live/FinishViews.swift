import SwiftUI
import BinisoftKit
import GeorgeCore

/// Rate effort, add a note, finish (→ Apple Health). On the iPhone a half-height sheet over live mode
/// (`LiveCoverRoot`), so the celebration takes over the same cover.
struct FinishWorkoutSheet: View {
    @Environment(LiveWorkoutController.self) private var live
    @Environment(GeorgeStore.self) private var store
    @Environment(HealthKitManager.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var effort = 6
    @State private var notes = ""
    @State private var isSaving = false
    @State private var prefilled = false
    /// Nothing happened for half an hour (left running after the gym): "End at last set" is offered,
    /// on by default, with this time (last set + rest).
    @State private var earlierEnd: Date?
    @State private var endAtLastSet = true
    @State private var endTime = Date()

    var body: some View {
        NavigationStack {
            GroundedForm {
                Section {
                    // Accent: the sets done are "done"; the figures come on the celebration.
                    HStack(spacing: 14) {
                        ZStack {
                            ProgressRing(progress: Double(live.content.completedSets) / Double(max(1, live.content.totalSets)), tint: .accentColor, lineWidth: 7)
                            Image(systemName: live.content.finishesComplete ? "flag.checkered" : "flag")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                        }
                        .frame(width: 56, height: 56)
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(headline)
                                .font(.headline)
                            // "15 of 18 sets · 52:10", on the live clocks' second.
                            TimelineView(live.tickSchedule) { _ in
                                Text("\(live.content.completedSets) of \(live.content.totalSets) set\(live.content.totalSets == 1 ? "" : "s") · \(Format.clock(LiveSeconds.gone(shownDuration)))")
                                    .font(.subheadline)
                                    .monospacedDigit()
                                    .foregroundStyle(Ink.secondary)
                            }
                            if live.pace.onTimeStreak >= 3 {
                                // Good pace in words: the flame is the streak's, orange is the action's.
                                Label("\(live.pace.onTimeStreak) sets in a row on time", systemImage: "clock.badge.checkmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Tone.goodText)
                            }
                        }
                    }
                    if live.content.hasParts {
                        if !live.content.finishesComplete {
                            Label("Not every part is done — it will be saved as “stopped early” and still counts.", systemImage: "info.circle")
                                .font(.caption)
                                .foregroundStyle(Ink.secondary)
                        }
                    } else if live.content.totalSets > 0 && live.content.completedSets < live.content.totalSets {
                        Label("\(live.content.totalSets - live.content.completedSets) sets left — it will be saved as “stopped early” and still counts.", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(Ink.secondary)
                    }
                }
                if live.content.hasParts {
                    partsSection
                }
                if let earlierEnd {
                    endSection(suggested: earlierEnd)
                }
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Effort")
                            Spacer()
                            Text("\(effort) · \(effortLabel)")
                                .foregroundStyle(effortColor)
                                .fontWeight(.semibold)
                        }
                        Slider(value: Binding(get: { Double(effort) }, set: { effort = Int($0.rounded()) }), in: 1...10, step: 1)
                            .tint(effortColor)
                    }
                } footer: {
                    Text(prefilledFromSets
                         ? "Suggested from how hard your sets felt. Saved to Apple Health as the workout effort score — Fitness and Bevel use it for training load."
                         : "Saved to Apple Health as the workout effort score — Fitness and Bevel use it for training load.")
                }
                Section("Notes") {
                    TextField("e.g. stopped early but lots done", text: $notes, axis: .vertical)
                        .lineLimit(2...6)
                }
                Section {
                    if health.isAvailable && store.settings.saveToHealth {
                        // Health's pink on the symbol only: the words stay readable in the secondary ink.
                        Label {
                            Text(healthLine).foregroundStyle(Ink.secondary)
                        } icon: {
                            Image(systemName: "heart.text.square.fill").foregroundStyle(.pink)
                        }
                        .font(.subheadline)
                    }
                }
            }
            .formStyle(.grouped)
            .safeAreaInset(edge: .bottom) {
                Button(action: finish) {
                    HStack {
                        if isSaving { ProgressView().tint(Tone.onAccent) }
                        Label("Finish Workout", systemImage: "flag.checkered")
                    }
                    .onAccentLabel()
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                }
                // The one primary, in the accent like every other.
                .primaryActionStyle()
                .disabled(isSaving)
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            .navigationTitle("Finish Workout")
            .inlineTitle()
            .toolbar {
                // Finishing is the button at the bottom only: one way, in the accent.
                ToolbarItem(placement: .cancellationAction) {
                    Button("Keep Going") { dismiss() }
                }
            }
            .onAppear {
                prefillEffort()
                prefillEnd()
            }
        }
    }

    /// Each part and how it stands ("Strength ✓", "Cardio not started"); a part not begun can be
    /// skipped on the way out, so the workout counts as done as planned.
    @ViewBuilder
    private var partsSection: some View {
        let summaries = live.content.partSummaries()
        Section {
            ForEach(summaries, id: \.part) { summary in
                LabeledContent(summary.part.displayName, value: outcomeText(summary))
            }
            ForEach(summaries.filter { $0.outcome == .notStarted }, id: \.part) { summary in
                Button {
                    live.skipOpenSets(of: summary.part)
                    finish()
                } label: {
                    Label("Skip \(summary.part.displayName) and Finish", systemImage: "forward.end")
                }
                .disabled(isSaving)
            }
        } header: {
            Text("Parts")
        }
    }

    private func outcomeText(_ summary: PartSummary) -> String {
        switch summary.outcome {
        case .completed: return "✓ Done"
        case .partial: return "\(summary.countedDone) of \(summary.countedTotal) · stopped early"
        case .skipped: return "Skipped"
        case .notStarted: return "Not started"
        }
    }

    private func finish() {
        guard !isSaving else { return }
        isSaving = true
        // No haptic here: the finish itself gives one (`LiveWorkoutController.finish`).
        // With the offer shown, the time is chosen here (now when switched off); without it George
        // decides (a strength workout left running for hours still ends at its last set).
        let offered = earlierEnd != nil
        let end = offered ? (endAtLastSet ? endTime : Date()) : nil
        Task {
            await live.finish(effort: effort, notes: notes, endedAt: end, endIsChosen: offered)
            isSaving = false
        }
    }

    // MARK: End time

    /// "End at last set": on by default when nothing happened for half an hour; the time can be changed.
    private func endSection(suggested: Date) -> some View {
        Section {
            Toggle(isOn: $endAtLastSet) {
                Text("End at last set")
                Text("\(suggested.formatted(date: .omitted, time: .shortened)) · last set + rest")
            }
            if endAtLastSet {
                DatePicker("Ended", selection: $endTime, in: endRange, displayedComponents: endComponents)
            }
        } footer: {
            Text(endAtLastSet ? "No sets for a while – the time after that doesn't count." : "Saved with the time until now.")
        }
    }

    private func prefillEnd() {
        guard earlierEnd == nil, let suggested = live.earlierFinishEnd() else { return }
        earlierEnd = suggested
        endTime = suggested
    }

    /// From the start to now.
    private var endRange: ClosedRange<Date> {
        let now = Date()
        return min(live.session?.startedAt ?? endTime, now)...now
    }

    /// The date too when the workout started on another day.
    private var endComponents: DatePickerComponents {
        let start = live.session?.startedAt ?? endTime
        return Calendar.current.isDate(start, inSameDayAs: Date()) ? [.hourAndMinute] : [.date, .hourAndMinute]
    }

    /// The time saved: up to the chosen end, or until now.
    private var shownDuration: Double {
        guard earlierEnd != nil, endAtLastSet else { return live.elapsed() }
        return live.activeSeconds(until: endTime)
    }

    private var healthLine: String {
        if live.isWaitingForWatch { return "Waiting for Apple Watch…" }
        // The watch saved its part (the rest comes from the iPhone), or nothing (the iPhone saves it all).
        if live.watchStoppedAt != nil { return WatchStopWording.finishLine(savedPart: live.watchSavedPart) }
        return live.watchIsRecording ? "Apple Watch recorded heart rate — saving from the watch" : "Will be saved to Apple Health"
    }

    /// Logged RPEs (from the "how many more reps" question; an answer kept as RIR counts as 10 − RIR)
    /// suggest the workout's effort.
    private var loggedRPEs: [Double] {
        live.content.allItems.flatMap(\.sets).filter(\.isDone).compactMap { set in
            set.rpe ?? set.rir.map { EffortPrompt.rpe(forRepsInReserve: $0) }
        }
    }

    private var prefilledFromSets: Bool { prefilled && !loggedRPEs.isEmpty }

    private func prefillEffort() {
        guard !prefilled else { return }
        prefilled = true
        // A calm yoga flow isn't "somewhat hard": the default follows the kind of workout.
        effort = live.session?.kind.defaultEffort ?? 6
        let rpes = loggedRPEs
        guard !rpes.isEmpty else { return }
        effort = min(10, max(1, Int((rpes.reduce(0, +) / Double(rpes.count)).rounded())))
    }

    /// "End early?" while sets are still open.
    private var headline: String {
        if live.content.isComplete { return "Every set done – brilliant." }
        return live.content.finishesComplete ? "Great effort – wrap it up?" : "End early?"
    }

    private var effortLabel: String {
        switch effort {
        case 1...2: return "Easy"
        case 3...4: return "Moderate"
        case 5...6: return "Somewhat hard"
        case 7...8: return "Hard"
        case 9: return "Very hard"
        default: return "All out"
        }
    }

    /// The effort's words in the contrast-safe status text colours (amber, never orange: that's the
    /// action's); the middle of the scale stays the ink.
    private var effortColor: Color {
        switch effort {
        case 1...3: return Tone.goodText
        case 4...6: return Ink.primary
        case 7...8: return Tone.cautionText
        default: return Tone.badText
        }
    }
}

// MARK: - George's review

/// The finish screen's "George's review" (George AI, route `.postWorkout`): written by itself when
/// Settings → George AI → "Review each workout" is on and AI is set up, else one tap away. Wins,
/// watch-outs and next time; "Talk About It" opens the review chat. Hidden without an Anthropic key.
struct GeorgeReviewCard: View {
    let sessionID: UUID
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?
    @State private var showChat = false

    var body: some View {
        if let ai, ai.isDemo || ai.service.hasKey {
            content(ai)
                .padding(Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .surface()
                .task(id: sessionID) { startIfWanted(ai) }
                .sheet(isPresented: $showChat) { CoachChatSheet(route: .postWorkout) }
        }
    }

    @ViewBuilder
    private func content(_ ai: GeorgeAIModel) -> some View {
        let mine = ai.reviewSessionID == sessionID && ai.chat.route == .postWorkout
        VStack(alignment: .leading, spacing: Space.s) {
            Eyebrow(text: "George's review", symbol: "sparkles", tint: Tone.accent)
            if let review = ai.review(for: sessionID) {
                CoachReviewContent(review: review)
                Button {
                    showChat = true
                } label: {
                    Label("Talk About It", systemImage: "bubble.left.and.bubble.right")
                }
                .buttonStyle(.georgeSecondary)
            } else if mine && ai.isRunning {
                HStack(spacing: Space.xs) {
                    ProgressView()
                        .controlSize(.small)
                    Text("George is looking at your workout…")
                        .font(.subheadline)
                        .foregroundStyle(Ink.secondary)
                }
            } else if mine, let error = ai.ending?.error {
                Text(error.message)
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try Again") { ai.retry() }
                    .buttonStyle(.georgeSecondary)
            } else if mine, !ai.chat.items.isEmpty {
                // Answered without the card: the words are in the chat.
                Button {
                    showChat = true
                } label: {
                    Label("Read George's Answer", systemImage: "bubble.left")
                }
                .buttonStyle(.georgeSecondary)
            } else {
                Text("What went well, what to watch and what to change next time.")
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    if ai.isReady {
                        ai.requestReview(sessionID: sessionID)
                    } else {
                        ai.newChat(route: .postWorkout)
                        showChat = true
                    }
                } label: {
                    Label("Ask George for a Review", systemImage: "sparkles")
                }
                .buttonStyle(.georgeSecondary(.capsule, prominent: true))
            }
        }
    }

    /// "Review each workout" on (and the demo's finish-review screen): George starts by itself.
    private func startIfWanted(_ ai: GeorgeAIModel) {
        guard ai.review(for: sessionID) == nil, ai.reviewSessionID != sessionID, ai.isReady else { return }
        let wanted = ai.isDemo ? LaunchOptions.current.screen == "finish-review" : ai.postWorkoutReview
        if wanted { ai.requestReview(sessionID: sessionID) }
    }
}
