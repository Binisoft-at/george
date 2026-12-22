import SwiftUI
import Charts
import TipKit
import BinisoftKit
import GeorgeCore

// MARK: - Live clock

/// The schedule every live clock redraws on: once a second, on the second the running countdown ends
/// on (`LiveWorkoutController.tickAnchor`), so a number changes exactly when its second runs out;
/// once a minute in low-frequency mode (Always On); and once only while paused, so a paused screen
/// stands still instead of redrawing the same numbers.
struct LiveTickSchedule: TimelineSchedule, Equatable {
    var anchor: Date
    var isPaused: Bool

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        let step: TimeInterval = mode == .lowFrequency ? 60 : 1
        // The last boundary at or before the start, on the anchor's fraction of a second.
        let steps = (startDate.timeIntervalSince(anchor) / step).rounded(.down)
        return Entries(upcoming: anchor.addingTimeInterval(steps * step), step: isPaused ? nil : step)
    }

    struct Entries: Sequence, IteratorProtocol {
        var upcoming: Date?
        let step: TimeInterval?

        mutating func next() -> Date? {
            guard let date = upcoming else { return nil }
            upcoming = step.map { date.addingTimeInterval($0) }
            return date
        }
    }
}

extension LiveWorkoutController {
    /// The schedule live mode's clocks redraw on right now.
    var tickSchedule: LiveTickSchedule { LiveTickSchedule(anchor: tickAnchor, isPaused: isPaused) }
}

/// Whole seconds as the live clocks show them. A tick lands on the boundary itself, where the
/// difference of two dates can come out a hair short or long – the margin keeps the number steady.
enum LiveSeconds {
    /// Seconds left of a countdown (rounded up: "0:01" until it is over).
    static func left(_ seconds: Double) -> Int { max(0, Int((seconds - 0.01).rounded(.up))) }
    /// Seconds gone on a clock that counts up.
    static func gone(_ seconds: Double) -> Int { max(0, Int((seconds + 0.01).rounded(.down))) }
}

extension LiveWorkoutController.Lateness {
    /// The words' colour: the ink on time, amber late, red very late (orange stays the action's).
    var textTint: Color {
        switch self {
        case .onTime: return Ink.primary
        case .late: return Tone.cautionText
        case .veryLate: return Tone.badText
        }
    }

    /// The ring's colour (a stroke, so the plain status colours): neutral on time, never an orange
    /// ring around the orange Start.
    var ringTint: Color {
        switch self {
        case .onTime: return Ink.secondary
        case .late: return Tone.warning
        case .veryLate: return .red
        }
    }
}

// MARK: - Coach bar (bottom of live mode)

