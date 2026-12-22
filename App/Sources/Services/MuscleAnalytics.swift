import Foundation
import Observation
import SwiftUI
import CoreData
import BinisoftKit
import GeorgeCore

/// Builds muscle-level analytics (freshness, muscular load, sets/volume per muscle) from the
/// workout log, resolving muscles through the exercise library. Cached per store revision, profile
/// (recovery scale and load band) and – with "Count other sports" on – the Apple Health workouts.
@MainActor
@Observable
final class MuscleAnalytics {
    private let store: GeorgeStore
    private let library: ExerciseLibrary
    /// Apple Health workouts (tennis, runs …) – nil in the tour's practice store.
    private let health: HealthKitManager?

    /// Everything the engine is built from; views use it as their `.task(id:)` so they recompute
    /// exactly when the analytics change.
    struct EngineKey: Hashable {
        /// The history index's version: moves only when performed workouts really changed (not with
        /// template edits, plans, settings or a running workout's sets).
        var revision: Int
        var libraryCount: Int
        var firstWeekday: Int
        /// The engine's days and weeks are in it: after travelling, load falls on the local days.
        var timeZone: TimeZone
        var setCeiling: Double
        var recoveryScale: Double
        var bandLow: Double
        var bandHigh: Double
        var countsOtherSports: Bool
        var healthVersion: Int
    }

    /// The engine last built and the key it was built for (always a pair).
    @ObservationIgnored private var cachedEngine: MuscleEngine?
    @ObservationIgnored private var cachedKey: EngineKey?
    /// The key of the engine last installed: observed, so a card that got an older engine (or none)
    /// from `engineIfReady()` redraws when the build lands.
    private(set) var readyEngineKey: EngineKey?
    /// The build `engineIfReady()` started off the main thread, and its key: one build per key.
    @ObservationIgnored private var building: Task<Void, Never>?
    @ObservationIgnored private var buildingKey: EngineKey?
    /// Settings → Workouts → "Count other sports in muscle recovery", mirrored so views refresh when it's switched.
    private(set) var countsOtherSports = CoachPrefs.countOtherSports
    @ObservationIgnored private var defaultsObserver: NSObjectProtocol?
    /// Set once the launch's history build (`SessionHistory.prewarm`) ended: observed, so cards that
    /// waited for it redraw.
    private var waitedForHistory = false
    @ObservationIgnored private var waitingForHistory: Task<Void, Never>?

