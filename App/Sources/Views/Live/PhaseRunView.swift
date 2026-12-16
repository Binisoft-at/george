import SwiftUI
import BinisoftKit
import GeorgeCore

/// A run of cardio phases as one live page (`LiveSegment.phases`): the phase now – its title, the
/// device and load, the intensity guide and the cue – a big countdown, the round, what comes next,
/// the time so far against the planned total, and every phase with its clock time. Phases chain by
/// themselves; the first one needs Start. Skip phase and End cardio never mark anything done.
struct PhaseRunView: View {
    let segment: LiveSegment
    @Environment(LiveWorkoutController.self) private var live
    @State private var confirmEnd = false

    var body: some View {
        let steps = live.content.phaseSteps(of: segment)
        let currentID = live.currentSet?.id
        let isHere = steps.contains { $0.setID == currentID }
        let open = steps.filter { live.content.set(id: $0.setID)?.isClosed == false }
        let shown = steps.first { $0.setID == currentID } ?? open.first
        VStack(spacing: 20) {
            if let shown {
                header(shown, isHere: isHere)
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    VStack(spacing: 10) {
                        if isHere, live.watchIsRecording {
                            PhaseHeartRateCapsule(reading: live.liveHeartRate(at: context.date), guide: guide(of: shown))
                                .transition(.scale(scale: 0.9).combined(with: .opacity))
                        }
                        if isHere {
                            PhaseRing(date: context.date, lineWidth: 14, large: true)
                                .frame(width: 220, height: 220)
                        } else {
                            ZStack {
                                ProgressRing(progress: 1, tint: .secondary, lineWidth: 14)
                                Text(Format.clock(shown.seconds))
                                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                                    .monospacedDigit()
                            }
                            .frame(width: 220, height: 220)
                        }
                        Text("\(Format.clock(elapsed(steps, at: context.date))) of \(Format.clock(steps.reduce(0) { $0 + $1.seconds }))")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                // While the phase runs here the bar at the bottom says what's next – said once.
                if !(isHere && live.isPhaseRunning && !live.isPaused), let next = open.first(where: { $0.offset > shown.offset }) {
                    Label("Next: \(next.title) \(Format.clock(next.seconds))", systemImage: "arrow.turn.down.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                controls(isHere: isHere, shown: shown)
            } else {
                CardioRecapCard(steps: steps, content: live.content) { live.edit($0) }
                    .surface(Radius.card, padding: Space.m)
            }
            stepList(steps, currentID: currentID)
        }
        .confirmationDialog("End cardio?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End Cardio", role: .destructive) { live.endCardio() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The running phase is saved with the time it ran; the phases left are skipped.")
        }
    }

    // MARK: Parts

    /// The phase's heart-rate guide, while guides are shown.
    private func guide(of step: PhaseStep) -> IntensityRange? {
        live.showsHRGuides ? live.content.item(at: step.ref)?.phase?.heartRate : nil
    }

    private func header(_ step: PhaseStep, isHere: Bool) -> some View {
        let item = live.content.item(at: step.ref)
        let set = live.content.set(at: step.ref)
        return VStack(spacing: 4) {
            Text((CoachScript.roundText(step.round, of: step.roundCount) ?? "Cardio").uppercased())
                .font(.caption.weight(.heavy))
                .foregroundStyle(Color.accentColor)
            Text(step.title)
                .font(.largeTitle.weight(.bold))
                .multilineTextAlignment(.center)
            if let line = deviceLine(item: item, set: set) {
                Text(line)
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            if let phase = item?.phase {
                // While the watch records, the heart-rate guide sits beside its number instead.
                let guide = phase.intensityText(showHeartRate: live.showsHRGuides && !(isHere && live.watchIsRecording))
                if !guide.isEmpty {
                    Text(guide)
                        .font(.subheadline.weight(.semibold))
                }
            }
            if let cue = item?.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !cue.isEmpty {
                Text(cue)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// "Bike · Level 6".
    private func deviceLine(item: WorkoutItem?, set: WorkoutSet?) -> String? {
        let parts = [item?.equipment ?? item?.name, set?.effectiveLoad].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func controls(isHere: Bool, shown: PhaseStep) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                if !isHere {
                    Button {
                        live.makeCurrent(setID: shown.setID)
                    } label: {
                        controlLabel("play.circle", "Do This Now")
                    }
                    .buttonStyle(.glassProminent)
                } else if live.isPaused {
                    Button {
                        live.resume()
                    } label: {
                        controlLabel("play.fill", "Resume")
                    }
                    .buttonStyle(.glassProminent)
                } else if live.timedSetEndsAt != nil {
                    Button {
                        live.pause()
                    } label: {
                        controlLabel("pause.fill", "Pause")
                    }
                    .buttonStyle(.glass)
                } else {
                    Button {
                        live.startSet()
                    } label: {
                        controlLabel("play.fill", "Start")
                    }
                    .buttonStyle(.glassProminent)
                }
                if isHere {
                    Button {
                        live.skipPhase()
                    } label: {
                        controlLabel("forward.end.fill", "Skip Phase")
                    }
                    .buttonStyle(.glass)
                    .accessibilityHint(live.isPhaseRunning ? "Saves the time it ran and starts the next phase" : "Skips it without marking it done")
                }
            }
            if isHere {
                Button(role: .destructive) {
                    confirmEnd = true
                } label: {
                    Label("End Cardio", systemImage: "stop.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glass)
            }
        }
    }

    private func controlLabel(_ symbol: String, _ title: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
    }

    /// Every phase with its clock time: done, stopped, skipped, now, or still to come.
    private func stepList(_ steps: [PhaseStep], currentID: UUID?) -> some View {
        VStack(spacing: 6) {
            ForEach(steps, id: \.setID) { step in
                let set = live.content.set(id: step.setID)
                let isNow = step.setID == currentID && set?.isClosed == false
                HStack(spacing: 12) {
                    Image(systemName: symbol(set: set, isNow: isNow))
                        .foregroundStyle(tint(set: set, isNow: isNow))
                        .font(.title3)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title(step))
                            .font(isNow ? .headline : .subheadline.weight(.semibold))
                        Text(state(step, set: set, isNow: isNow))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Text("\(Format.clock(step.offset))–\(Format.clock(step.offset + step.seconds))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(isNow ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func title(_ step: PhaseStep) -> String {
        guard let round = step.round, let count = step.roundCount, count > 1 else { return step.title }
        return "\(step.title) · \(round)/\(count)"
    }

    private func state(_ step: PhaseStep, set: WorkoutSet?, isNow: Bool) -> String {
        guard let set else { return "" }
        if set.isDone {
            return set.startedAt == nil ? "Logged without timer" : "Done · \(Format.clock(set.seconds ?? step.seconds))"
        }
        switch set.outcome {
        case .stopped?: return "Stopped \(Format.clock(set.seconds ?? 0))"
        case .skipped?: return "Skipped"
        case nil: return isNow ? (live.isPhaseRunning ? "Now" : "Up now – tap Start") : Format.clock(step.seconds)
        }
    }

    private func symbol(set: WorkoutSet?, isNow: Bool) -> String {
        if set?.isDone == true { return "checkmark.circle.fill" }
        switch set?.outcome {
        case .stopped?: return "stop.circle"
        case .skipped?: return "forward.circle"
        case nil: return isNow ? "play.circle.fill" : "circle"
        }
    }

    private func tint(set: WorkoutSet?, isNow: Bool) -> Color {
        if set?.isDone == true || isNow { return .accentColor }
        return set?.outcome == .stopped ? .orange : .secondary
    }

    /// The segment's time so far: phases done (their seconds), stopped (the time they ran) and the
    /// one running now.
    private func elapsed(_ steps: [PhaseStep], at date: Date) -> Int {
        var total = 0.0
        for step in steps {
            guard let set = live.content.set(id: step.setID) else { continue }
            if set.isDone {
                total += Double(set.seconds ?? step.seconds)
            } else if set.outcome == .stopped {
                total += Double(set.seconds ?? 0)
            } else if step.setID == live.currentSet?.id, let remaining = live.phaseRemaining(at: date) {
                total += max(0, Double(step.seconds) - remaining)
            }
        }
        return Int(total)
    }
}

/// One page of the live pager (`LiveSegment`): a block of exercises (`BlockPage`), or a run of cardio
/// phases (`PhaseRunView`). While the strength part is closed and the cardio waits, the cardio's
/// first page is the transition card instead.
struct LiveSegmentPage: View {
    let segment: LiveSegment
    /// The superset/circuit letter of a block ("A").
    let letter: (UUID) -> String
    let onFinish: () -> Void
    @Environment(LiveWorkoutController.self) private var live

    var body: some View {
        let blocks = live.content.blocks
        if let transition = live.partTransition, startsCardio {
            PartTransitionCard(transition: transition, onFinish: onFinish)
        } else if segment.isPhases {
            PhaseRunView(segment: segment)
        } else if let index = segment.blockIndices.first, blocks.indices.contains(index) {
            BlockPage(block: blocks[index], letter: letter(blocks[index].id))
        }
    }

    /// The page holds the cardio part's first block.
    private var startsCardio: Bool {
        let content = live.content
        guard let first = content.blocks.indices.first(where: { content.part(ofBlock: $0) == .cardio }) else { return false }
        return segment.blockIndices.contains(first)
    }
}