/// The bar at the bottom of live mode: one eyebrow and one name, one big number and one line, and the
/// one primary in a ring that shows how far the state has run.
/// - resting: the rest left (teal) with −15 s / +15 s, what's up next, Start
/// - ready: NOW (GET READY before the first set) and how late the set is against the planned rest
/// - working: the set's time, or a hold's countdown, and Done
/// - paused: the frozen workout clock and Resume
/// While the page in view runs the countdown itself (a cardio phase, a hold), the bar only says what
/// comes next. Tap it (or swipe up) for the full panel with pace, controls and what's next.
struct CoachBar: View {
    let onExpand: () -> Void
    let onFinish: () -> Void
    /// False while the page in view shows the running countdown: the time is on screen once.
    var showsClock = true
    @Environment(LiveWorkoutController.self) private var live
    /// Live mode's tips: Start's shows when its turn has come (`EnvironmentValues.liveTips`).
    @Environment(\.liveTips) private var tips
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Prefs.startButton) private var startButtonOn = true

    var body: some View {
        Group {
            if live.currentSet == nil {
                finishBar
            } else {
                TimelineView(live.tickSchedule) { context in
                    bar(at: context.date)
                }
            }
        }
        .background {
            // ␣ drives the primary on a keyboard (Mac, iPad): start, done, resume, start the cardio.
            Button("") { primary() }
                .keyboardShortcut(.space, modifiers: [])
                .opacity(0)
                .accessibilityHidden(true)
        }
        .gesture(
            DragGesture(minimumDistance: 20).onEnded { value in
                if value.translation.height < -30 { onExpand() }
            }
        )
    }

    // MARK: States without a set

    @ViewBuilder
    private var finishBar: some View {
        if live.content.isEmpty {
            // An empty workout: add exercises, or just track the time and finish.
            HStack(spacing: 10) {
                Button(action: onFinish) {
                    Label("Finish", systemImage: "flag.checkered")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.georgeSecondary)
                Button {
                    live.requestAddExercise = true
                } label: {
                    Label("Add Exercise", systemImage: "plus")
                        .onAccentLabel()
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .primaryActionStyle()
            }
        } else {
            // Every set is done: the one thing left, in the accent like every primary.
            Button(action: onFinish) {
                Label("Finish Workout", systemImage: "flag.checkered")
                    .onAccentLabel()
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .primaryActionStyle()
        }
    }

    // MARK: The bar

    /// What the bar shows at one moment.
    private struct Readout {
        var eyebrow: String
        /// Quiet by default: the bar's one accent is its primary.
        var eyebrowTint: Color = Ink.secondary
        /// "A2" before the name when a superset hands over to its next exercise.
        var letter: String? = nil
        var name: String
        /// The one big number and its colour; nil shows none.
        var number: String? = nil
        var numberTint: Color = Ink.primary
        var countsDown = false
        /// The long form when it fits, otherwise the short one – never "…".
        var line: (long: String, short: String)? = nil
        /// The ring around the primary (0…1); nil draws none.
        var progress: Double? = nil
        var ringTint: Color = .accentColor
        /// Resting: eyebrow and name share a line, ±15 s sit next to the number.
        var resting = false
    }

    @ViewBuilder
    private func bar(at date: Date) -> some View {
        let readout = readout(at: date)
        Group {
            if typeSize.isAccessibilitySize {
                // Large text: one column, a full-width primary, a bar instead of the ring.
                VStack(alignment: .leading, spacing: 10) {
                    texts(readout)
                    if readout.resting { restButtons }
                    if let progress = readout.progress {
                        ProgressBar(progress: progress, tint: readout.ringTint, height: 6, animated: false)
                            .accessibilityHidden(true)
                    }
                    primaryButton(fullWidth: true)
                }
                .padding(14)
            } else {
                HStack(spacing: 12) {
                    texts(readout)
                    primaryButton(fullWidth: false)
                        .overlay {
                            if let progress = readout.progress {
                                ProgressRing(progress: progress, tint: readout.ringTint, lineWidth: 4)
                                    .padding(-7)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(7)
                }
                .padding(.leading, 16)
                .padding(.trailing, 8)
                .padding(.vertical, 6)
            }
        }
        .floatingGlass(cornerRadius: 28)
        // The number and the ring step once a second without animating; only a new state (a rest
        // starts or changes, a set or hold starts, pause) rolls the number and eases the ring.
        .animation(reduceMotion ? nil : .snappy, value: segmentKey)
    }

    private func texts(_ readout: Readout) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if readout.resting {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    eyebrow(readout)
                    name(readout)
                }
            } else {
                eyebrow(readout)
                HStack(spacing: 6) {
                    if let letter = readout.letter {
                        GroupLetterCapsule(text: letter)
                    }
                    name(readout)
                }
            }
            if let number = readout.number {
                HStack(spacing: 8) {
                    Text(number)
                        .font(.glanceNumber)
                        .monospacedDigit()
                        .foregroundStyle(readout.numberTint)
                        .contentTransition(.numericText(countsDown: readout.countsDown))
                        .lineLimit(1)
                        .fixedSize()
                    if readout.resting && !typeSize.isAccessibilitySize {
                        Spacer(minLength: 4)
                        restButtons
                    }
                }
            }
            if let line = readout.line {
                ViewThatFits(in: .horizontal) {
                    Text(line.long)
                    Text(line.short)
                }
                .font(.caption)
                .foregroundStyle(Ink.secondary)
                .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture(perform: onExpand)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Pace and controls", onExpand)
    }

    private func eyebrow(_ readout: Readout) -> some View {
        Text(readout.eyebrow)
            .font(.caption2.weight(.heavy))
            .tracking(0.5)
            .foregroundStyle(readout.eyebrowTint)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .fixedSize(horizontal: readout.resting, vertical: false)
    }

    private func name(_ readout: Readout) -> some View {
        Text(readout.name)
            .font(.headline)
            .foregroundStyle(Ink.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    /// −15 s and +15 s while resting: quiet capsules next to the number (the short labels when tight).
    private var restButtons: some View {
        ViewThatFits(in: .horizontal) {
            restButtonPair(minus: "−15 s", plus: "+15 s")
            restButtonPair(minus: "−15", plus: "+15")
        }
    }

    private func restButtonPair(minus: String, plus: String) -> some View {
        HStack(spacing: 6) {
            Button(minus) { live.addRest(-15) }
                .accessibilityLabel("15 seconds less rest")
            Button(plus) { live.addRest(15) }
                .accessibilityLabel("15 seconds more rest")
        }
        .buttonStyle(.georgeSecondary)
        .fixedSize()
    }

    /// The bar's one primary – what Space does too.
    private func primary() {
        if live.isPaused {
            live.resume()
        } else if live.partTransition != nil {
            live.startCardio()
        } else {
            live.primaryAction()
        }
    }

    @ViewBuilder
    private func primaryButton(fullWidth: Bool) -> some View {
        let _ = startButtonOn
        let style = CoachPrimaryStyle(fullWidth: fullWidth)
        if live.isPaused {
            Button(action: primary) { Label("Resume", systemImage: "play.fill") }
                .buttonStyle(style)
                .accessibilityLabel("Resume the workout")
        } else if live.partTransition != nil {
            Button(action: primary) { Label("Start Cardio", systemImage: "play.fill") }
                .buttonStyle(style)
                .accessibilityLabel("Start the cardio")
        } else if live.primaryIsStart {
            Button(action: primary) { Label("Start", systemImage: "play.fill") }
                .buttonStyle(style)
                .accessibilityLabel(live.phase == .resting ? "Skip rest and start the set" : "Start the set")
                .popoverTip(tips?.currentTip as? GeorgeTips.CoachStartTip)
        } else {
            Button(action: primary) { Label("Done", systemImage: "checkmark") }
                .buttonStyle(style)
                .accessibilityLabel("Mark set done")
        }
    }

    /// Changes only when the state really changes, not with every tick.
    private var segmentKey: String {
        [
            live.restEndsAt.map { "\($0.timeIntervalSinceReferenceDate)" } ?? "-",
            live.timedSetEndsAt.map { "\($0.timeIntervalSinceReferenceDate)" } ?? "-",
            live.currentSet?.id.uuidString ?? "-",
            live.isPaused ? "paused" : "running",
            "\(live.timedSide ?? 0)",
            "\(live.phase)",
        ].joined(separator: "|")
    }

    // MARK: What it says

    private func readout(at date: Date) -> Readout {
        let name = live.currentItem?.displayName ?? ""
        if live.isPaused {
            // No number: the top bar holds the frozen clock.
            return Readout(eyebrow: GlanceCopy.paused, eyebrowTint: Ink.secondary, name: name,
                           line: (long: "Clock and rest stopped", short: "Stopped"))
        }
        if let transition = live.partTransition {
            var readout = Readout(eyebrow: GlanceCopy.nextPart, name: transition.title)
            if !transition.detail.isEmpty { readout.line = (long: transition.detail, short: transition.detail) }
            return readout
        }
        // The page shows the countdown: the bar says what follows it (a rest stays here, with ±15 s).
        if !showsClock, live.phase != .resting {
            return Readout(eyebrow: GlanceCopy.next, eyebrowTint: Ink.secondary, name: nextLine)
        }
        switch live.phase {
        case .resting:
            let left = LiveSeconds.left(live.restEndsAt.map { $0.timeIntervalSince(date) } ?? 0)
            return Readout(eyebrow: GlanceCopy.restUpNext, eyebrowTint: Tone.restText, name: name,
                           number: Format.clock(left), numberTint: Tone.restText, countsDown: true, line: positionLine,
                           progress: Double(left) / Double(max(1, live.restTotal)), ringTint: Tone.rest, resting: true)
        case .working:
            return workingReadout(name: name, at: date)
        case .ready:
            return readyReadout(name: name, at: date)
        }
    }

    private func workingReadout(name: String, at date: Date) -> Readout {
        if let item = live.currentItem, let end = live.timedSetEndsAt, let total = live.timedTarget {
            let left = end.timeIntervalSince(date)
            if let side = live.timedSide {
                // Per side: the number and the ring show the side that's running.
                let perSide = Double(total) / 2
                let sideLeft = max(0, left - (side == 1 ? perSide : 0))
                return Readout(eyebrow: GlanceCopy.side(side, of: 2), eyebrowTint: Tone.workText, name: name,
                               number: Format.clock(LiveSeconds.left(sideLeft)), numberTint: Tone.workText, countsDown: true,
                               // Side 2's zero ends the hold: it ticks itself off, no switch.
                               line: side == 1 ? (long: "Switch sides at zero", short: "Switch at zero")
                                               : (long: "Ticks itself off at zero", short: "Ticks off at zero"),
                               progress: sideLeft / max(1, perSide), ringTint: Tone.work)
            }
            let isPhase = item.phase != nil
            return Readout(eyebrow: isPhase ? phaseEyebrow : GlanceCopy.hold, eyebrowTint: Tone.workText, name: name,
                           number: Format.clock(LiveSeconds.left(left)), numberTint: Tone.workText, countsDown: true,
                           line: isPhase ? (long: "Next: " + nextLine, short: nextLine) : (long: "Ticks itself off at zero", short: "Ticks off at zero"),
                           progress: max(0, left) / Double(max(1, total)), ringTint: Tone.work)
        }
        let working = live.pace.workingSeconds(at: date)
        let expected = live.currentItem.flatMap { item in live.currentSet.map { PaceTracker.workSeconds(for: $0, item: item) } } ?? 45
        let label = setLabel
        return Readout(eyebrow: GlanceCopy.setInProgress, eyebrowTint: Tone.workText, name: name,
                       number: Format.clock(LiveSeconds.gone(working)), numberTint: Tone.workText,
                       line: label.isEmpty ? (long: "Tick it off when finished", short: "Tick it off") : (long: "\(label) · Tick it off when finished", short: label),
                       progress: min(1, working / max(1, expected)), ringTint: Tone.work)
    }

    private func readyReadout(name: String, at date: Date) -> Readout {
        let label = setLabel
        // A superset hands over within its round: straight on to the next exercise.
        if let letter = handoffLetter {
            var readout = Readout(eyebrow: GlanceCopy.nextInRound, letter: letter, name: name,
                                  line: (long: label.isEmpty ? "Straight on" : "Straight on · \(label)", short: "Straight on"))
            if let waiting = live.waitingDelta(at: date) { lateness(waiting, into: &readout) }
            return readout
        }
        guard let waiting = live.waitingDelta(at: date) else {
            // Nothing done yet (or nothing to measure the wait against): get ready.
            let first = live.content.completedSets == 0
            // After the first set the eyebrow names the position already: the line is the numbers.
            let line = first || label.isEmpty ? positionLine : (long: label, short: label)
            return Readout(eyebrow: first ? GlanceCopy.getReady : nowEyebrow, name: name, line: line)
        }
        // The eyebrow names the set already: the line is its numbers and the planned rest.
        let planned = live.plannedRestBeforeCurrent
        var readout = Readout(eyebrow: nowEyebrow, name: name)
        if label.isEmpty {
            readout.line = positionLine
        } else if planned > 0 {
            let rest = Format.clock(Int(planned))
            // Over: the ring and the number say how far – the rest it followed may not be this exercise's.
            readout.line = (long: waiting >= 0 ? "\(label) · Over the planned rest" : "\(label) · Rest \(rest) planned", short: label)
        } else {
            readout.line = (long: label, short: label)
        }
        lateness(waiting, into: &readout)
        return readout
    }

    /// The wait against the planned rest: what's left of it (teal, like every rest), then how far
    /// over – neutral within today's slack, amber past it, red 90 s on (the spoken nudges' steps).
    private func lateness(_ waiting: Double, into readout: inout Readout) {
        let planned = live.plannedRestBeforeCurrent
        if waiting < 0 {
            let left = LiveSeconds.left(-waiting)
            readout.number = Format.clock(left)
            readout.numberTint = Tone.restText
            readout.countsDown = true
            readout.progress = planned > 0 ? Double(left) / planned : nil
            readout.ringTint = Tone.rest
        } else {
            let lateness = live.lateness(waiting: waiting)
            readout.number = "+" + Format.clock(LiveSeconds.gone(waiting))
            readout.numberTint = lateness.textTint
            readout.progress = 1
            readout.ringTint = lateness.ringTint
        }
    }

    // MARK: Lines

    /// "8 × 60 kg"; a cardio phase its time ("4:00").
    private var setLabel: String {
        guard let item = live.currentItem, let set = live.currentSet else { return "" }
        if item.phase != nil {
            let seconds = set.targetSeconds ?? set.seconds ?? 0
            return seconds > 0 ? Format.clock(seconds) : ""
        }
        let label = set.label(mode: item.mode, unit: live.unit)
        return label == "—" ? "" : label
    }

    /// "Set 2 of 4 · 8 × 60 kg"; in a superset, circuit or interval "Round 2 of 4 · …".
    private var positionLine: (long: String, short: String)? {
        guard let item = live.currentItem, let set = live.currentSet else { return nil }
        let long = LiveLines.setLine(item: item, set: set, ref: live.currentRef, live: live).capitalizedFirst
        guard !long.isEmpty else { return nil }
        let short = setLabel
        return (long, short.isEmpty ? long : short)
    }

    /// "NOW · SET 2 OF 4", "NOW · WARM-UP", "NOW · DROP SET"; in a superset or circuit its round.
    private var nowEyebrow: String {
        guard let item = live.currentItem, let set = live.currentSet else { return GlanceCopy.getReady }
        let round = live.currentRef.flatMap { live.content.roundPosition(of: $0) }
        return LiveLines.nowEyebrow(item: item, set: set, round: round)
    }

    /// A running phase: "NOW · ROUND 2 OF 4", or "NOW".
    private var phaseEyebrow: String {
        let round = live.currentRef.flatMap { live.content.roundPosition(of: $0) }.flatMap { CoachScript.roundText($0.round, of: $0.count) }
        return round.map { "NOW · \($0.uppercased())" } ?? "NOW"
    }

    /// What follows the current set: "Active recovery · 3:00" (the next phase of the chain), "Lizard
    /// Pose · 45s", or that it's the last one.
    private var nextLine: String {
        if live.currentItem?.phase != nil, let ref = live.currentRef {
            guard let next = live.content.chainedPhase(after: ref), let item = live.content.item(at: next),
                  let set = live.content.set(at: next) else { return "Last phase" }
            let seconds = set.targetSeconds ?? set.seconds ?? 0
            return seconds > 0 ? "\(item.displayName) · \(Format.clock(seconds))" : item.displayName
        }
        guard let next = live.upNext else { return "Last one" }
        let label = next.set.label(mode: next.item.mode, unit: live.unit)
        return label.isEmpty || label == "—" ? next.item.displayName : "\(next.item.displayName) · \(label)"
    }

    /// "A2" when the last set was done in the same superset round as the one that's due and no rest
    /// lies between them.
    private var handoffLetter: String? {
        guard live.plannedRestBeforeCurrent == 0, let current = live.currentRef, let lastID = live.lastCompletedSetID,
              let last = live.content.locate(setID: lastID), last.blockIndex == current.blockIndex,
              let round = live.content.roundPosition(of: current)?.round,
              live.content.roundPosition(of: last)?.round == round else { return nil }
        return LiveLines.slotLetter(of: current, in: live.content)
    }
}

/// The coach bar's one primary: a 64-pt accent circle (the state's ring sits around it), or – with
/// large text – a full-width accent capsule with its title.
private struct CoachPrimaryStyle: ButtonStyle {
    var fullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        PrimaryBody(configuration: configuration, fullWidth: fullWidth)
    }

    private struct PrimaryBody: View {
        let configuration: ButtonStyleConfiguration
        let fullWidth: Bool
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            Group {
                if fullWidth {
                    configuration.label
                        .labelStyle(.titleAndIcon)
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Capsule().fill(Color.accentColor))
                        .contentShape(Capsule())
                } else {
                    configuration.label
                        .labelStyle(.iconOnly)
                        .font(.title2.weight(.bold))
                        .frame(width: 64, height: 64)
                        .background(Circle().fill(Color.accentColor))
                        .contentShape(Circle())
                }
            }
            // The label on the accent: white in light mode, navy on the dark mode's peach.
            .foregroundStyle(Tone.onAccent)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: configuration.isPressed)
        }
    }
}

