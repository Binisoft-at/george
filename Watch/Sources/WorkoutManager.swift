import Foundation
import HealthKit
import Observation
import GeorgeCore

/// Records the George workout as an Apple Health workout on the watch (heart rate, active energy)
/// and streams live metrics to the phone. The phone stays the source of truth for the workout itself:
/// a live state from the phone starts a recording, a snapshot without one ends it.
@MainActor
@Observable
final class WorkoutManager: NSObject {
    enum Phase: Equatable {
        case idle, starting, running, paused, ending

        /// A recording exists and is not being saved.
        var isActive: Bool { self == .starting || self == .running || self == .paused }
    }

    /// What became of the last recording that ended, for the finish summary's Apple Health line.
    enum SaveOutcome: Equatable {
        /// Ended without discard: the builder is saving it.
        case saving
        /// In Apple Health.
        case saved(healthWorkoutID: UUID)
        /// Discarded, failed, or nothing was recording.
        case notSaved
    }

    static let shared = WorkoutManager(healthStore: HKHealthStore())

    /// Seconds an unmatched recording (launched by the phone, never tied to a George session) may live.
    /// Home says "Starting workout from iPhone…" until then, not the red End row.
    nonisolated static let orphanGrace: TimeInterval = 30

    let healthStore: HKHealthStore

    private(set) var phase: Phase = .idle
    /// The George session this recording belongs to (nil until the phone tells us).
    private(set) var sessionID: UUID?
    private(set) var title: String?
    /// Beats per minute: the latest reading, also once it stopped coming (see `currentHeartRate`).
    private(set) var heartRate: Double?
    /// When the latest heart-rate reading was measured (watch clock); nil for the demo's made-up one.
    private(set) var heartRateAt: Date?
    /// The latest reading is older than `LiveHeartRate.freshFor` (off the wrist, no sensor contact).
    private(set) var heartRateIsStale = false
    private(set) var averageHeartRate: Double?
    /// Kilocalories.
    private(set) var activeEnergy: Double?
    private(set) var lastError: String?
    /// Watch clock: when this recording started (nil without one).
    private(set) var recordingStartedAt: Date?
    /// The last recording that ended (or was asked to end) and what became of it.
    private(set) var lastSave: (sessionID: UUID?, outcome: SaveOutcome)?

    var isRecording: Bool { phase != .idle }

    /// The heart rate the live pages show: nil ("--") once the reading went stale, never a number
    /// that stopped.
    var currentHeartRate: Double? { heartRateIsStale ? nil : heartRate }

    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    /// Phone clock: when the George session started, used to recognise stale snapshots.
    @ObservationIgnored private var phoneStartedAt: Date?
    @ObservationIgnored private var endRequestedAt: Date?
    @ObservationIgnored private var discardOnEnd = false
    /// Phone clock: when the phone says the workout ended (its finish time, or the end of a workout
    /// handed over to a Mac) – the recording's collection ends there when that's earlier than now.
    @ObservationIgnored private var requestedEnd: Date?
    /// Finished here: wait a moment for the phone's end before saving (`WatchRecordingEnd.waitsForPhoneEnd`).
    @ObservationIgnored private var waitsForPhoneEnd = false
    @ObservationIgnored private var isFinalizing = false
    /// Bumped on every start so late async steps of an older attempt bail out.
    @ObservationIgnored private var attempt = 0
    /// George sessions already recorded (or ended) in this run: never auto-start them again.
    @ObservationIgnored private var recordedSessionIDs: Set<UUID> = []
    @ObservationIgnored private var metricsTask: Task<Void, Never>?
    /// What the last live message carried and when, for `LiveMetricsCadence`.
    @ObservationIgnored private var lastMetricsSentAt: Date?
    @ObservationIgnored private var lastSentBeats: Int?
    @ObservationIgnored private var lastSentEnergy: Double?
    @ObservationIgnored private var staleHeartRateTask: Task<Void, Never>?

    private init(healthStore: HKHealthStore) {
        self.healthStore = healthStore
        super.init()
    }

