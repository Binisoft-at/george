import Foundation
import BinisoftKitCore

// The training targets in Thalia's Planbasis (ThaliaPlanBasis.swift), read from the owner's own German or English
// words: "Dreimal pro Woche Bewegung, je mindestens 30 Minuten." → 3 sessions a week of at least 30 min;
// "Jede Woche fünf Minuten länger, höchstens 45 Minuten." → +5 min a week from the section's start, at most 45.
//
// Only sections about training count (keywords in the title or text: Sport, Training, Bewegung, Kraft, Gym, Laufen,
// Run, Strength, Cardio …). What can't be read is simply not a target; George never guesses a number. Daily and
// monthly patterns ("täglich 10 Minuten", "zweimal im Monat") are left out: George's targets are weekly.

/// Training targets read from Thalia's Planbasis.
public enum PlanBasisTargets {
    /// What one section asks for.
    public struct Parsed: Equatable, Sendable {
        public var sessionsPerWeek: Int?
        public var minutesPerSession: Int?
        public var minutesPerWeek: Int?
        public var progression: Progression?

        public init(sessionsPerWeek: Int? = nil, minutesPerSession: Int? = nil, minutesPerWeek: Int? = nil,
                    progression: Progression? = nil) {
            self.sessionsPerWeek = sessionsPerWeek
            self.minutesPerSession = minutesPerSession
            self.minutesPerWeek = minutesPerWeek
            self.progression = progression
        }

        public var isEmpty: Bool {
            sessionsPerWeek == nil && minutesPerSession == nil && minutesPerWeek == nil && progression == nil
        }
    }

    /// "Each week five minutes longer, at most 45 minutes".
    public struct Progression: Equatable, Hashable, Sendable, Codable {
        /// Minutes added each `everyWeeks` weeks.
        public var stepMinutes: Int
        public var capMinutes: Int?
        public var everyWeeks: Int

        public init(stepMinutes: Int, capMinutes: Int? = nil, everyWeeks: Int = 1) {
            self.stepMinutes = stepMinutes
            self.capMinutes = capMinutes
            self.everyWeeks = max(1, everyWeeks)
        }

        /// "5 min longer each week, up to 45 min"
        public var line: String {
            var text = "\(stepMinutes) min longer " + (everyWeeks == 1 ? "each week" : "every \(everyWeeks) weeks")
            if let capMinutes { text += ", up to \(capMinutes) min" }
            return text
        }

        /// The value after `weeks` full weeks from `base`: never below the base, never above the cap.
        public func applied(to base: Int, weeks: Int) -> Int {
            let steps = max(0, weeks) / max(1, everyWeeks)
            let grown = base + stepMinutes * steps
            guard let capMinutes else { return grown }
            return max(base, min(capMinutes, grown))
        }
    }

    /// The week's targets as of a day: all training sections that apply, merged (the highest of each), with their
    /// progressions applied from each section's start.
    public struct Weekly: Equatable, Hashable, Sendable, Codable {
        public var sessionsPerWeek: Int?
        public var minutesPerSession: Int?
        public var minutesPerWeek: Int?
        /// The progression that set a target, if one did.
        public var progression: Progression?
        /// The training sections it comes from (ids and headings), in Thalia's order.
        public var entryIDs: [String]
        public var headings: [String]

        public init(sessionsPerWeek: Int? = nil, minutesPerSession: Int? = nil, minutesPerWeek: Int? = nil,
                    progression: Progression? = nil, entryIDs: [String] = [], headings: [String] = []) {
            self.sessionsPerWeek = sessionsPerWeek
            self.minutesPerSession = minutesPerSession
            self.minutesPerWeek = minutesPerWeek
            self.progression = progression
            self.entryIDs = entryIDs
            self.headings = headings
        }

        /// A number George can check a week against.
        public var hasTargets: Bool { sessionsPerWeek != nil || minutesPerSession != nil || minutesPerWeek != nil }

