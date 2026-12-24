#if !os(watchOS)
import Foundation
import CoreData
import SwiftData
import Observation
import BinisoftKit
import GeorgeCore
#if os(macOS)
import AppKit
import Security
#else
import UIKit
#endif

// Thalia exchange (Binisoft exchange v1, docs/THALIA.md): George writes its finished workouts as small
// JSON files into the shared App Group on this device; Thalia reads them. Never on the Watch, never
// from the demo, preview or in-memory store, never anything from Apple Health.

/// The App Group side: folder, entitlement check, Darwin notification, Thalia's catalog.
enum ThaliaExchange {
    /// `<App Group>/George` – nil without the App Group (unsigned builds) and, on the Mac, without the
    /// entitlement. Call off the main thread.
    static func appFolder() -> URL? {
        guard let group = AppIdentifiers.main.sharedAppGroup else { return nil }
        #if os(macOS)
        guard hasAppGroupEntitlement(group) else { return nil }
        #endif
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return root.appendingPathComponent(ThaliaExport.appName, isDirectory: true)
    }

    /// Thalia's catalog next to George's folder; nil until Thalia wrote it on this device.
    static func catalog(appFolder: URL) -> ExchangeCatalog? {
        let thalia = appFolder.deletingLastPathComponent().appendingPathComponent("Thalia", isDirectory: true)
        let url = BinisoftExchange.exchangeFolder(appFolder: thalia).appendingPathComponent(BinisoftExchange.catalogFileName)
        guard let data = try? Data(contentsOf: url), case .success(let catalog) = ExchangeReader.catalog(data) else { return nil }
        return catalog
    }

    /// After a write: Thalia may look right away (it also reads on launch, in the foreground and every 5 minutes).
    static func postChanged() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(BinisoftExchange.changedNotification as CFString), nil, nil, true)
    }

    #if os(macOS)
    /// Does the signed app really have the group? Without it macOS may ask about other apps' data.
    /// Off the main thread, not during launch.
    static func hasAppGroupEntitlement(_ group: String) -> Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let value = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil)
        return (value as? [String])?.contains(group) ?? false
    }
    #endif
}

/// What one sync writes, as plain values built on the main actor from the synced store.
struct ThaliaSnapshot: Sendable {
    /// A finished workout and its stored content: which parts were performed is read by the writer,
    /// off the main thread (`ThaliaParts(stored:)`).
    struct Workout: Sendable {
        var workout: ThaliaWorkout
        var contentData: Data?
    }

    var enabled: Bool
    var workouts: [Workout]
    var templates: [ThaliaTemplate]
    /// The kinds of all finished free workouts (no template) – one `frei-<kind>` ref each in `source.json`.
    var freeKinds: [String]
    var appVersion: String
    var now: Date
    var timeZone: TimeZone
    /// The George-only fitness score per day (`FitnessScoreModel.exchangeDays`: past days frozen as first
    /// delivered). Never the full score – it holds Apple Health values.
    var fitness: [FitnessDayFacts] = []
}

struct ThaliaWriteResult: Sendable {
    /// The App Group folder exists on this device (signed build with the group).
    var available: Bool
    /// A file was written or deleted.
    var wrote: Bool
    var catalog: ExchangeCatalog?
}

/// Writes off the main thread, one sync at a time.
actor ThaliaWriter {
    private var folderChecked = false
    private var folder: URL?

    private func appFolder() -> URL? {
        if !folderChecked {
            folder = ThaliaExchange.appFolder()
            folderChecked = true
            if folder == nil { AppLog.info("Thalia: no App Group on this device – nothing is written", category: "thalia") }
        }
        return folder
    }

    /// Whether the exchange is there and Thalia's catalog, without writing.
    func status() -> ThaliaWriteResult {
        guard let folder = appFolder() else { return ThaliaWriteResult(available: false, wrote: false, catalog: nil) }
        return ThaliaWriteResult(available: true, wrote: false, catalog: ThaliaExchange.catalog(appFolder: folder))
    }

    func write(_ snapshot: ThaliaSnapshot) -> ThaliaWriteResult {
        guard let folder = appFolder() else { return ThaliaWriteResult(available: false, wrote: false, catalog: nil) }
        let zone = snapshot.timeZone
        let today = ExchangeDate.day(snapshot.now, timeZone: zone)
        var wrote = false
        do {
            // Switched off counts as "nothing there": days that had a file get "facts":[].
            var facts: [String: [ExchangeFact]] = [:]
            if snapshot.enabled {
                let workouts = snapshot.workouts.map { entry in
                    var workout = entry.workout
                    workout.parts = ThaliaParts(stored: entry.contentData)
                    return workout
                }
                facts = ThaliaExport.factsByDay(workouts, fitness: snapshot.fitness, today: today, timeZone: zone)
            }
            if try ThaliaExchangeWriter.sync(facts, source: ThaliaExport.source, appFolder: folder, today: today,
                                             now: snapshot.now, timeZone: zone) {
                wrote = true
            }
            if snapshot.enabled,
               try ThaliaExchangeWriter.syncSource(refs: ThaliaExport.refs(snapshot.templates, freeKinds: snapshot.freeKinds),
                                                   source: ThaliaExport.source,
                                                   app: ThaliaExport.appName, appVersion: snapshot.appVersion,
                                                   appFolder: folder, today: today, now: snapshot.now, timeZone: zone) {
                wrote = true
            }
        } catch {
            AppLog.warning("Thalia: writing failed – \(error.localizedDescription)", category: "thalia")
        }
        if wrote {
            ThaliaExchange.postChanged()
            AppLog.info("Thalia: exchange files updated", category: "thalia")
        }
        return ThaliaWriteResult(available: true, wrote: wrote, catalog: ThaliaExchange.catalog(appFolder: folder))
    }
}

