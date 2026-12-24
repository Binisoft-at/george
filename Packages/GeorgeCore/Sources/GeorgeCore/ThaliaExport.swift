import Foundation

// What George tells Thalia (Binisoft exchange v1, see docs/THALIA.md): one `workout.done` fact per
// finished workout – for a workout with parts one for its strength part and one `cardio.done` for its
// cardio part, each only when performed –, a day's training and cardio minutes (`value` facts
// `training_min` / `cardio_min`, Thalia 1.12), and the templates as refs. A free workout's ref names
// its kind (`frei-tennis`). Only George's own synced records – nothing from Apple Health.
// For Hera (George 2.0, hera/docs/SISTER-APPS.md §George): the minutes of each part on its fact, the
// details of each finished workout and the George-only fitness score – ThaliaExport+Hera.swift.

/// Which parts of a workout with parts were performed (GeorgeCore part counting).
public struct ThaliaParts: Hashable, Sendable {
    public var strength: Bool
    public var cardio: Bool
    /// Seconds of the cardio part's done and stopped phases and timed sets – the time the session
    /// page shows for the part (`PartSummary.doneSeconds`), whether or not the part counts as performed.
    public var cardioSeconds: Int

    public init(strength: Bool, cardio: Bool, cardioSeconds: Int = 0) {
        self.strength = strength
        self.cardio = cardio
        self.cardioSeconds = cardioSeconds
    }

    /// Nil for a workout without parts (all older data): it is written as one workout, as before.
    public init?(content: WorkoutContent) {
        guard content.hasParts else { return nil }
        let summaries = content.partSummaries()
        let performed = content.partOutcomes().filter { $0.outcome == .completed || $0.outcome == .partial }.map(\.part)
        self.init(strength: performed.contains(.strength), cardio: performed.contains(.cardio),
                  cardioSeconds: summaries.first { $0.part == .cardio }?.doneSeconds ?? 0)
    }