        /// "3 sessions a week, at least 30 min"; "" without targets.
        public var line: String {
            var parts: [String] = []
            if let sessionsPerWeek {
                parts.append("\(sessionsPerWeek) \(sessionsPerWeek == 1 ? "session" : "sessions") a week")
                if let minutesPerSession { parts.append("at least \(minutesPerSession) min") }
            } else if let minutesPerSession {
                parts.append("sessions of at least \(minutesPerSession) min")
            }
            if let minutesPerWeek { parts.append("\(minutesPerWeek) min a week" + (parts.isEmpty ? "" : " in total")) }
            guard let first = parts.first else { return "" }
            return ([first.prefix(1).uppercased() + first.dropFirst()] + parts.dropFirst()).joined(separator: ", ")
        }

        /// "From Thalia's Planbasis: 3 sessions a week, at least 30 min"
        public var sourceLine: String {
            hasTargets ? "From Thalia's Planbasis: \(line)" : "Thalia's Planbasis has no numbers George can count yet."
        }
    }

    // MARK: Sections

    /// Whether a section is about training (a keyword in its title or text, German or English).
    public static func isTrainingRelated(_ entry: ThaliaPlanBasisEntry) -> Bool {
        isTrainingRelated(text: entry.title + "\n" + entry.text)
    }

    public static func isTrainingRelated(text: String) -> Bool {
        words(text).contains(where: isTrainingWord)
    }

    /// The training sections that apply on `day`, in Thalia's order.
    public static func trainingEntries(_ file: ThaliaPlanBasisFile?, on day: String) -> [ThaliaPlanBasisEntry] {
        (file?.active(on: day) ?? []).filter(isTrainingRelated)
    }

    /// The targets as of `day` ("2026-12-24"); nil without a training section that applies.
    public static func weekly(_ file: ThaliaPlanBasisFile?, on day: String, timeZone: TimeZone = .current) -> Weekly? {
        let entries = trainingEntries(file, on: day)
        guard !entries.isEmpty else { return nil }
        let parsed = entries.map { (entry: $0, parsed: parse(title: $0.title, text: $0.text)) }
        var result = Weekly(entryIDs: entries.map(\.id), headings: entries.map(\.heading))
        result.sessionsPerWeek = parsed.compactMap(\.parsed.sessionsPerWeek).max()
        result.minutesPerSession = parsed.compactMap(\.parsed.minutesPerSession).max()
        result.minutesPerWeek = parsed.compactMap(\.parsed.minutesPerWeek).max()
        let mergedSession = result.minutesPerSession
        let mergedWeek = result.minutesPerWeek
        for item in parsed {
            guard let progression = item.parsed.progression else { continue }
            let weeks = item.entry.startDay(timeZone: timeZone).flatMap { start -> Int? in
                guard let from = BinisoftExchange.civilDays(start), let now = BinisoftExchange.civilDays(day) else { return nil }
                return max(0, (now - from) / 7)
            } ?? 0
            // Its own section's base first, then the merged one: per session before per week.
            if let base = item.parsed.minutesPerSession ?? (item.parsed.minutesPerWeek == nil ? mergedSession : nil) {
                let value = progression.applied(to: base, weeks: weeks)
                if value >= (result.minutesPerSession ?? 0) {
                    if value > base { result.progression = progression }
                    result.minutesPerSession = value
                }
            } else if let base = item.parsed.minutesPerWeek ?? mergedWeek {
                let value = progression.applied(to: base, weeks: weeks)
                if value >= (result.minutesPerWeek ?? 0) {
                    if value > base { result.progression = progression }
                    result.minutesPerWeek = value
                }
            } else if result.progression == nil {
                result.progression = progression
            }
        }
        return result
    }

