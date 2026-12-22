import Foundation

// MARK: - Optimistic updates

// What the watch changes in its copy of the live workout right after a tap, mirroring what the
// phone will do; the phone's next live state is taken as the truth. Pure, so the rules are tested.
extension WatchLiveState {
    public struct SetPosition: Equatable, Sendable {
        public let exerciseIndex: Int
        public let setIndex: Int

        public init(exerciseIndex: Int, setIndex: Int) {
            self.exerciseIndex = exerciseIndex
            self.setIndex = setIndex
        }
    }

    public func position(of setID: UUID) -> SetPosition? {
        for (exerciseIndex, exercise) in exercises.enumerated() {
            if let setIndex = exercise.sets.firstIndex(where: { $0.id == setID }) {
                return SetPosition(exerciseIndex: exerciseIndex, setIndex: setIndex)
            }
        }
        return nil
    }

    /// The first set that is still open (not done, skipped or stopped).
    public func firstOpenSet() -> SetPosition? {
        for (exerciseIndex, exercise) in exercises.enumerated() {
            if let setIndex = exercise.sets.firstIndex(where: { !$0.isClosed }) {
                return SetPosition(exerciseIndex: exerciseIndex, setIndex: setIndex)
            }
        }
        return nil
    }

    public var currentExercise: WatchExercise? {
        guard let id = currentSetID, let location = position(of: id) else { return nil }
        return exercises[location.exerciseIndex]
    }

    public var currentSet: WatchSet? {
        guard let id = currentSetID, let location = position(of: id) else { return nil }
        return exercises[location.exerciseIndex].sets[location.setIndex]
    }

    /// Seconds of rest left at `date`, or nil when not resting.
    public func restRemaining(at date: Date) -> TimeInterval? {
        guard let restEndsAt, restEndsAt > date else { return nil }
        return restEndsAt.timeIntervalSince(date)
    }

    /// When a running timed set (hold) ends; nil when none runs or the workout is paused.
    public var holdEndsAt: Date? {
        guard !isPaused, restEndsAt == nil, let setStartedAt, let timedSetSeconds, timedSetSeconds > 0 else { return nil }
        return setStartedAt.addingTimeInterval(TimeInterval(timedSetSeconds))
    }

    /// Seconds left of a running hold (0 once over, until the phone logs it), or nil.
    public func holdRemaining(at date: Date) -> TimeInterval? {
        guard let holdEndsAt else { return nil }
        return max(0, holdEndsAt.timeIntervalSince(date))
    }

    /// The set that's due: the phone's current one, else the first open set (older phones).
    public var due: (exercise: WatchExercise, set: WatchSet, number: Int, of: Int)? {
        if let current, !current.set.isClosed { return current }
        guard let location = firstOpenSet() else { return nil }
        let exercise = exercises[location.exerciseIndex]
        return (exercise, exercise.sets[location.setIndex], location.setIndex + 1, exercise.sets.count)
    }

    public var hasOpenSet: Bool { firstOpenSet() != nil }

    /// The energy check-in is offered until the first set starts or is done.
    public var showsEnergyCheckIn: Bool { asksEnergy == true && completedSets == 0 && setStartedAt == nil }

    /// The coach's question while part of it is still unanswered.
    public var openQuestion: WatchQuestion? {
        guard let question, question.asksFatigue || question.asksReps else { return nil }
        return question
    }

    /// A question or check-in card is showing.
    public var hasPrompt: Bool { showsEnergyCheckIn || openQuestion != nil }

    /// The main button is Start (rather than Done) while the current set waits and the Start button
    /// is on. A hold always starts first, as on the phone.
    public var primaryIsStart: Bool {
        guard setStartedAt == nil, let set = currentSet, !set.isDone else { return false }
        return usesStartButton != false || set.isTimed == true
    }

    /// Logs a set with what was really done and moves on if it was current. Returns false when it
    /// was already done (the values are still updated, as on the phone).
    @discardableResult
    public mutating func logSet(_ id: UUID, reps: Int?, weightKg: Double?, now: Date = Date()) -> Bool {
        guard let location = position(of: id) else { return false }
        if let reps { exercises[location.exerciseIndex].sets[location.setIndex].reps = reps }
        if let weightKg { exercises[location.exerciseIndex].sets[location.setIndex].weightKg = weightKg }
        guard !exercises[location.exerciseIndex].sets[location.setIndex].isDone else { return false }
        exercises[location.exerciseIndex].sets[location.setIndex].isDone = true
        // A skipped phase logged anyway is done, as on the phone.
        exercises[location.exerciseIndex].sets[location.setIndex].outcome = nil
        completedSets += 1
        if currentSetID == id {
            currentSetID = nextOpenSetID(after: location)
            setStartedAt = nil
            lastSetEndedAt = now
        }
        return true
    }

    /// `logSet`, and when it was the current set, the rest the phone said follows it
    /// (`restAfterCurrent`) starts on the wrist at once instead of a round trip later. As on the
    /// phone, a rest that would be over within a second doesn't start.
    @discardableResult
    public mutating func logSetAndRest(_ id: UUID, reps: Int?, weightKg: Double?, now: Date) -> Bool {
        let wasCurrent = currentSetID == id
        guard logSet(id, reps: reps, weightKg: weightKg, now: now) else { return false }
        guard wasCurrent else { return true }
        // It was for the set just logged; the phone's next state brings the new one's.
        let rest = restAfterCurrent
        restAfterCurrent = nil
        if let rest, TimeInterval(rest) > 1 {
            startRest(rest, now: now)
        }
        return true
    }

