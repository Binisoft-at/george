import Foundation

/// Small, locale-light formatting helpers shared by the iOS, macOS and watchOS apps.
public enum Format {
    public static func weight(_ kg: Double, unit: WeightUnit) -> String {
        let value = unit.fromKilograms(kg)
        return "\(number(value)) \(unit.rawValue)"
    }

    /// 12 -> "12", 12.5 -> "12.5", 12.25 -> "12.25". Not a number reads "0", and a value that rounds
    /// to zero never reads "-0".
    public static func number(_ value: Double) -> String {
        guard !value.isNaN else { return "0" }
        if value.rounded() == value {
            // Int(_:) traps on infinity and beyond its range: such a number (bad stored data) prints as is.
            return abs(value) < 1e15 ? String(Int(value)) : String(format: "%.0f", value)
        }
        let rounded = (value * 100).rounded() / 100
        var text = String(format: "%.2f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text == "-0" ? "0" : text
    }

    /// 45 -> "45s", 90 -> "1:30", 600 -> "10 min", 3700 -> "1h 1m"
    public static func shortDuration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds)s" }
        if seconds >= 3600 {
            let h = seconds / 3600
            let m = (seconds % 3600) / 60
            return m == 0 ? "\(h)h" : "\(h)h \(m)m"
        }
        if seconds % 60 == 0 { return "\(seconds / 60) min" }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// Clock style: 65 -> "1:05", 3725 -> "1:02:05"
    public static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// "42 min", "1h 5m"
    public static func minutes(_ seconds: Double) -> String {
        let total = Int((seconds / 60).rounded())
        if total < 60 { return "\(total) min" }
        let h = total / 60
        let m = total % 60
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    public static func distance(_ meters: Double) -> String {
        if meters >= 1000 { return "\(number((meters / 10).rounded() / 100)) km" }
        return "\(number(meters.rounded())) m"
    }

    /// Program weeks as the CSV writes them: [1, 2, 4] -> "1-2/4", [3] -> "3", [3, 4, 5, 6] -> "3-6".
    /// Also the id of a week version ("w" + this).
    public static func weekSpec(_ weeks: [Int]) -> String {
        let sorted = Array(Set(weeks)).sorted()
        var parts: [String] = []
        var index = 0
        while index < sorted.count {
            var end = index
            while end + 1 < sorted.count && sorted[end + 1] == sorted[end] + 1 { end += 1 }
            parts.append(end == index ? String(sorted[index]) : "\(sorted[index])-\(sorted[end])")
            index = end + 1
        }
        return parts.joined(separator: "/")
    }

    public static func volume(_ kg: Double, unit: WeightUnit) -> String {
        let value = unit.fromKilograms(kg)
        if value >= 10_000 { return "\(number((value / 100).rounded() / 10))k \(unit.rawValue)" }
        return "\(Int(value.rounded())) \(unit.rawValue)"
    }
}

/// Parsing of loosely written durations/distances/numbers as they appear in CSVs and quick inputs.
public enum LooseParse {
    /// "30", "30s", "45 sec", "1:30", "2m", "2 min", "1h", "1h30m", "90''" -> seconds. A bare number
    /// is seconds. German units with or without a dot ("4 Min.", "30 Sek.", "1 Std.") are read only
    /// where the older rules found nothing, so every cell that parsed before still parses the same.
    /// Ranges ("5-8 min") and "4x4" stay unreadable.
    public static func seconds(_ raw: String) -> Int? {
        seconds(raw, extended: false) ?? seconds(raw, extended: true)
    }

    /// `extended`: German units and a dot after a unit ("Min.").
    private static func seconds(_ raw: String, extended: Bool) -> Int? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return nil }
        text = text.replacingOccurrences(of: "''", with: "s").replacingOccurrences(of: "\"", with: "s")
        if text.contains(":") {
            let parts = text.split(separator: ":").map { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard parts.allSatisfy({ $0 != nil }) else { return nil }
            let values = parts.compactMap { $0 }
            // Absurd parts ("99999999999:00") would overflow the multiplication below.
            guard values.allSatisfy({ (0..<1_000_000).contains($0) }) else { return nil }
            if values.count == 2 { return values[0] * 60 + values[1] }
            if values.count == 3 { return values[0] * 3600 + values[1] * 60 + values[2] }
            return nil
        }
        // Tokenize into number+unit pairs: "1h30m", "2 min", "45sec"
        var total = 0.0
        var number = ""
        var unit = ""
        var matchedAny = false
        func flush() -> Bool {
            guard !number.isEmpty else { return unit.isEmpty }
            guard let value = Double(number.replacingOccurrences(of: ",", with: ".")) else { return false }
            switch unit {
            case "", "s", "sec", "secs", "second", "seconds": total += value
            case "m", "min", "mins", "minute", "minutes", "'": total += value * 60
            case "h", "hr", "hrs", "hour", "hours": total += value * 3600
            case "sek" where extended, "sekunde" where extended, "sekunden" where extended: total += value
            case "minuten" where extended: total += value * 60
            case "std" where extended, "stunde" where extended, "stunden" where extended: total += value * 3600
            default: return false
            }
            matchedAny = true
            number = ""
            unit = ""
            return true
        }
        for ch in text {
            // "4 Min.": the dot ends an abbreviated unit.
            if extended && ch == "." && !unit.isEmpty { continue }
            if ch.isNumber || ch == "." || ch == "," {
                if !unit.isEmpty { guard flush() else { return nil } }
                number.append(ch)
            } else if ch.isLetter || ch == "'" {
                unit.append(ch)
            } else if ch == " " {
                continue
            } else {
                return nil
            }
        }
        guard flush(), matchedAny else { return nil }
        // A runaway number ("999…9s") is no duration – and Int(_:) would trap on it.
        guard total.isFinite, total >= 0, total < 1_000_000_000 else { return nil }
        return Int(total.rounded())
    }