    /// The text for George AI: the training sections that apply on `day` (title, text, kind, dates), the targets read
    /// from them, and this week's progress (`PlanFit.week`). The Planbasis is the owner's own text, not Health data.
    public static func aiSummary(_ file: ThaliaPlanBasisFile?, on day: String, progress: PlanFit.Week? = nil,
                                 adherence: Double? = nil, timeZone: TimeZone = .current) -> AIJSON {
        let entries = trainingEntries(file, on: day)
        var object: [String: AIJSON] = [
            "source": "thalia_planbasis",
            "day": .string(day),
            "health_derived": false,
            "entries": .array(entries.map { entry in
                var row: [String: AIJSON] = ["title": .string(entry.title), "text": .string(entry.text)]
                if !entry.kindRaw.isEmpty { row["kind"] = .string(entry.kindRaw) }
                if let from = entry.from { row["from"] = .string(from) }
                if let to = entry.to { row["to"] = .string(to) }
                return .object(row)
            }),
        ]
        if let weekly = weekly(file, on: day, timeZone: timeZone), weekly.hasTargets || weekly.progression != nil {
            var targets: [String: AIJSON] = [:]
            if let value = weekly.sessionsPerWeek { targets["sessions_per_week"] = .number(Double(value)) }
            if let value = weekly.minutesPerSession { targets["min_minutes_per_session"] = .number(Double(value)) }
            if let value = weekly.minutesPerWeek { targets["minutes_per_week"] = .number(Double(value)) }
            if let progression = weekly.progression {
                var row: [String: AIJSON] = ["step_minutes": .number(Double(progression.stepMinutes)),
                                             "every_weeks": .number(Double(progression.everyWeeks))]
                if let cap = progression.capMinutes { row["cap_minutes"] = .number(Double(cap)) }
                targets["progression"] = .object(row)
            }
            if weekly.hasTargets { targets["summary"] = .string(weekly.line) }
            object["targets"] = .object(targets)
        }
        if let progress { object["this_week"] = progress.aiSummary() }
        if let adherence, adherence.isFinite {
            object["weeks_met_share_last_4"] = .number((min(1, max(0, adherence)) * 100).rounded() / 100)
        }
        if entries.isEmpty { object["note"] = "No training section of the Planbasis applies today." }
        return .object(object)
    }

    // MARK: Reading the words

    /// What one section's title and text ask for. The title is read too ("3x Training pro Woche").
    public static func parse(title: String = "", text: String) -> Parsed {
        var result = Parsed()
        var steps: [Progression] = []
        var caps: [Int] = []
        for clause in clauses(title) + clauses(text) {
            let read = readClause(clause)
            if let value = read.sessions { result.sessionsPerWeek = max(result.sessionsPerWeek ?? 0, value) }
            if let value = read.perSession { result.minutesPerSession = max(result.minutesPerSession ?? 0, value) }
            if let value = read.perWeek { result.minutesPerWeek = max(result.minutesPerWeek ?? 0, value) }
            if let step = read.step { steps.append(step) }
            caps += read.caps
        }
        if var step = steps.first {
            if step.capMinutes == nil, let cap = caps.max() { step.capMinutes = cap }
            result.progression = step
        }
        return result
    }

    struct Token: Equatable {
        var word: String
        var number: Double?
    }

    private struct ClauseRead {
        var sessions: Int?
        var perSession: Int?
        var perWeek: Int?
        var step: Progression?
        var caps: [Int] = []
    }

    private enum Unit { case times, sessions, days, minutes, hours }

