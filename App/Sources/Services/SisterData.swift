import Foundation
import Observation
import BinisoftKit
import GeorgeCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Posted on the main queue when one of the sister apps' Darwin notifications came in.
private let sisterDarwinRelay = Notification.Name("at.binisoft.george.sisters.relay")

/// What the sister apps share on this device, read from the shared App Group (iPhone, iPad, Mac):
/// Nina's day files (`<group>/Nina/exchange/days`), Hera's day scores (`<group>/Hera/sisters/scores.json`)
/// and Thalia's Planbasis (`<group>/Thalia/exchange/planbasis.json`).
///
/// Read off the main thread, kept in memory only. Hera's values come from Apple Health: they feed the
/// full, on-device fitness score and go to George AI only behind the device-only Health switch – never
/// into the synced store, the exchange, a partner share or the watch. Nina's days and the Planbasis are
/// the owner's own entries. The first real read also creates George's folder `<group>/George`, so the
/// sisters can see George is set up on this device.
@MainActor
@Observable
final class SisterData {
    /// Nina's nutrition days (the last 14).
    private(set) var nina = NinaNutritionRead()
    /// Hera's day scores – HEALTH-DERIVED.
    private(set) var hera: HeraScoresSummary?
    /// Thalia's Planbasis: shared, not shared (yet) or unreadable.
    private(set) var planBasis = ThaliaPlanBasisRead()
    /// For Settings, in plain English ("Nina: …").
    private(set) var problems: [String] = []
    /// Moves whenever a read found something different (the fitness score refreshes on it).
    private(set) var revision = 0
    /// When the files were last read.
    private(set) var lastRead: Date?

    @ObservationIgnored let isDemo: Bool
    /// This week's progress against the Planbasis (`FitnessScoreModel` sets it) for `planBasisAISummary`.
    @ObservationIgnored private var planProgress: (week: PlanFit.Week?, adherence: Double?) = (nil, nil)
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var again = false
    @ObservationIgnored private var madeFolder = false
    @ObservationIgnored private var observing = false
    @ObservationIgnored private var darwinRegistered = false

    /// `demo`: made-up sister data (a Planbasis, a few Nina and Hera days); nothing is read or written.
    init(demo: Bool = false) {
        isDemo = demo
        if demo {
            let today = Date()
            nina = SisterData.demoNina(today: today)
            hera = SisterData.demoHera(today: today)
            planBasis = SisterData.demoPlanBasis(today: today)
            lastRead = today
        }
    }

