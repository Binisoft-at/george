import Foundation
import Observation
import BinisoftKit
import GeorgeCore

/// George AI during a workout (iPhone, iPad and the Mac's workout window – never the watch): one
/// conversation per workout on the `.live` route – low effort, no retries, 12 seconds at most. The
/// answer is ONE line in live mode's notice slot (and spoken when the voice coach is on); a
/// `propose_set_change` becomes a one-tap chip, never applied on its own. An answer that doesn't
/// come within 12 seconds shows nothing.
///
/// Automatic cues are off unless turned on (Settings → George AI → Live coaching), at most
/// `GeorgeAI.maxAutomaticCues` per workout.
@MainActor
@Observable
final class LiveCoachAI {
    /// What the notice slot shows.
    struct Line: Identifiable, Equatable {
        let id = UUID()
        var text: String
        /// An answer to the person's question (else an automatic cue).
        var asked: Bool
        /// The chip: a set change George proposes (`GeorgeAI.Proposal` with a `.setChange` payload).
        var change: GeorgeAI.Proposal?
    }

    /// The quick questions on the Ask George sheet.
    static let quickQuestions = ["Go heavier?", "Swap this exercise", "How long should I rest?"]

    private(set) var line: Line?
    /// A question or cue is on its way.
    private(set) var isAsking = false
    /// Automatic cues given in this workout.
    private(set) var cuesThisWorkout = 0

    @ObservationIgnored private weak var model: GeorgeAIModel?
    @ObservationIgnored private weak var live: LiveWorkoutController?
    @ObservationIgnored private var conversation: AIConversation?
    @ObservationIgnored private var chat = GeorgeAI.Chat(route: .live)
    @ObservationIgnored private var sessionID: UUID?
    /// State lines since the last message ("Bench Press set 2/3: 60 kg × 8 …").
    @ObservationIgnored private var stateLines: [String] = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var heartTask: Task<Void, Never>?
    /// The set change the last answer proposed (the sink puts it here, the answer shows it).
    @ObservationIgnored private var proposedChange: GeorgeAI.Proposal?

    init() {}

    /// Called once by `GeorgeAIModel`.
    func attach(model: GeorgeAIModel) {
        self.model = model
    }

    /// Live mode tells the coach about its sets (`LiveWorkoutView` calls it when it appears).
    func attach(to live: LiveWorkoutController) {
        self.live = live
        live.aiCoach = self
    }

    /// AI is set up (key, consent, model) – the Ask George button shows.
    var isAvailable: Bool { model?.isReady == true }

    /// The model's service, for the setup view on the Ask sheet.
    var service: AIService? { model?.service }

    var isDemo: Bool { model?.isDemo == true }

    // MARK: From live mode

    /// After each ticked set: its state line for the next message, and an automatic cue when one is
    /// turned on and due.
    func setLogged(at ref: WorkoutContent.SetRef, in live: LiveWorkoutController) {
        guard let model, let session = live.session else { return }
        self.live = live
        beginWorkoutIfNeeded(session.id)
        guard let state = Self.state(at: ref, in: live) else { return }
        let sharing = model.sharing
        stateLines.append(GeorgeAI.liveLine(state, sharing: sharing))
        if stateLines.count > 6 { stateLines.removeFirst(stateLines.count - 6) }
        // A new set: an old automatic line goes.
        if let line, !line.asked, line.change == nil { hide() }
        guard model.isReady, !model.isDemo else { return }
        let enabled = model.liveCueTriggers
        if let trigger = GeorgeAI.automaticCue(for: state, enabled: enabled, cuesSoFar: cuesThisWorkout, sharing: sharing) {
            cue(trigger)
        }
        watchRecovery(after: state, enabled: enabled, in: live)
    }

    /// "Share Apple Health values" turned off: the conversation that may hold heart rates goes, and the
    /// next question starts over with a fresh brief (without them).
    func healthSharingStopped() {
        task?.cancel()
        task = nil
        isAsking = false
        heartTask?.cancel()
        heartTask = nil
        if let conversation { Task { await conversation.cancel() } }
        conversation = nil
        chat = GeorgeAI.Chat(route: .live)
        stateLines = []
        proposedChange = nil
    }

    /// The workout ended (finished, discarded, ended elsewhere): its conversation goes.
    func workoutEnded() {
        task?.cancel()
        hideTask?.cancel()
        heartTask?.cancel()
        if let conversation { Task { await conversation.cancel() } }
        conversation = nil
        chat = GeorgeAI.Chat(route: .live)
        sessionID = nil
        stateLines = []
        proposedChange = nil
        cuesThisWorkout = 0
        isAsking = false
        line = nil
    }