/// The ring in the panel and on a page's dial: the rest countdown, a timed set's countdown, the time
/// a set has been going, or – while waiting – the rest left, then the time over it.
struct PhaseRing: View {
    let date: Date
    var lineWidth: CGFloat = 6
    var large = false
    /// False on a page's own dial: a rest runs in the coach bar; the dial keeps the set's own time.
    var showsRest = true
    @Environment(LiveWorkoutController.self) private var live
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = ringState
        ZStack {
            // The big ring eases from second to second; small ones step (they redraw once a
            // second). Only the ring: the number steps cleanly instead of crossfading.
            ProgressRing(progress: state.progress, tint: state.tint, lineWidth: lineWidth)
                .animation(large && !reduceMotion ? .easeInOut(duration: 0.3) : nil, value: state.progress)
            VStack(spacing: 0) {
                Text(state.text)
                    .font(large ? .glanceNumber : .system(.title2, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    // A small ring keeps its size: past xxxLarge "+1:38" would no longer fit it.
                    .dynamicTypeSize(...(large ? DynamicTypeSize.accessibility5 : DynamicTypeSize.xxxLarge))
                if large {
                    Text(state.caption)
                        .font(.headline)
                        .foregroundStyle(Ink.secondary)
                }
            }
            .padding(lineWidth + 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(state.text) \(state.caption)")
    }

    private struct RingState {
        var progress: Double
        var text: String
        var caption: String
        var tint: Color
    }

    private var ringState: RingState {
        if live.isPaused {
            // A hold or phase paused mid-way keeps what was left of it, in grey.
            if let left = live.timedRemaining(at: date) {
                let total = Double(max(1, live.timedTarget ?? 1))
                return RingState(progress: min(1, left / total), text: Format.clock(LiveSeconds.left(left)), caption: "paused", tint: .gray)
            }
            return RingState(progress: 1, text: "II", caption: "paused", tint: .gray)
        }
        switch live.phase {
        case .resting where showsRest:
            let remaining = LiveSeconds.left(live.restEndsAt.map { $0.timeIntervalSince(date) } ?? 0)
            return RingState(progress: Double(remaining) / Double(max(1, live.restTotal)), text: Format.clock(remaining),
                             caption: "rest", tint: Tone.rest)
        case .working:
            if let end = live.timedSetEndsAt, let total = live.timedTarget {
                let left = max(0, end.timeIntervalSince(date))
                if let side = live.timedSide {
                    // Per side: the ring and the number show the side that's running.
                    let perSide = Double(total) / 2
                    let sideLeft = max(0, left - (side == 1 ? perSide : 0))
                    return RingState(progress: sideLeft / max(1, perSide), text: Format.clock(LiveSeconds.left(sideLeft)),
                                     caption: "side \(side) of 2", tint: Tone.work)
                }
                return RingState(progress: left / Double(max(1, total)), text: Format.clock(LiveSeconds.left(left)),
                                 caption: "left", tint: Tone.work)
            }
            let working = live.pace.workingSeconds(at: date)
            let expected = live.currentItem.flatMap { item in live.currentSet.map { PaceTracker.workSeconds(for: $0, item: item) } } ?? 45
            return RingState(progress: min(1, working / max(1, expected)), text: Format.clock(LiveSeconds.gone(working)),
                             caption: "working", tint: working > expected * 1.5 ? Tone.warning : Tone.work)
        case .ready, .resting:
            let planned = live.plannedRestBeforeCurrent
            if live.phase == .ready, planned > 0, let waiting = live.waitingDelta(at: date) {
                if waiting <= 0 {
                    // Still within the planned rest: keep counting down.
                    let left = LiveSeconds.left(-waiting)
                    return RingState(progress: Double(left) / planned, text: Format.clock(left), caption: "rest left", tint: Tone.rest)
                }
                // Over the planned rest: one number – how much over, coloured by today's slack.
                return RingState(progress: 1, text: "+" + Format.clock(LiveSeconds.gone(waiting)), caption: "over rest",
                                 tint: live.lateness(waiting: waiting).ringTint)
            }
            if let target = live.timedTarget {
                return RingState(progress: 1, text: Format.clock(target), caption: "ready", tint: Tone.work)
            }
            return RingState(progress: 1, text: "GO", caption: "ready", tint: .accentColor)
        }
    }
}

/// A timed set (warm-up bike, plank, hold) in the exercise card: its time as a ring – the target
/// before it starts (the coach bar's primary starts it), the time left while it runs.
struct TimedSetDial: View {
    let item: WorkoutItem
    let set: WorkoutSet
    @Environment(LiveWorkoutController.self) private var live

    var body: some View {
        TimelineView(live.tickSchedule) { context in
            HStack(spacing: 16) {
                PhaseRing(date: context.date, lineWidth: 8, showsRest: false)
                    .frame(width: 92, height: 92)
                VStack(alignment: .leading, spacing: 4) {
                    if live.phase == .working, live.timedSetEndsAt != nil {
                        if let side = live.timedSide {
                            Text(side == 1 ? "Side 1 of 2" : "Side 2 of 2 – switched")
                                .font(.title3.weight(.bold))
                            // Side 2's zero ends the hold: it ticks itself off, no switch.
                            Text(side == 1 ? "Switch sides at zero" : "Ticks itself off at zero")
                                .font(.caption)
                                .foregroundStyle(Ink.secondary)
                        } else {
                            Text("Hold")
                                .font(.title3.weight(.bold))
                            Text("Ticks itself off at zero")
                                .font(.caption)
                                .foregroundStyle(Ink.secondary)
                        }
                    } else {
                        Text("\(Format.clock(set.targetSeconds ?? set.seconds ?? 0))\(item.perSide ? " each side" : "")")
                            .font(.title3.weight(.bold))
                            .monospacedDigit()
                        Text(caption)
                            .font(.caption)
                            .foregroundStyle(Ink.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// Where its timer starts: the coach bar's primary below.
    private var caption: String {
        if live.isPaused { return "Paused – Resume below" }
        return live.primaryIsStart ? "Start below" : "Tick it off below when held"
    }
}

// MARK: - Quick feedback after an exercise

/// After an exercise's last set: how fatigued the muscles are (one tap), plus – for rep sets – how
/// many more reps were possible. Both feed the muscle model and the next weight suggestion.
struct FeedbackCard: View {
    let request: LiveWorkoutController.EffortRequest
    /// Undo for the tick that asked (the exercise's last set): the card covers the Undo pill, so it
    /// carries the Undo itself.
    var onUndo: (() -> Void)? = nil
    /// The tick's words ("Bench Press · last set done") for VoiceOver's "Undo …".
    var undoText: String = ""
    @Environment(LiveWorkoutController.self) private var live

    private struct Choice: Identifiable {
        let id: Int
        let title: String
        let caption: String?
    }

    /// Fatigue in quarters (id 1…4 → 25…100 %), named in words: a bare number next to "Fresh" read as freshness.
    private let fatigueChoices = [Choice(id: 1, title: "Fresh", caption: nil), Choice(id: 2, title: "Worked", caption: nil),
                                  Choice(id: 3, title: "Tired", caption: nil), Choice(id: 4, title: "Spent", caption: nil)]
    private let repChoices = [Choice(id: 0, title: "0", caption: nil), Choice(id: 1, title: "1", caption: nil),
                              Choice(id: 2, title: "2", caption: nil), Choice(id: 3, title: "3+", caption: nil)]

    /// One question at a time: fatigue first (if asked), then reps left. Each tap is saved at once.
    private var showsFatigue: Bool { request.asksFatigue && request.fatigue == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(request.itemName) done")
                        .font(.subheadline.weight(.bold))
                    Text(question)
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let onUndo {
                    LiveUndoButton(text: undoText, action: onUndo)
                }
                // One control for "don't answer": a tap or click closes the question, holding it offers the rest.
                Menu {
                    Button { live.skipFeedbackForThisWorkout() } label: { Label("Not in This Workout", systemImage: "moon.zzz") }
                    Button { live.stopAskingFeedback() } label: { Label("Stop Asking (Settings → Live Workout & Coach)", systemImage: "bell.slash") }
                } label: {
                    // Drawn like `.georgeIcon` (a menu's label doesn't take every button style).
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Ink.secondary)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Ground.raised))
                        .overlay(Circle().strokeBorder(Ink.primary.opacity(0.07), lineWidth: 1))
                        .contentShape(Circle())
                } primaryAction: {
                    live.closeFeedback()
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .accessibilityLabel("Close")
                // The held menu's choices as actions too: VoiceOver can't be expected to find a long press.
                .accessibilityAction(named: "Not in This Workout") { live.skipFeedbackForThisWorkout() }
                .accessibilityAction(named: "Stop Asking") { live.stopAskingFeedback() }
            }
            HStack(spacing: 6) {
                if showsFatigue {
                    ForEach(fatigueChoices) { choice in
                        choiceButton(title: choice.title, caption: choice.caption) { live.recordFatigue(Double(choice.id) / 4) }
                    }
                } else {
                    ForEach(repChoices) { choice in
                        choiceButton(title: choice.title, caption: nil) { live.recordReps(inReserve: choice.id) }
                    }
                }
            }
        }
        .padding(12)
        .floatingGlass(cornerRadius: 24)
    }

    private var question: String {
        if showsFatigue {
            return request.muscles.isEmpty ? "How fatigued are the muscles?" : "How fatigued are your \(request.muscles)?"
        }
        return "Reps left in the tank on the last set?"
    }

    private func choiceButton(title: String, caption: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(title).font(.subheadline.weight(.bold)).monospacedDigit()
                if let caption {
                    Text(caption).font(.caption2).foregroundStyle(Ink.secondary)
                }
            }
        }
        .buttonStyle(.georgeSecondary(.rounded))
    }
}

/// "Undo" in a notice card's header, for the tick that card is about: text, a full 44-pt target.
struct LiveUndoButton: View {
    /// The tick's words ("Bench Press · set 2 of 4 done").
    let text: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Undo")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 8)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text.isEmpty ? "Undo" : "Undo \(text)")
    }
}

// MARK: - Full panel

/// The coach bar, expanded: the ring, all controls, now / up next / after that, and the pace –
/// planned against actual rest, how far behind or ahead, when you'll finish, and how to get faster.
/// On the iPhone a tray that opens at half height with the controls on top; on the Mac an inspector
/// column with the big ring.
struct LivePanelSheet: View {
    let onFinish: () -> Void
    @Environment(LiveWorkoutController.self) private var live
    @Environment(\.liveActions) private var actions
    @Environment(\.dismiss) private var dismiss
    /// "End cardio" asks first: the phases left are skipped, and live mode can't take that back.
    @State private var confirmEndCardio = false
    /// Motivation Off shows just the numbers: no body figure.
    @AppStorage(Prefs.motivation) private var motivationRaw = MotivationStyle.full.rawValue

    var body: some View {
        #if os(macOS)
        // A column next to live mode (inspector): no toolbar – the header holds the title and buttons.
        VStack(spacing: 0) {
            macHeader
            Divider()
            panel
        }
        #else
        NavigationStack {
            panel
                .navigationTitle("Pace & Controls")
                .inlineTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        muteButton
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        #endif
    }

    private var panel: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Only what changes with the clock sits in the timelines.
                #if os(macOS)
                TimelineView(live.tickSchedule) { context in
                    PhaseRing(date: context.date, lineWidth: 14, large: true)
                        .frame(width: 230, height: 230)
                        .padding(.top, 8)
                }
                #else
                compactHeader
                #endif
                mainControls
                UpcomingList()
                TimelineView(live.tickSchedule) { context in
                    VStack(spacing: 20) {
                        PaceSection(snapshot: live.paceSnapshot(at: context.date))
                        statsSection(at: context.date)
                    }
                }
                musclesTile
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
    }

    #if !os(macOS)
    /// The ring small, beside what's happening and the workout clock: the controls fit in the
    /// half-height tray.
    private var compactHeader: some View {
        HStack(spacing: 14) {
            TimelineView(live.tickSchedule) { context in
                PhaseRing(date: context.date, lineWidth: 7)
            }
            .frame(width: 72, height: 72)
            VStack(alignment: .leading, spacing: 2) {
                // "Over rest" names what the ring's "+1:37" counts.
                TimelineView(live.tickSchedule) { context in
                    Text(compactTitle(at: context.date))
                        .font(.title3.weight(.bold))
                        .lineLimit(1)
                }
                // Labelled, so it doesn't read like a 5-second timer. One Text: a timer laid out on its
                // own reserves the width of its longest value and would leave a gap after the label.
                Text("Workout \(workoutClock)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Ink.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }

    /// The title beside the small ring, which has no room for its caption: "Paused" for its "II",
    /// "Over rest" once the wait runs past the planned rest.
    private func compactTitle(at date: Date) -> String {
        if live.isPaused { return "Paused" }
        if live.phase == .ready, live.currentSet != nil, live.plannedRestBeforeCurrent > 0,
           let waiting = live.waitingDelta(at: date), waiting > 0 {
            return "Over rest"
        }
        return title
    }
    #endif

    private var muteButton: some View {
        Button {
            live.toggleVoiceMute()
        } label: {
            Image(systemName: live.isVoiceMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
        }
        .accessibilityLabel(live.isVoiceMuted ? "Unmute voice" : "Mute voice")
    }

    #if os(macOS)
    private var macHeader: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.headline)
                .lineLimit(1)
            Spacer(minLength: 8)
            muteButton
                .buttonStyle(.borderless)
                .help(live.isVoiceMuted ? "Unmute voice" : "Mute voice")
            Button {
                live.showPanel = false
            } label: {
                Image(systemName: "sidebar.trailing")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Hide Pace & Controls")
            .help("Hide Pace & Controls")
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }
    #endif

    private var title: String {
        switch live.phase {
        case .resting: return "Rest"
        case .ready: return live.currentSet == nil ? "All sets done" : "Ready"
        case .working: return "Set in progress"
        }
    }

    private var mainControls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                control("backward.end.fill", "Back") { live.moveThread(by: -1) }
                control(live.isPaused ? "play.fill" : "pause.fill", live.isPaused ? "Resume" : "Pause") { live.togglePause() }
                if live.currentItem?.phase != nil {
                    // A phase is skipped (or stopped with its time), never marked done.
                    control("forward.end.fill", "Skip phase") { live.skipPhase() }
                } else {
                    control("forward.end.fill", "Skip") { live.moveThread(by: 1) }
                }
            }
            if let item = live.currentItem, let set = live.currentSet, item.isExerciseItem {
                HStack(spacing: 12) {
                    // A band exercise goes to a lighter band on its row, never to fewer kilograms.
                    if !item.usesBand(workoutKind: live.session?.kind), (set.effectiveWeight ?? 0) > 0 {
                        control("arrow.down.circle", "Lower weight") { afterClosing { actions.dropWeight(set.id, item.id) } }
                    }
                    control("arrow.triangle.swap", "Swap exercise") { afterClosing { actions.swap(item.id) } }
                }
            }
            partControls
            if live.phase == .resting {
                HStack(spacing: 12) {
                    control("gobackward.15", "−15 s") { live.addRest(-15) }
                    control("goforward.15", "+15 s") { live.addRest(15) }
                    control("forward.fill", "Skip rest") { live.skipRest() }
                }
            }
            // The tray's one primary, in the accent like the coach bar's.
            if live.isPaused {
                Button {
                    live.resume()
                } label: {
                    Label("Resume", systemImage: "play.fill")
                        .onAccentLabel()
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .primaryActionStyle()
            } else if live.currentSet != nil {
                Button {
                    live.primaryAction()
                } label: {
                    Label(live.primaryIsStart ? "Start Set" : "Set Done", systemImage: live.primaryIsStart ? "play.fill" : "checkmark")
                        .onAccentLabel()
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .primaryActionStyle()
            } else {
                Button(action: onFinish) {
                    Label("Finish Workout", systemImage: "flag.checkered")
                        .onAccentLabel()
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .primaryActionStyle()
            }
        }
    }

    /// A workout with parts: finish or skip the strength part (the cardio then waits for Start), skip
    /// the cardio before it began, or end it (the running phase keeps its time, the rest is skipped).
    @ViewBuilder
    private var partControls: some View {
        if live.content.hasParts, let part = live.currentPart {
            switch part {
            case .strength:
                control("flag.checkered", strengthStarted ? "Finish strength now" : "Skip strength") { live.skipOpenSets(of: .strength) }
            case .cardio:
                if live.content.awaitsCardio {
                    control("forward.end", "Skip cardio") { live.skipOpenSets(of: .cardio) }
                } else {
                    control("stop.fill", "End cardio") { confirmEndCardio = true }
                        .confirmationDialog("End cardio?", isPresented: $confirmEndCardio, titleVisibility: .visible) {
                            Button("End Cardio", role: .destructive) { live.endCardio() }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("The running phase is saved with the time it ran; the phases left are skipped.")
                        }
                }
            }
        }
    }

    /// A strength set is done already ("Finish strength now" rather than "Skip strength").
    private var strengthStarted: Bool {
        let content = live.content
        return content.blocks.indices.contains { b in
            content.part(ofBlock: b) == .strength && content.blocks[b].items.contains { $0.completedSets > 0 }
        }
    }

    /// Closes the panel first – the next sheet opens from the live screen. On the Mac the panel is a
    /// column next to live mode and stays.
    private func afterClosing(_ action: @escaping @MainActor () -> Void) {
        #if os(macOS)
        action()
        #else
        live.showPanel = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            action()
        }
        #endif
    }

    private func control(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.title3)
                Text(title).font(.caption.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 38)
        }
        .buttonStyle(.georgeSecondary(.rounded))
    }

    private func statsSection(at date: Date) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            #if os(macOS)
            // The tray's header has the clock on the iPhone.
            timeStat
            #endif
            stat("Sets", "\(live.content.completedSets) of \(live.content.totalSets)", "checklist")
            let volume = live.content.workingVolumeKg(workoutKind: live.session?.kind)
            if volume > 0 { stat("Volume", RowFormat.volume(volume, unit: live.unit), "scalemass") }
            if let reading = live.liveHeartRate(at: date) { stat("Heart rate", "\(reading.whole) bpm", "heart.fill") }
            if live.watchIsRecording, let kcal = live.watchEnergy, kcal >= 1 { stat("Active energy", "\(Int(kcal.rounded())) kcal", "bolt.heart.fill") }
        }
    }

    /// The body figure, each muscle glowing more the more of its planned sets are done (outside the
    /// timeline: it changes with a set, not with the clock).
    @ViewBuilder
    private var musclesTile: some View {
        if live.content.totalSets > 0 && MotivationStyle(rawValue: motivationRaw) != .off {
            VStack(alignment: .leading, spacing: 8) {
                Label("Muscles so far", systemImage: "figure.strengthtraining.traditional")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
                MiniBodyFill(pulse: live.completionPulse)
                    .frame(height: 120)
                    .frame(maxWidth: .infinity)
            }
            .padding(12)
            .surface(Radius.small + 2)
        }
    }

    private func stat(_ title: String, _ value: String, _ symbol: String) -> some View {
        statTile(title, symbol) { Text(value) }
    }

    #if os(macOS)
    private var timeStat: some View {
        statTile("Time", "clock") { workoutClock }
    }
    #endif

    /// The workout clock counts by itself (stopped while paused), on its own second.
    private var workoutClock: Text {
        let start = live.clockStart()
        return Text(timerInterval: start...start.addingTimeInterval(2 * 24 * 3600),
                    pauseTime: live.isPaused ? start.addingTimeInterval(live.elapsed()) : nil,
                    countsDown: false, showsHours: true)
    }

    private func statTile<Value: View>(_ title: String, _ symbol: String, @ViewBuilder value: () -> Value) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(Ink.secondary)
            value().font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .surface(Radius.small + 2)
    }
}

