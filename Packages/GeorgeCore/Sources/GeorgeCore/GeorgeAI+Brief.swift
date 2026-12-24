import Foundation
import BinisoftKitCore

// The first message of every George AI conversation starts with George's context block: the mode,
// the reply language, the units, "Today is …" and the athlete brief – the same status lines the
// Smart Trainer's brief has (energy, hard sets per muscle against the usual week), the active
// program, the week goal, the last workout, recent confirmed records and what George remembers,
// plus the sections other parts of George build (the fitness score, Hera, Nina, Thalia). It is
// frozen with the conversation (part of its history), so the system prompt stays the same for
// everyone and a resumed chat never fails the API's prefix check. Later messages carry only
// "Today is …" and "Since your last message: …".
//
// What may be sent decides what is written: `Sharing` holds this device's switches, and anything
// read from Apple Health (or from Hera, whose scores come from Health) arrives as `HealthDerived`,
// which only those switches open.

extension GeorgeAI {
    // MARK: What may be sent

    /// This device's sharing switches (Settings → George AI; all off by default, never synced).
    public struct Sharing: Equatable, Sendable {
        /// "Share Apple Health values": heart rate, sleep, HRV, VO₂max, body values – and Hera's scores.
        public var healthValues: Bool
        /// "Share Nina data": nutrition from Nina's exchange files.
        public var nina: Bool
        /// "Share Thalia goals": the Thalia goals linked to George.
        public var thalia: Bool

        public init(healthValues: Bool = false, nina: Bool = false, thalia: Bool = false) {
            self.healthValues = healthValues
            self.nina = nina
            self.thalia = thalia
        }

        public static let none = Sharing()
    }

    /// The device-only defaults keys of the sharing switches (UserDefaults, never iCloud).
    public enum DeviceKey {
        public static let shareHealth = "george.ai.shareHealth"
        public static let shareNina = "george.ai.shareNina"
        public static let shareThalia = "george.ai.shareThalia"
    }

    /// A value read from Apple Health, or from Hera (whose scores come from Health). It reaches the
    /// AI only when the person shares Apple Health values on this device.
    public struct HealthDerived<Value: Sendable>: Sendable {
        let wrapped: Value

        public init(_ value: Value) {
            wrapped = value
        }

        /// The value when `sharing` allows Health values; nil otherwise.
        public func value(_ sharing: Sharing) -> Value? {
            sharing.healthValues ? wrapped : nil
        }
    }

    // MARK: Language