    /// "400", "400m", "1.5km", "1 mi", "800 yd" -> meters
    public static func meters(_ raw: String) -> Double? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: " ", with: "")
        guard !text.isEmpty else { return nil }
        let numberPart = String(text.prefix { $0.isNumber || $0 == "." || $0 == "," }).replacingOccurrences(of: ",", with: ".")
        let unitPart = String(text.dropFirst(numberPart.count))
        guard let value = Double(numberPart), value.isFinite else { return nil }
        switch unitPart {
        case "", "m", "meter", "meters", "metre", "metres": return value
        case "km", "k": return value * 1000
        case "mi", "mile", "miles": return value * 1609.344
        case "yd", "yard", "yards": return value * 0.9144
        case "ft", "feet": return value * 0.3048
        default: return nil
        }
    }

    public static func double(_ raw: String) -> Double? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
            .lowercased()
            .replacingOccurrences(of: "kg", with: "")
            .replacingOccurrences(of: "lbs", with: "")
            .replacingOccurrences(of: "lb", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        // "nan", "inf" and "1e999" are numbers to Double(_:), but they can't be stored (JSON has no
        // NaN or infinity) – a plan with one of them must not lose the whole workout.
        guard let value = Double(text), value.isFinite else { return nil }
        return value
    }

    /// The digits after the comma when `raw` is one number written with a decimal comma – "62,5",
    /// "61,25", "1,5 km", "62,5kg" – else nil ("15,12,10", "20,22.5", "abc").
    public static func decimalCommaFractionDigits(_ raw: String) -> Int? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // A unit may follow the number ("62,5 kg", "1,5km", "2,5 min").
        let number = text.prefix { $0.isASCII && ($0.isNumber || $0 == ",") }
        let rest = text.dropFirst(number.count).trimmingCharacters(in: .whitespaces)
        guard rest.allSatisfy({ $0.isLetter || $0 == "'" }) else { return nil }
        let parts = number.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return parts[1].count
    }

    /// Per-set values of a numeric cell (weight, rpe, distance, duration). With `decimalComma` (a
    /// semicolon file written by Excel or Numbers in a comma locale) a comma is a decimal point and
    /// values are separated by `/`, `|` or `;`; a cell with several commas ("15,12,10") is still a list.
    /// Otherwise it splits like `list(_:)`.
    public static func numberList(_ raw: String, decimalComma: Bool) -> [String] {
        guard decimalComma else { return list(raw) }
        let parts = raw.components(separatedBy: CharacterSet(charactersIn: "/;|"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return parts.flatMap { part -> [String] in
            part.filter({ $0 == "," }).count > 1 ? list(part) : [part]
        }
    }

    public static func bool(_ raw: String) -> Bool {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "y", "yes", "true", "x", "each", "both", "each side", "per side", "✓", "✔", "ja": return true
        default: return false
        }
    }

    /// Program weeks written as "3", "3-6", "1/3" or "2-6/8-11" (`,` `;` `/` `|` or spaces between
    /// parts) -> the weeks, sorted, each once. Nil when empty or unreadable (a date Excel made of
    /// "1/3", "W3", "6-3").
    public static func weeks(_ raw: String) -> [Int]? {
        let parts = raw.replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "\\s*-\\s*", with: "-", options: .regularExpression)
            .components(separatedBy: CharacterSet(charactersIn: ",;/| \t"))
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        var weeks = Set<Int>()
        for part in parts {
            let bounds = part.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
            guard (1...2).contains(bounds.count), let low = bounds[0], let high = bounds[bounds.count - 1],
                  low >= 1, low <= high, high <= 1000 else { return nil }
            weeks.formUnion(low...high)
        }
        return weeks.sorted()
    }

    /// A calendar day written "2027-03-01" (also "2027-3-1") or "01.03.2027" -> "2027-03-01"; nil
    /// for anything else, 31 February included.
    public static func day(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let numbers: [Int]
        if text.contains("-") {
            let parts = text.split(separator: "-", omittingEmptySubsequences: false)
            guard parts.count == 3, parts[0].count == 4 else { return nil }
            numbers = parts.compactMap { Int($0) }
        } else {
            let parts = text.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 3, parts[2].count == 4 else { return nil }
            numbers = parts.reversed().compactMap { Int($0) }
        }
        guard numbers.count == 3, (1...9999).contains(numbers[0]), (1...12).contains(numbers[1]),
              (1...31).contains(numbers[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let date = calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2])),
              calendar.component(.day, from: date) == numbers[2] else { return nil }
        return String(format: "%04d-%02d-%02d", numbers[0], numbers[1], numbers[2])
    }

    /// Splits "12,10,8", "12/10/8", "12;10;8" or "12 | 10 | 8" into parts. Ranges like "8-12" stay intact.
    public static func list(_ raw: String) -> [String] {
        let separators = CharacterSet(charactersIn: ",/;|")
        return raw.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