/// Where Pace & Controls (`LivePanelSheet`) opens: a sheet on iPhone/iPad, an inspector column next to
/// live mode on the Mac – no sheet over the workout window there.
struct LivePanelPresentation: ViewModifier {
    let onFinish: () -> Void
    @Environment(LiveWorkoutController.self) private var live
    #if !os(macOS)
    /// Opens at half height every time (back to it once closed); pulled up, it shows everything.
    @State private var detent: PresentationDetent = .medium
    #endif

    func body(content: Content) -> some View {
        let shown = Binding(get: { live.showPanel }, set: { live.showPanel = $0 })
        #if os(macOS)
        content
            .inspector(isPresented: shown) {
                LivePanelSheet(onFinish: onFinish)
                    .inspectorColumnWidth(min: 300, ideal: 340, max: 440)
            }
        #else
        content
            .sheet(isPresented: shown, onDismiss: { detent = .medium }) {
                LivePanelSheet(onFinish: onFinish)
                    .presentationDetents([.medium, .large], selection: $detent)
                    .presentationDragIndicator(.visible)
                    // Opaque: the page's tiles and the coach bar don't show through behind the controls.
                    .presentationBackground(Ground.page)
            }
        #endif
    }
}

/// Now, up next, after that.
struct UpcomingList: View {
    @Environment(LiveWorkoutController.self) private var live