    init(store: GeorgeStore, library: ExerciseLibrary, health: HealthKitManager? = nil) {
        self.store = store
        self.library = library
        self.health = health
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let value = CoachPrefs.countOtherSports
                if value != self.countsOtherSports { self.countsOtherSports = value }
            }
        }
    }

    deinit {
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
    }

    /// Which muscles an exercise trains: library primary (1) + secondary (0.5), the item's own
    /// muscle list overriding the library's primary muscles.
    func contributions(for item: WorkoutItem) -> [MuscleContribution] {
        library.contributions(for: item)
    }

    /// Whether the history may be read now: it is built (`SessionHistory.isReady`), or the launch's
    /// build off the main thread ended. Until then Today's cards show a placeholder instead of
    /// building the whole history on the main thread at the first frame (the engine and `engineKey`
    /// read it); they redraw when it's in.
    var historyIsReady: Bool {
        if waitedForHistory || SessionHistory.shared.isReady(store) { return true }
        if waitingForHistory == nil {
            waitingForHistory = Task { [weak self] in
                guard let store = self?.store else { return }
                await SessionHistory.shared.prewarm(store).value
                self?.waitedForHistory = true
            }
        }
        return false
    }

    var engineKey: EngineKey {
        let profile = store.profile
        let band = profile.loadRatioBand
        let countsOtherSports = health != nil && self.countsOtherSports
        return EngineKey(
            revision: SessionHistory.shared.version(store),
            libraryCount: library.catalog.exercises.count,
            firstWeekday: store.settings.weekStartsOn,
            timeZone: store.calendar.timeZone,
            setCeiling: Double(profile.weeklySets.upperBound),
            // Recovery takes a little longer with age (Settings → Your Training → Your Profile).
            recoveryScale: profile.recoveryScale,
            bandLow: band.lowerBound,
            bandHigh: band.upperBound,
            countsOtherSports: countsOtherSports,
            healthVersion: countsOtherSports ? (health?.workoutsVersion ?? 0) : 0
        )
    }

    /// The engine for the current key, built here on the main thread when it isn't (detail screens,
    /// live mode). Cards that can wait use `engineIfReady()`.
    var engine: MuscleEngine {
        let key = engineKey
        if let cachedEngine, cachedKey == key { return cachedEngine }
        let engine = inputs(for: key).build()
        install(engine, for: key)
        return engine
    }

    /// The engine when it is built for the current key. Otherwise starts the build off the main
    /// thread (one per key) and returns the engine built before – or nil, also while the history is
    /// still read at launch; the caller redraws when the new one is in. For cards on Today and
    /// Muscles, so a new workout or a changed setting never rebuilds the engine inside a redraw.
    func engineIfReady() -> MuscleEngine? {
        _ = readyEngineKey
        guard historyIsReady else { return nil }
        let key = engineKey
        if let cachedEngine, cachedKey == key { return cachedEngine }
        if buildingKey != key { startBuild(for: key) }
        return cachedEngine
    }

    private func startBuild(for key: EngineKey) {
        building?.cancel()
        buildingKey = key
        let inputs = self.inputs(for: key)
        building = Task { [weak self] in
            let engine = await Task.detached(priority: .userInitiated) { inputs.build() }.value
            guard let self, !Task.isCancelled else { return }
            self.building = nil
            self.buildingKey = nil
            // Kept only while it is still the engine asked for (the main thread may have built it
            // meanwhile); a key that moved on starts its own build at the next ask.
            guard self.cachedKey != key, self.engineKey == key else { return }
            self.install(engine, for: key)
        }
    }

    private func install(_ engine: MuscleEngine, for key: EngineKey) {
        cachedEngine = engine
        cachedKey = key
        if readyEngineKey != key { readyEngineKey = key }
    }

    /// What the engine is made of, read on the main actor as plain values: the records, their effort
    /// ratings, each exercise's muscles (resolved once per exercise through the library), other sports.
    private func inputs(for key: EngineKey) -> EngineInputs {
        let history = SessionHistory.shared
        let records = history.records(store)
        var efforts: [UUID: Int] = [:]
        var muscles: [ContributionKey: [MuscleContribution]] = [:]
        for record in records {
            let effort = history.effort(of: record.id)
            if effort != 0 { efforts[record.id] = effort }
            // Only items with a done set become events (`MuscleEngine.events`).
            for item in record.content.allItems where item.sets.contains(where: \.isDone) {
                let itemKey = ContributionKey(item)
                if muscles[itemKey] == nil { muscles[itemKey] = contributions(for: item) }
            }
        }
        // Other sports add load (recovery, muscular load) but never sets.
        let sports = key.countsOtherSports ? (health.map { SportLoad.events(from: $0.healthWorkouts) } ?? []) : []
        // A jump over the usual week only warns when a muscle got more than the profile's weekly target.
        return EngineInputs(records: records, efforts: efforts, contributions: muscles, sportEvents: sports,
                            calendar: store.calendar, recoveryScale: key.recoveryScale,
                            loadBand: key.bandLow...key.bandHigh, setCeiling: key.setCeiling)
    }

    func plannedLoad(_ content: WorkoutContent, kind: WorkoutKind) -> [MuscleGroup: Double] {
        MusclePlan.load(of: content, kind: kind, contributions: { [unowned self] in self.contributions(for: $0) })
    }

    /// Hard sets per muscle. Pass the workout's kind so stretch, yoga, mobility and cardio don't count as sets.
    func plannedSets(_ content: WorkoutContent, completedOnly: Bool, kind: WorkoutKind? = nil) -> [MuscleGroup: Double] {
        MusclePlan.sets(of: content, completedOnly: completedOnly, kind: kind, contributions: { [unowned self] in self.contributions(for: $0) })
    }

    /// 0…1 — how fresh the muscles a workout targets are right now.
    func readiness(of content: WorkoutContent, kind: WorkoutKind) -> Double {
        engine.readiness(for: plannedLoad(content, kind: kind))
    }

    /// Muscles a workout loads that aren't recovered yet, most fatigued first.
    func fatiguedTargets(of content: WorkoutContent, kind: WorkoutKind, minimumShare: Double = 0.1) -> [MuscleFreshness] {
        let load = plannedLoad(content, kind: kind)
        let total = load.values.reduce(0, +)
        guard total > 0 else { return [] }
        return load
            .filter { $0.value / total >= minimumShare }
            .map { engine.freshness(of: $0.key) }
            .filter { $0.status != .recovered }
            .sorted { $0.freshness < $1.freshness }
    }

    // MARK: Muscular load

    private struct LoadSummaryKey: Hashable {
        var group: MuscleGroup?
        var days: Int
        var day: Date
    }

    /// Load summaries of the current engine (`loadSummary(group:days:now:)`).
    @ObservationIgnored private var loadSummaries: (key: EngineKey, values: [LoadSummaryKey: LoadSummary])?

    /// The engine's muscular load (whole body or one muscle), kept per muscle, days and day while the
    /// engine stays the same: the load card, the muscle detail and every exercise's progression chip in
    /// live mode ask for the same ones on each redraw. It only depends on the day of `now`.
    func loadSummary(group: MuscleGroup? = nil, days: Int = 30, now: Date = Date()) -> LoadSummary {
        summary(of: engine, group: group, days: days, now: now)
    }

    /// `loadSummary` of the engine `engineIfReady()` has – nil until there is one.
    func readyLoadSummary(group: MuscleGroup? = nil, days: Int = 30, now: Date = Date()) -> LoadSummary? {
        engineIfReady().map { summary(of: $0, group: group, days: days, now: now) }
    }

    /// `engine` is always the cached one (`cachedKey` is its key).
    private func summary(of engine: MuscleEngine, group: MuscleGroup?, days: Int, now: Date) -> LoadSummary {
        guard let engineKey = cachedKey else { return engine.loadSummary(group: group, days: days, now: now) }
        let key = LoadSummaryKey(group: group, days: days, day: engine.calendar.startOfDay(for: now))
        var values = loadSummaries?.key == engineKey ? (loadSummaries?.values ?? [:]) : [:]
        if let hit = values[key] { return hit }
        let summary = engine.loadSummary(group: group, days: days, now: now)
        if values.count >= 64 { values.removeAll() }
        values[key] = summary
        loadSummaries = (key: engineKey, values: values)
        return summary
    }
}

