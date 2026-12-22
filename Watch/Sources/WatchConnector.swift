import Foundation
import Observation
import WatchConnectivity
import GeorgeCore

/// The Sendable part of a WatchConnectivity dictionary: the message type and its JSON payload.
/// `[String: Any]` is not Sendable, so delegate callbacks reduce dictionaries to this before hopping
/// to the main actor, and outgoing sends rebuild the dictionary from it.
struct WirePacket: Sendable {
    let type: WatchWire.MessageType
    let data: Data

    init?(_ dictionary: [String: Any]) {
        guard let type = WatchWire.type(of: dictionary),
              let data = dictionary[WatchWire.payloadKey] as? Data else { return nil }
        self.type = type
        self.data = data
    }

    init?<Value: Encodable>(_ value: Value, as type: WatchWire.MessageType) {
        self.init(WatchWire.pack(value, as: type))
    }

    var dictionary: [String: Any] {
        [WatchWire.typeKey: type.rawValue, WatchWire.payloadKey: data]
    }

    func decode<Value: Decodable>(_ valueType: Value.Type) -> Value? {
        WatchWire.unpack(dictionary, as: valueType)
    }
}

/// How an outgoing packet travels to the phone.
enum DeliveryPolicy: Equatable {
    /// `sendMessage` when reachable, dropped otherwise (live metrics, snapshot requests).
    case bestEffort
    /// `sendMessage` when reachable, otherwise queued with `transferUserInfo`.
    case queued
    /// Like `.queued`, and a failed `sendMessage` falls back to `transferUserInfo`.
    /// Only for packets that are harmless if they arrive twice.
    case guaranteed
}

extension WatchCommand {
    var deliveryPolicy: DeliveryPolicy {
        switch self {
        case .requestSnapshot:
            return .bestEffort
        case .startTemplate, .startSession:
            // Never queued: starts go through `WatchConnector.requestStart`, which the user can cancel.
            return .bestEffort
        case .pause, .resume, .finish, .discard,
             .completeSet, .undoSet, .dropWeight, .makeCurrent, .answerFeedback, .recordEnergy, .skipSet:
            // Safe to deliver twice, so a failed sendMessage falls back to transferUserInfo: each names
            // its set or question (the phone logs, unticks, skips or drops a set only if it isn't already),
            // asks for a state the phone then already has (paused, running, ended), or replaces the
            // earlier answer (energy).
            return .guaranteed
        default:
            // Toggles, "done current set", Start, rest changes and thread moves act on whatever is
            // current when they arrive, so a repeat would do something new: never sent twice.
            return .queued
        }
    }

    /// Starts a new workout on the phone.
    var startsWorkout: Bool {
        switch self {
        case .startTemplate, .startSession: return true
        default: return false
        }
    }
}

/// A workout start the watch asked the phone for and is waiting on.
struct StartRequest: Equatable, Identifiable {
    enum Status: Equatable {
        /// The phone has it (or is reachable): waiting for its live workout.
        case starting
        /// The phone isn't reachable: queued for at most `WatchConnector.startLifetime`, cancellable.
        case waitingForPhone
    }

    let id: UUID
    let command: WatchCommand
    let title: String?
    let sentAt: Date
    var status: Status
    /// The watch already records it (started from an App Intent): a start that fails or is
    /// cancelled throws that recording away.
    var recordsHere = false
}

/// A set the watch's own Done just logged: the metrics page offers Undo and Edit for a few seconds.
struct LoggedSet: Equatable, Identifiable {
    let setID: UUID
    let exercise: String
    /// As logged: "8 × 60 kg".
    let label: String
    /// It was the plan's current set: Undo makes it due again, as on the phone.
    var wasCurrent = false
    /// The rest its Done started on the wrist (`logSetAndRest`): Undo takes it back.
    var restEndsAt: Date? = nil
    /// The live state just before the Done (after any resume) and right after it: while the watch
    /// still shows `stateAfter`, Undo puts `stateBefore` back whole – the set's start, the rest that
    /// ran, the rest that follows it.
    var stateBefore: WatchLiveState? = nil
    var stateAfter: WatchLiveState? = nil

    var id: UUID { setID }
}

/// Watch side of the iPhone link. The phone owns all data; the watch shows the last snapshot,
/// mirrors the live workout and sends commands back. Local commands are applied optimistically
/// and the phone's next live state is taken as the truth.
@MainActor
@Observable
final class WatchConnector: NSObject, WCSessionDelegate {
    static let shared = WatchConnector(defaults: .standard)