    var body: some View {
        let rows = upcoming
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 12) {
                    Text(index == 0 ? "NOW" : (index == 1 ? "NEXT" : "THEN"))
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(index == 0 ? Ink.primary : Ink.secondary)
                        .frame(width: 40, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.item.displayName)
                            .font(index == 0 ? .headline : .subheadline.weight(.semibold))
                            .lineLimit(2)
                        Text(LiveLines.setLine(item: row.item, set: row.set, ref: live.content.locate(setID: row.set.id), live: live))
                            .font(.caption)
                            .foregroundStyle(Ink.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                // The NOW row a shade stronger, not the accent: that's the panel's Start.
                .background(index == 0 ? Color.secondary.opacity(0.14) : Color.secondary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private var upcoming: [(item: WorkoutItem, set: WorkoutSet)] {
        var result: [(item: WorkoutItem, set: WorkoutSet)] = []
        var ref = live.currentRef
        while let current = ref, result.count < 3 {
            if let item = live.content.item(at: current), let set = live.content.set(at: current), !set.isClosed {
                result.append((item, set))
            }
            let next = live.content.nextPendingSet(after: current)
            if next == current || next == live.currentRef { break }
            ref = next
        }
        return result
    }
}

/// Pace: how far behind or ahead, this break against the plan, when you'll finish, and tips.
struct PaceSection: View {
    let snapshot: LiveWorkoutController.PaceSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Pace", systemImage: "gauge.with.dots.needle.67percent")
                .font(.headline)
            HStack(alignment: .firstTextBaseline) {
                Text(WorkoutPace.deltaText(snapshot.totalDelta).capitalizedFirst)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(color(snapshot.totalDelta))
                Spacer()
            }
            VStack(spacing: 8) {
                row("This break", breakText)
                if let average = snapshot.averageDelta {
                    row("Average break", "\(WorkoutPace.signed(average)) vs. plan")
                }
                row("Finish at this pace", "\(Format.minutes(snapshot.projectedDuration)) (planned \(Format.minutes(snapshot.plannedDuration)))")
            }
            if snapshot.gaps.count >= 2 {
                GapChart(gaps: Array(snapshot.gaps.suffix(12)))
                    .frame(height: 120)
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(snapshot.tips, id: \.self) { tip in
                    Label(tip, systemImage: "lightbulb")
                        .font(.callout)
                }
            }
        }
        .padding()
        .surface(Radius.tile)
    }

    private var breakText: String {
        let planned = Format.clock(Int(snapshot.plannedRest))
        if let waiting = snapshot.waitingDelta {
            return "planned \(planned) · now \(WorkoutPace.signed(waiting))"
        }
        if let last = snapshot.lastGap {
            return "planned \(Format.clock(Int(last.planned))) · took \(Format.clock(Int(last.actual))) (\(WorkoutPace.signed(last.delta)))"
        }
        return "planned \(planned)"
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundStyle(Ink.secondary)
            Spacer(minLength: 8)
            Text(value).multilineTextAlignment(.trailing).monospacedDigit()
        }
        .font(.subheadline)
    }

