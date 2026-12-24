import Foundation

/// Helpers for the owner's Anthropic API key. The key itself lives only in the Keychain
/// (BinisoftKit `AIKeychain`); everywhere else the app shows `hint(for:)`.
public enum AIKey {
    /// Every Anthropic API key starts with this.
    public static let prefix = "sk-ant-"

    /// What arrived from the clipboard, cleaned: whitespace, line breaks and quotes removed.
    public static func normalized(_ pasted: String) -> String {
        var text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        let quotes: Set<Character> = ["\"", "'", "`", "\u{201C}", "\u{201D}", "\u{2018}", "\u{2019}"]
        while let first = text.first, quotes.contains(first) { text.removeFirst() }
        while let last = text.last, quotes.contains(last) { text.removeLast() }
        return text.filter { !$0.isWhitespace && !$0.isNewline }
    }

    /// Why a (normalized) key can't be right, in plain words; nil when it looks fine.
    /// Only the API can say whether it really works.
    public static func problem(with key: String) -> String? {
        if key.isEmpty { return "Paste your API key first." }
        if key.hasPrefix(prefix + "admin") {
            return "This is an Admin key. Create a normal API key in the Claude Console instead."
        }
        if !key.hasPrefix(prefix) { return "An Anthropic API key starts with \u{201C}\(prefix)\u{201D}." }
        if key.count < 30 { return "The key looks too short – copy it again from the Claude Console." }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        if key.unicodeScalars.contains(where: { !allowed.contains($0) || !$0.isASCII }) {
            return "The key contains characters that don't belong to it – copy it again."
        }
        return nil
    }

    /// `sk-ant-…xyz4` – the only form of the key that is ever shown or logged.
    public static func hint(for key: String) -> String {
        let tail = key.count > 4 ? String(key.suffix(4)) : ""
        return prefix + "…" + tail
    }

    /// Replaces anything that looks like an Anthropic key with its hint (for logs and error text).
    public static func redacted(_ text: String) -> String {
        guard text.contains(prefix) else { return text }
        var output = ""
        var rest = Substring(text)
        let keyCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        while let range = rest.range(of: prefix) {
            output += rest[..<range.lowerBound]
            var end = range.upperBound
            while end < rest.endIndex, let scalar = rest[end].unicodeScalars.first,
                  rest[end].unicodeScalars.count == 1, scalar.isASCII, keyCharacters.contains(scalar) {
                end = rest.index(after: end)
            }
            output += hint(for: String(rest[range.lowerBound..<end]))
            rest = rest[end...]
        }
        output += rest
        return output
    }
}

/// The person's "yes" to sending data to the AI. Kept on the device, per app; a new `version`
/// (the app changed what it sends) asks again.
public struct AIConsent: Codable, Sendable, Hashable {
    public var version: Int
    public var date: Date

    public init(version: Int, date: Date = Date()) {
        self.version = version
        self.date = date
    }

    public func covers(version required: Int) -> Bool { version >= required }
}

/// Pages of the Claude Console (the owner's Anthropic account) the apps link to.
public enum AIConsoleLinks {
    public static let home = URL(string: "https://platform.claude.com/")!
    /// Create and manage API keys.
    public static let apiKeys = URL(string: "https://platform.claude.com/keys/api-keys")!
    /// Token usage per day and model.
    public static let usage = URL(string: "https://platform.claude.com/spending/api-usage")!
    /// Exact costs.
    public static let cost = URL(string: "https://platform.claude.com/spending/cost")!
    /// Add credit.
    public static let billing = URL(string: "https://platform.claude.com/spending/billing")!
    /// A monthly spend limit.
    public static let spendLimits = URL(string: "https://platform.claude.com/spending/spend-limits")!
}

/// Context lines for the user turn. The system prompt must stay byte-stable for caching, so
/// anything that changes (the date, the time) goes into the message instead.
public enum AIPromptContext {
    /// "Today is Tuesday, 22 December 2026, 09:14 (Europe/Vienna, UTC+01:00)."
    public static func now(_ date: Date = Date(), timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEEE, d MMMM yyyy, HH:mm"
        let seconds = timeZone.secondsFromGMT(for: date)
        let sign = seconds < 0 ? "-" : "+"
        let minutes = abs(seconds) / 60
        let offset = "UTC" + sign + String(format: "%02ld:%02ld", minutes / 60, minutes % 60)
        return "Today is \(formatter.string(from: date)) (\(timeZone.identifier), \(offset))."
    }
}