    private static func readClause(_ t: [Token]) -> ClauseRead {
        var read = ClauseRead()
        let words = Set(t.map(\.word))
        let hasWeek = !words.isDisjoint(with: weekWords)
        let hasMonth = !words.isDisjoint(with: monthWords)
        let isDaily = !words.isDisjoint(with: dailyWords) || t.indices.dropFirst().contains { i in
            dayWords.contains(t[i].word) && dayLeadIns.contains(t[i - 1].word)
        }
        let isTotal = !words.isDisjoint(with: totalWords)
        if isDaily && !hasWeek { return read }
        if hasMonth && !hasWeek { return read }

        // Counts: "dreimal", "3x", "drei Einheiten", "an 3 Tagen", "alle 2 Tage".
        var counts: [Int] = []
        for i in t.indices {
            if let n = timesWord(t[i].word) {
                if hasWeek { counts.append(n) }
                continue
            }
            guard let unit = units[t[i].word], unit == .times || unit == .sessions || unit == .days,
                  let amount = amount(before: i, in: t), amount.value >= 1, amount.value == amount.value.rounded(),
                  amount.value <= 31 else { continue }
            let n = Int(amount.value)
            if unit == .days, amount.start >= 1, ["alle", "every"].contains(t[amount.start - 1].word) {
                counts.append(max(1, 7 / n))
                continue
            }
            switch unit {
            case .times, .days:
                if hasWeek { counts.append(n) }
            default:
                counts.append(n)
            }
        }
        if let most = counts.max() { read.sessions = min(14, max(1, most)) }

        // Minutes: targets, steps of a progression and caps.
        var bases: [(minutes: Int, saysWeek: Bool, readsWeekly: Bool)] = []
        var hasStep = false
        for i in t.indices {
            guard let unit = units[t[i].word], unit == .minutes || unit == .hours else { continue }
            var found = amount(before: i, in: t)
            var stepBetween = false
            if found == nil, i >= 2, stepAfterWords.contains(t[i - 1].word), let n = number(t[i - 2]) {
                // "5 more minutes"
                found = (n, i - 2)
                stepBetween = true
            }
            if found == nil, unit == .hours, i >= 1, ["an", "a", "one", "eine", "ein", "einer"].contains(t[i - 1].word) {
                found = (i >= 2 && ["half", "halbe"].contains(t[i - 2].word) ? 0.5 : 1, i - 1)
            }
            guard let amount = found, amount.value > 0 else { continue }
            let minutes = Int((unit == .hours ? amount.value * 60 : amount.value).rounded())
            guard minutes >= 1, minutes <= 3000 else { continue }
            if isCap(before: amount.start, in: t) {
                if minutes <= 600 { read.caps.append(minutes) }
                continue
            }
            if stepBetween || isStep(amountStart: amount.start, unitIndex: i, in: t) {
                hasStep = true
                guard read.step == nil, minutes <= 60, !hasMonth else { continue }
                read.step = Progression(stepMinutes: minutes, everyWeeks: everyWeeks(in: t) ?? 1)
                continue
            }
            let perSessionMarked = (max(0, amount.start - 2)..<amount.start).contains { perSessionWords.contains(t[$0].word) }
            if perSessionMarked {
                bases.append((minutes, false, false))
            } else {
                // "150 Minuten pro Woche", "insgesamt 150 Minuten"; otherwise a week's minutes when the clause names a
                // week but no number of sessions ("Pro Woche 2 Stunden Sport"), or two hours and more beside a count
                // (the lenient reading: a week's total is easier to meet than each session's).
                let says = isTotal || followedByWeek(unitIndex: i, in: t)
                let reads = hasWeek && (counts.isEmpty || minutes >= 120)
                bases.append((minutes, says, reads))
            }
        }
        // In a clause with a progression the week words belong to it: its other minutes are per session unless
        // they say "a week" themselves.
        for base in bases {
            let perWeek = base.saysWeek || (!hasStep && base.readsWeekly)
            if perWeek {
                read.perWeek = max(read.perWeek ?? 0, base.minutes)
            } else if base.minutes <= 600 {
                read.perSession = max(read.perSession ?? 0, base.minutes)
            }
        }
        if var step = read.step, let cap = read.caps.max() {
            step.capMinutes = cap
            read.step = step
        }
        return read
    }

    /// The amount just before index `u`: a digit or number word ("forty five" too), the lower end of a range
    /// ("2–3", "30 bis 45").
    private static func amount(before u: Int, in t: [Token]) -> (value: Double, start: Int)? {
        guard u >= 1, var value = number(t[u - 1]) else { return nil }
        var start = u - 1
        if start >= 1, value >= 1, value < 10, value == value.rounded(), let tens = englishTens[t[start - 1].word] {
            value += tens
            start -= 1
        }
        if start >= 2, rangeWords.contains(t[start - 1].word), let low = number(t[start - 2]), low <= value {
            value = low
            start -= 2
        }
        return (value, start)
    }