/// Keeps the exchange files up to date: about 2 s after George saves, right after an iCloud import,
/// in the foreground and when the day changes. Settings → iCloud & Backups → Thalia.
@MainActor
@Observable
final class ThaliaSync {
    /// Settings → iCloud & Backups → Thalia → "Send to Thalia". Synced (settings extras), so every device writes the same.
    var isEnabled: Bool {
        get { store.settings.extras.bool(SettingsExtras.Key.thaliaDeliver) ?? true }
        set {
            guard newValue != isEnabled else { return }
            store.settings.extras.set(newValue, for: SettingsExtras.Key.thaliaDeliver)
            store.save()
            schedule(after: .milliseconds(300))
        }
    }
    /// When George last wrote a file on this device.
    private(set) var lastWritten: Date?
    /// Thalia's catalog on this device (nil until Thalia wrote one).
    private(set) var catalog: ExchangeCatalog? = nil
    /// False in demo/preview/in-memory launches and where the App Group is missing.
    private(set) var isAvailable: Bool

    @ObservationIgnored private let store: GeorgeStore
    @ObservationIgnored private let isRealStore: Bool
    @ObservationIgnored private let writer = ThaliaWriter()
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var started = false
    /// The muscle analytics (each exercise's muscles, for the workouts' load) and the fitness score (its
    /// George-only days), once `connect` was called. Without them the files carry neither.
    @ObservationIgnored private weak var muscles: MuscleAnalytics?
    @ObservationIgnored private weak var fitness: FitnessScoreModel?

    init(store: GeorgeStore, mode: StorageMode, launch: LaunchOptions) {
        self.store = store
        let defaults = UserDefaults.standard
        lastWritten = defaults.object(forKey: Prefs.thaliaLastWritten) as? Date
        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        switch mode {
        // Only the synced store: a device whose iCloud store failed (local only) may hold stale data and
        // would remove workouts in Thalia that other devices delivered.
        case .iCloud: isRealStore = !launch.isDemo && !isPreview
        case .local, .memory, .demo: isRealStore = false
        }
        isAvailable = isRealStore
    }

    /// 1.1.0 kept the switch on the device; carry a "switched off" over into the synced settings once.
    private func migrateDeviceSwitch() {
        let defaults = UserDefaults.standard
        guard let old = defaults.object(forKey: Prefs.thaliaDeliver) as? Bool else { return }
        defaults.removeObject(forKey: Prefs.thaliaDeliver)
        if !old, store.settings.extras.bool(SettingsExtras.Key.thaliaDeliver) == nil {
            store.settings.extras.set(false, for: SettingsExtras.Key.thaliaDeliver)
            store.save()
        }
    }