    /// The ink on time, amber a little behind, red well behind – never the accent: that's the action's.
    private func color(_ delta: Double) -> Color {
        if delta > 60 { return Tone.badText }
        if delta > 10 { return Tone.cautionText }
        return Ink.primary
    }
}

/// Each break: planned (grey) against actual (coloured by how late).
struct GapChart: View {
    let gaps: [RestGap]

    private struct Row: Identifiable {
        let id: Int
        let planned: Double
        let actual: Double
    }

    var body: some View {
        let rows = gaps.enumerated().map { Row(id: $0.offset + 1, planned: $0.element.planned, actual: $0.element.actual) }
        Chart(rows) { row in
            BarMark(x: .value("Break", "\(row.id)"), y: .value("Seconds", row.actual))
                .foregroundStyle(row.actual - row.planned > 60 ? Color.red : (row.actual - row.planned > 10 ? Tone.warning : Color.green))
                .cornerRadius(3)
            RectangleMark(x: .value("Break", "\(row.id)"), y: .value("Planned", row.planned), width: .ratio(0.9), height: 3)
                .foregroundStyle(Color.primary.opacity(0.7))
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.2))
                AxisValueLabel {
                    if let seconds = value.as(Double.self) { Text(Format.clock(Int(seconds))) }
                }
            }
        }
        .accessibilityLabel("Breaks against the planned rest")
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - Plan thread