    /// Last snapshot from the phone (restored from disk on launch so the app shows data instantly).
    private(set) var snapshot: WatchSnapshot?
    /// The running workout, or nil when none is running.
    private(set) var live: WatchLiveState?
    private(set) var isReachable = false
    private(set) var isActivated = false
    /// A start the user asked for that hasn't turned into a live workout yet.
    private(set) var startRequest: StartRequest?
    /// Why the last start didn't happen (shown on the home screen until acknowledged).
    private(set) var startProblem: String?
    /// Finish summaries the user closed on the watch (session IDs, newest last).
    private var dismissedSummaryIDs: [UUID] = []
    /// The set the watch's own Done just logged (never one ticked on the phone): cleared after
    /// `loggedLifetime`, by the next tap, and when the workout ends.
    private(set) var lastLogged: LoggedSet?
    /// Mirrors `liveIsFromPhone` for the pages: false while the live workout is only the disk cache's.
    private(set) var isLiveConfirmed = false
    /// The watch's own summary of the workout it just finished, until the phone's comes.
    private(set) var localFinish: WatchFinishSummary?

    private let defaults: UserDefaults
    @ObservationIgnored private var didRequestActivation = false
    /// True once the current `live` value was confirmed by the phone in this run (not just the disk cache).
    @ObservationIgnored private var liveIsFromPhone = false
    @ObservationIgnored private var lastLoggedTask: Task<Void, Never>?
    @ObservationIgnored private var lastLiveMessageAt: Date?
    @ObservationIgnored private var lastPhoneDataAt: Date?
    /// Workouts that ended (on the phone or here), with when. Late live states for them are ignored.
    /// One the phone ended is reopened by a snapshot the phone made after that (it runs it again:
    /// continued back on this iPhone from another device); one finished here never is
    /// (`distantFuture`); one discarded here is, by a snapshot made after the tap (a late Discard the
    /// phone ignored).
    @ObservationIgnored private var closedSessionIDs: [UUID: Date] = [:]
    @ObservationIgnored private var outbox: [(packet: WirePacket, policy: DeliveryPolicy)] = []
    @ObservationIgnored private var lastSnapshotRequestAt: Date?
    @ObservationIgnored private var alarmTask: Task<Void, Never>?
    @ObservationIgnored private var scheduledAlarm: CountdownAlarm?
    /// Last command tapped on the watch: progress right after it is ours, not news from the phone.
    @ObservationIgnored private var lastLocalActionAt: Date?
    @ObservationIgnored private var holdEndedAt: Date?
    @ObservationIgnored private var lastRemoteHapticAt: Date?
    @ObservationIgnored private var startPacket: WirePacket?
    @ObservationIgnored private var startTransfer: WCSessionUserInfoTransfer?
    @ObservationIgnored private var startDeadlineTask: Task<Void, Never>?
    /// The workouts the Action button and Siri offer (ids and names), to tell the system when they change.
    @ObservationIgnored private var suggestedWorkoutKeys: [String] = []

    nonisolated private static let cacheKey = "george.watch.snapshot"
    private static let dismissedSummariesKey = "george.watch.dismissedSummaries"
    /// The phone drops starts older than this; the watch gives up waiting then too.
    nonisolated static let startLifetime: TimeInterval = 120
    /// How long to wait for the live workout once the phone has the start.
    private static let startReplyWait: TimeInterval = 30
    /// A finish summary is offered this long after the workout was saved.
    private static let summaryLifetime: TimeInterval = 30 * 60
    /// How long Undo stays on offer after the watch logged a set.
    private static let loggedLifetime: TimeInterval = 6

    private init(defaults: UserDefaults) {
        self.defaults = defaults
        super.init()
        restoreCachedSnapshot()
        dismissedSummaryIDs = (defaults.stringArray(forKey: Self.dismissedSummariesKey) ?? []).compactMap(UUID.init(uuidString:))
        suggestedWorkoutKeys = Self.suggestionKeys(for: snapshot)
    }

    // MARK: Lifecycle