    // MARK: Authorization

    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)]
        let read: Set<HKObjectType> = [HKObjectType.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
        do {
            try await healthStore.requestAuthorization(toShare: share, read: read)
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Start

    /// Starts a recording. Safe to call repeatedly: while one runs, this only attaches the George
    /// session ID if it was not known yet (e.g. after `handle(_ workoutConfiguration:)`).
    func start(configuration: HKWorkoutConfiguration, sessionID: UUID?, title: String?, phoneStartedAt: Date? = nil) {
        guard phase == .idle else {
            adopt(sessionID: sessionID, title: title, phoneStartedAt: phoneStartedAt)
            return
        }
        if let sessionID, recordedSessionIDs.contains(sessionID) { return }
        attempt += 1
        let token = attempt
        phase = .starting
        self.sessionID = sessionID
        self.title = title
        self.phoneStartedAt = phoneStartedAt
        if let sessionID { recordedSessionIDs.insert(sessionID) }
        heartRate = nil
        clearHeartRateAge()
        averageHeartRate = nil
        activeEnergy = nil
        lastMetricsSentAt = nil
        lastSentBeats = nil
        lastSentEnergy = nil
        lastError = nil
        discardOnEnd = false
        requestedEnd = nil
        waitsForPhoneEnd = false
        isFinalizing = false
        endRequestedAt = nil
        recordingStartedAt = Date()
        Task { await self.beginSession(configuration: configuration, token: token) }
        if sessionID == nil { scheduleOrphanCheck(token: token) }
    }

    private func beginSession(configuration: HKWorkoutConfiguration, token: Int) async {
        await requestAuthorization()
        guard attempt == token, phase == .starting, session == nil else { return }

        let newSession: HKWorkoutSession
        do {
            newSession = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        } catch {
            lastError = error.localizedDescription
            reset()
            return
        }
        let newBuilder = newSession.associatedWorkoutBuilder()
        newBuilder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
        newSession.delegate = self
        newBuilder.delegate = self
        session = newSession
        builder = newBuilder
        persistRecoveryInfo()

        let start = Date()
        newSession.startActivity(with: start)
        do {
            try await newBuilder.beginCollection(at: start)
        } catch {
            lastError = error.localizedDescription
            if attempt == token { end(discard: true) }
            return
        }
        guard attempt == token, phase.isActive else { return }
        // A pause that arrived while HealthKit was starting up.
        if let live = WatchConnector.shared.live, live.sessionID == sessionID, live.isPaused {
            newSession.pause()
        }
        startMetricsLoop()
    }

    private func adopt(sessionID newID: UUID?, title newTitle: String?, phoneStartedAt newStart: Date?) {
        guard let newID else { return }
        if sessionID == nil {
            sessionID = newID
            recordedSessionIDs.insert(newID)
            persistRecoveryInfo()
        }
        guard sessionID == newID else { return }
        if phoneStartedAt == nil { phoneStartedAt = newStart }
        if let newTitle, newTitle != title {
            title = newTitle
            persistRecoveryInfo()
        }
    }

    // MARK: Control

    /// A demo screen (the "Watch screens" workflow): made-up heart rate and kcal, no recording.
    func showDemoMetrics(heartRate: Double, activeEnergy: Double) {
        self.heartRate = heartRate
        clearHeartRateAge()
        self.activeEnergy = activeEnergy
    }

    /// "finish-local": the Apple Health line of the summary, with no recording behind it.
    func showDemoSave(_ outcome: SaveOutcome, sessionID: UUID) {
        lastSave = (sessionID, outcome)
    }

    /// What became of the recording of `sessionID`, if it was the last one to end here.
    func saveOutcome(for sessionID: UUID) -> SaveOutcome? {
        guard let lastSave, lastSave.sessionID == sessionID else { return nil }
        return lastSave.outcome
    }

    func pause() {
        guard phase == .running, let session else { return }
        session.pause()
    }

    func resume() {
        guard phase == .paused, let session else { return }
        session.resume()
    }

    /// Ends the recording: saves it to Apple Health, or throws it away with `discard`. `requested`:
    /// the phone's end for it (phone clock), used when it lies inside the recording.
    func end(discard: Bool = false, at requested: Date? = nil) {
        switch phase {
        case .idle, .ending:
            return
        case .starting where session == nil:
            // Still waiting for authorization: cancel the pending start.
            attempt += 1
            lastSave = (sessionID, SaveOutcome.notSaved)
            reset()
            return
        default:
            break
        }
        lastSave = (sessionID, discard ? SaveOutcome.notSaved : SaveOutcome.saving)
        discardOnEnd = discard
        requestedEnd = requested
        phase = .ending
        endRequestedAt = Date()
        stopMetricsLoop()
        session?.end()
        scheduleFinalizeFallback(token: attempt)
    }

    /// The user finished or discarded the George workout on the watch. `waitForPhoneEnd`: a Finish
    /// the phone may move earlier (a strength workout left running ends at its last set there).
    func endRecording(sessionID id: UUID, discard: Bool, waitForPhoneEnd: Bool = false) {
        recordedSessionIDs.insert(id)
        guard (sessionID == nil || sessionID == id), phase.isActive else {
            // Nothing of this workout records here (none ran, or another one's): the watch saves
            // nothing to Apple Health for it. One already being saved keeps its status.
            if !(phase == .ending && sessionID == id) { lastSave = (id, SaveOutcome.notSaved) }
            return
        }
        waitsForPhoneEnd = waitForPhoneEnd && !discard
        end(discard: discard)
    }

    /// Throws away a recording no George workout claimed yet (`sessionID == nil`): the start that
    /// began it (an App Intent) was cancelled, failed or timed out. A matched one is never touched.
    func discardUnmatchedRecording() {
        guard sessionID == nil, phase.isActive else { return }
        end(discard: true)
    }

    // MARK: Phone sync

    /// Called with every live state from the phone. `snapshot` is set when it came with a snapshot
    /// (application context); then `live == nil` means the phone has no running workout.
    func phoneDidUpdate(live: WatchLiveState?, snapshot: WatchSnapshot?) {
        guard let live else {
            phoneHasNoWorkout(snapshot: snapshot)
            return
        }
        switch phase {
        case .idle:
            guard !recordedSessionIDs.contains(live.sessionID) else { return }
            start(configuration: live.kind.healthConfiguration(), sessionID: live.sessionID, title: live.title, phoneStartedAt: live.startedAt)
        case .ending:
            // Re-synced by `WatchConnector.workoutRecordingDidEnd()` once saved.
            return
        case .starting, .running, .paused:
            adopt(sessionID: live.sessionID, title: live.title, phoneStartedAt: live.startedAt)
            if sessionID == live.sessionID {
                if live.isPaused { pause() } else { resume() }
            } else if !isStale(snapshot?.generatedAt) {
                // The phone moved on to another workout: save this one (at the end the phone gives it,
                // or thrown away as it says); the next starts once saved. A snapshot made before this
                // recording's workout started says nothing about its end.
                let latest = snapshot ?? WatchConnector.shared.snapshot
                endAsPhoneSays(isStale(latest?.generatedAt) ? nil : latest)
            }
        }
    }

    private func phoneHasNoWorkout(snapshot: WatchSnapshot?) {
        guard phase.isActive, !isStale(snapshot?.generatedAt) else { return }
        guard let recordingID = sessionID else {
            // Launched by the phone but never matched to a George workout – unless the watch's own
            // start is still waiting for its workout.
            if let recordingStartedAt, Date().timeIntervalSince(recordingStartedAt) > Self.orphanGrace,
               WatchConnector.shared.startRequest == nil {
                end(discard: true)
            }
            return
        }
        // Handed over to a Mac: the recording goes on until the phone says the workout ended there.
        if WatchRecordingEnd.verdict(for: recordingID, in: snapshot) == .keep { return }
        endAsPhoneSays(snapshot)
    }

    /// Ends the recording as the phone's snapshot says: thrown away (discarded), or saved – at the
    /// phone's end for it when that is earlier than now (finished at the last set, ended on a Mac).
    private func endAsPhoneSays(_ snapshot: WatchSnapshot?) {
        guard let recordingID = sessionID else {
            end(discard: false)
            return
        }
        switch WatchRecordingEnd.verdict(for: recordingID, in: snapshot) {
        case .discard:
            end(discard: true)
        case .save(let endedAt):
            end(discard: false, at: endedAt)
        case .keep:
            // Only one recording at a time: the phone's new workout gets it.
            end(discard: false)
        }
    }

    /// A snapshot generated before this recording's workout started cannot end it.
    private func isStale(_ generatedAt: Date?) -> Bool {
        guard let generatedAt, let reference = phoneStartedAt ?? recordingStartedAt else { return false }
        return generatedAt < reference
    }

    private func scheduleOrphanCheck(token: Int) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(WorkoutManager.orphanGrace + 1))
            // A start the watch asked for is still on its way: its workout comes, or its failure throws
            // a recording it began away (`discardUnmatchedRecording`). Checked once it's over, so a
            // recording the phone launched for a start that then failed doesn't stay.
            while WatchConnector.shared.startRequest != nil, self?.attempt == token {
                try? await Task.sleep(for: .seconds(5))
            }
            guard let self, self.attempt == token, self.phase.isActive, self.sessionID == nil,
                  let startedAt = self.recordingStartedAt else { return }
            let connector = WatchConnector.shared
            if connector.hasPhoneData(since: startedAt), connector.live == nil {
                self.end(discard: true)
            }
        }
    }

    // MARK: Session events (main actor)

    private func sessionDidChange(_ id: ObjectIdentifier, to state: HKWorkoutSessionState, at date: Date) {
        guard let session, ObjectIdentifier(session) == id else { return }
        switch state {
        case .running:
            if phase != .ending { phase = .running }
        case .paused:
            if phase != .ending { phase = .paused }
        case .ended:
            if phase != .ending {
                // Ended by the system rather than by us.
                phase = .ending
                stopMetricsLoop()
            }
            Task { await self.finalize(endDate: date) }
        default:
            break
        }
    }

    private func sessionDidFail(_ id: ObjectIdentifier, message: String) {
        guard let session, ObjectIdentifier(session) == id else { return }
        lastError = message
    }

    private func apply(_ reading: LiveReading, builderID: ObjectIdentifier) {
        guard let builder, ObjectIdentifier(builder) == builderID else { return }
        // Only real changes: an observed property redraws its pages on every write, and the
        // builder reports each collected type separately.
        if let value = reading.heartRate, value != heartRate { heartRate = value }
        if let at = reading.heartRateAt, at != heartRateAt {
            heartRateAt = at
            refreshHeartRateAge()
        }
        if let value = reading.averageHeartRate, value != averageHeartRate { averageHeartRate = value }
        if let value = reading.activeEnergy, value != activeEnergy { activeEnergy = value }
    }

    /// Marks the reading stale once it is older than `LiveHeartRate.freshFor`, at that moment rather
    /// than at the next reading (which may never come while the watch is off the wrist).
    private func refreshHeartRateAge() {
        staleHeartRateTask?.cancel()
        staleHeartRateTask = nil
        guard let heartRateAt else {
            if heartRateIsStale { heartRateIsStale = false }
            return
        }
        let freshLeft = LiveHeartRate.freshFor - Date().timeIntervalSince(heartRateAt)
        let isStale = freshLeft < 0
        if heartRateIsStale != isStale { heartRateIsStale = isStale }
        guard !isStale else { return }
        staleHeartRateTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(freshLeft + 0.1))
            guard !Task.isCancelled else { return }
            self?.refreshHeartRateAge()
        }
    }

    private func clearHeartRateAge() {
        staleHeartRateTask?.cancel()
        staleHeartRateTask = nil
        heartRateAt = nil
        if heartRateIsStale { heartRateIsStale = false }
    }

    /// The heart rate the phone may show: only while the reading is at most `LiveHeartRate.freshFor`
    /// old (one without a time, the demo's, counts as now).
    private func freshHeartRate(at date: Date) -> Double? {
        guard let heartRate else { return nil }
        guard let heartRateAt else { return heartRate }
        return date.timeIntervalSince(heartRateAt) <= LiveHeartRate.freshFor ? heartRate : nil
    }

    // MARK: Finish

    private func finalize(endDate: Date) async {
        guard !isFinalizing, let builder else { return }
        isFinalizing = true
        if discardOnEnd {
            builder.discardWorkout()
            lastSave = (sessionID, SaveOutcome.notSaved)
        } else {
            // Finished here: the phone may move the end earlier (left running past its believable length).
            if waitsForPhoneEnd, requestedEnd == nil { requestedEnd = await phoneEndAfterFinishHere() }
            // The phone's end (its finish time, the end on a Mac) when it lies inside the recording, so a
            // workout finished at its last set doesn't cover the whole night; otherwise, and on any
            // error, the moment the session ended.
            // Never before a pause or resume HealthKit holds for it (a workout's events lie inside its time).
            let lastEvent = builder.workoutEvents.map(\.dateInterval.end).max()
            var collectionEnd = WatchRecordingEnd.collectionEnd(requested: requestedEnd, startedAt: builder.startDate ?? recordingStartedAt,
                                                                lastEvent: lastEvent, now: endDate)
            do {
                try await builder.endCollection(at: collectionEnd)
            } catch {
                lastError = error.localizedDescription
                if collectionEnd != endDate {
                    collectionEnd = endDate
                    do {
                        try await builder.endCollection(at: endDate)
                    } catch {
                        lastError = error.localizedDescription
                    }
                }
            }
            let metadata = workoutMetadata()
            if !metadata.isEmpty {
                do {
                    try await builder.addMetadata(metadata)
                } catch {
                    lastError = error.localizedDescription
                }
            }
            var saved: SavedWorkout?
            do {
                saved = try await Self.finishedWorkout(of: builder)
            } catch {
                lastError = error.localizedDescription
            }
            if let saved {
                lastSave = (sessionID, SaveOutcome.saved(healthWorkoutID: saved.id))
            } else {
                lastSave = (sessionID, SaveOutcome.notSaved)
            }
            // The running totals cover the time up to now: for an end moved earlier, the saved
            // workout's own numbers (Apple Health works them out for its time), or none.
            let moved = WatchRecordingEnd.endMovedEarlier(collectionEnd: collectionEnd, sessionEnd: endDate)
            if moved, saved != nil {
                await deleteEnergySamples(from: collectionEnd, to: endDate)
            }
            // With the George session it belongs to: the phone links it by that, also when this
            // arrives late (after a relaunch, a watchOS-ended recording, or a queued Finish).
            WatchConnector.shared.send(WatchMetrics(
                heartRate: heartRate,
                averageHeartRate: moved ? saved?.averageHeartRate : averageHeartRate,
                activeEnergy: moved ? saved?.activeEnergy : activeEnergy,
                healthWorkoutID: saved?.id,
                endedAt: collectionEnd,
                sessionID: sessionID
            ))
        }
        reset()
        WatchConnector.shared.workoutRecordingDidEnd()
    }

    /// Removes the active-energy samples this recording wrote after the workout's moved end (a night
    /// left running): the saved workout no longer covers them, yet they would still fill the Move
    /// ring. Only this app's samples that start in that time go; one that straddles the end stays, and
    /// what can't be removed stays too.
    private func deleteEnergySamples(from start: Date, to end: Date) async {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate),
        ])
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            healthStore.deleteObjects(of: HKQuantityType(.activeEnergyBurned), predicate: predicate) { _, _, _ in continuation.resume() }
        }
    }

    /// Saves the workout and returns only its (Sendable) id and numbers, so the non-Sendable
    /// `HKWorkout` never crosses into the main actor.
    nonisolated private static func finishedWorkout(of builder: HKLiveWorkoutBuilder) async throws -> SavedWorkout? {
        // Typed as optional so this compiles whether the SDK's async variant returns `HKWorkout` or `HKWorkout?`.
        let workout: HKWorkout? = try await builder.finishWorkout()
        guard let workout else { return nil }
        let beatsPerMinute = HKUnit.count().unitDivided(by: HKUnit.minute())
        return SavedWorkout(
            id: workout.uuid,
            averageHeartRate: workout.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: beatsPerMinute),
            activeEnergy: workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: HKUnit.kilocalorie())
        )
    }

    /// After a Finish tapped here: the end the phone gives the workout, when its snapshot brings it
    /// within `WatchRecordingEnd.phoneEndWait` (nil otherwise: the session's end counts).
    private func phoneEndAfterFinishHere() async -> Date? {
        guard let id = sessionID else { return nil }
        let deadline = Date().addingTimeInterval(WatchRecordingEnd.phoneEndWait)
        // An end from before this recording began (an earlier part of a continued workout) isn't it.
        let recordingStart = builder?.startDate ?? recordingStartedAt
        while Date() < deadline {
            if let phoneEnd = WatchRecordingEnd.phoneEnd(for: id, in: WatchConnector.shared.snapshot, recordingStart: recordingStart) { return phoneEnd }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return nil
    }

    private func workoutMetadata() -> [String: Any] {
        var metadata: [String: Any] = [:]
        if let configuration = session?.workoutConfiguration {
            switch configuration.locationType {
            case .indoor: metadata[HKMetadataKeyIndoorWorkout] = true
            case .outdoor: metadata[HKMetadataKeyIndoorWorkout] = false
            default: break
            }
        }
        if let sessionID { metadata[HealthMetadataKey.sessionID] = sessionID.uuidString }
        if let title, !title.isEmpty { metadata[HealthMetadataKey.workoutTitle] = title }
        return metadata
    }

    /// Safety net in case the session never reports `.ended`.
    private func scheduleFinalizeFallback(token: Int) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard let self, self.attempt == token, self.phase == .ending, !self.isFinalizing else { return }
            await self.finalize(endDate: self.endRequestedAt ?? Date())
        }
    }

    private func reset() {
        stopMetricsLoop()
        session?.delegate = nil
        builder?.delegate = nil
        session = nil
        builder = nil
        phase = .idle
        sessionID = nil
        title = nil
        recordingStartedAt = nil
        phoneStartedAt = nil
        endRequestedAt = nil
        discardOnEnd = false
        requestedEnd = nil
        waitsForPhoneEnd = false
        isFinalizing = false
        RecoveryInfo.clear()
    }

    // MARK: Live metrics

    /// Sends now, then as often as `LiveMetricsCadence` says: quick while the phone shows the
    /// numbers (`WatchLiveState.wantsLiveMetrics`, read on every pass), seldom while it doesn't.
    private func startMetricsLoop() {
        metricsTask?.cancel()
        // The first message tells the phone that the watch records this workout: at once.
        sendLiveMetrics()
        metricsTask = Task { [weak self] in
            while !Task.isCancelled {
                let wanted = WatchConnector.shared.live?.wantsLiveMetrics ?? true
                try? await Task.sleep(for: .seconds(wanted ? LiveMetricsCadence.minimumGap : LiveMetricsCadence.background))
                guard !Task.isCancelled, let self else { return }
                self.sendLiveMetricsIfDue()
            }
        }
    }

    private func stopMetricsLoop() {
        metricsTask?.cancel()
        metricsTask = nil
    }

    /// The phone shows the live numbers again (`wantsLiveMetrics` turned true): one message now, and
    /// the quick cadence from here.
    func metricsWanted() {
        guard phase.isActive, metricsTask != nil else { return }
        startMetricsLoop()
    }

    private func sendLiveMetricsIfDue(now: Date = Date()) {
        guard phase.isActive else { return }
        let wanted = WatchConnector.shared.live?.wantsLiveMetrics ?? true
        let since = lastMetricsSentAt.map { now.timeIntervalSince($0) } ?? .infinity
        let slack = LiveMetricsCadence.slack
        let due: Bool
        if wanted {
            let beats = freshHeartRate(at: now).map { Int($0.rounded()) }
            let changed = beats != lastSentBeats || (activeEnergy ?? 0) - (lastSentEnergy ?? 0) >= 1
            due = since >= LiveMetricsCadence.maximumSilence - slack || (changed && since >= LiveMetricsCadence.minimumGap - slack)
        } else {
            due = since >= LiveMetricsCadence.background - slack
        }
        if due { sendLiveMetrics(now: now) }
    }

    private func sendLiveMetrics(now: Date = Date()) {
        guard phase.isActive else { return }
        let beats = freshHeartRate(at: now)
        WatchConnector.shared.send(WatchMetrics(
            heartRate: beats,
            averageHeartRate: averageHeartRate,
            activeEnergy: activeEnergy,
            sessionID: sessionID
        ))
        lastMetricsSentAt = now
        lastSentBeats = beats.map { Int($0.rounded()) }
        lastSentEnergy = activeEnergy
    }

    // MARK: Crash recovery

    private func persistRecoveryInfo() {
        RecoveryInfo.save(sessionID: sessionID, title: title)
    }

    /// Reattaches to a workout session that was running when the app was terminated.
    func recoverActiveWorkout() {
        guard phase == .idle else { return }
        attempt += 1
        let token = attempt
        phase = .starting
        recordingStartedAt = Date()
        healthStore.recoverActiveWorkoutSession { @Sendable recovered, error in
            let message = error?.localizedDescription
            Task { @MainActor in
                WorkoutManager.shared.finishRecovery(recovered, errorMessage: message, token: token)
            }
        }
    }

    private func finishRecovery(_ recovered: HKWorkoutSession?, errorMessage: String?, token: Int) {
        guard attempt == token, phase == .starting, session == nil else { return }
        guard let recovered else {
            if let errorMessage { lastError = errorMessage }
            reset()
            return
        }
        let recoveredBuilder = recovered.associatedWorkoutBuilder()
        if recoveredBuilder.dataSource == nil {
            recoveredBuilder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: recovered.workoutConfiguration)
        }
        recovered.delegate = self
        recoveredBuilder.delegate = self
        session = recovered
        builder = recoveredBuilder
        let info = RecoveryInfo.load()
        sessionID = info.sessionID ?? sessionID
        title = info.title ?? title
        if let sessionID { recordedSessionIDs.insert(sessionID) }
        recordingStartedAt = recovered.startDate ?? recordingStartedAt
        switch recovered.state {
        case .paused:
            phase = .paused
            startMetricsLoop()
        case .ended, .stopped:
            phase = .running
            end(discard: false)
        default:
            phase = .running
            startMetricsLoop()
        }
    }
}