    deinit {
        // Lives as long as the app; only for completeness.
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    // MARK: What's there

    /// Nina shares at least one day.
    var hasNina: Bool { !nina.days.isEmpty }
    /// Hera shares at least one day's scores (Health-derived).
    var hasHera: Bool { !(hera?.days.isEmpty ?? true) }
    /// Thalia shares a Planbasis that could be read.
    var hasPlanBasis: Bool { planBasis.state == .shared && planBasis.file != nil }

    /// Hera's recovery and sleep per day for the full score's recovery part (HEALTH-DERIVED).
    var heraDays: [FitnessScore.HeraDay] {
        (hera?.days ?? []).map { FitnessScore.HeraDay(day: $0.day, recovery: $0.recovery, sleep: $0.sleep) }
    }

    /// The Planbasis's weekly targets that apply today (nil without a Planbasis or numbers George can count).
    func planTargets(on date: Date = Date(), timeZone: TimeZone = .current) -> PlanBasisTargets.Weekly? {
        guard let file = planBasis.file else { return nil }
        return PlanBasisTargets.weekly(file, on: ExchangeDate.day(date, timeZone: timeZone), timeZone: timeZone)
    }

    /// The fitness score's view of the Planbasis: this week and the share of the last four weeks met.
    func setPlanProgress(week: PlanFit.Week?, adherence: Double?) {
        planProgress = (week, adherence)
    }

    // MARK: For George AI

    /// Nina's last `days` days (1–14), averaged – nil while Nina shares nothing.
    func ninaAISummary(days: Int) -> AIJSON? {
        guard hasNina else { return nil }
        let window = min(14, max(1, days))
        return NinaNutrition.summary(of: nina.days, today: today, days: window).aiSummary()
    }

    /// Hera's scores – HEALTH-DERIVED: only behind the device-only "Share Apple Health values" switch.
    func heraAISummary() -> AIJSON? {
        guard hasHera, let hera else { return nil }
        return hera.aiSummary()
    }

    /// The Planbasis's training sections, targets and this week's progress – nil while Thalia shares none.
    func planBasisAISummary() -> AIJSON? {
        guard hasPlanBasis, let file = planBasis.file else { return nil }
        return PlanBasisTargets.aiSummary(file, on: today, progress: planProgress.week,
                                          adherence: planProgress.adherence, timeZone: .current)
    }

    private var today: String { ExchangeDate.day(Date(), timeZone: .current) }

    // MARK: Reading

    /// Reads the three sources again, off the main thread. A call while a read runs reads once more after it.
    func refresh() {
        guard !isDemo else { return }
        if running != nil {
            again = true
            return
        }
        running = Task { [weak self] in
            await self?.readLoop()
        }
    }

    /// `refresh()` and wait for it.
    func refreshNow() async {
        refresh()
        await running?.value
    }

    private func readLoop() async {
        repeat {
            again = false
            let now = Date()
            let timeZone = TimeZone.current
            let createFolder = !madeFolder
            let read = await Task.detached(priority: .utility) {
                SisterData.readFiles(now: now, timeZone: timeZone, createFolder: createFolder)
            }.value
            if read.madeFolder { madeFolder = true }
            apply(read, at: now)
        } while again
        running = nil
    }

    private func apply(_ read: SisterRead, at now: Date) {
        lastRead = now
        var changed = false
        if read.nina != nina { nina = read.nina; changed = true }
        if read.hera != hera { hera = read.hera; changed = true }
        if read.planBasis != planBasis { planBasis = read.planBasis; changed = true }
        if read.problems != problems { problems = read.problems }
        if changed { revision &+= 1 }
    }

    /// One read of the App Group. Never on the main thread (file reads; the Mac's entitlement check).
    nonisolated private static func readFiles(now: Date, timeZone: TimeZone, createFolder: Bool) -> SisterRead {
        guard let appFolder = ThaliaExchange.appFolder() else { return SisterRead() }
        let group = appFolder.deletingLastPathComponent()
        var made = false
        if createFolder {
            do {
                try FileManager.default.createDirectory(at: appFolder, withIntermediateDirectories: true)
                made = true
            } catch {
                AppLog.warning("George's shared folder: \(error.localizedDescription)", category: "sisters")
            }
        }
        let today = ExchangeDate.day(now, timeZone: timeZone)
        let nina = NinaNutrition.read(groupFolder: group, today: today, days: 14)
        let hera = HeraScoresSummary.read(groupFolder: group, today: today, now: now)
        let plan = ThaliaPlanBasis.read(groupFolder: group)
        var problems: [String] = []
        problems += nina.problems.map { "Nina: \($0)" }
        problems += hera.problems.map { "Hera: \($0)" }
        problems += plan.problems.map { "Thalia's Planbasis: \($0)" }
        return SisterRead(nina: nina, hera: hera.summary, planBasis: plan, problems: problems, madeFolder: made)
    }

    // MARK: Observing

    /// Reads soon and again whenever a sister app says it wrote (Darwin notifications
    /// `at.binisoft.exchange.changed`, `at.binisoft.hera.sisters.changed`), when George becomes active and
    /// when the day changes.
    func startObserving() {
        guard !isDemo, !observing else { return }
        observing = true
        registerDarwin()
        let center = NotificationCenter.default
        #if os(macOS)
        let active = NSApplication.didBecomeActiveNotification
        #else
        let active = UIApplication.didBecomeActiveNotification
        #endif
        for name in [sisterDarwinRelay, active, Notification.Name.NSCalendarDayChanged] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        // The first read a moment after launch (on the Mac it checks the App Group entitlement first).
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.refresh()
        }
    }