/// Shown while you look at another exercise than the one that's due: swiping only looks.
struct ViewingPill: View {
    @Environment(LiveWorkoutController.self) private var live

    var body: some View {
        Button {
            live.returnToCurrent()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "eye")
                    .foregroundStyle(Ink.secondary)
                // One line: the coach bar right below names what's due.
                Text("Just looking")
                    .font(.caption.weight(.bold))
                Spacer(minLength: 4)
                Label("Back", systemImage: "arrow.uturn.backward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            // One caption line: still a 44-pt target, as tall as the Undo pill.
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .floatingGlass(cornerRadius: 20)
        .accessibilityHint("Shows the exercise that's due now")
    }
}

/// A set was done outside the planned order: it counts – stay on the plan, or continue from here?
struct OffPlanCard: View {
    let notice: LiveWorkoutController.OffPlanNotice
    /// Undo for the tick that went off plan: the card covers the Undo pill, so it carries the Undo.
    var onUndo: (() -> Void)? = nil
    /// The tick's words ("Rows · set 1 of 3 done") for VoiceOver's "Undo …".
    var undoText: String = ""
    @Environment(LiveWorkoutController.self) private var live

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Ink.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Off plan: \(notice.itemName)")
                        .font(.subheadline.weight(.bold))
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let onUndo {
                    LiveUndoButton(text: undoText, action: onUndo)
                        .padding(.top, -10)
                }
            }
            HStack(spacing: 8) {
                if notice.plannedName != nil {
                    Button {
                        live.stayOnPlan()
                    } label: {
                        Text("Stay on plan")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.georgeSecondary(.rounded))
                }
                // Short label (the exercise is named in the title above). Both choices are neutral:
                // the coach bar's Start below stays the one accent.
                Button {
                    live.continueOffPlan()
                } label: {
                    Text("Continue here")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.georgeSecondary(.rounded))
                .accessibilityLabel("Continue with \(notice.itemName)")
            }
        }
        .padding(14)
        .floatingGlass(cornerRadius: 24)
    }

    /// Only the count: the coach bar right below names what's next on plan.
    private var detail: String { "\(notice.setText) counted." }
}