/// What the muscle engine is built from, as plain values: built off the main thread by
/// `engineIfReady()`, on it by `engine` – the same way both times.
private struct EngineInputs: Sendable {
    var records: [SessionRecord]
    var efforts: [UUID: Int]
    var contributions: [ContributionKey: [MuscleContribution]]
    var sportEvents: [MuscleEvent]
    var calendar: Calendar
    var recoveryScale: Double
    var loadBand: ClosedRange<Double>
    var setCeiling: Double

    func build() -> MuscleEngine {
        let events = MuscleEngine.events(
            from: records,
            effort: { efforts[$0] ?? 0 },
            contributions: { contributions[ContributionKey($0)] ?? [] }
        )
        return MuscleEngine(events: events + sportEvents, calendar: calendar, recoveryScale: recoveryScale,
                            loadBand: loadBand, setCeiling: setCeiling)
    }
}

/// Everything `ExerciseLibrary.contributions(for:)` reads of an item – the library match (id, name,
/// kind) and the item's own muscles – so items alike share one lookup.
private struct ContributionKey: Hashable, Sendable {
    var exerciseID: String?
    var name: String
    var kind: WorkoutKind?
    var muscles: [String]

    init(_ item: WorkoutItem) {
        exerciseID = item.exerciseID
        name = item.name
        kind = item.kind
        muscles = item.muscles
    }
}

// MARK: - History index

/// The performed sessions as plain records, shared by the muscle engine, the Progress tab, exercise
/// history and "last time" lookups. Checked when `historyRevision` moves – only the workouts that are
/// new or changed since are decoded (`HistoryIndex`); the first build decodes on all cores, off the
/// main thread when it is prewarmed at launch (`prewarm`).
@MainActor
final class SessionHistory {
    static let shared = SessionHistory()

    private var index = HistoryIndex()
    private var cachedRevision = -1
    private var cachedStore: ObjectIdentifier?
    /// Moves whenever the records change (also when the index changes stores: never repeats).
    private var currentVersion = 0
    /// The build `prewarm` runs, one at a time.
    private var prewarming: (store: ObjectIdentifier, task: Task<Void, Never>)?

    /// Whether the index was built for `store`: `records` then reads it without a full build on the
    /// main thread (what changed since is decoded as always). Views that can wait show "Loading
    /// history…" until it is, awaiting `prewarm`.
    func isReady(_ store: GeorgeStore) -> Bool {
        cachedStore == ObjectIdentifier(store)
    }