    private static func number(_ token: Token) -> Double? {
        token.number ?? numberWords[token.word]
    }

    private static func isCap(before start: Int, in t: [Token]) -> Bool {
        guard start >= 1 else { return false }
        let one = t[start - 1].word
        if capWords.contains(one) {
            // "30 bis 45" is a range, not a cap.
            return !(one == "bis" && start >= 2 && number(t[start - 2]) != nil)
        }
        guard start >= 2 else { return false }
        let two = t[start - 2].word
        if ["zu", "auf", "of"].contains(one), capWords.contains(two) { return true }
        if (two == "up" && one == "to") || (two == "at" && one == "most") { return true }
        if ["als", "than"].contains(one), ["mehr", "more"].contains(two) { return true }
        return false
    }

    /// "5 Minuten länger", "plus 5 min", "um 5 Minuten steigern", "add 5 minutes", "increase by 5 minutes".
    private static func isStep(amountStart: Int, unitIndex: Int, in t: [Token]) -> Bool {
        if unitIndex + 1 < t.count, stepAfterWords.contains(t[unitIndex + 1].word) { return true }
        var j = amountStart - 1
        var looked = 0
        while j >= 0, looked < 3 {
            let word = t[j].word
            if stepBeforeWords.contains(word) { return true }
            guard ["um", "by", "jeweils", "je", "each", "noch"].contains(word) else { break }
            j -= 1
            looked += 1
        }
        var k = unitIndex + 1
        while k < t.count, k <= unitIndex + 2 {
            if stepVerbs.contains(t[k].word) { return true }
            k += 1
        }
        return false
    }

    /// "alle 2 Wochen" / "every 2 weeks" → 2.
    private static func everyWeeks(in t: [Token]) -> Int? {
        for i in t.indices.dropFirst(2) where weekWords.contains(t[i].word) && ["alle", "every"].contains(t[i - 2].word) {
            if let n = number(t[i - 1]), n >= 1, n <= 8, n == n.rounded() { return Int(n) }
        }
        return nil
    }

    /// "150 Minuten pro Woche", "150 min/Woche", "150 minutes a week".
    private static func followedByWeek(unitIndex: Int, in t: [Token]) -> Bool {
        var j = unitIndex + 1
        while j < t.count, j <= unitIndex + 3 {
            let word = t[j].word
            if weekWords.contains(word) { return true }
            guard weekConnectors.contains(word) else { return false }
            j += 1
        }
        return false
    }

    private static func timesWord(_ word: String) -> Int? {
        if let n = englishTimes[word] { return n }
        guard word.hasSuffix("mal"), word.count > 3 else { return nil }
        let stem = String(word.dropLast(3))
        guard let n = numberWords[stem], n >= 1, n <= 14, n == n.rounded() else { return nil }
        return Int(n)
    }

    // MARK: Tokens

    /// Lower case, with ä/ö/ü/ß folded to a/o/u/ss (the word lists hold both "funf" and "fuenf").
    static func fold(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for character in text.lowercased() {
            switch character {
            case "ä", "à", "á", "â": out.append("a")
            case "ö", "ò", "ó", "ô": out.append("o")
            case "ü", "ù", "ú", "û": out.append("u")
            case "é", "è", "ê": out.append("e")
            case "ß": out.append("ss")
            default: out.append(character)
            }
        }
        return out
    }

    /// The words of a text, folded.
    static func words(_ text: String) -> [String] {
        clauses(text).flatMap { $0.map(\.word) }
    }