    /// The parts of a stored workout (`contentData`). Content without a `"part"` key has no parts and
    /// isn't decoded – most workouts, so the Thalia sync stays cheap.
    public init?(stored data: Data?) {
        guard let data, data.range(of: Data(#""part""#.utf8)) != nil else { return nil }
        self.init(content: WorkoutContent.decode(data))
    }
}

/// A workout as the Thalia export sees it (plain values, built from the synced store).
public struct ThaliaWorkout: Hashable, Sendable {
    /// How the workout got into George's synced store.
    public enum Source: String, Hashable, Sendable {
        /// Recorded or logged in George on iPhone, iPad or Mac.
        case george
        /// Recorded with George on the Apple Watch; arrived through George's own sync.
        case watch
        /// Only read back from Apple Health (another app, or a Health copy) – never exported.
        case appleHealth
    }

    /// The synced id of the workout (`WorkoutSession.id`).
    public var id: UUID
    public var title: String
    /// The template it was started from (synced id), nil for a free workout.
    public var templateID: UUID?
    /// The template's current name (or the name stored with the workout if the template is gone).
    public var templateTitle: String?
    /// When it ended.
    public var endedAt: Date
    /// Completed or stopped early (planned, running and skipped workouts are not exported).
    public var isFinished: Bool
    public var source: Source
    /// The parts performed, for a workout with parts; nil for one without (written as before).
    public var parts: ThaliaParts?
    /// The workout's kind (`WorkoutKind.rawValue`: "gym", "tennis" …) – names a free workout's ref and
    /// decides whether a workout without parts is cardio.
    public var kind: String
    /// Active seconds, pauses excluded – the duration George shows for the workout.
    public var activeSeconds: Double
    /// The owner's effort rating in George, 1–10; 0 = not rated (`WorkoutSession.effort`).
    public var effort: Int
    /// The energy check-in before the first set, 1–5; 0 = not asked, -1 = skipped (`WorkoutSession.energyBefore`).
    public var energyBefore: Int
    /// Hard sets, volume and load per muscle from George's own sets (`ThaliaWorkoutLoad.byWorkout`); nil = not known.
    public var load: ThaliaWorkoutLoad?

    public init(id: UUID, title: String, templateID: UUID?, templateTitle: String?, endedAt: Date, isFinished: Bool,
                source: Source = .george, parts: ThaliaParts? = nil, kind: String = "", activeSeconds: Double = 0,
                effort: Int = 0, energyBefore: Int = 0, load: ThaliaWorkoutLoad? = nil) {
        self.id = id
        self.title = title
        self.templateID = templateID
        self.templateTitle = templateTitle
        self.endedAt = endedAt
        self.isFinished = isFinished
        self.source = source
        self.parts = parts
        self.kind = kind
        self.activeSeconds = activeSeconds
        self.effort = effort
        self.energyBefore = energyBefore
        self.load = load
    }

    /// Whole minutes as George shows them (`Format.minutes`: rounded).
    public var minutes: Int {
        guard activeSeconds.isFinite, activeSeconds > 0 else { return 0 }
        return Int((activeSeconds / 60).rounded())
    }

    /// The cardio minutes within `minutes`: the cardio part of a workout with parts; all of a workout
    /// without parts that George counts as cardio (cardio, HIIT); never more than `minutes`.
    public var cardioMinutes: Int {
        let total = minutes
        if let parts {
            return min(total, Int((Double(max(0, parts.cardioSeconds)) / 60).rounded()))
        }
        return WorkoutKind(kind).unitCategory == .cardio ? total : 0
    }

    /// The minutes on the `workout.done` fact: all of a workout without parts; for one with parts the
    /// time outside its cardio part (the strength part), so the two facts add up to `minutes`.
    public var workoutMinutes: Int {
        parts == nil ? minutes : max(0, minutes - cardioMinutes)
    }
}

/// A template as a ref in `source.json`.
public struct ThaliaTemplate: Hashable, Sendable {
    public var id: UUID
    public var title: String

    public init(id: UUID, title: String) {
        self.id = id
        self.title = title
    }
}

public enum ThaliaExport {
    /// The app folder's name in the App Group and the display name in `source.json`.
    public static let appName = "George"
    /// "george"
    public static let source = BinisoftExchange.sourceID(appName)
    /// The ref of workouts without a template (and without a kind of their own).
    public static let freeRef = "frei"
    public static let freeTitle = "Freies Workout"
    /// Shown when a template has no name.
    public static let untitled = "Ohne Namen"
    /// The day's minutes (`value` facts, Thalia 1.12): metric ids, also their `ref`s.
    public static let trainingMinutes = "training_min"
    public static let cardioMinutes = "cardio_min"
    /// The unit of the minutes on `workout.done` and `cardio.done` (Hera's order).
    public static let minuteUnit = "min"

    /// The ref of a free workout of `kind`: "frei-tennis", "frei-gym"; "frei" for no kind ("other").
    /// Stable, lower case, only a–z, 0–9 and "-".
    public static func freeRef(kind: String) -> String {
        let slug = kindSlug(kind)
        return slug.isEmpty ? freeRef : freeRef + "-" + slug
    }

    /// "Frei · Tennis"; "Freies Workout" for no kind.
    public static func freeRefTitle(kind: String) -> String {
        guard !kindSlug(kind).isEmpty else { return freeTitle }
        return "Frei · " + WorkoutKind(kind).displayName
    }

    /// The kind as a ref slug: "tennis", "tennis-drills", "rueckenschule" → "ruckenschule"; "" for none.
    static func kindSlug(_ kind: String) -> String {
        let normalized = WorkoutKind(kind).rawValue
        guard normalized != WorkoutKind.other.rawValue else { return "" }
        let folded = normalized.replacingOccurrences(of: "ß", with: "ss")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        var slug = ""
        for scalar in folded.unicodeScalars {
            switch scalar {
            case "a"..."z", "0"..."9": slug.unicodeScalars.append(scalar)
            default: if !slug.isEmpty, !slug.hasSuffix("-") { slug.append("-") }
            }
        }
        while slug.hasSuffix("-") { slug.removeLast() }
        return slug
    }

    /// The facts of one workout; none when it is not finished or only came from Apple Health.
    /// Without parts one `workout.done` (`wo-<UUID>`), exactly as before. With parts a `workout.done`
    /// when the strength part was performed and a `cardio.done` (`cardio-<UUID>`) when the cardio
    /// part was – adapted or stopped early too, never for a part that wasn't performed. Never a fact
    /// for the whole workout and its parts at once. Each carries its part's whole minutes (`value`,
    /// `unit` "min"; left out at 0), then come the workout's details for Hera (`detailFacts`) – none
    /// for a workout that writes neither fact (no part performed): Hera joins them to a workout.
    public static func facts(for workout: ThaliaWorkout, timeZone: TimeZone = .current) -> [ExchangeFact] {
        guard workout.isFinished, workout.source != .appleHealth else { return [] }
        let ref: String
        let refTitle: String
        if let templateID = workout.templateID {
            ref = templateID.uuidString
            refTitle = clean(workout.templateTitle) ?? untitled
        } else {
            ref = freeRef(kind: workout.kind)
            refTitle = freeRefTitle(kind: workout.kind)
        }
        let title = clean(workout.title) ?? refTitle
        let at = ExchangeDate.string(workout.endedAt, timeZone: timeZone)
        var facts: [ExchangeFact] = []
        if workout.parts?.strength ?? true {
            let minutes = workout.workoutMinutes
            facts.append(ExchangeFact(id: "wo-" + workout.id.uuidString, kind: ExchangeKind.workoutDone.rawValue, ref: ref,
                                      refTitle: refTitle, title: title, value: minutes > 0 ? Double(minutes) : nil,
                                      unit: minutes > 0 ? minuteUnit : nil, at: at, origin: .app))
        }
        if workout.parts?.cardio == true {
            let minutes = workout.cardioMinutes
            facts.append(ExchangeFact(id: "cardio-" + workout.id.uuidString, kind: ExchangeKind.cardioDone.rawValue, ref: ref,
                                      refTitle: refTitle, title: title + " · Cardio", value: minutes > 0 ? Double(minutes) : nil,
                                      unit: minutes > 0 ? minuteUnit : nil, at: at, origin: .app))
        }
        guard !facts.isEmpty else { return [] }
        return facts + detailFacts(for: workout, ref: ref, refTitle: refTitle, at: at)
    }

    /// The `workout.done` fact of one workout (`facts(for:)`); nil when it writes none.
    public static func fact(for workout: ThaliaWorkout, timeZone: TimeZone = .current) -> ExchangeFact? {
        facts(for: workout, timeZone: timeZone).first { $0.kind == ExchangeKind.workoutDone.rawValue }
    }

    /// The facts of the last `BinisoftExchange.keepDays` days up to `today`, by day ("2026-11-22"),
    /// each day in file order. Days in the future are left out; a fact that sync duplicated (the same
    /// workout twice: the same fact id) counts once. A day with finished workouts also gets its
    /// minutes: `training_min` (all of them) and `cardio_min` (their cardio), each only when above 0.
    /// A workout's details come from the copy whose minutes count (its latest finished one), never
    /// mixed from two copies. `fitness`: the George-only fitness score of each day (`fitnessFacts`),
    /// in the same window, the first entry of a day counts.
    public static func factsByDay(_ workouts: [ThaliaWorkout], fitness: [FitnessDayFacts] = [], today: String,
                                  timeZone: TimeZone = .current) -> [String: [ExchangeFact]] {
        guard let oldest = BinisoftExchange.day(today, adding: -BinisoftExchange.keepDays) else { return [:] }
        // Deterministic on every device: for duplicates the latest end wins.
        let ordered = workouts.sorted { ($0.id.uuidString, $1.endedAt) < ($1.id.uuidString, $0.endedAt) }
        var seen = Set<String>()
        var counted = Set<UUID>()
        var training: [String: Int] = [:]
        var cardio: [String: Int] = [:]
        var result: [String: [ExchangeFact]] = [:]
        for workout in ordered {
            let day = ExchangeDate.day(workout.endedAt, timeZone: timeZone)
            guard day >= oldest, day <= today else { continue }
            // A later copy of a counted workout adds no details of its own (an effort only one copy has).
            let isCounted = counted.contains(workout.id)
            for fact in facts(for: workout, timeZone: timeZone)
            where !(isCounted && isDetail(fact)) && seen.insert(fact.id).inserted {
                result[day, default: []].append(fact)
            }
            // Minutes of every finished George workout, once per workout (its latest copy).
            guard workout.isFinished, workout.source != .appleHealth, counted.insert(workout.id).inserted else { continue }
            training[day, default: 0] += workout.minutes
            cardio[day, default: 0] += workout.cardioMinutes
        }
        for (day, minutes) in training where minutes > 0 {
            result[day, default: []].append(minutesFact(trainingMinutes, minutes, day: day))
        }
        for (day, minutes) in cardio where minutes > 0 {
            result[day, default: []].append(minutesFact(cardioMinutes, minutes, day: day))
        }
        for entry in fitness where entry.day >= oldest && entry.day <= today {
            for fact in fitnessFacts(entry) where seen.insert(fact.id).inserted {
                result[entry.day, default: []].append(fact)
            }
        }
        return result.mapValues(ExchangeFact.sorted)
    }

    /// `{"id":"training_min-2026-11-22","kind":"value","metric":"training_min","ref":"training_min",
    /// "refTitle":"Trainingsminuten","value":45,"unit":"min","origin":"app"}`
    static func minutesFact(_ metric: String, _ minutes: Int, day: String) -> ExchangeFact {
        let info = ExchangeMetric.named(metric)
        return ExchangeFact(id: metric + "-" + day, kind: ExchangeKind.value.rawValue, ref: metric,
                            refTitle: info?.title ?? metric, value: Double(minutes), unit: info?.unit ?? "min",
                            metric: metric, origin: .app)
    }

    /// `source.json` refs: every template (by name), then "Freies Workout", then one ref per kind of
    /// free workout in George (`freeKinds`, "frei-tennis" …, by ref).
    public static func refs(_ templates: [ThaliaTemplate], freeKinds: [String] = []) -> [ExchangeRef] {
        var seen = Set<UUID>()
        let sorted = templates.sorted { lhs, rhs in
            let l = lhs.title.lowercased(), r = rhs.title.lowercased()
            if l != r { return l < r }
            if lhs.title != rhs.title { return lhs.title < rhs.title }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        var refs: [ExchangeRef] = []
        for template in sorted where seen.insert(template.id).inserted {
            refs.append(ExchangeRef(id: template.id.uuidString, title: clean(template.title) ?? untitled, kind: "workout"))
        }
        refs.append(ExchangeRef(id: freeRef, title: freeTitle, kind: "workout"))
        var kinds: [String: String] = [:]
        for kind in freeKinds {
            let ref = freeRef(kind: kind)
            if ref != freeRef, kinds[ref] == nil { kinds[ref] = freeRefTitle(kind: kind) }
        }
        for ref in kinds.keys.sorted() {
            refs.append(ExchangeRef(id: ref, title: kinds[ref] ?? ref, kind: "workout"))
        }
        return refs
    }

    /// Thalia's link for a measure that counts a template's workouts (all workouts without an id).
    public static func workoutLink(templateID: UUID?) -> String {
        let base = "app:\(source):workout"
        guard let templateID else { return base }
        return base + "=" + templateID.uuidString
    }

    /// The proposed link for a measure that counts a template's cardio parts (all of them without an
    /// id): `app:george:cardio[=<template UUID>]`. Thalia doesn't offer it yet (docs/THALIA.md); George
    /// only shows such a measure once Thalia's catalog has one.
    public static func cardioLink(templateID: UUID?) -> String {
        let base = "app:\(source):cardio"
        guard let templateID else { return base }
        return base + "=" + templateID.uuidString
    }

    private static func clean(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

/// Writes the exchange files (format v1) into `appFolder` = `<App Group>/George`.
public enum ThaliaExchangeWriter {
    /// `facts`: every fact of the last 62 days from the synced store, by day ("2026-11-22").
    /// Writes only days whose facts changed (unchanged files keep their bytes and `generatedAt`),
    /// gives a day that had a file and now has nothing `"facts":[]`, never creates a file for a day
    /// without anything, and deletes day files older than 62 days. Returns true if anything changed.
    @discardableResult
    public static func sync(_ facts: [String: [ExchangeFact]], source: String, appFolder: URL, today: String,
                            now: Date = Date(), timeZone: TimeZone = .current) throws -> Bool {
        let manager = FileManager.default
        var changed = false
        for offset in 0...BinisoftExchange.keepDays {
            guard let day = BinisoftExchange.day(today, adding: -offset) else { continue }
            let url = BinisoftExchange.dayFileURL(appFolder: appFolder, day: day)
            let sorted = ExchangeFact.sorted(facts[day] ?? [])
            let old = try? Data(contentsOf: url)
            if old == nil && sorted.isEmpty { continue }
            if let old, case .success(let read) = ExchangeReader.dayFile(old),
               let same = try? ExchangeDayFile(source: source, day: day, generatedAt: read.file.generatedAt, facts: sorted).encoded(),
               same == old { continue }
            let file = ExchangeDayFile(source: source, day: day, generatedAt: ExchangeDate.string(now, timeZone: timeZone), facts: sorted)
            try BinisoftExchange.write(file.encoded(), to: url)
            changed = true
        }
        let days = BinisoftExchange.daysFolder(appFolder: appFolder)
        let names = (try? manager.contentsOfDirectory(atPath: days.path)) ?? []
        for name in BinisoftExchange.expiredDayFiles(names, today: today) {
            try? manager.removeItem(at: days.appendingPathComponent(name))
            changed = true
        }
        return changed
    }

    /// `source.json`: written right away when the refs, the app or its version changed, otherwise at
    /// most once a day (heartbeat). Returns true if it was written.
    @discardableResult
    public static func syncSource(refs: [ExchangeRef], source: String, app: String, appVersion: String, appFolder: URL,
                                  today: String, now: Date = Date(), timeZone: TimeZone = .current) throws -> Bool {
        let url = BinisoftExchange.sourceFileURL(appFolder: appFolder)
        let info = ExchangeSourceInfo(source: source, app: app, appVersion: appVersion,
                                      generatedAt: ExchangeDate.string(now, timeZone: timeZone), refs: refs)
        // A broken ref in the old file is dropped while reading, so the refs differ and the file is rewritten.
        if let old = try? Data(contentsOf: url), case .success(let read) = ExchangeReader.source(old),
           read.sameContent(as: info),
           let written = ExchangeDate.parse(read.generatedAt),
           ExchangeDate.day(written, timeZone: timeZone) == today {
            return false
        }
        try BinisoftExchange.write(info.encoded(), to: url)
        return true
    }
}