    /// Builds the index off the main thread (the launch task): the stored values are read on the main
    /// actor, decoded in a detached task and installed if the history didn't move meanwhile (else it
    /// starts again, at most three times). `records` stays synchronous and correct all along – a caller
    /// that needs it earlier builds it on the main thread, as before. A build already running is
    /// shared; await the task's `value` to wait for it.
    @discardableResult
    func prewarm(_ store: GeorgeStore) -> Task<Void, Never> {
        let id = ObjectIdentifier(store)
        if let running = prewarming, running.store == id { return running.task }
        let task = Task {
            for _ in 0..<3 where !isReady(store) {
                if await buildOffMain(store) { break }
            }
            if prewarming?.store == id { prewarming = nil }
        }
        prewarming = (id, task)
        return task
    }

    /// One build from snapshots; false when the history moved while it decoded (nothing installed).
    private func buildOffMain(_ store: GeorgeStore) async -> Bool {
        let revision = store.historyRevision
        let stored = store.fetchPerformedSessions().map { session in
            StoredSession(stamp: session.historyStamp, record: session.record(content: WorkoutContent()),
                          effort: session.effort, contentData: session.contentData)
        }
        let entries = await Task.detached(priority: .userInitiated) { StoredSession.entries(stored) }.value
        // Built on the main thread meanwhile (a screen needed it): nothing to do.
        if isReady(store) { return true }
        guard store.historyRevision == revision else { return false }
        var built = HistoryIndex()
        built.update(to: entries.mapValues(\.stamp)) { _ in entries }
        index = built
        cachedStore = ObjectIdentifier(store)
        // The next read still compares the stamps once (without the content): a save meanwhile that
        // made a performed workout planned again didn't move the history – `contains` said no while
        // the index wasn't built.
        cachedRevision = -1
        currentVersion &+= 1
        return true
    }

    /// Performed sessions, oldest first.
    func records(_ store: GeorgeStore) -> [SessionRecord] {
        refresh(store)
        return index.records
    }

    /// Moves only when the records really changed – caches built from them key on it (a history
    /// bump that changed nothing costs one look at the stamps, no rebuild).
    func version(_ store: GeorgeStore) -> Int {
        refresh(store)
        return currentVersion
    }

    /// The effort rating (1–10, 0 = none) of a session in the last `records` result.
    func effort(of sessionID: UUID) -> Int { index.effort(of: sessionID) }

    /// Whether the session was performed when the index last looked (a save that makes it planned
    /// again still changes the history). False while the index belongs to another store.
    func contains(_ sessionID: UUID, in store: GeorgeStore) -> Bool {
        cachedStore == ObjectIdentifier(store) && index.contains(sessionID)
    }

    private func refresh(_ store: GeorgeStore) {
        let id = ObjectIdentifier(store)
        let revision = store.historyRevision
        if cachedRevision == revision, cachedStore == id { return }
        if cachedStore != id {
            index = HistoryIndex()
            currentVersion &+= 1
        }
        cachedStore = id
        cachedRevision = revision
        if index.isEmpty {
            // First build: one fetch with the content, decoded on all cores.
            let sessions = store.fetchPerformedSessions()
            let contents = WorkoutContent.decodeAll(sessions.map(\.contentData))
            var entries: [UUID: HistoryIndex.Entry] = [:]
            var stamps: [UUID: HistoryStamp] = [:]
            for (session, content) in zip(sessions, contents) {
                let stamp = session.historyStamp
                stamps[session.id] = stamp
                entries[session.id] = HistoryIndex.Entry(stamp: stamp, record: session.record(content: content), effort: session.effort)
            }
            if index.update(to: stamps, decode: { _ in entries }) { currentVersion &+= 1 }
            return
        }
        // Later: the stamps without the content; only new and changed workouts are read and decoded.
        let sessions = store.fetchPerformedSessions(scalarsOnly: true)
        var byID: [UUID: WorkoutSession] = [:]
        var stamps: [UUID: HistoryStamp] = [:]
        for session in sessions {
            byID[session.id] = session
            stamps[session.id] = session.historyStamp
        }
        let didChange = index.update(to: stamps) { changed in
            if changed.count > 32 {
                // Many at once (a big import): one fetch with the content instead of one per workout.
                for session in store.fetchPerformedSessions() { byID[session.id] = session }
            }
            let contents = WorkoutContent.decodeAll(changed.map { byID[$0]?.contentData })
            var entries: [UUID: HistoryIndex.Entry] = [:]
            for (sessionID, content) in zip(changed, contents) {
                guard let session = byID[sessionID] else { continue }
                entries[sessionID] = HistoryIndex.Entry(stamp: session.historyStamp, record: session.record(content: content), effort: session.effort)
            }
            return entries
        }
        if didChange { currentVersion &+= 1 }
    }
}