    /// Settings → George AI → Coach language.
    public enum ReplyLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
        case automatic, english, german

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .automatic: return "Automatic"
            case .english: return "English"
            case .german: return "Deutsch"
            }
        }

        public static let footer = "George answers in the language you write in. Automatic uses it for cues and reviews too – the language of your last message, else your device's."

        /// The context's "Reply language:" value: "English" or "German". Automatic follows the last
        /// message the person wrote, else the device's preferred languages.
        public func resolved(lastMessage: String? = nil, preferredLanguages: [String] = Locale.preferredLanguages) -> String {
            switch self {
            case .english: return "English"
            case .german: return "German"
            case .automatic:
                if let lastMessage, let guess = GeorgeAI.guessLanguage(lastMessage) { return guess }
                return preferredLanguages.first?.lowercased().hasPrefix("de") == true ? "German" : "English"
            }
        }
    }

    /// "German" or "English" when a text clearly reads as one (a few common words), else nil.
    static func guessLanguage(_ text: String) -> String? {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        guard !words.isEmpty else { return nil }
        let german: Set<String> = ["ich", "und", "nicht", "das", "der", "die", "ist", "wie", "mein", "meine", "mir", "mich", "heute",
                                   "bitte", "kannst", "du", "war", "woche", "übung", "übungen", "satz", "sätze", "wiederholungen",
                                   "was", "warum", "soll", "wieviel", "gestern", "morgen", "einen", "eine", "für", "mit"]
        let english: Set<String> = ["i", "and", "not", "the", "is", "how", "my", "me", "today", "please", "can", "you", "was", "week",
                                    "exercise", "set", "sets", "reps", "what", "why", "should", "yesterday", "tomorrow", "a", "for",
                                    "with"]
        let germanHits = words.filter(german.contains).count + (text.contains { "äöüß".contains($0) } ? 1 : 0)
        let englishHits = words.filter(english.contains).count
        if germanHits > englishHits, germanHits >= 1 { return "German" }
        if englishHits > germanHits, englishHits >= 1 { return "English" }
        return nil
    }

    // MARK: The athlete brief

    /// Today's energy, as the Smart Trainer's brief says it.
    public enum EnergyToday: Equatable, Sendable {
        /// The day's check-in (1–5).
        case checkIn(Int)
        /// Set in the running workout.
        case live(CoachIntensity)
        /// The energy rhythm expects a low day.
        case lowExpected
        case unknown

        /// "Energy today: 4 of 5 (check-in)".
        public var line: String {
            switch self {
            case .checkIn(let level): return "Energy today: \(min(5, max(1, level))) of 5 (check-in)"
            case .live(let intensity): return "Energy today: \(intensity.title.lowercased()) (set in the workout)"
            case .lowExpected: return "Energy today: low expected (the energy rhythm)"
            case .unknown: return "Energy today: no check-in"
            }
        }
    }

    /// The brief's status lines – the same as the Smart Trainer's: the energy, the whole body's and
    /// each muscle's hard sets in 7 days against the usual week, with the load status. Muscles with
    /// less than half a set both ways are left out. Give loads from George's own workouts unless
    /// Health sharing is on: with "Count other sports", Apple Health workouts move the status.
    public static func statusLines(energy: EnergyToday, whole: LoadPoint?, muscles: [(group: MuscleGroup, point: LoadPoint)]) -> [String] {
        var lines = [energy.line]
        if let whole, whole.status != .calibrating || whole.acuteSets > 0 {
            lines.append("Whole body: \(halfSets(whole.acuteSets)) sets in 7 days (usual week \(halfSets(whole.usualSets))) – \(whole.status.rawValue)")
        }
        for (group, point) in muscles.sorted(by: { $0.group < $1.group }) where point.acuteSets >= 0.5 || point.usualSets >= 0.5 {
            lines.append("\(group.displayName): \(halfSets(point.acuteSets)) hard sets in 7 days (usual week \(halfSets(point.usualSets))) – \(point.status.rawValue)")
        }
        return lines
    }

    /// Sets to the nearest half: "12", "7.5".
    static func halfSets(_ value: Double) -> String {
        Format.number((value * 2).rounded() / 2)
    }

    /// The active program, as the brief names it.
    public struct ProgramBrief: Equatable, Sendable {
        public struct Workout: Equatable, Sendable {
            public var name: String
            /// Its workout_key – or, for a template without one, its id (`uuidString`): replace_template
            /// finds a template by either.
            public var key: String?
            /// Calendar weekdays (1 = Sunday … 7 = Saturday).
            public var scheduleDays: [Int]
            public var exerciseCount: Int
            public var minutes: Int?

            public init(name: String, key: String? = nil, scheduleDays: [Int] = [], exerciseCount: Int, minutes: Int? = nil) {
                self.name = name
                self.key = key
                self.scheduleDays = scheduleDays
                self.exerciseCount = exerciseCount
                self.minutes = minutes
            }
        }

        public var name: String
        public var key: String?
        /// The plan week today is in, and the plan's length.
        public var week: Int?
        public var weekCount: Int?
        public var weekKind: WeekKind?
        public var workouts: [Workout]
        /// What Today offers next.
        public var nextWorkout: String?

        public init(name: String, key: String? = nil, week: Int? = nil, weekCount: Int? = nil, weekKind: WeekKind? = nil,
                    workouts: [Workout], nextWorkout: String? = nil) {
            self.name = name
            self.key = key
            self.week = week
            self.weekCount = weekCount
            self.weekKind = weekKind
            self.workouts = workouts
            self.nextWorkout = nextWorkout
        }

        static let weekdayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

        /// "Active program: Spring Block (program_key spring-block), week 3 of 8 (deload). Workouts: Full Body A
        /// (workout_key A, Mon;Thu, 6 exercises, about 55 min); …. Next: Full Body B."
        public var line: String {
            var text = "Active program: \(name)"
            if let key { text += " (program_key \(key))" }
            if let week {
                text += ", week \(week)" + (weekCount.map { " of \($0)" } ?? "")
                if let weekKind, weekKind != .normal { text += " (\(weekKind.rawValue))" }
            }
            let list = workouts.map { workout -> String in
                var details: [String] = []
                if let key = workout.key { details.append("workout_key \(key)") }
                let days = workout.scheduleDays.filter { (1...7).contains($0) }.map { Self.weekdayNames[$0 - 1] }
                if !days.isEmpty { details.append(days.joined(separator: ";")) }
                details.append(GeorgeAI.count(workout.exerciseCount, "exercise"))
                if let minutes = workout.minutes, minutes > 0 { details.append("about \(minutes) min") }
                return "\(workout.name) (\(details.joined(separator: ", ")))"
            }
            if !list.isEmpty { text += ". Workouts: " + list.joined(separator: "; ") }
            if let nextWorkout { text += ". Next: \(nextWorkout)" }
            return text + "."
        }
    }

    /// The athlete brief and what decides how it is written.
    public struct Brief: Sendable {
        /// Extra context another part of George builds (the fitness score, Hera, Nina, Thalia).
        public struct Section: Equatable, Sendable {
            /// Whose data it is: Nina's and Thalia's need their own switches.
            public enum Source: String, Sendable {
                case george, nina, thalia
            }

            public var title: String
            public var body: String
            public var source: Source

            public init(title: String, body: String, source: Source = .george) {
                self.title = title
                self.body = body
                self.source = source
            }

            /// A section from a compact JSON summary (the other parts' `aiSummary()`).
            public init(title: String, json: AIJSON, source: Source = .george) {
                self.init(title: title, body: json.jsonString, source: source)
            }
        }

        public var route: Route
        /// The resolved language ("German"), see `ReplyLanguage.resolved`.
        public var replyLanguage: String
        /// The unit the person sees (tools always speak kg).
        public var unit: WeightUnit
        /// The age only as the person set it in George; one from Apple Health's birth date goes in
        /// `healthAge`.
        public var profile: TrainingProfile?
        /// The age from Apple Health, for a profile without one: written only with Health sharing on.
        public var healthAge: HealthDerived<Int>?
        /// `statusLines(energy:whole:muscles:)`.
        public var status: [String]
        public var program: ProgramBrief?
        /// The week goal in workout days, and the days that count so far (`GeorgeAI.shareable` days:
        /// Apple Health workouts only with Health sharing on).
        public var weekGoal: (goal: Int, done: Int)?
        /// "2026-12-22: Upper A, 52 min, 18 sets".
        public var lastWorkout: String?
        /// Recent records George confirmed, newest first.
        public var records: [PersonalRecord]
        public var memory: [MemoryNote]
        public var sections: [Section]
        /// Sections from Apple Health or Hera: written only with Health sharing on.
        public var healthSections: [HealthDerived<Section>]

        public init(route: Route, replyLanguage: String, unit: WeightUnit = .kg, profile: TrainingProfile? = nil, status: [String] = [],
                    program: ProgramBrief? = nil, weekGoal: (goal: Int, done: Int)? = nil, lastWorkout: String? = nil,
                    records: [PersonalRecord] = [], memory: [MemoryNote] = [], sections: [Section] = [],
                    healthSections: [HealthDerived<Section>] = [], healthAge: HealthDerived<Int>? = nil) {
            self.route = route
            self.replyLanguage = replyLanguage
            self.unit = unit
            self.profile = profile
            self.status = status
            self.program = program
            self.weekGoal = weekGoal
            self.lastWorkout = lastWorkout
            self.records = records
            self.memory = memory
            self.sections = sections
            self.healthSections = healthSections
            self.healthAge = healthAge
        }
    }

    /// Records in the brief.
    public static let briefRecords = 6

    /// The first message's context block. `now`: `AIPromptContext.now()`; `date`: the moment it is
    /// written (expired memory notes are left out).
    public static func context(_ brief: Brief, now: String, sharing: Sharing, at date: Date = Date(),
                               timeZone: TimeZone = .current) -> String {
        var lines = [
            "Mode: \(brief.route.mode)",
            "Reply language: \(brief.replyLanguage)",
            brief.unit == .kg ? "Units: kg" : "Units: kg in tools; the person sees \(brief.unit.rawValue) – convert for them",
            now,
        ]
        var athlete: [String] = []
        if let profile = brief.profile {
            var text = "Training profile: goal \(profile.goal.rawValue), experience \(profile.experience.rawValue)"
            if let age = profile.age ?? brief.healthAge?.value(sharing) { text += ", age \(age)" }
            athlete.append(text)
        }
        athlete += brief.status
        if let program = brief.program { athlete.append(program.line) } else { athlete.append("Active program: none") }
        if let goal = brief.weekGoal {
            athlete.append("Week goal: \(count(goal.goal, "workout day")), \(goal.done) so far")
        }
        if let last = brief.lastWorkout { athlete.append("Last workout: \(last)") }
        let records = StatsEngine.collapsedPerExercise(brief.records).sorted { $0.date > $1.date }.prefix(briefRecords)
        if !records.isEmpty {
            let list = records.map { "\($0.exerciseName) \($0.detail(unit: .kg)) (\(ExchangeDate.day($0.date, timeZone: timeZone)))" }
            athlete.append("Recent records (confirmed by George): " + list.joined(separator: "; "))
        }
        lines += ["", "Athlete"] + athlete.map { "- \($0)" }
        if let memory = memorySection(brief.memory, at: date) {
            lines += ["", "What George remembers", memory]
        }
        for section in brief.sections where allows(section.source, sharing) {
            lines += ["", section.title, section.body]
        }
        for section in brief.healthSections.compactMap({ $0.value(sharing) }) {
            lines += ["", section.title + " (Apple Health, shared by the person)", section.body]
        }
        return contextTag + "\n" + lines.joined(separator: "\n") + "\n</context>"
    }

    static func allows(_ source: Brief.Section.Source, _ sharing: Sharing) -> Bool {
        switch source {
        case .george: return true
        case .nina: return sharing.nina
        case .thalia: return sharing.thalia
        }
    }

    // MARK: Later messages

    /// "Since your last message: you logged Upper A (52 min, 18 sets); energy check-in 4 of 5." – nil
    /// when nothing happened.
    public static func sinceLastMessage(_ events: [String]) -> String? {
        let cleaned = events.map { $0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".;"))) }
            .filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return nil }
        return "Since your last message: " + cleaned.joined(separator: "; ") + "."
    }

    /// "you logged Upper A (52 min, 18 sets)".
    public static func loggedEvent(_ session: SessionRecord) -> String {
        let minutes = Int((session.durationSeconds / 60).rounded())
        var details: [String] = []
        if minutes > 0 { details.append("\(minutes) min") }
        let sets = session.content.workingSets
        if sets > 0 { details.append(count(sets, "set")) }
        return "you logged \(session.title)" + (details.isEmpty ? "" : " (\(details.joined(separator: ", ")))")
    }

    /// The blocks that go before a later message: the context ("Today is …" and what happened since)
    /// and George's notes on cards.
    public static func laterContext(now: String, since events: [String] = [], notes: [String] = []) -> [String] {
        var lines = [now]
        if let since = sinceLastMessage(events) { lines.append(since) }
        return [contextTag + "\n" + lines.joined(separator: "\n") + "\n</context>"] + notes.map(note)
    }

    /// The note after an answer a safety classifier stopped (sent with the next message).
    public static let refusedNote = note("The previous answer was stopped by a safety classifier. Don't guess why; answer the new message as usual.")
}

/// Two Health values compare by what they hold (SwiftUI's change checks); reading still needs the switch.
extension GeorgeAI.HealthDerived: Equatable where Value: Equatable {}
