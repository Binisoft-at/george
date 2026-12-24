import Foundation
import Observation
import BinisoftKit
import GeorgeCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// George's fitness score (GeorgeCore `FitnessScore`, "gfs-1"): the full score with everything this device
/// knows (George, Apple Health, Hera) and the George-only score (strength and consistency from George's own
/// records), for each of the last 62 days, computed off the main thread.
///
/// Where the values go:
/// - The full score is device-only: shown here, kept in Application Support (excluded from backup) and – on
///   iPhone, while Hera is set up and "Share with Hera" is on – written for Hera (`<group>/George/hera/fitness.json`).
/// - The George-only score may leave the device: its days (frozen once delivered) go to Thalia through the
///   exchange, behind Thalia's switch (`ThaliaSync`).
/// - Nothing goes into the synced store. Demo, preview and in-memory launches write nothing. The watch has none
///   of this.
@MainActor
@Observable
final class FitnessScoreModel {
    // MARK: Shown

    /// Today's full score (device-only).
    private(set) var full: FitnessScore.Result?
    /// Today's George-only score.
    private(set) var georgeOnly: FitnessScore.Result?
    /// Today's shown full score (smoothed).
    private(set) var today: FitnessScore.ShownDay?
    /// The full score's start (the first days' mean), kept across launches.
    private(set) var baseline: FitnessScore.Baseline?
    /// The full score's shown track, oldest first (the trend chart).
    private(set) var history: [FitnessScore.ShownDay] = []
    private(set) var georgeOnlyToday: FitnessScore.ShownDay?
    private(set) var georgeOnlyBaseline: FitnessScore.Baseline?
    private(set) var georgeOnlyHistory: [FitnessScore.ShownDay] = []
    /// The parts behind this week's change, largest first.
    private(set) var why: [FitnessScore.PartChange] = []
    /// The George-only days for Thalia: past days as first delivered, today fresh.
    private(set) var exchangeDays: [FitnessScore.ExchangeDay] = []
    /// Moves when `exchangeDays` changed (Thalia's sync listens).
    private(set) var exchangeRevision = 0
    /// The Planbasis's targets this week, this week against them and the last four weeks' share met.
    private(set) var planTargets: PlanBasisTargets.Weekly?
    private(set) var planWeek: PlanFit.Week?
    private(set) var planAdherence: Double?
    /// A computation is running (the first one shows "Working it out…").
    private(set) var isComputing = false
    /// When the score was last computed (nil until the first time; the kept days show meanwhile).
    private(set) var lastComputed: Date?
    /// "Share with Hera" (device-only, on by default).
    private(set) var sharesWithHera: Bool

    @ObservationIgnored let isDemo: Bool
    @ObservationIgnored private let store: GeorgeStore
    @ObservationIgnored private let health: HealthKitManager
    @ObservationIgnored private let sisters: SisterData
    /// Writes the device file and Hera's file: not for demo, preview or in-memory stores.
    @ObservationIgnored private let writesFiles: Bool
    @ObservationIgnored private var overview: FitnessScore.Overview?
    @ObservationIgnored private var stored = FitnessScoreCache()
    @ObservationIgnored private var computing: Task<Void, Never>?
    @ObservationIgnored private var again = false
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var started = false