/// A performed workout as `SessionHistory.prewarm` reads it on the main actor: plain values and the
/// stored content, decoded off the main thread.
private struct StoredSession: Sendable {
    var stamp: HistoryStamp
    /// Without its content yet.
    var record: SessionRecord
    var effort: Int
    var contentData: Data?

    /// The history entries, the contents decoded on all cores (as the first build on the main thread).
    static func entries(_ sessions: [StoredSession]) -> [UUID: HistoryIndex.Entry] {
        let contents = WorkoutContent.decodeAll(sessions.map(\.contentData))
        var entries: [UUID: HistoryIndex.Entry] = [:]
        for (session, content) in zip(sessions, contents) {
            var record = session.record
            record.content = content
            entries[record.id] = HistoryIndex.Entry(stamp: session.stamp, record: record, effort: session.effort)
        }
        return entries
    }
}

// MARK: - Fresh after iCloud

/// Workouts that arrive through iCloud don't go through the store's saves: after every finished
/// import (debounced) this compares a cheap fingerprint of the store and moves only the counters the
/// import changed – the history for performed workouts, the data for plans, templates and settings,
/// `liveRevision` for a workout running on another device. A set ticked on the iPhone while the Mac
/// sits idle doesn't make the Mac rebuild its history, muscles or Today.
@MainActor
final class CloudImportRefresher {
    /// Posted after each import was looked at (the running workout checks whether it ended or moved
    /// to another device: `LiveWorkoutController.syncedStatusChanged`).
    static let didRefresh = Notification.Name("George.cloudImportRefreshed")

    private let store: GeorgeStore
    private var observer: NSObjectProtocol?
    private var pending: Task<Void, Never>?
    /// The store as the last import (or the launch) left it.
    private var fingerprint: SyncFingerprint?

