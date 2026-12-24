import Foundation

// George's side of the Hera fitness file (format: HeraFitnessFormat.swift, which Hera copies verbatim and
// which knows no George types): the full score's days as George shows them, and the writer. Device-only:
// the app calls it only on iPhone, iPad and Mac, excludes `<group>/George/hera` from backup and posts
// `HeraFitness.changedNotification` after a change.

extension FitnessScore {
    /// Hera's file from George's daily results. `days`: full-score results of any range – older days give
    /// the smoothing its history and the baseline its first 28 days; only today and the 62 days before go
    /// into the file. George-only results are ignored (the file carries the full score). `baseline`
    /// defaults to the one of `days`.
    public static func heraFile(days: [DayResult], today: String, appVersion: String, generatedAt: Date, timeZone: TimeZone,
                                goal: TrainingGoal? = nil, baseline: Baseline? = nil) -> HeraFitnessFile {
        let full = days.filter { $0.result.variant == .full }
        let results = Dictionary(uniqueDays(full).map { ($0.day, $0.result) }, uniquingKeysWith: { _, last in last })
        let oldest = BinisoftExchange.day(today, adding: -HeraFitness.keepDays) ?? today
        var entries: [HeraFitnessFile.Day] = []
        for shown in track(full) where shown.day >= oldest && shown.day <= today {
            guard let score = shown.shownScore.map({ min(100, max(0, $0)) }), let result = results[shown.day] else { continue }
            entries.append(HeraFitnessFile.Day(day: shown.day, score: score, band: HeraFitnessBand(score: score).rawValue,
                                               coverage: result.coveragePercent, parts: heraParts(result)))
        }
        let base = (baseline ?? FitnessScore.baseline(full)).flatMap { $0.version == version ? $0 : nil }
        let current = entries.last.map { last in
            HeraFitnessFile.Current(day: last.day, score: last.score, band: last.band, coverage: last.coverage,
                                    baseline: base.map { min(100, max(0, $0.rounded)) },
                                    change: base.map { last.score - min(100, max(0, $0.rounded)) }, parts: last.parts)
        }
        let latestGoal = goal ?? uniqueDays(full).last(where: { $0.day <= today })?.result.goal ?? .fitness
        return HeraFitnessFile(appVersion: appVersion, generatedAt: ExchangeDate.string(generatedAt, timeZone: timeZone),
                               timeZone: timeZone.identifier, scoreVersion: version, goal: latestGoal.rawValue,
                               current: current, days: entries)
    }

    /// A result's parts with data, whole points.
    static func heraParts(_ result: Result) -> HeraFitnessFile.Parts {
        func points(_ part: Part) -> Int? {
            guard let p = result.part(part), p.hasData, let rounded = p.rounded else { return nil }
            return min(100, max(0, rounded))
        }
        return HeraFitnessFile.Parts(cardio: points(.cardio), strength: points(.strength), consistency: points(.consistency),
                                     body: points(.body), recovery: points(.recovery))
    }
}

/// Writes and removes George's Hera file `<appFolder>/hera/fitness.json` (`appFolder` = `<group>/George`).
/// Foundation only, tested on Linux with a temporary folder; file protection, backup exclusion and the
/// Darwin notification stay in the app. Never on Apple Watch.
public enum HeraFitnessWriter {
    /// What a sync did.
    public enum Change: String, Sendable {
        case written, removed, unchanged
    }

    /// `<appFolder>/hera/fitness.json`
    public static func fileURL(appFolder: URL) -> URL {
        HeraFitness.fileURL(appFolder: appFolder)
    }

    /// Writes `file` (atomically, creating the folders) unless the file on disk already says the same: same
    /// content apart from `generatedAt`, written the same local day – so Hera still sees a fresh
    /// `generatedAt` once a day (heartbeat). Returns true when written.
    @discardableResult
    public static func write(_ file: HeraFitnessFile, appFolder: URL, options: Data.WritingOptions = [.atomic]) throws -> Bool {
        let url = fileURL(appFolder: appFolder)
        if let old = try? Data(contentsOf: url), case .success(let read) = HeraFitnessReader.read(old),
           sameDay(read.file.generatedAt, file.generatedAt) {
            var same = file
            same.generatedAt = read.file.generatedAt
            if let bytes = try? HeraFitness.encode(same), bytes == old { return false }
        }
        let data = try HeraFitness.encode(file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: options.union(.atomic))
        return true
    }

    /// Removes the file and the then empty `hera/` folder. Returns true when a file was removed.
    @discardableResult
    public static func remove(appFolder: URL) throws -> Bool {
        let manager = FileManager.default
        let url = fileURL(appFolder: appFolder)
        var removed = false
        if manager.fileExists(atPath: url.path) {
            try manager.removeItem(at: url)
            removed = true
        }
        let folder = HeraFitness.folder(appFolder: appFolder)
        if let rest = try? manager.contentsOfDirectory(atPath: folder.path), rest.isEmpty {
            try? manager.removeItem(at: folder)
        }
        return removed
    }

    /// The whole rule in one call: written only while `enabled` (George's switch) and Hera is set up on
    /// this device (`<group>/Hera` exists); otherwise a file written earlier is removed. `file` nil (no
    /// data yet) writes nothing and keeps nothing stale either.
    @discardableResult
    public static func sync(_ file: HeraFitnessFile?, groupFolder: URL, enabled: Bool,
                            options: Data.WritingOptions = [.atomic]) throws -> Change {
        let appFolder = HeraFitness.appFolder(groupFolder: groupFolder)
        guard enabled, HeraFitness.isHeraSetUp(groupFolder: groupFolder), let file else {
            return try remove(appFolder: appFolder) ? .removed : .unchanged
        }
        return try write(file, appFolder: appFolder, options: options) ? .written : .unchanged
    }

    /// Two stamps of the same local day: their first ten characters are the writer's local date.
    static func sameDay(_ a: String, _ b: String) -> Bool {
        let dayA = String(a.prefix(10)), dayB = String(b.prefix(10))
        return HeraFitness.isDay(dayA) && dayA == dayB
    }
}