// MARK: - HealthKit delegates (called on HealthKit's queues)

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        let id = ObjectIdentifier(workoutSession)
        Task { @MainActor in
            self.sessionDidChange(id, to: toState, at: date)
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let id = ObjectIdentifier(workoutSession)
        let message = error.localizedDescription
        Task { @MainActor in
            self.sessionDidFail(id, message: message)
        }
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let reading = LiveReading(builder: workoutBuilder)
        let id = ObjectIdentifier(workoutBuilder)
        Task { @MainActor in
            self.apply(reading, builderID: id)
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}

/// How often the live heart rate and energy go to the phone. While it shows them: when the rounded
/// heart rate changes or the energy rises by a kilocalorie, at most every `minimumGap` and at least
/// every `maximumSilence`. While it doesn't: every `background`. The watch's final numbers don't
/// wait for any of this.
private enum LiveMetricsCadence {
    static let minimumGap: TimeInterval = 5
    static let maximumSilence: TimeInterval = 15
    static let background: TimeInterval = 30
    /// A pass that wakes a moment early still counts.
    static let slack: TimeInterval = 0.25
}

/// A saved workout's id and its own numbers, handed to the main actor (`HKWorkout` isn't Sendable).
private struct SavedWorkout: Sendable {
    var id: UUID
    var averageHeartRate: Double?
    var activeEnergy: Double?
}

/// Current values read from the builder on HealthKit's queue, handed to the main actor.
private struct LiveReading: Sendable {
    var heartRate: Double?
    /// When the latest heart-rate sample was measured.
    var heartRateAt: Date?
    var averageHeartRate: Double?
    var activeEnergy: Double?

    init(builder: HKLiveWorkoutBuilder) {
        let beatsPerMinute = HKUnit.count().unitDivided(by: HKUnit.minute())
        if let statistics = builder.statistics(for: HKQuantityType(.heartRate)) {
            heartRate = statistics.mostRecentQuantity()?.doubleValue(for: beatsPerMinute)
            heartRateAt = statistics.mostRecentQuantityDateInterval()?.end
            averageHeartRate = statistics.averageQuantity()?.doubleValue(for: beatsPerMinute)
        }
        if let statistics = builder.statistics(for: HKQuantityType(.activeEnergyBurned)) {
            activeEnergy = statistics.sumQuantity()?.doubleValue(for: HKUnit.kilocalorie())
        }
    }
}

/// Which George session a running recording belongs to, kept on disk for crash recovery.
private enum RecoveryInfo {
    static let sessionIDKey = "george.workout.sessionID"
    static let titleKey = "george.workout.title"

    static func save(sessionID: UUID?, title: String?) {
        let defaults = UserDefaults.standard
        defaults.set(sessionID?.uuidString, forKey: sessionIDKey)
        defaults.set(title, forKey: titleKey)
    }

    static func load() -> (sessionID: UUID?, title: String?) {
        let defaults = UserDefaults.standard
        let id = defaults.string(forKey: sessionIDKey).flatMap { UUID(uuidString: $0) }
        return (id, defaults.string(forKey: titleKey))
    }

    static func clear() {
        save(sessionID: nil, title: nil)
    }
}