    /// `mode`: the store's storage mode – files are written only for a stored (iCloud or local) store. nil:
    /// decided by the launch (demo writes nothing).
    init(store: GeorgeStore, health: HealthKitManager, sisters: SisterData, demo: Bool = false, mode: StorageMode? = nil) {
        self.store = store
        self.health = health
        self.sisters = sisters
        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        isDemo = demo || LaunchOptions.current.isDemo
        let stores: Bool
        switch mode {
        case .some(.memory), .some(.demo): stores = false
        default: stores = true
        }
        writesFiles = stores && !isDemo && !isPreview
        sharesWithHera = UserDefaults.standard.object(forKey: FitnessScoreModel.shareWithHeraKey) as? Bool ?? true
        if isDemo { applyDemo() }
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    // MARK: Reading

    /// The shown George-only score today (nil without one) – what may be shared.
    var georgeOnlyScore: Int? {
        guard georgeOnly?.hasScore == true else { return nil }
        return georgeOnlyToday?.shownScore ?? georgeOnly?.score
    }

    /// Today's shown full score; nil while there isn't enough data.
    var shownScore: Int? { full?.hasScore == true ? today?.shownScore : nil }
    var band: FitnessScore.Band? { shownScore.map(FitnessScore.Band.init(score:)) }
    /// Whole points since the start (the baseline); nil without both. From the shown, rounded numbers (score
    /// and start), so "79", "start 70" and "+9" always agree on the card, the detail and the Mac page.
    var changeSinceStart: Int? {
        guard let baseline, let score = shownScore else { return nil }
        return score - baseline.rounded
    }
    /// "Strength up 2 · Cardio down 1" – nil when nothing moved this week.
    var whyLine: String? { FitnessScore.whyLine(why) }
    /// The training goal the score weighs for.
    var goal: TrainingGoal { TrainingGoal(rawValue: store.settings.goalRaw) ?? .fitness }
    /// "Include body measurements" (synced setting, on by default).
    var includesBody: Bool { store.settings.extras.fitnessIncludesBody }
    /// George asked for Apple Health access on this device.
    var hasAskedHealth: Bool { health.isAvailable && UserDefaults.standard.bool(forKey: Prefs.healthAsked) }
    /// Apple Health has types George never asked for here (an update from 1.x added the score's): the
    /// score page offers Connect Apple Health again.
    private(set) var healthNeedsAsking = false
    var healthIsAvailable: Bool { health.isAvailable }

    // MARK: Switches

    static let shareWithHeraKey = "fitness.shareWithHera"

    /// "Share with Hera": off removes the file George wrote for Hera right away.
    func setSharesWithHera(_ value: Bool) {
        guard value != sharesWithHera else { return }
        sharesWithHera = value
        UserDefaults.standard.set(value, forKey: Self.shareWithHeraKey)
        #if os(iOS)
        syncHera()
        #endif
    }

    /// "Include body measurements" in the score (synced); recomputes.
    func setIncludesBody(_ value: Bool) {
        guard value != includesBody else { return }
        store.updateSettings { $0.extras.fitnessIncludesBody = value }
        schedule(after: .milliseconds(300))
    }

    /// The body inputs sheet: sex ("Not set" = nil) and typed height, waist and body fat (nil removes one).
    /// Returns false for a value outside its range (nothing saved then).
    @discardableResult
    func saveBodyInputs(sex: FitnessScore.Sex?, values: [FitnessScore.BodyField: Double?]) -> Bool {
        var extras = store.settings.extras
        var accepted = true
        extras.fitnessSex = sex
        for (field, value) in values {
            let old = extras.typedBody(field)?.value
            // An unchanged value keeps its date (so its age stays right).
            if let value, let old, abs(old - value) < 0.05 { continue }
            if !extras.setTypedBody(field, value) { accepted = false }
        }
        guard accepted else { return false }
        if extras != store.settings.extras {
            store.updateSettings { $0.extras = extras }
            schedule(after: .milliseconds(300))
        }
        return true
    }

    /// Asks for Apple Health access (the new score types included), then recomputes.
    func requestHealthAccess() async {
        await health.requestAuthorization()
        UserDefaults.standard.set(true, forKey: Prefs.healthAsked)
        healthNeedsAsking = await health.needsAuthorizationRequest()
        await health.loadSignals()
        await refresh()
    }

    // MARK: Lifecycle

    /// Loads the kept days, starts listening (workouts, settings, Apple Health, the sister apps, a new day,
    /// back in the app) and computes a few seconds after launch.
    func start() {
        guard !isDemo, !started else { return }
        started = true
        observeChanges()
        let center = NotificationCenter.default
        #if os(macOS)
        let active = NSApplication.didBecomeActiveNotification
        #else
        let active = UIApplication.didBecomeActiveNotification
        #endif
        observers.append(center.addObserver(forName: active, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Apple Health may have new values (VO2max, sleep) since.
                if let last = self.lastComputed, Date().timeIntervalSince(last) < 15 * 60 { return }
                self.schedule(after: .seconds(2))
            }
        })
        for name in [Notification.Name.NSCalendarDayChanged, Notification.Name.NSSystemTimeZoneDidChange] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.schedule(after: .seconds(1)) }
            })
        }
        let loadsFile = writesFiles
        Task { [weak self] in
            var cache: FitnessScoreCache?
            if loadsFile {
                cache = await Task.detached(priority: .utility) { FitnessScoreCache.load() }.value
            }
            guard let self else { return }
            if let cache, cache.scoreVersion == FitnessScore.version, self.lastComputed == nil {
                self.stored = cache
                self.apply(FitnessScore.Overview(today: ExchangeDate.day(Date(), timeZone: .current), full: cache.full,
                                                 georgeOnly: cache.georgeOnly, storedBaseline: cache.baseline,
                                                 storedGeorgeOnlyBaseline: cache.georgeOnlyBaseline,
                                                 storedExchange: cache.exchange), plan: nil)
            }
            self.schedule(after: .seconds(4))
        }
    }

    /// Workouts finished, logged, edited or synced and settings changes move the store's counters; Apple
    /// Health's workouts, signals and weight and the sister apps' files move theirs.
    private func observeChanges() {
        withObservationTracking {
            _ = store.historyRevision
            _ = store.revision
            _ = health.workoutsVersion
            _ = health.healthSignals
            _ = health.latestBodyMassKg
            _ = sisters.revision
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.schedule()
                self?.observeChanges()
            }
        }
    }

    /// Debounced: a burst of changes ends in one computation.
    func schedule(after delay: Duration = .seconds(2)) {
        guard !isDemo else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    /// Computes the 62 days again (off the main thread) and shows them. A call while one runs computes once
    /// more after it and waits for that.
    func refresh() async {
        guard !isDemo else { return }
        if let computing {
            again = true
            await computing.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.computeLoop()
        }
        computing = task
        await task.value
    }

    private func computeLoop() async {
        isComputing = true
        repeat {
            again = false
            await computeOnce()
        } while again
        isComputing = false
        computing = nil
    }

    private func computeOnce() async {
        if health.isAvailable { healthNeedsAsking = await health.needsAuthorizationRequest() }
        let now = Date()
        let calendar = store.calendar
        let history = SessionHistory.shared
        if !history.isReady(store) { await history.prewarm(store).value }
        let all = history.records(store)
        // The oldest day scored looks back 120 days.
        let oldest = calendar.addingDays(-(BinisoftExchange.keepDays + 130), to: calendar.startOfDay(for: now))
        let records = all.filter { $0.date >= oldest }
        var efforts: [UUID: Int] = [:]
        for record in records {
            let effort = history.effort(of: record.id)
            if effort != 0 { efforts[record.id] = effort }
        }
        let settings = store.settings
        let extras = settings.extras
        let goal = TrainingGoal(rawValue: settings.goalRaw) ?? .fitness
        // George's own weeks (no Apple Health): the weekly goal's adherence without a Planbasis.
        let weeks = store.streakSummary(healthEntries: [], now: now).history
        let goalWeeks = weeks.map {
            FitnessScore.GoalWeek(weekStart: $0.weekStart, goal: $0.goal, days: $0.effectiveDays, isBreak: $0.outcome == .excused)
        }
        let breaks = Set(weeks.filter { $0.outcome == .excused }.map(\.weekStart))
        let planFile = sisters.planBasis.file
        let george = FitnessScore.GeorgeData(
            records: records, efforts: efforts, goal: goal, includesBody: extras.fitnessIncludesBody,
            // George's own birth year (Settings → Your Training); Apple Health's comes with `health`.
            birthYear: settings.birthYear, sex: extras.fitnessSex, bodyMassKg: settings.bodyMassKg,
            bodyMassTyped: extras.bodyMassTyped, typedHeight: extras.typedBody(.height), typedWaist: extras.typedBody(.waist),
            typedBodyFat: extras.typedBody(.bodyFat), planBasis: planFile, goalWeeks: goalWeeks, breakWeeks: breaks,
            firstRecord: all.first?.date
        )
        let healthData = await health.fitnessData()
        let hera = sisters.heraDays
        let stored = self.stored
        let computed = await Task.detached(priority: .utility) {
            FitnessScoreModel.compute(george: george, health: healthData, hera: hera, now: now, calendar: calendar, stored: stored)
        }.value
        lastComputed = now
        apply(computed.overview, plan: computed.plan)
        sisters.setPlanProgress(week: computed.plan.week, adherence: computed.plan.adherence)
        let cache = FitnessScoreCache(overview: computed.overview)
        self.stored = cache
        if writesFiles {
            Task.detached(priority: .utility) { cache.save() }
            #if os(iOS)
            syncHera()
            #endif
        }
    }

    /// One computation, as plain values (any thread).
    nonisolated private static func compute(george: FitnessScore.GeorgeData, health: FitnessScore.HealthData,
                                            hera: [FitnessScore.HeraDay], now: Date, calendar: Calendar,
                                            stored: FitnessScoreCache) -> Computed {
        let days = FitnessScore.history(george: george, health: health, hera: hera, today: now, calendar: calendar)
        let today = ExchangeDate.day(now, timeZone: calendar.timeZone)
        let overview = FitnessScore.Overview(today: today, full: days.full, georgeOnly: days.georgeOnly,
                                             storedBaseline: stored.baseline, storedGeorgeOnlyBaseline: stored.georgeOnlyBaseline,
                                             storedExchange: stored.exchange)
        var plan = PlanState()
        if let file = george.planBasis {
            plan.targets = PlanBasisTargets.weekly(file, on: today, timeZone: calendar.timeZone)
            if let targets = plan.targets {
                plan.week = PlanFit.week(george.records, targets: targets, containing: now, calendar: calendar)
            }
            plan.adherence = PlanFit.adherence(george.records, file: file, asOf: now, calendar: calendar,
                                               breakWeeks: george.breakWeeks, firstRecord: george.firstRecord)
        }
        return Computed(overview: overview, plan: plan)
    }

    private func apply(_ overview: FitnessScore.Overview, plan: PlanState?) {
        self.overview = overview
        full = overview.fullToday
        georgeOnly = overview.georgeOnlyToday
        today = overview.shownToday
        baseline = overview.baseline
        history = overview.fullTrack
        georgeOnlyToday = overview.georgeOnlyShownToday
        georgeOnlyBaseline = overview.georgeOnlyBaseline
        georgeOnlyHistory = overview.georgeOnlyTrack
        why = overview.why
        if overview.exchange != exchangeDays {
            exchangeDays = overview.exchange
            exchangeRevision &+= 1
        }
        if let plan {
            planTargets = plan.targets
            planWeek = plan.week
            planAdherence = plan.adherence
        }
    }

    // MARK: Hera (iPhone)

    #if os(iOS)
    /// Writes Hera's file while Hera is set up and "Share with Hera" is on; removes it otherwise.
    private func syncHera() {
        guard writesFiles else { return }
        let enabled = sharesWithHera
        let file: HeraFitnessFile? = overview.flatMap { overview in
            overview.full.isEmpty ? nil : FitnessScore.heraFile(
                days: overview.full, today: overview.today, appVersion: AppVersion.main.marketing, generatedAt: Date(),
                timeZone: .current, goal: overview.fullToday?.goal, baseline: overview.baseline)
        }
        Task.detached(priority: .utility) {
            FitnessScoreModel.writeHeraFile(file, enabled: enabled)
        }
    }

    nonisolated private static func writeHeraFile(_ file: HeraFitnessFile?, enabled: Bool) {
        guard let appFolder = ThaliaExchange.appFolder() else { return }
        let group = appFolder.deletingLastPathComponent()
        do {
            let change = try HeraFitnessWriter.sync(file, groupFolder: group, enabled: enabled,
                                                    options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            if change == .written {
                // Device-only: never in an iCloud or computer backup (the folder too – an atomic write
                // replaces the file, and with it the file's own flag).
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                var folder = HeraFitness.folder(appFolder: appFolder)
                try? folder.setResourceValues(values)
                var url = HeraFitness.fileURL(appFolder: appFolder)
                try? url.setResourceValues(values)
            }
            if change != .unchanged {
                CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                                     CFNotificationName(HeraFitness.changedNotification as CFString), nil, nil, true)
            }
        } catch {
            AppLog.warning("Hera fitness file: \(error.localizedDescription)", category: "fitness")
        }
    }
    #endif

    // MARK: George AI

    /// The score for George AI. `includeHealth` (the device-only "Share Apple Health values" switch): the full
    /// score; otherwise the George-only score, which holds no Apple Health or Hera values.
    func aiSummary(includeHealth: Bool) -> AIJSON {
        let result = includeHealth ? full : georgeOnly
        let shown = includeHealth ? today : georgeOnlyToday
        let start = includeHealth ? baseline : georgeOnlyBaseline
        var object: [String: AIJSON] = [
            "source": .string("george_fitness_score"),
            "variant": .string(includeHealth ? "full" : "george_only"),
            "health_derived": .bool(includeHealth && (result?.usesHealthData ?? false)),
            "disclaimer": .string(FitnessScore.disclaimer),
        ]
        if let result, result.hasScore {
            object["score"] = result.aiSummary(shown: shown?.shown, baseline: start)
            if let change = shown?.weekChange {
                object["week_change"] = AIJSON.number((change * 10).rounded() / 10)
            } else {
                object["week_change"] = AIJSON.null
            }
            if includeHealth, let line = whyLine { object["why_this_week"] = .string(line) }
        } else {
            object["score"] = AIJSON.null
            object["note"] = .string("No fitness score yet: George needs a few more workouts or values.")
        }
        return AIJSON.object(object)
    }

    // MARK: Demo

    /// Made-up days for demo screens and previews (GeorgeCore `FitnessScore.demoHistory`), with the demo
    /// Planbasis: nothing is read or written.
    static func demo(store: GeorgeStore, health: HealthKitManager, sisters: SisterData) -> FitnessScoreModel {
        FitnessScoreModel(store: store, health: health, sisters: sisters, demo: true)
    }

    private func applyDemo() {
        let now = Date()
        let calendar = Calendar.training(timeZone: .current)
        let days = FitnessScore.demoHistory(today: now, calendar: calendar)
        let today = ExchangeDate.day(now, timeZone: .current)
        let overview = FitnessScore.Overview(today: today, full: days.full, georgeOnly: days.georgeOnly)
        var plan = PlanState()
        let file = SisterData.demoPlanBasisFile(today: now)
        plan.targets = PlanBasisTargets.weekly(file, on: today)
        if let targets = plan.targets {
            let weekStart = ExchangeDate.day(calendar.weekStart(for: now), timeZone: .current)
            plan.week = PlanFit.Week(weekStart: weekStart, trainingDays: 2, countedDays: 2, minutes: 75, targets: targets)
        }
        plan.adherence = 0.75
        apply(overview, plan: plan)
        lastComputed = now
    }
}