    /// "Do this now": an open set becomes the current one. Returns false when nothing changed.
    public mutating func makeCurrent(_ id: UUID) -> Bool {
        guard let location = position(of: id), !exercises[location.exerciseIndex].sets[location.setIndex].isDone,
              currentSetID != id else { return false }
        currentSetID = id
        setStartedAt = nil
        // The phone sends the new set's target with its next state.
        timedSetSeconds = nil
        return true
    }

    /// Flips a set. Returns the new `isDone`, or nil when the set is unknown.
    @discardableResult
    public mutating func toggleSet(_ id: UUID) -> Bool? {
        guard let location = position(of: id) else { return nil }
        exercises[location.exerciseIndex].sets[location.setIndex].isDone.toggle()
        exercises[location.exerciseIndex].sets[location.setIndex].outcome = nil
        let isDone = exercises[location.exerciseIndex].sets[location.setIndex].isDone
        completedSets = max(0, completedSets + (isDone ? 1 : -1))
        if isDone, currentSetID == id {
            currentSetID = nextOpenSetID(after: location)
        }
        return isDone
    }

    /// Completes the current set (or the first open one) and moves on. Returns false when nothing was open.
    @discardableResult
    public mutating func completeCurrentSet() -> Bool {
        var candidate: SetPosition? = nil
        if let id = currentSetID, let location = position(of: id),
           !exercises[location.exerciseIndex].sets[location.setIndex].isDone {
            candidate = location
        } else {
            candidate = firstOpenSet()
        }
        guard let target = candidate else { return false }
        exercises[target.exerciseIndex].sets[target.setIndex].isDone = true
        completedSets += 1
        currentSetID = nextOpenSetID(after: target)
        setStartedAt = nil
        lastSetEndedAt = Date()
        return true
    }

    /// "I'm starting the set now" (optimistic; the phone's next state has the real numbers).
    public mutating func startSet(now: Date) {
        guard setStartedAt == nil, firstOpenSet() != nil else { return }
        restEndsAt = nil
        restTotalSeconds = nil
        setStartedAt = now
    }

    /// The next open set after `location` in program order, wrapping around. The phone may pick a
    /// different one (supersets); its next live state corrects it.
    public func nextOpenSetID(after location: SetPosition) -> UUID? {
        let ordered = exercises.flatMap(\.sets)
        let flatIndex = exercises.prefix(location.exerciseIndex).reduce(0) { $0 + $1.sets.count } + location.setIndex
        let later = ordered.dropFirst(flatIndex + 1).first(where: { !$0.isClosed })
        return (later ?? ordered.first(where: { !$0.isClosed }))?.id
    }

    /// "Skip phase" (optimistic; the phone's next state has the real one): a running phase stops and
    /// the next one of the schedule starts now; one that hadn't started is skipped. False when the
    /// set is unknown or already closed.
    public mutating func skipPhase(_ id: UUID, now: Date) -> Bool {
        guard let location = position(of: id), !exercises[location.exerciseIndex].sets[location.setIndex].isClosed else { return false }
        // Running by the schedule's clock too: the phone may be asleep and not have moved on to it yet.
        let running = phaseSchedule?.current(at: now)?.setID == id || (currentSetID == id && setStartedAt != nil)
        exercises[location.exerciseIndex].sets[location.setIndex].outcome = running ? "stopped" : "skipped"
        guard running || currentSetID == id else { return true }
        let rest = phaseSchedule.map { schedule in Array(schedule.phases.drop { $0.setID != id }.dropFirst()) } ?? []
        guard running, let next = rest.first else {
            currentSetID = nextOpenSetID(after: location)
            setStartedAt = nil
            phaseSchedule = nil
            return true
        }
        // The rest of the run moves up to start now.
        var start = now
        let moved = rest.map { phase -> WatchPhase in
            var copy = phase
            let seconds = phase.seconds
            copy.startsAt = start
            copy.endsAt = start.addingTimeInterval(seconds)
            start = copy.endsAt
            return copy
        }
        phaseSchedule = WatchPhaseSchedule(phases: moved)
        currentSetID = next.setID
        setStartedAt = now
        timedSetSeconds = Int(next.seconds.rounded())
        return true
    }

    public mutating func markPaused(at date: Date) {
        guard !isPaused else { return }
        accumulatedSeconds = elapsed(at: date)
        resumedAt = nil
        isPaused = true
    }

    public mutating func markResumed(at date: Date) {
        guard isPaused else { return }
        isPaused = false
        resumedAt = date
    }

    public mutating func startRest(_ seconds: Int, now: Date) {
        guard seconds > 0 else { return }
        restEndsAt = now.addingTimeInterval(TimeInterval(seconds))
        restTotalSeconds = seconds
    }

    public mutating func addRest(_ seconds: Int, now: Date) {
        guard let endsAt = restEndsAt, endsAt > now else {
            startRest(seconds, now: now)
            return
        }
        restEndsAt = endsAt.addingTimeInterval(TimeInterval(seconds))
        restTotalSeconds = (restTotalSeconds ?? Int(endsAt.timeIntervalSince(now).rounded(.up))) + seconds
    }

    public mutating func skipRest() {
        restEndsAt = nil
        restTotalSeconds = nil
    }
}