    /// The text in clauses (split at . ! ? ; : and line breaks – not inside "1.5" or after "max."), each a list of
    /// words, numbers, "~" for a dash, "pro" for a slash and "plus" for a plus sign.
    static func clauses(_ text: String) -> [[Token]] {
        let chars = Array(fold(text))
        var clauses: [[Token]] = []
        var current: [Token] = []
        func flush() {
            if !current.isEmpty { clauses.append(current) }
            current = []
        }
        func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if isDigit(c) {
                var digits = ""
                var j = i
                while j < chars.count, isDigit(chars[j]) { digits.append(chars[j]); j += 1 }
                if j + 1 < chars.count, chars[j] == "," || chars[j] == ".", isDigit(chars[j + 1]) {
                    digits.append(".")
                    j += 1
                    while j < chars.count, isDigit(chars[j]) { digits.append(chars[j]); j += 1 }
                }
                current.append(Token(word: digits, number: Double(digits)))
                i = j
            } else if c.isLetter {
                var word = ""
                var j = i
                while j < chars.count, chars[j].isLetter { word.append(chars[j]); j += 1 }
                current.append(Token(word: word, number: nil))
                i = j
            } else {
                if c.isNewline {
                    flush()
                } else {
                    switch c {
                    case ".":
                        if let last = current.last, last.number == nil, abbreviations.contains(last.word) { break }
                        flush()
                    case "!", "?", ";", ":", "•": flush()
                    case "-", "–", "—": current.append(Token(word: "~", number: nil))
                    case "/": current.append(Token(word: "pro", number: nil))
                    case "+": current.append(Token(word: "plus", number: nil))
                    default: break
                    }
                }
                i += 1
            }
        }
        flush()
        return clauses
    }

    // MARK: Word lists (folded)

    static func isTrainingWord(_ word: String) -> Bool {
        guard word.count >= 2, !notTraining.contains(word) else { return false }
        if trainingExact.contains(word) { return true }
        if trainingPrefixes.contains(where: { word.hasPrefix($0) }) { return true }
        return trainingSuffixes.contains(where: { word.count > $0.count && word.hasSuffix($0) })
    }

    static let trainingExact: Set<String> = [
        "sport", "training", "trainieren", "trainiere", "trainiert", "bewegung", "bewegen", "kraft", "gym", "gymnastik",
        "fitness", "laufen", "lauf", "laufe", "joggen", "jogging", "rad", "radfahren", "radeln", "radtour", "fahrrad",
        "schwimmen", "workout", "workouts", "run", "runs", "running", "strength", "cardio", "ausdauer", "yoga", "pilates",
        "hiit", "mobility", "dehnen", "stretching", "walking", "wandern", "spazieren", "spaziergang", "spaziergange",
        "exercise", "exercises", "exercising", "lifting", "weights", "swim", "swimming", "cycling", "bike", "biking",
        "dauerlauf", "waldlauf", "intervalle", "klettern", "bouldern", "rudern", "tennis", "fussball", "gewichte",
    ]
    static let trainingPrefixes = [
        "sport", "training", "trainings", "trainier", "kraft", "workout", "jogg", "schwimm", "cardio", "ausdauer",
        "fitness", "bewegung", "laufeinheit", "laufrunde", "lauftraining", "radfahr", "krafttrain",
    ]
    static let trainingSuffixes = ["training", "sport", "workout", "workouts", "trainings"]
    /// Words that look like training but aren't ("transport", "laufende Kosten", "Kraftstoff").
    static let notTraining: Set<String> = [
        "transport", "transporte", "kraftstoff", "kraftwerk", "kraftfahrzeug", "kraftfahrzeuge", "laufend", "laufende",
        "laufenden", "laufender", "rund", "runter", "gymnasium", "sportwagen",
    ]

    static let weekWords: Set<String> = ["woche", "wochen", "wochentlich", "woechentlich", "week", "weeks", "weekly", "wk"]
    static let monthWords: Set<String> = ["monat", "monate", "monatlich", "month", "months", "monthly"]
    static let dailyWords: Set<String> = ["taglich", "taeglich", "tagtaglich", "daily", "everyday"]
    static let dayWords: Set<String> = ["tag", "day"]
    static let dayLeadIns: Set<String> = ["jeden", "jedem", "every", "each", "pro", "per", "am", "a", "im"]
    static let totalWords: Set<String> = ["insgesamt", "gesamt", "total", "zusammen", "summe"]
    static let perSessionWords: Set<String> = ["je", "jeweils", "each"]
    static let weekConnectors: Set<String> = ["pro", "per", "a", "die", "der", "in", "im", "the", "each", "every", "jede", "jeder", "~"]
    static let rangeWords: Set<String> = ["~", "bis", "to", "oder", "or"]
    static let capWords: Set<String> = ["hochstens", "hoechstens", "maximal", "max", "maximum", "bis", "langstens", "laengstens"]
    static let stepAfterWords: Set<String> = ["langer", "laenger", "mehr", "longer", "more", "extra", "zusatzlich", "zusaetzlich", "dazu"]
    static let stepBeforeWords: Set<String> = [
        "plus", "add", "adding", "increase", "increasing", "steigern", "steigere", "steigert", "steigerung", "erhohen",
        "erhoehen", "erhohe", "erhoehe", "verlangern", "verlaengern",
    ]
    static let stepVerbs: Set<String> = [
        "steigern", "steigere", "steigert", "erhohen", "erhoehen", "erhoht", "erhoeht", "verlangern", "verlaengern",
        "verlangert", "verlaengert", "increase", "increased",
    ]
    static let abbreviations: Set<String> = ["max", "min", "mind", "ca", "bzw", "zb", "inkl", "std", "wo", "mo", "evtl"]

    private static let units: [String: Unit] = {
        var map: [String: Unit] = [:]
        for word in ["mal", "x", "times", "time"] { map[word] = .times }
        for word in ["einheit", "einheiten", "trainingseinheit", "trainingseinheiten", "sporteinheit", "sporteinheiten",
                     "training", "trainings", "session", "sessions", "workout", "workouts", "laufe", "runs"] { map[word] = .sessions }
        for word in ["tag", "tage", "tagen", "day", "days", "trainingstag", "trainingstage", "trainingstagen", "sporttag",
                     "sporttage", "sporttagen"] { map[word] = .days }
        for word in ["min", "mins", "minute", "minuten", "minutes"] { map[word] = .minutes }
        for word in ["h", "std", "stunde", "stunden", "hour", "hours", "hr", "hrs"] { map[word] = .hours }
        return map
    }()

    static let englishTimes: [String: Int] = ["once": 1, "twice": 2, "thrice": 3]
    static let englishTens: [String: Double] = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60]

    static let numberWords: [String: Double] = {
        var map: [String: Double] = [
            "ein": 1, "eine": 1, "einen": 1, "einer": 1, "einem": 1, "eins": 1, "zwei": 2, "zwo": 2, "drei": 3, "vier": 4, "funf": 5,
            "fuenf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwolf": 12, "zwoelf": 12,
            "funfzehn": 15, "fuenfzehn": 15, "zwanzig": 20, "dreissig": 30, "vierzig": 40, "funfzig": 50, "fuenfzig": 50,
            "sechzig": 60, "siebzig": 70, "achtzig": 80, "neunzig": 90, "halbe": 0.5, "halben": 0.5, "half": 0.5,
            "eineinhalb": 1.5, "anderthalb": 1.5,
            "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
            "eleven": 11, "twelve": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60,
            "ninety": 90,
        ]
        let ones: [(String, Double)] = [("ein", 1), ("zwei", 2), ("drei", 3), ("vier", 4), ("funf", 5), ("fuenf", 5),
                                        ("sechs", 6), ("sieben", 7), ("acht", 8), ("neun", 9)]
        let tens: [(String, Double)] = [("zwanzig", 20), ("dreissig", 30), ("vierzig", 40), ("funfzig", 50),
                                        ("fuenfzig", 50), ("sechzig", 60)]
        for (one, a) in ones {
            for (ten, b) in tens { map[one + "und" + ten] = a + b }
        }
        return map
    }()
}