/// The Planbasis side of one computation.
private struct PlanState: Sendable {
    var targets: PlanBasisTargets.Weekly?
    var week: PlanFit.Week?
    var adherence: Double?
}

private struct Computed: Sendable {
    var overview: FitnessScore.Overview
    var plan: PlanState
}

// MARK: - Device file

/// The score's days as last computed, the kept baselines and the days delivered to Thalia – in Application
/// Support, excluded from backup, never synced (`fitness-score.json`).
struct FitnessScoreCache: Codable, Sendable {
    var v = 1
    var scoreVersion = FitnessScore.version
    var full: [FitnessScore.DayResult] = []
    var georgeOnly: [FitnessScore.DayResult] = []
    var baseline: FitnessScore.Baseline?
    var georgeOnlyBaseline: FitnessScore.Baseline?
    var exchange: [FitnessScore.ExchangeDay] = []
    var savedAt = Date()

    init() {}

    init(overview: FitnessScore.Overview) {
        full = overview.full
        georgeOnly = overview.georgeOnly
        baseline = overview.baseline
        georgeOnlyBaseline = overview.georgeOnlyBaseline
        exchange = overview.exchange
        savedAt = Date()
    }

    static var fileURL: URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        #if os(macOS)
        let root = support.appendingPathComponent(Bundle.main.bundleIdentifier ?? "George", isDirectory: true)
        #else
        let root = support
        #endif
        return root.appendingPathComponent("FitnessScore", isDirectory: true).appendingPathComponent("fitness-score.json")
    }

    static func load() -> FitnessScoreCache? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(FitnessScoreCache.self, from: data)
    }

    func save() {
        guard let url = Self.fileURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            let data = try encoder.encode(self)
            var folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
            try data.write(to: url, options: [.atomic])
            var file = url
            try? file.setResourceValues(values)
        } catch {
            AppLog.warning("Fitness score file: \(error.localizedDescription)", category: "fitness")
        }
    }

    /// Removes the file (George's data reset).
    static func remove() {
        guard let url = fileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