    /// Starts watching for changes; the first sync runs a few seconds after launch.
    func start() {
        guard isRealStore, !started else { return }
        started = true
        migrateDeviceSwitch()
        observeRevision()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil,
                                            queue: .main) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, event.endDate != nil else { return }
            MainActor.assumeIsolated { self?.schedule() }
        })
        #if os(macOS)
        let foreground = NSApplication.didBecomeActiveNotification
        #else
        let foreground = UIApplication.willEnterForegroundNotification
        #endif
        for name in [foreground, Notification.Name.NSCalendarDayChanged, Notification.Name.NSSystemTimeZoneDidChange] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.schedule() }
            })
        }
        schedule(after: .seconds(5))
    }

    /// The load of each workout (hard sets, volume, per muscle) and the George-only fitness score per day
    /// go into the files from the next sync on (call right after `start()`); a new score day writes again.
    func connect(muscles: MuscleAnalytics, fitness: FitnessScoreModel) {
        self.muscles = muscles
        self.fitness = fitness
        guard isRealStore else { return }
        observeFitness()
    }

    private func observeFitness() {
        guard let fitness else { return }
        withObservationTracking {
            _ = fitness.exchangeRevision
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.schedule()
                self?.observeFitness()
            }
        }
    }

    /// Saves that change something move the store's counters (iCloud imports too, see
    /// `CloudImportRefresher`): finished workouts move `historyRevision`, templates (Thalia's links)
    /// move `revision`. A running workout's sets move neither.
    private func observeRevision() {
        withObservationTracking {
            _ = store.historyRevision
            _ = store.revision
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.schedule()
                self?.observeRevision()
            }
        }
    }

    /// Debounced: bursts of saves and imports end in one sync.
    func schedule(after delay: Duration = .seconds(2)) {
        guard isRealStore else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.run()
        }
    }

    private func run() async {
        let snapshot = await makeSnapshot()
        // Nothing here and no iCloud import on this install yet (a new install): the store may still be
        // filling, so the days Thalia has aren't emptied until the first import came in. Settings still
        // learns whether Thalia is there and what it offers.
        let holds = snapshot.workouts.isEmpty && UserDefaults.standard.double(forKey: Prefs.lastCloudImport) == 0
        let result: ThaliaWriteResult
        if holds {
            result = await writer.status()
        } else {
            result = await writer.write(snapshot)
        }
        isAvailable = result.available
        catalog = result.catalog
        if result.wrote {
            lastWritten = snapshot.now
            UserDefaults.standard.set(snapshot.now, forKey: Prefs.thaliaLastWritten)
        }
    }

    /// Finished workouts of the last 62 days and all templates, from the synced store.
    private func makeSnapshot() async -> ThaliaSnapshot {
        let now = Date()
        let oldest = now.addingTimeInterval(-Double(BinisoftExchange.keepDays + 2) * 86_400)
        let loads = await workoutLoads(from: oldest)
        // Only the last weeks' workouts. Their content goes along as stored bytes (whether a part was
        // performed decides the facts) and is decoded by the writer, off the main thread.
        let sessions = store.fetchSessions(datedFrom: oldest).filter { $0.status.isPerformed }
        var templateNames = FetchDescriptor<WorkoutTemplate>()
        templateNames.propertiesToFetch = [\.id, \.name]
        let templates = (try? store.context.fetch(templateNames)) ?? []
        let names = Dictionary(templates.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        // Every kind of free workout George has (not only the last weeks'), so Thalia can offer
        // "frei-tennis" before the next tennis session arrives.
        var free = FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.templateID == nil })
        free.propertiesToFetch = [\.kindRaw, \.statusRaw]
        let freeKinds = Set(((try? store.context.fetch(free)) ?? []).filter { $0.status.isPerformed }.map(\.kindRaw))
        let workouts: [ThaliaSnapshot.Workout] = sessions.compactMap { session in
            let end = session.endedAt ?? session.date
            guard end >= oldest else { return nil }
            let workout = ThaliaWorkout(
                id: session.id,
                title: session.title,
                templateID: session.templateID,
                templateTitle: session.templateID.flatMap { names[$0] } ?? session.templateName,
                endedAt: end,
                isFinished: session.status.isPerformed,
                // Watch workouts are in the synced store once George's own sync brought them here.
                source: session.recordedOnWatch ? .watch : .george,
                kind: session.kindRaw,
                // The duration George shows: active time, pauses excluded.
                activeSeconds: session.durationSeconds,
                // Only a real rating: an untouched "Log Activity" default is no rating
                // (`ThaliaExport.reportedEffort`).
                effort: ThaliaExport.reportedEffort(stored: session.effort, kind: session.kind,
                                                    setCount: session.setCount, hasTemplate: session.templateID != nil),
                energyBefore: ThaliaExport.reportedEnergyBefore(session.energyBefore),
                load: loads[session.id]
            )
            return ThaliaSnapshot.Workout(workout: workout, contentData: session.contentData)
        }
        return ThaliaSnapshot(
            enabled: isEnabled,
            workouts: workouts,
            templates: templates.map { ThaliaTemplate(id: $0.id, title: $0.name) },
            freeKinds: freeKinds.sorted(),
            appVersion: AppVersion.main.marketing,
            now: now,
            timeZone: .current,
            fitness: (fitness?.exchangeDays ?? []).map(\.facts)
        )
    }

    /// Each George workout's load since `oldest` – the same events as Progress and freshness
    /// (`MuscleAnalytics`: its effort ratings and each exercise's muscles), George's own records only,
    /// no other sports from Apple Health. Empty until `connect` was called.
    private func workoutLoads(from oldest: Date) async -> [UUID: ThaliaWorkoutLoad] {
        guard let muscles else { return [:] }
        let history = SessionHistory.shared
        if !history.isReady(store) { await history.prewarm(store).value }
        let records = history.records(store).filter { $0.date >= oldest.addingTimeInterval(-86_400) }
        guard !records.isEmpty else { return [:] }
        return ThaliaWorkoutLoad.byWorkout(records, effort: { history.effort(of: $0) },
                                           contributions: { muscles.contributions(for: $0) })
    }

    /// The Thalia measures (from Thalia's catalog on this device) that count this template's workouts
    /// – and its cardio parts (`app:george:cardio=…`, Thalia after 1.11.0, docs/THALIA.md).
    func measures(countingTemplate id: UUID) -> [ExchangeCatalog.MeasureEntry] {
        guard let catalog else { return [] }
        return catalog.measures(linkedTo: ThaliaExport.workoutLink(templateID: id))
            + catalog.measures(linkedTo: ThaliaExport.cardioLink(templateID: id))
    }
}
#endif
