import SwiftUI
import BinisoftKit
import GeorgeCore

/// A run of cardio phases as one live page (`LiveSegment.phases`): the phase now – its round and
/// title, the device, load, guide and cue on one line – the heart rate against its guide, one big
/// countdown with Pause and Skip right under it, the time so far against the planned total (and
/// what's next when the coach bar doesn't say it), then every phase with its clock time. Phases
/// chain by themselves; the first one starts with the coach bar's primary. Skip phase and End
/// cardio never mark anything done.
struct PhaseRunView: View {
    let segment: LiveSegment
    @Environment(LiveWorkoutController.self) private var live
    @State private var confirmEnd = false
    /// The countdown is the page's one big thing – scaled with the text, but never past 220 pt.
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize: CGFloat = 190

    var body: some View {
        let steps = live.content.phaseSteps(of: segment)
        let currentID = live.currentSet?.id
        let isHere = steps.contains { $0.setID == currentID }
        let open = steps.filter { live.content.set(id: $0.setID)?.isClosed == false }
        let shown = steps.first { $0.setID == currentID } ?? open.first
        let size = min(ringSize, 220)
        VStack(spacing: 16) {
            if let shown {
                header(shown, isHere: isHere)
                TimelineView(live.tickSchedule) { context in
                    VStack(spacing: 12) {
                        if isHere, live.watchIsRecording {
                            PhaseHeartRateCapsule(reading: live.liveHeartRate(at: context.date), guide: guide(of: shown))
                                .transition(.scale(scale: 0.9).combined(with: .opacity))
                        }
                        if isHere {
                            PhaseRing(date: context.date, lineWidth: 14, large: true, showsRest: false)
                                .frame(width: size, height: size)
                        } else {
                            ZStack {
                                ProgressRing(progress: 1, tint: .secondary, lineWidth: 14)
                                Text(Format.clock(shown.seconds))
                                    .font(.glanceNumber)
                                    .monospacedDigit()
                            }
                            .frame(width: size, height: size)
                        }
                        controls(isHere: isHere, shown: shown)
                        progressLine(steps, open: open, shown: shown, isHere: isHere, at: context.date)
                    }
                }
            } else {
                CardioRecapCard(steps: steps, content: live.content) { live.edit($0) }
                    .surface(Radius.card, padding: Space.m)
            }
            stepList(steps, currentID: currentID)
            if shown != nil && isHere {
                Button(role: .destructive) {
                    confirmEnd = true
                } label: {
                    Label("End Cardio", systemImage: "stop.fill")
                        .foregroundStyle(Tone.badText)
                }
                .buttonStyle(.georgeSecondary(.rounded))
                .accessibilityHint("Saves the running phase with its time and skips the phases left")
            }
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
            // Quiet: the accent is the coach bar's Start/Done.
            Text((CoachScript.roundText(step.round, of: step.roundCount) ?? "Cardio").uppercased())
                .font(.caption.weight(.heavy))
                .foregroundStyle(Ink.secondary)
            Text(step.title)
                .font(.title.weight(.bold))
                .multilineTextAlignment(.center)
            if let line = detailLine(item: item, set: set, isHere: isHere) {
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// "Bike · Level 6 · Z2 · RPE 3–4 · Easy pedalling": the device and load, the guide (while the
    /// watch records, the heart-rate guide sits beside its number instead) and the cue, one line.
    private func detailLine(item: WorkoutItem?, set: WorkoutSet?, isHere: Bool) -> String? {
        var parts = [item?.equipment ?? item?.name, set?.effectiveLoad].compactMap { $0 }
        if let phase = item?.phase {
            parts.append(phase.intensityText(showHeartRate: live.showsHRGuides && !(isHere && live.watchIsRecording)))
        }
        if let cue = item?.notes?.trimmingCharacters(in: .whitespacesAndNewlines) { parts.append(cue) }
        let line = parts.filter { !$0.isEmpty }.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }

    /// Right under the ring: Pause or Resume while the phase runs (or is paused mid-way) and Skip
    /// Phase; a phase that isn't due offers Do This Now. Start is the coach bar's primary.
    @ViewBuilder
    private func controls(isHere: Bool, shown: PhaseStep) -> some View {
        if !isHere {
            Button {
                live.makeCurrent(setID: shown.setID)
            } label: {
                controlLabel("play.circle", "Do This Now")
            }
            .buttonStyle(.georgeSecondary(.rounded, prominent: true))
        } else {
            HStack(spacing: 10) {
                if live.isPhaseRunning {
                    Button {
                        live.togglePause()
                    } label: {
                        controlLabel(live.isPaused ? "play.fill" : "pause.fill", live.isPaused ? "Resume" : "Pause")
                    }
                    .buttonStyle(.georgeSecondary(.rounded))
                }
                Button {
                    live.skipPhase()
                } label: {
                    controlLabel("forward.end.fill", "Skip Phase")
                }
                .buttonStyle(.georgeSecondary(.rounded))
                .accessibilityHint(live.isPhaseRunning ? "Saves the time it ran and starts the next phase" : "Skips it without marking it done")
            }
        }
    }

    private func controlLabel(_ symbol: String, _ title: String) -> some View {
        Label(title, systemImage: symbol)
            .frame(minHeight: 32)
    }

    /// "12:03 of 35:00 · Next: Active recovery 3:00" – the time so far against the planned total,
    /// and what follows the phase on screen. While the page runs the phase (`isHere`) the coach bar
    /// already says what's next, so the line keeps only the time.
    private func progressLine(_ steps: [PhaseStep], open: [PhaseStep], shown: PhaseStep, isHere: Bool, at date: Date) -> some View {
        var parts = ["\(Format.clock(elapsed(steps, at: date))) of \(Format.clock(steps.reduce(0) { $0 + $1.seconds }))"]
        if !isHere, let next = open.first(where: { $0.offset > shown.offset }) {
            parts.append("Next: \(next.title) \(Format.clock(next.seconds))")
        }
        return Text(parts.joined(separator: " · "))
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(Ink.secondary)
            .multilineTextAlignment(.center)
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
                            .foregroundStyle(Ink.secondary)
                    }
                    Spacer(minLength: 8)
                    Text("\(Format.clock(step.offset))–\(Format.clock(step.offset + step.seconds))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Ink.secondary)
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
        case nil: return isNow ? (live.isPhaseRunning ? "Now" : "Up now – Start below") : Format.clock(step.seconds)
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
        // Stopped early: amber like every "attention", never orange (the action's).
        return set?.outcome == .stopped ? Tone.warning : Ink.secondary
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