    func activate() {
        guard !didRequestActivation, WCSession.isSupported() else { return }
        didRequestActivation = true
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    /// A demo screen (the "Watch screens" workflow): shows a made-up snapshot with its running workout; the phone
    /// link stays off.
    func showDemo(_ snapshot: WatchSnapshot) {
        self.snapshot = snapshot
        live = snapshot.live
        // Comes as from the phone: no "Waiting for iPhone…" on the demo pages.
        isLiveConfirmed = true
    }

    /// "live-logged": the logged-set banner as right after a Done, held (no time-out) for the screenshot.
    func showDemoLogged(_ logged: LoggedSet) {
        lastLoggedTask?.cancel()
        lastLogged = logged
    }

    /// "finish-local": the watch's own summary, as right after a Finish here.
    func showDemoFinish(_ summary: WatchFinishSummary) {
        localFinish = summary
    }

    /// Asks the phone for a fresh snapshot (throttled unless `force`).
    func refresh(force: Bool = false) {
        guard isActivated, isReachable else { return }
        let now = Date()
        if !force, let last = lastSnapshotRequestAt, now.timeIntervalSince(last) < 30 { return }
        lastSnapshotRequestAt = now
        send(.requestSnapshot)
    }

    /// Whether anything arrived from the phone since `date`.
    func hasPhoneData(since date: Date) -> Bool {
        (lastPhoneDataAt ?? .distantPast) >= date
    }

    // MARK: Sending

    /// Sends a command with when and for which workout it was meant, so the phone can drop it when
    /// it arrives late (queued while out of range) or after that workout ended.
    func send(_ command: WatchCommand) {
        let envelope = WatchCommandEnvelope(command: command, sentAt: Date(), sessionID: live?.sessionID)
        guard let packet = WirePacket(envelope, as: .command) else { return }
        deliver(packet, policy: command.deliveryPolicy)
    }

    func send(_ metrics: WatchMetrics) {
        guard let packet = WirePacket(metrics, as: .metrics) else { return }
        let isFinal = metrics.healthWorkoutID != nil || metrics.endedAt != nil
        deliver(packet, policy: isFinal ? .guaranteed : .bestEffort)
    }

    /// Sends a command and applies it to the local live state right away (optimistic UI),
    /// mirroring what the phone will do, including pausing/resuming and ending the HealthKit recording.
    func perform(_ command: WatchCommand) {
        if command.startsWorkout {
            requestStart(command, title: nil)
            return
        }
        // Any newer tap ends the Undo offer for the set logged before it.
        clearLastLogged()
        lastLocalActionAt = Date()
        send(command)
        guard var state = live else { return }
        let now = Date()
        switch command {
        case .toggleSet(let id):
            guard let location = state.position(of: id) else { return }
            // Logging a set carries on after a pause; unticking one doesn't (as on the phone).
            if !state.exercises[location.exerciseIndex].sets[location.setIndex].isDone {
                resumeIfPaused(&state, at: now)
            }
            if state.toggleSet(id) == true {
                Haptics.success()
            } else {
                Haptics.click()
            }
        case .completeCurrentSet:
            guard state.firstOpenSet() != nil else { return }
            resumeIfPaused(&state, at: now)
            if state.completeCurrentSet() { Haptics.success() }
        case .startSet:
            resumeIfPaused(&state, at: now)
            state.startSet(now: now)
            Haptics.start()
        case .startRest(let seconds):
            state.startRest(seconds, now: now)
        case .addRest(let seconds):
            state.addRest(seconds, now: now)
            Haptics.click()
        case .skipRest:
            state.skipRest()
            Haptics.click()
        case .pause:
            guard !state.isPaused else { return }
            state.markPaused(at: now)
            WorkoutManager.shared.pause()
            Haptics.stop()
        case .resume:
            guard state.isPaused else { return }
            state.markResumed(at: now)
            WorkoutManager.shared.resume()
            Haptics.start()
        case .finish:
            Haptics.success()
            // Home shows the time, kcal and heart rate at once; the phone's summary replaces it.
            let manager = WorkoutManager.shared
            let recordsIt = manager.phase.isActive && (manager.sessionID == nil || manager.sessionID == state.sessionID)
            localFinish = WatchFinishSummary.local(from: state, at: now, energyKcal: recordsIt ? manager.activeEnergy : nil,
                                                   averageHeartRate: recordsIt ? manager.averageHeartRate : nil)
            close(state.sessionID)
            // A strength workout left running for hours ends at its last set on the phone: the
            // recording waits a moment for that end instead of covering the hours since.
            let waits = isReachable && WatchRecordingEnd.waitsForPhoneEnd(kind: state.kind, activeSeconds: state.elapsed(at: now))
            WorkoutManager.shared.endRecording(sessionID: state.sessionID, discard: false, waitForPhoneEnd: waits)
            return
        case .discard:
            Haptics.click()
            // Closed from the tap: if the phone ignores this Discard (the workout went on there), its
            // next snapshot shows it again here.
            close(state.sessionID, from: WatchClosing.closedFrom(command, tappedAt: now))
            WorkoutManager.shared.endRecording(sessionID: state.sessionID, discard: true)
            return
        case .completeSet(let id, let reps, let weightKg):
            guard let location = state.position(of: id) else { return }
            if !state.exercises[location.exerciseIndex].sets[location.setIndex].isDone {
                resumeIfPaused(&state, at: now)
            }
            let before = state
            // The rest that follows starts here at once instead of a round trip later; the phone's
            // next state replaces it.
            if state.logSetAndRest(id, reps: reps, weightKg: weightKg, now: now) {
                Haptics.success()
                let exercise = state.exercises[location.exerciseIndex]
                let logged = exercise.sets[location.setIndex]
                setLastLogged(LoggedSet(
                    setID: id, exercise: exercise.name, label: loggedLabel(logged, changed: reps != nil || weightKg != nil),
                    wasCurrent: before.currentSetID == id, restEndsAt: state.restEndsAt != before.restEndsAt ? state.restEndsAt : nil,
                    stateBefore: before, stateAfter: state
                ))
            } else {
                Haptics.click()
            }
        case .undoSet(let id):
            // "Mark not done": only a set that is done; the workout stays paused if it is.
            guard let location = state.position(of: id),
                  state.exercises[location.exerciseIndex].sets[location.setIndex].isDone else { return }
            state.toggleSet(id)
            Haptics.click()
        case .skipSet(let id):
            // "Skip phase", as the phone does it: a running phase stops, the next one starts now.
            resumeIfPaused(&state, at: now)
            guard state.skipPhase(id, now: now) else { return }
            Haptics.click()
        case .dropWeight:
            // The phone inserts the drop set and makes it current; its next live state shows it.
            Haptics.click()
            return
        case .makeCurrent(let setID):
            guard state.makeCurrent(setID) else { return }
            Haptics.click()
        case .moveThread:
            Haptics.click()
            return
        case .toggleVoiceMute:
            state.voiceMuted = !(state.voiceMuted ?? false)
            Haptics.click()
        case .answerFeedback(let setID, let repsInReserve, let fatigue):
            guard var question = state.question, question.setID == setID else { return }
            if fatigue != nil { question.asksFatigue = false }
            if repsInReserve != nil { question.asksReps = false }
            state.question = (question.asksFatigue || question.asksReps) ? question : nil
            Haptics.click()
        case .recordEnergy:
            state.asksEnergy = false
            Haptics.click()
        default:
            return
        }
        setLive(state)
    }

    // MARK: Primary action

    /// The live pages' one primary, also for the Action button and Siri ("Next set"): Resume while
    /// paused, Start while the set waits for it, otherwise Done for the set that's due. With every set
    /// done it only clicks – Finish stays on the pages, where its sheet asks for the effort. `shown` is
    /// the state a page drew: Done logs that set by id, so a reflex tap after the phone logged it (the
    /// end of a hold) changes nothing and never logs the set the phone has moved on to.
    @discardableResult
    func performPrimaryAction(shown: WatchLiveState? = nil) -> Bool {
        guard let state = shown ?? live else {
            Haptics.click()
            return false
        }
        if state.isPaused {
            // Paused: carries on – never logs a set or starts one.
            perform(.resume)
        } else if state.primaryIsStart {
            perform(.startSet)
        } else if state.hasOpenSet, let due = state.due {
            perform(.completeSet(id: due.set.id, reps: nil, weightKg: nil))
        } else {
            Haptics.click()
            return false
        }
        return true
    }

    // MARK: Logged set (Undo)

    /// Undo on the logged-set banner: the set is marked not done and, as on the phone, is due again;
    /// the rest its Done started on the wrist goes too.
    func undoLastLogged() {
        guard let logged = lastLogged else { return }
        // Nothing came from the phone since the Done: the state before it comes back.
        let restores = logged.stateAfter != nil && live == logged.stateAfter
        perform(.markNotDone(logged.setID, phone: snapshot))
        if restores, var before = logged.stateBefore, let after = logged.stateAfter,
           let location = after.position(of: logged.setID) {
            // The reps and weight it was logged with stay, as on the phone (Undo only unticks it).
            let done = after.exercises[location.exerciseIndex].sets[location.setIndex]
            if before.position(of: logged.setID) == location {
                before.exercises[location.exerciseIndex].sets[location.setIndex].reps = done.reps
                before.exercises[location.exerciseIndex].sets[location.setIndex].weightKg = done.weightKg
            }
            setLive(before)
            return
        }
        guard var state = live else { return }
        var changed = false
        if let restEndsAt = logged.restEndsAt, state.restEndsAt == restEndsAt {
            state.skipRest()
            changed = true
        }
        if logged.wasCurrent, state.makeCurrent(logged.setID) {
            changed = true
        }
        if changed { setLive(state) }
    }

    private func setLastLogged(_ logged: LoggedSet) {
        lastLoggedTask?.cancel()
        lastLogged = logged
        lastLoggedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(WatchConnector.loggedLifetime))
            guard !Task.isCancelled, let self, self.lastLogged?.setID == logged.setID else { return }
            self.lastLogged = nil
        }
    }

    private func clearLastLogged() {
        lastLoggedTask?.cancel()
        lastLoggedTask = nil
        if lastLogged != nil { lastLogged = nil }
    }

    /// The banner's set line: the phone's label, or what was logged when the set log sheet changed
    /// the reps or weight ("10 × 62.5 kg").
    private func loggedLabel(_ set: WatchSet, changed: Bool) -> String {
        guard changed else { return set.label }
        let unit = snapshot?.unit ?? .kg
        let weight = set.weightKg.flatMap { kg in kg > 0 ? "\(Format.number(WeightStep.display(kg, unit: unit))) \(unit.rawValue)" : nil }
        switch (set.reps ?? set.targetReps, weight) {
        case let (reps?, weight?): return "\(reps) × \(weight)"
        case let (reps?, nil): return "\(reps) reps"
        case let (nil, weight?): return weight
        case (nil, nil): return set.label
        }
    }

    // MARK: Starting a workout

    /// Asks the phone to start a workout. Never queued silently: while the phone is unreachable the
    /// home screen shows "Waiting for iPhone…" with Cancel, and the start is given up after
    /// `startLifetime` (the phone would drop it by then anyway). `recordsHere`: the watch already
    /// records it (an App Intent started the recording); a start that doesn't happen throws it away.
    func requestStart(_ command: WatchCommand, title: String?, recordsHere: Bool = false) {
        guard command.startsWorkout, live == nil, startRequest == nil else { return }
        let envelope = WatchCommandEnvelope(command: command, sentAt: Date(), sessionID: nil)
        guard let packet = WirePacket(envelope, as: .command) else { return }
        startProblem = nil
        startPacket = packet
        startRequest = StartRequest(id: UUID(), command: command, title: title, sentAt: envelope.sentAt, status: .starting,
                                    recordsHere: recordsHere)
        Haptics.click()
        deliverStart()
    }

    /// Cancel on "Waiting for iPhone…": the queued transfer is withdrawn so it can't fire later.
    func cancelStart() {
        guard let request = startRequest else { return }
        endStartRequest()
        if request.recordsHere { WorkoutManager.shared.discardUnmatchedRecording() }
        Haptics.click()
    }

    func clearStartProblem() {
        startProblem = nil
    }

    private func deliverStart() {
        guard let request = startRequest, let packet = startPacket else { return }
        guard WCSession.isSupported() else {
            failStart("This watch can't reach an iPhone.")
            return
        }
        let session = WCSession.default
        guard session.activationState == .activated else {
            // Sent once WatchConnectivity is up (see `activationCompleted`).
            setStartStatus(.waitingForPhone)
            scheduleStartDeadline(at: request.sentAt.addingTimeInterval(Self.startLifetime))
            return
        }
        guard session.isReachable else {
            queueStartTransfer()
            return
        }
        let id = request.id
        setStartStatus(.starting)
        scheduleStartDeadline(at: Date().addingTimeInterval(Self.startReplyWait))
        session.sendMessage(packet.dictionary, replyHandler: { @Sendable _ in
            Task { @MainActor in self.startReachedPhone(id) }
        }, errorHandler: { @Sendable _ in
            Task { @MainActor in self.startMessageFailed(id) }
        })
    }

    /// Queues the start with `transferUserInfo` and keeps the transfer, so Cancel can withdraw it.
    private func queueStartTransfer() {
        guard let request = startRequest, let packet = startPacket else { return }
        let deadline = request.sentAt.addingTimeInterval(Self.startLifetime)
        guard deadline > Date() else {
            startTimedOut(request.id)
            return
        }
        startTransfer?.cancel()
        startTransfer = WCSession.default.transferUserInfo(packet.dictionary)
        setStartStatus(.waitingForPhone)
        scheduleStartDeadline(at: deadline)
    }

    private func startReachedPhone(_ id: UUID) {
        guard startRequest?.id == id else { return }
        setStartStatus(.starting)
        scheduleStartDeadline(at: Date().addingTimeInterval(Self.startReplyWait))
    }

    private func startMessageFailed(_ id: UUID) {
        guard startRequest?.id == id, startTransfer == nil else { return }
        queueStartTransfer()
    }

    private func userInfoTransferFinished(_ transferID: ObjectIdentifier, delivered: Bool) {
        guard let transfer = startTransfer, ObjectIdentifier(transfer) == transferID, let request = startRequest else { return }
        startTransfer = nil
        if delivered {
            startReachedPhone(request.id)
        } else {
            failStart("Couldn't reach your iPhone. Nothing was started.")
        }
    }

    private func startTimedOut(_ id: UUID) {
        guard let request = startRequest, request.id == id else { return }
        failStart(request.status == .waitingForPhone
                  ? "Your iPhone wasn't reachable, so nothing was started."
                  : "Your iPhone didn't start the workout. Try again or start it there.")
    }

    private func failStart(_ message: String) {
        let recordsHere = startRequest?.recordsHere == true
        endStartRequest()
        if recordsHere { WorkoutManager.shared.discardUnmatchedRecording() }
        startProblem = message
        Haptics.failure()
    }

    private func setStartStatus(_ status: StartRequest.Status) {
        guard var request = startRequest, request.status != status else { return }
        request.status = status
        startRequest = request
    }

    private func scheduleStartDeadline(at date: Date) {
        guard let id = startRequest?.id else { return }
        startDeadlineTask?.cancel()
        startDeadlineTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.startTimedOut(id)
        }
    }

    /// Forgets the pending start and withdraws anything still queued for it.
    private func endStartRequest() {
        startDeadlineTask?.cancel()
        startDeadlineTask = nil
        startTransfer?.cancel()
        startTransfer = nil
        startPacket = nil
        startRequest = nil
        cancelQueuedStarts()
    }

    /// Withdraws start commands still waiting in WatchConnectivity's queue (e.g. from before a relaunch).
    private func cancelQueuedStarts() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        for transfer in session.outstandingUserInfoTransfers where transfer !== startTransfer {
            guard let packet = WirePacket(transfer.userInfo), packet.type == .command else { continue }
            let command = packet.decode(WatchCommandEnvelope.self)?.command ?? packet.decode(WatchCommand.self)
            if command?.startsWorkout == true { transfer.cancel() }
        }
    }

    // MARK: Finish summary

    /// The workout just saved, while it's recent and not closed on the watch: the phone's summary
    /// when it has come for that workout, else the watch's own (`localFinish`) of one finished here.
    var finishSummary: WatchFinishSummary? {
        guard live == nil else { return nil }
        var latest = snapshot?.lastFinished
        if let local = localFinish, latest?.sessionID != local.sessionID,
           local.finishedAt > (latest?.finishedAt ?? .distantPast) {
            latest = local
        }
        guard let summary = latest, Date().timeIntervalSince(summary.finishedAt) < Self.summaryLifetime,
              !dismissedSummaryIDs.contains(summary.sessionID) else { return nil }
        return summary
    }

    /// The phone's summary of `sessionID` has come (records and the streak are the phone's to know).
    func hasPhoneSummary(for sessionID: UUID) -> Bool {
        snapshot?.lastFinished?.sessionID == sessionID
    }

    func dismissFinishSummary(_ sessionID: UUID) {
        guard !dismissedSummaryIDs.contains(sessionID) else { return }
        dismissedSummaryIDs = Array((dismissedSummaryIDs + [sessionID]).suffix(20))
        defaults.set(dismissedSummaryIDs.map(\.uuidString), forKey: Self.dismissedSummariesKey)
    }

    /// Called by `WorkoutManager` after a recording was saved or discarded, so a workout the phone
    /// started in the meantime gets its own recording.
    func workoutRecordingDidEnd() {
        guard liveIsFromPhone, let live else { return }
        WorkoutManager.shared.phoneDidUpdate(live: live, snapshot: nil)
    }

    private func deliver(_ packet: WirePacket, policy: DeliveryPolicy) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            if policy != .bestEffort { outbox.append((packet: packet, policy: policy)) }
            return
        }
        if session.isReachable {
            let fallBackToUserInfo = policy == .guaranteed
            session.sendMessage(packet.dictionary, replyHandler: nil, errorHandler: { @Sendable _ in
                guard fallBackToUserInfo else { return }
                WCSession.default.transferUserInfo(packet.dictionary)
            })
        } else if policy != .bestEffort {
            session.transferUserInfo(packet.dictionary)
        }
    }

    // MARK: Receiving (main actor)

    private enum Origin {
        /// Delivered by the phone while this app runs.
        case phone
        /// `receivedApplicationContext` read at activation: possibly old, never drives HealthKit.
        case storedContext
    }

    private func activationCompleted(activated: Bool, reachable: Bool, storedContext: WirePacket?) {
        isActivated = activated
        isReachable = reachable
        guard activated else { return }
        if let storedContext { receive(storedContext, origin: .storedContext) }
        // Starts queued before a relaunch have no Cancel button any more: withdraw them.
        cancelQueuedStarts()
        let queued = outbox
        outbox.removeAll()
        for item in queued {
            deliver(item.packet, policy: item.policy)
        }
        if startRequest != nil, startTransfer == nil { deliverStart() }
        refresh(force: true)
    }

    private func reachabilityChanged(_ reachable: Bool) {
        let becameReachable = reachable && !isReachable
        isReachable = reachable
        if becameReachable { refresh(force: true) }
    }

    private func receive(_ packet: WirePacket, origin: Origin) {
        switch packet.type {
        case .snapshot:
            guard let incoming = packet.decode(WatchSnapshot.self) else { return }
            apply(incoming, origin: origin)
        case .live:
            guard let incoming = packet.decode(WatchLiveState.self) else { return }
            applyLive(incoming)
        default:
            break
        }
    }

    private func apply(_ incoming: WatchSnapshot, origin: Origin) {
        if let current = snapshot, incoming.generatedAt < current.generatedAt { return }
        snapshot = incoming
        if origin == .phone { lastPhoneDataAt = Date() }
        // The phone runs a workout again that it had ended here (continued back on it from another
        // device): a snapshot it made after that reopens it.
        if origin == .phone, let id = incoming.live?.sessionID, let closedAt = closedSessionIDs[id],
           incoming.generatedAt > closedAt {
            closedSessionIDs[id] = nil
        }
        if shouldAdoptLive(from: incoming) {
            let adopted = openState(incoming.live)
            if origin == .phone { noticeRemoteProgress(from: live, to: adopted) }
            setLive(adopted)
            if origin == .phone {
                markLiveFromPhone()
                WorkoutManager.shared.phoneDidUpdate(live: live, snapshot: incoming)
            }
        } else {
            ComplicationBridge.write(snapshot: snapshot, live: live)
        }
        saveCache()
        // After the cache: the Action button's list of workouts is read from it.
        let keys = Self.suggestionKeys(for: snapshot)
        if keys != suggestedWorkoutKeys {
            suggestedWorkoutKeys = keys
            StartGeorgeWorkoutIntent.invalidateSuggestedWorkouts()
        }
    }

    /// What the Action button's workout list shows: each choice's id and name.
    private static func suggestionKeys(for snapshot: WatchSnapshot?) -> [String] {
        WatchStartResolver.choices(snapshot: snapshot).map { "\($0.id)|\($0.title)" }
    }

    private func applyLive(_ incoming: WatchLiveState) {
        guard closedSessionIDs[incoming.sessionID] == nil else { return }
        let now = Date()
        lastLiveMessageAt = now
        lastPhoneDataAt = now
        markLiveFromPhone()
        let isNewSession = live?.sessionID != incoming.sessionID
        noticeRemoteProgress(from: live, to: incoming)
        setLive(incoming)
        if isNewSession { saveCache() }
        WorkoutManager.shared.phoneDidUpdate(live: incoming, snapshot: nil)
    }

    /// Application contexts and live messages travel separately and can arrive out of order.
    private func shouldAdoptLive(from incoming: WatchSnapshot) -> Bool {
        guard let current = live else { return true }
        if incoming.live?.sessionID == current.sessionID {
            // Same workout: a live message received after this context was generated is fresher.
            guard let lastMessage = lastLiveMessageAt else { return true }
            return incoming.generatedAt >= lastMessage.addingTimeInterval(-2)
        }
        // Ended or replaced: a context generated before this workout started (phone clock) is stale.
        return incoming.generatedAt >= current.startedAt
    }

    private func openState(_ state: WatchLiveState?) -> WatchLiveState? {
        guard let state, closedSessionIDs[state.sessionID] == nil else { return nil }
        return state
    }

    private func markLiveFromPhone() {
        liveIsFromPhone = true
        // Set once: an observed property notifies on every write.
        if !isLiveConfirmed { isLiveConfirmed = true }
    }

    private func setLive(_ newValue: WatchLiveState?) {
        let old = live
        if let old, old.sessionID != newValue?.sessionID, closedSessionIDs[old.sessionID] == nil {
            closedSessionIDs[old.sessionID] = Date()
        }
        // The Undo offer belongs to its workout.
        if old?.sessionID != newValue?.sessionID { clearLastLogged() }
        // A new workout: the Action button's next press is Next Set (its first press started one).
        if let newValue, old?.sessionID != newValue.sessionID {
            Task { await WatchActionButton.donateNextSet() }
        }
        if live != newValue { live = newValue }
        // A live workout arrived: the pending start is answered (or overtaken by one from the phone).
        if newValue != nil, startRequest != nil { endStartRequest() }
        scheduleCountdownHaptics()
        // Writes only when what the complication shows changed.
        ComplicationBridge.write(snapshot: snapshot, live: live)
        // The phone shows the live numbers again: one message now, then the quick cadence.
        if let old, let newValue, old.sessionID == newValue.sessionID, old.wantsLiveMetrics == false,
           newValue.wantsLiveMetrics ?? true {
            WorkoutManager.shared.metricsWanted()
        }
    }

    /// A set ticked on the phone: a success haptic on the wrist (not for the watch's own taps or
    /// the end of a hold, which already played one).
    private func noticeRemoteProgress(from old: WatchLiveState?, to new: WatchLiveState?) {
        guard let old, let new, old.sessionID == new.sessionID, new.completedSets > old.completedSets else { return }
        let now = Date()
        if let at = lastLocalActionAt, now.timeIntervalSince(at) < 4 { return }
        if let at = holdEndedAt, now.timeIntervalSince(at) < 5 { return }
        if let at = lastRemoteHapticAt, now.timeIntervalSince(at) < 2 { return }
        lastRemoteHapticAt = now
        Haptics.success()
    }

    private func close(_ sessionID: UUID, from date: Date = .distantFuture) {
        // Finished here: never reopened by a phone snapshot that crossed with it. Discarded here:
        // reopened by a snapshot the phone made after the tap (`WatchClosing`).
        closedSessionIDs[sessionID] = date
        setLive(nil)
        saveCache()
    }

    private func resumeIfPaused(_ state: inout WatchLiveState, at date: Date) {
        // The phone resumes a paused workout when a set is logged; mirror that.
        guard state.isPaused else { return }
        state.markResumed(at: date)
        WorkoutManager.shared.resume()
    }

    /// The end of a rest or of a running hold, which the wrist counts down to – for a per-side hold
    /// also the moment to switch sides.
    private struct CountdownAlarm: Equatable {
        enum Kind: Equatable { case rest, hold, phases }
        let kind: Kind
        let endsAt: Date
        /// Per-side holds: the end of side 1 (clicks, then a buzz to switch sides).
        let switchSidesAt: Date?
        /// Cardio phases: where one phase ends and the next begins (clicks, then a buzz) before the
        /// last one ends at `endsAt` – the watch moves on with the clock while the phone sleeps.
        var boundaries: [Date] = []

        init?(_ state: WatchLiveState?) {
            guard let state, !state.isPaused else { return nil }
            if let restEndsAt = state.restEndsAt {
                kind = .rest
                endsAt = restEndsAt
                switchSidesAt = nil
            } else if let schedule = state.phaseSchedule, schedule.pausedRemaining == nil, let last = schedule.phases.last {
                kind = .phases
                endsAt = last.endsAt
                switchSidesAt = nil
                boundaries = schedule.phases.dropLast().map(\.endsAt)
            } else if let holdEndsAt = state.holdEndsAt {
                kind = .hold
                endsAt = holdEndsAt
                switchSidesAt = state.holdSwitchAt
            } else {
                return nil
            }
        }
    }

    /// Clicks at 3, 2 and 1 seconds before `date` (one that is already past is skipped).
    private static func countdownClicks(before date: Date) async {
        for secondsBefore in [3.0, 2.0, 1.0] {
            let delay = date.addingTimeInterval(-secondsBefore).timeIntervalSinceNow
            // Already past (the countdown was scheduled late): skip that click.
            guard delay > -0.3 else { continue }
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            Haptics.click()
        }
    }

    /// Clicks at 3, 2 and 1 seconds before a rest or hold ends, then a notification (rest) or a
    /// success (hold) – on the wrist, even with the wrist down, the voice off or music playing
    /// (the workout session keeps the app running). A per-side hold first counts down to the
    /// switch and buzzes there.
    private func scheduleCountdownHaptics() {
        let alarm = CountdownAlarm(live)
        guard alarm != scheduledAlarm else { return }
        alarmTask?.cancel()
        alarmTask = nil
        scheduledAlarm = alarm
        guard let alarm, alarm.endsAt > Date() else { return }
        alarmTask = Task { [weak self] in
            if let switchAt = alarm.switchSidesAt, switchAt > Date() {
                await WatchConnector.countdownClicks(before: switchAt)
                let delay = switchAt.timeIntervalSinceNow
                if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
                guard !Task.isCancelled, self?.scheduledAlarm == alarm else { return }
                // Switch sides.
                Haptics.notify()
            }
            // The next cardio phase begins.
            for boundary in alarm.boundaries where boundary > Date() {
                await WatchConnector.countdownClicks(before: boundary)
                let delay = boundary.timeIntervalSinceNow
                if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
                guard !Task.isCancelled, self?.scheduledAlarm == alarm else { return }
                Haptics.notify()
            }
            await WatchConnector.countdownClicks(before: alarm.endsAt)
            guard !Task.isCancelled else { return }
            let delay = alarm.endsAt.timeIntervalSinceNow
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled, let self, self.scheduledAlarm == alarm else { return }
            switch alarm.kind {
            case .rest:
                Haptics.notify()
            case .hold, .phases:
                self.holdEndedAt = Date()
                Haptics.success()
            }
        }
    }

    // MARK: Cache

    private func saveCache() {
        guard var cached = snapshot else { return }
        cached.live = live
        guard let data = try? WatchWire.encoder.encode(cached) else { return }
        defaults.set(data, forKey: Self.cacheKey)
    }

    private func restoreCachedSnapshot() {
        guard let data = defaults.data(forKey: Self.cacheKey),
              let cached = try? WatchWire.decoder.decode(WatchSnapshot.self, from: data) else { return }
        snapshot = cached
        live = cached.live
    }

    /// The phone's last snapshot as cached on disk, from any thread: App Intents read their workouts
    /// from it without waiting for the main actor.
    nonisolated static func cachedSnapshot() -> WatchSnapshot? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey) else { return nil }
        return try? WatchWire.decoder.decode(WatchSnapshot.self, from: data)
    }

    // MARK: WCSessionDelegate (called on a background queue)

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let activated = activationState == .activated
        let reachable = session.isReachable
        let stored = activated ? WirePacket(session.receivedApplicationContext) : nil
        Task { @MainActor in
            self.activationCompleted(activated: activated, reachable: reachable, storedContext: stored)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.reachabilityChanged(reachable)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let packet = WirePacket(applicationContext) else { return }
        Task { @MainActor in
            self.receive(packet, origin: .phone)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let packet = WirePacket(message) else { return }
        Task { @MainActor in
            self.receive(packet, origin: .phone)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        let packet = WirePacket(message)
        replyHandler([:])
        guard let packet else { return }
        Task { @MainActor in
            self.receive(packet, origin: .phone)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let packet = WirePacket(userInfo) else { return }
        Task { @MainActor in
            self.receive(packet, origin: .phone)
        }
    }

    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        let transferID = ObjectIdentifier(userInfoTransfer)
        let delivered = error == nil
        Task { @MainActor in
            self.userInfoTransferFinished(transferID, delivered: delivered)
        }
    }
}