    init(store: GeorgeStore) {
        self.store = store
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, let ended = event.endDate, event.succeeded else { return }
            // Restore asks first while this device may be behind iCloud (`RestoreCaution`).
            UserDefaults.standard.set(ended.timeIntervalSinceReferenceDate, forKey: Prefs.lastCloudImport)
            MainActor.assumeIsolated {
                // Welcome on a new device waits for the first import before it offers a sample program.
                self?.store.noteCloudImport()
                self?.scheduleBump()
            }
        }
        // Copies two devices made before they synced (settings, exercise notes, break weeks): merged
        // once at launch, then after every import. The fingerprint the first import is compared with.
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.store.resolveDuplicates()
            if self.fingerprint == nil { self.fingerprint = self.store.syncFingerprint() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private func scheduleBump() {
        pending?.cancel()
        pending = Task { [weak self] in
            // Imports come in bursts; the main context also needs a moment to merge them.
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self else { return }
            self.store.resolveDuplicates()
            let now = self.store.syncFingerprint()
            let change = now.changes(since: self.fingerprint)
            self.fingerprint = now
            self.store.bump(change)
            // Ended, deleted or continued elsewhere – also when no counter moved (sets merged in).
            NotificationCenter.default.post(name: Self.didRefresh, object: self.store)
            if !change.isEmpty {
                AppLog.info("iCloud import – refreshed \(Self.describe(change))", category: "sync")
                // A plan or workout from another device moves the training days: the reminders follow
                // even while no screen is up to see the revision move (in the background).
                if !LaunchOptions.current.isDemo { ReminderScheduler.scheduleSoon(store: self.store) }
            }
        }
    }

    private static func describe(_ change: StoreChange) -> String {
        var parts: [String] = []
        if change.contains(.history) { parts.append("history") }
        if change.contains(.data) { parts.append("data") }
        if change.contains(.live) { parts.append("running workout") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Colours

enum MusclePalette {
    /// Neutral fill for muscles without data.
    static let empty = Color.secondary.opacity(0.22)

    /// Single warm ramp for magnitudes (volume, load): light amber → red-orange.
    static func heat(_ value: Double) -> Color {
        guard value > 0 else { return empty }
        let t = max(0.08, min(1, value))
        let lo = (r: 247.0, g: 201.0, b: 107.0)
        let hi = (r: 232.0, g: 70.0, b: 30.0)
        return Color(
            red: (lo.r + (hi.r - lo.r) * t) / 255,
            green: (lo.g + (hi.g - lo.g) * t) / 255,
            blue: (lo.b + (hi.b - lo.b) * t) / 255
        )
    }

    /// Fills (body map, dots, bars): green → amber → red.
    static func freshness(_ status: FreshnessStatus) -> Color {
        switch status {
        // Dark mode: a deeper emerald and a warmer red, so a fresh body glows instead of shouting.
        case .recovered: return Color.dynamic(light: "#30D158", dark: "#2FBF71")
        case .fatigued: return Color.dynamic(light: "#FFB21A", dark: "#FFB547")
        case .depleted: return Color.dynamic(light: "#FF453A", dark: "#FF6248")
        }
    }

    /// Words in a freshness colour, readable on the card background.
    static func freshnessText(_ status: FreshnessStatus) -> Color {
        switch status {
        case .recovered: return Tone.goodText
        case .fatigued: return Tone.cautionText
        case .depleted: return Tone.badText
        }
    }

    static func load(_ status: LoadStatus) -> Color {
        switch status {
        case .calibrating: return .gray
        case .detraining: return Color(hex: "#F2A93B")
        case .peaking: return Color(hex: "#64D2FF")
        case .maintaining: return Color(hex: "#B4A9F5")
        case .productive: return Color(hex: "#30D158")
        case .fatigued: return Color(hex: "#FF7A45")
        case .overtraining: return Color(hex: "#FF3B30")
        }
    }

    /// Words in a load colour, readable on the card background.
    static func loadText(_ status: LoadStatus) -> Color {
        switch status {
        case .calibrating: return Ink.secondary
        case .detraining: return Tone.cautionText
        case .peaking: return Ink.primary
        case .maintaining: return Tone.calmText
        case .productive: return Tone.goodText
        case .fatigued: return Tone.cautionText
        case .overtraining: return Tone.badText
        }
    }
}

extension FreshnessStatus {
    /// Fill colour (maps, dots, bars).
    var color: Color { MusclePalette.freshness(self) }
    /// Colour for the status word.
    var textColor: Color { MusclePalette.freshnessText(self) }
    /// A symbol, so the status never relies on colour alone.
    var symbol: String {
        switch self {
        case .recovered: return "checkmark.circle.fill"
        case .fatigued: return "hourglass"
        case .depleted: return "exclamationmark.triangle.fill"
        }
    }
}

extension LoadStatus {
    /// Fill colour (gauge, chart points, status strip).
    var color: Color { MusclePalette.load(self) }
    /// Colour for the status word.
    var textColor: Color { MusclePalette.loadText(self) }
}

extension MuscleFreshness {
    /// "Ready now", "Ready in ~14 h", "Ready in ~2 days"
    var readyText: String {
        if hoursUntilRecovered <= 0.5 { return "Ready now" }
        if hoursUntilRecovered < 36 { return "Ready in ~\(Int(hoursUntilRecovered.rounded())) h" }
        return "Ready in ~\(Int((hoursUntilRecovered / 24).rounded())) days"
    }
}

extension LoadPoint {
    /// There is a usual week to compare with (not calibrating).
    var showsRatio: Bool { status != .calibrating && chronic > 0.01 }

    /// "150 %" – or the sets while there is no usual week yet.
    var headline: String {
        showsRatio ? "\(percentOfUsual) %" : "\(Int(acuteSets.rounded()))"
    }

    /// What the headline number is.
    var headlineCaption: String {
        showsRatio ? "of your usual week" : "sets in 7 days"
    }

    /// "52 sets in 7 days · usual ≈ 24 a week" – real sets (the % compares effort-weighted load).
    var detailLine: String {
        let sets = "\(Int(acuteSets.rounded())) sets in 7 days"
        guard usualSets > 0.01 else { return sets }
        return sets + " · usual ≈ \(Int(usualSets.rounded())) a week"
    }

    /// "80–130 %"
    var bandText: String {
        "\(Int((lowRatio * 100).rounded()))–\(Int((highRatio * 100).rounded())) %"
    }

    /// For VoiceOver and chart tooltips: "150 % of your usual week, fatigued".
    var spokenSummary: String {
        showsRatio
            ? "\(percentOfUsual) % of your usual week, \(status.displayName.lowercased())"
            : "\(Int(acuteSets.rounded())) sets in 7 days, \(status.displayName.lowercased())"
    }
}

extension TrainingProfile {
    /// "80–130 %" – the optimal load band of this profile.
    var loadBandText: String {
        "\(Int((loadRatioBand.lowerBound * 100).rounded()))–\(Int((loadRatioBand.upperBound * 100).rounded())) %"
    }
}