    private func registerDarwin() {
        guard !darwinRegistered else { return }
        darwinRegistered = true
        let darwin = CFNotificationCenterGetDarwinNotifyCenter()
        let token = UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque())
        for name in [BinisoftExchange.changedNotification, HeraScores.changedNotification] {
            CFNotificationCenterAddObserver(darwin, token, { _, _, _, _, _ in
                // Any thread: hop to the main queue through NotificationCenter.
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: sisterDarwinRelay, object: nil)
                }
            }, name as CFString, nil, .deliverImmediately)
        }
    }
}

/// One read of the three sources, as plain values.
private struct SisterRead: Sendable {
    var nina = NinaNutritionRead()
    var hera: HeraScoresSummary?
    var planBasis = ThaliaPlanBasisRead()
    var problems: [String] = []
    var madeFolder = false
}

// MARK: - Demo

extension SisterData {
    /// A made-up Planbasis: two training sections (sessions and minutes, a progression) and one that isn't
    /// about training.
    static func demoPlanBasisFile(today: Date, timeZone: TimeZone = .current) -> ThaliaPlanBasisFile {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -21, to: calendar.startOfDay(for: today)) ?? today
        let startDay = ExchangeDate.day(start, timeZone: timeZone)
        return ThaliaPlanBasisFile(
            generatedAt: today,
            entries: [
                ThaliaPlanBasisEntry(id: "demo-training", title: "Training",
                                     text: "3 Einheiten pro Woche, je mindestens 30 Minuten.",
                                     kind: "regel", from: startDay, order: 1),
                ThaliaPlanBasisEntry(id: "demo-steps", title: "Ausdauer steigern",
                                     text: "Insgesamt 90 Minuten pro Woche, alle 2 Wochen 10 Minuten mehr, bis 120 Minuten.",
                                     kind: "progression", from: startDay, order: 2),
                ThaliaPlanBasisEntry(id: "demo-reading", title: "Lesen",
                                     text: "Jeden Abend 20 Seiten.", kind: "regel", order: 3),
            ]
        )
    }

    static func demoPlanBasis(today: Date) -> ThaliaPlanBasisRead {
        ThaliaPlanBasisRead(state: .shared, file: demoPlanBasisFile(today: today), hasThalia: true)
    }

    /// A week of made-up nutrition days.
    static func demoNina(today: Date) -> NinaNutritionRead {
        let calendar = Calendar.current
        let kcal: [Double] = [2150, 1980, 2240, 2050, 2310, 1890, 2120]
        let protein: [Double] = [128, 115, 140, 122, 135, 104, 131]
        let days = (0..<7).map { back -> NinaNutritionDay in
            let date = calendar.date(byAdding: .day, value: -back, to: today) ?? today
            return NinaNutritionDay(day: ExchangeDate.day(date, timeZone: .current), kcal: kcal[back], proteinG: protein[back])
        }
        return NinaNutritionRead(days: days.reversed(), hasFolder: true)
    }

    /// A week of made-up recovery and sleep scores.
    static func demoHera(today: Date) -> HeraScoresSummary {
        let calendar = Calendar.current
        let recovery = [72, 68, 75, 61, 70, 77, 74]
        let sleep = [80, 74, 83, 66, 78, 85, 81]
        let days = (0..<7).map { back -> HeraScoresFile.Day in
            let date = calendar.date(byAdding: .day, value: -back, to: today) ?? today
            return HeraScoresFile.Day(day: ExchangeDate.day(date, timeZone: .current), recovery: recovery[back], sleep: sleep[back])
        }
        let file = HeraScoresFile(appVersion: "1.0", generatedAt: ExchangeDate.string(today, timeZone: .current),
                                  timeZone: TimeZone.current.identifier, days: days.reversed())
        return HeraScoresSummary(file: file, today: ExchangeDate.day(today, timeZone: .current), now: today)
    }
}