    // MARK: Asking

    /// "Ask George": the person's question (one of the quick ones or their own words).
    func ask(_ question: String) {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isAsking else { return }
        if let session = live?.session { beginWorkoutIfNeeded(session.id) }
        if isDemo {
            show(Line(text: GeorgeAI.demoAnswer(for: .live), asked: true, change: nil))
            return
        }
        send(text, asked: true)
    }

    func hide() {
        hideTask?.cancel()
        line = nil
    }

    /// Applies the chip's set change through live mode's own set editing; returns its Undo.
    func applyChange() -> (() -> Void)? {
        guard let live, let proposal = line?.change, case .setChange(let change) = proposal.payload,
              let item = Self.target(of: change, in: live.content, current: live.currentItem) else { return nil }
        let before = item
        var content = live.content
        content.updateItem(id: item.id) { $0 = change.applied(to: $0) }
        live.replaceContent(content)
        _ = chat.decide(proposal.id, .appliedSetChange)
        Haptics.success()
        hide()
        return { [weak self, weak live] in
            guard let live else { return }
            var restored = live.content
            restored.updateItem(id: before.id) { current in
                // Sets done since keep what was logged; the others go back to how they were.
                for index in current.sets.indices where index < before.sets.count && !current.sets[index].isClosed {
                    current.sets[index] = before.sets[index]
                }
                current.restSeconds = before.restSeconds
            }
            live.replaceContent(restored)
            _ = self?.chat.decide(proposal.id, .undone)
        }
    }

    /// The chip's "Not now".
    func discardChange() {
        guard let proposal = line?.change else { return }
        _ = chat.decide(proposal.id, .discarded)
        hide()
    }

    // MARK: Sending

    private func cue(_ trigger: GeorgeAI.CueTrigger) {
        guard !isAsking else { return }
        cuesThisWorkout += 1
        send(GeorgeAI.note("Automatic cue (\(trigger.rawValue)): one short line for the person, or nothing new to say."), asked: false)
    }

    private func beginWorkoutIfNeeded(_ id: UUID) {
        guard sessionID != id else { return }
        workoutEnded()
        sessionID = id
    }