/// Where an exercise sits in the plan: done, due now, still open from earlier, or later.
struct PlanPositionChip: View {
    let position: LiveWorkoutController.PlanPosition

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(tint.opacity(0.12), in: Capsule())
    }

    private var text: String {
        switch position {
        case .done: return "Done"
        case .now: return "Due now"
        case .skipped: return "Still open – skipped earlier"
        case .later: return "Later in the plan"
        }
    }

    private var symbol: String {
        switch position {
        case .done: return "checkmark.circle.fill"
        // Not the play glyph: that's the Start button's.
        case .now: return "smallcircle.filled.circle"
        case .skipped: return "arrow.uturn.backward.circle"
        case .later: return "clock"
        }
    }

    private var tint: Color {
        switch position {
        // "Done" is the accent, like a done set – no green of its own.
        case .done: return .accentColor
        case .now: return Ink.primary
        // Still open: amber like every "attention", never orange (the action's).
        case .skipped: return Tone.cautionText
        case .later: return Ink.secondary
        }
    }
}

/// The set lines the coach bar and the up-next list share.
@MainActor
enum LiveLines {
    /// "Set 2 of 4 · 8 × 60 kg" (the final set "Set 4 of 4" – not the spoken "last set", which reads
    /// like "last time" next to the card's "Last 8 × 60 kg"); in a superset, circuit or interval
    /// "Round 2 of 4 · 10 × 20 kg"; a cardio phase "Round 2 of 4 · 4:00 · Z4 · RPE 7–8" (its guide and load).
    static func setLine(item: WorkoutItem, set: WorkoutSet, ref: WorkoutContent.SetRef?, live: LiveWorkoutController) -> String {
        let round = ref.flatMap { live.content.roundPosition(of: $0) }.flatMap { CoachScript.roundText($0.round, of: $0.count) }
        if item.phase != nil {
            let seconds = set.targetSeconds ?? set.seconds ?? 0
            return [round, seconds > 0 ? Format.clock(seconds) : nil, live.phaseDetail(setID: set.id)]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
        // Counted as the card's eyebrow counts them ("NOW · SET 4 OF 4", "NOW · DROP SET"), so the bar
        // and the card never give one set two numbers.
        let working = item.sets.filter { $0.kind != .warmup && $0.kind != .drop }
        let visual: String = set.kind == .warmup ? "Warm-up set" : set.kind == .drop ? "Drop set"
            : (working.firstIndex { $0.id == set.id }.map { working.count > 1 ? "Set \($0 + 1) of \(working.count)" : "" } ?? "")
        let position = round ?? visual
        return [position, set.label(mode: item.mode, unit: live.unit)].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The due set's eyebrow (`GlanceCopy`): "NOW · SET 2 OF 4" counting working sets, "NOW · WARM-UP",
    /// "NOW · DROP SET"; in a superset, circuit or interval its round ("NOW · ROUND 2 OF 4").
    static func nowEyebrow(item: WorkoutItem, set: WorkoutSet, round: (round: Int, count: Int)? = nil) -> String {
        if set.kind == .warmup { return GlanceCopy.nowWarmUp }
        if set.kind == .drop { return GlanceCopy.nowDropSet }
        if let round, let text = CoachScript.roundText(round.round, of: round.count) { return "NOW · \(text.uppercased())" }
        let working = item.sets.filter { $0.kind != .warmup && $0.kind != .drop }
        guard let index = working.firstIndex(where: { $0.id == set.id }) else { return GlanceCopy.now(set: 1, of: 1) }
        return GlanceCopy.now(set: index + 1, of: working.count)
    }

    /// The letter of a superset or circuit ("A"): grouped blocks in order, A, B, C …
    static func groupLetter(blockID: UUID, in content: WorkoutContent) -> String {
        let grouped = content.blocks.filter { $0.style.isGrouped && $0.items.count > 1 }
        let index = grouped.firstIndex { $0.id == blockID } ?? 0
        return String(Character(UnicodeScalar(65 + (index % 26)) ?? "A"))
    }

    /// "A2" for the second exercise of superset A; nil outside a superset or circuit.
    static func slotLetter(of ref: WorkoutContent.SetRef, in content: WorkoutContent) -> String? {
        guard content.blocks.indices.contains(ref.blockIndex) else { return nil }
        let block = content.blocks[ref.blockIndex]
        guard block.style.isGrouped && block.items.count > 1 else { return nil }
        return "\(groupLetter(blockID: block.id, in: content))\(ref.itemIndex + 1)"
    }
}

/// "A1" on the primary colour: an exercise's place in a superset or circuit.
struct GroupLetterCapsule: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(Tone.selectedLabel)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Tone.selected, in: Capsule())
    }
}