    private func send(_ text: String, asked: Bool) {
        guard let model, model.isReady, let live, let conversation = prepare(model) else { return }
        isAsking = true
        let lines = stateLines
        stateLines = []
        let first = chat.contextSentAt == nil
        let intensity = live.intensity
        let route = GeorgeAI.Route.live
        let settings = model.settings(for: route)
        let sessionID = self.sessionID
        task = Task { [weak self] in
            guard let self else { return }
            var context: [String]
            let setsNote = lines.isEmpty ? [] : [GeorgeAI.note("Sets so far:\n" + lines.joined(separator: "\n"))]
            if first {
                let known = model.energyToday()
                let energy: GeorgeAI.EnergyToday = (known == .unknown || known == .lowExpected) ? .live(intensity) : known
                let brief = await model.brief(for: route, lastMessage: asked ? text : nil, energy: energy)
                context = [GeorgeAI.context(brief, now: AIPromptContext.now(), sharing: model.sharing)] + setsNote
                self.chat.contextSentAt = Date()
            } else {
                context = GeorgeAI.laterContext(now: AIPromptContext.now(), notes: self.chat.pendingNotes) + setsNote
                self.chat.pendingNotes = []
            }
            if let settings { await conversation.update(from: settings) }
            // 12 seconds, then nothing: the conversation is stopped and no line shows.
            let timedOut = LiveDeadlineFlag()
            let deadline = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(GeorgeAI.liveDeadline * 1_000_000_000))
                guard !Task.isCancelled else { return }
                timedOut.fired = true
                await conversation.cancel()
            }
            var answer = ""
            var completed = false
            for await event in conversation.send(text, context: context) {
                switch event {
                case .messageAdded(let message):
                    self.chat.messages.append(message)
                    if message.role == .assistant {
                        let words = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !words.isEmpty { answer = words }
                    }
                case .finished(let result):
                    completed = result.ending == .completed
                    if case .failed(let error) = result.ending { model.service.handle(error) }
                default:
                    break
                }
            }
            deadline.cancel()
            self.isAsking = false
            self.task = nil
            guard completed, !timedOut.fired, self.sessionID == sessionID, !Task.isCancelled else {
                self.proposedChange = nil
                return
            }
            let change = self.proposedChange
            self.proposedChange = nil
            let shown = GeorgeAI.clampLiveReply(answer)
            guard !shown.isEmpty || change != nil else { return }
            self.show(Line(text: shown.isEmpty ? (change?.summary ?? "") : shown, asked: asked, change: change))
        }
    }

    private func show(_ newLine: Line) {
        line = newLine
        if !newLine.text.isEmpty {
            VoiceCoach.shared.say(newLine.text, cue: .setUp, context: live?.currentSet?.id)
        }
        hideTask?.cancel()
        let id = newLine.id
        let seconds: Double = newLine.change != nil ? 45 : (newLine.asked ? 25 : 15)
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self, self.line?.id == id else { return }
            self.line = nil
        }
    }

    private func prepare(_ model: GeorgeAIModel) -> AIConversation? {
        if let conversation { return conversation }
        let toolbox = GeorgeToolbox(model: model, route: .live, sink: CoachCardSink(
            nextID: { [weak self] in self?.chat.nextProposalID ?? GeorgeAI.nextProposalID(after: []) },
            addProposal: { [weak self] proposal in
                guard let self else { return }
                self.chat.addProposal(proposal)
                if case .setChange = proposal.payload { self.proposedChange = proposal }
            },
            addReview: { _ in }
        ))
        do {
            let made = try model.service.makeConversation(system: GeorgeAI.system, toolbox: toolbox.tools, history: chat.messages)
            conversation = made
            return made
        } catch {
            return nil
        }
    }

    /// Slow heart-rate recovery: the heart rate a minute into the rest against the set's end – only
    /// with "Share Apple Health values" and the cue turned on (watch heart rate is Apple Health data).
    private func watchRecovery(after state: GeorgeAI.LiveSetState, enabled: Set<GeorgeAI.CueTrigger>, in live: LiveWorkoutController) {
        heartTask?.cancel()
        guard let model, model.sharing.healthValues, enabled.contains(.slowHeartRateRecovery),
              let atEnd = live.heartRate, let rest = state.restSeconds, rest >= 45 else { return }
        let window = min(60, rest - 10)
        heartTask = Task { [weak self, weak live] in
            try? await Task.sleep(nanoseconds: UInt64(window) * 1_000_000_000)
            guard !Task.isCancelled, let self, let live, let after = live.heartRate, let model = self.model else { return }
            var measured = state
            measured.heartRate = GeorgeAI.HealthDerived(GeorgeAI.HeartRateRecovery(atSetEnd: Int(atEnd.rounded()),
                                                                                    afterRest: Int(after.rounded()), seconds: window))
            if GeorgeAI.automaticCue(for: measured, enabled: [.slowHeartRateRecovery], cuesSoFar: self.cuesThisWorkout,
                                     sharing: model.sharing) != nil {
                self.stateLines.append(GeorgeAI.liveLine(measured, sharing: model.sharing))
                self.cue(.slowHeartRateRecovery)
            }
        }
    }

    // MARK: The set as George AI sees it

    /// The ticked set at `ref`, with what was planned for it and the rest that follows.
    static func state(at ref: WorkoutContent.SetRef, in live: LiveWorkoutController) -> GeorgeAI.LiveSetState? {
        guard let item = live.content.item(at: ref), let set = live.content.set(at: ref) else { return nil }
        return GeorgeAI.LiveSetState(
            exercise: item.displayName, setNumber: ref.setIndex + 1, setCount: item.sets.count,
            weightKg: set.weight, reps: set.reps, seconds: set.seconds, meters: set.meters, band: set.load,
            plannedReps: set.targetReps, plannedRIR: set.targetRIR, loggedRIR: set.rir,
            restSeconds: live.restEndsAt != nil ? live.restTotal : nil,
            isLastSetOfExercise: item.sets.allSatisfy(\.isClosed), skipped: set.outcome != nil && !set.isDone
        )
    }

    /// The exercise a set change is about: by its id, else its name – the one that's due first.
    static func target(of change: GeorgeAI.SetChange, in content: WorkoutContent, current: WorkoutItem?) -> WorkoutItem? {
        let candidates = content.allItems.filter { item in
            if let id = change.exerciseID, let own = item.exerciseID { return id == own }
            return item.name.caseInsensitiveCompare(change.exercise) == .orderedSame
                || item.displayName.caseInsensitiveCompare(change.exercise) == .orderedSame
        }
        if let current, candidates.contains(where: { $0.id == current.id }) { return current }
        return candidates.first { !$0.isComplete } ?? candidates.first
    }
}

/// Set when a live answer ran out of time (both tasks run on the main actor).
@MainActor
final class LiveDeadlineFlag {
    var fired = false
}
