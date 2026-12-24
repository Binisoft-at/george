import Foundation

// Display names and circle names are the only free text partners see (App Review 1.2: filtering).
// A name is trimmed, kept to one line of 1–30 characters without hidden characters, and checked
// against a small list of insults and slurs in English and German – whole words only, so
// "Scunthorpe" or "Barsch" pass, case, accents and simple letter swaps ("sh1t") folded.

public enum PartnerNames {
    public static let maxLength = 30

    /// Why a name isn't taken – each with a plain sentence for under the field.
    public enum Problem: String, Hashable, Sendable {
        case empty, tooLong, lineBreaks, hiddenCharacters, tooManyMarks, notAllowed

        public var text: String {
            switch self {
            case .empty: return "Enter a name."
            case .tooLong: return "Keep it to \(PartnerNames.maxLength) characters or fewer."
            case .lineBreaks: return "Use one line, without line breaks."
            case .hiddenCharacters: return "Remove hidden or control characters."
            case .tooManyMarks: return "Use fewer accents or marks on one letter."
            case .notAllowed: return "Please choose a different name."
            }
        }
    }

    public enum Result: Hashable, Sendable {
        /// The name as it is stored and shown: trimmed, inner spaces folded to one.
        case ok(String)
        case rejected(Problem)

        public var name: String? {
            if case .ok(let name) = self { return name }
            return nil
        }

        public var problem: Problem? {
            if case .rejected(let problem) = self { return problem }
            return nil
        }

        /// The sentence to show, nil when the name is fine.
        public var reason: String? { problem?.text }
    }

    /// Ready-made circle names (no typing needed).
    public static let circlePresets = ["Gym crew", "Training partners", "Morning workouts", "Weekend warriors", "Lifting club", "Running crew"]

    /// What a member without a readable name shows as.
    public static let memberFallback = "A partner"
    /// What a circle without a readable name shows as.
    public static let circleFallback = "Circle"
    /// The longest workout title or exercise name partners see (`check(_:maxLength:)`).
    public static let workoutNameLength = 60

    /// Checks a display name or circle name.
    public static func check(_ raw: String) -> Result {
        check(raw, maxLength: maxLength)
    }

    /// The same check with another length limit (a stored challenge title).
    public static func check(_ raw: String, maxLength: Int) -> Result {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleaned = ""
        var pendingSpace = false
        var visible = false
        for scalar in trimmed.unicodeScalars {
            let properties = scalar.properties
            if isLineBreak(scalar) { return .rejected(.lineBreaks) }
            if properties.generalCategory == .control || isHidden(scalar) { return .rejected(.hiddenCharacters) }
            if properties.isWhitespace {
                pendingSpace = !cleaned.isEmpty
                continue
            }
            if pendingSpace {
                cleaned.append(" ")
                pendingSpace = false
            }
            cleaned.unicodeScalars.append(scalar)
            // Something to see and tell apart: a letter, a digit or a symbol (emoji) – not only dots.
            switch properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .decimalNumber, .letterNumber, .otherNumber, .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
                visible = true
            default: break
            }
        }
        guard visible, !cleaned.isEmpty else { return .rejected(.empty) }
        guard cleaned.count <= maxLength else { return .rejected(.tooLong) }
        // Marks stacked on one letter ("Zalgo" text) count as one character but spill over the
        // lines around them.
        guard !cleaned.contains(where: { $0.unicodeScalars.filter(isMark).count > maxMarks }) else { return .rejected(.tooManyMarks) }
        guard !isBlocked(cleaned) else { return .rejected(.notAllowed) }
        return .ok(cleaned)
    }

    /// The name to show for a name from someone else's device: the checked name, or `fallback` when
    /// it doesn't pass (an older or changed app may have written anything).
    public static func shown(_ raw: String, fallback: String) -> String {
        check(raw).name ?? fallback
    }

    /// `shown` with another length limit (workout titles and exercise names: `workoutNameLength`).
    public static func shown(_ raw: String, fallback: String, maxLength: Int) -> String {
        check(raw, maxLength: maxLength).name ?? fallback
    }

    /// Whether the text contains a blocked word or phrase. The joiners a name may keep (U+200C,
    /// U+200D) are left out first, so they can't split a word.
    public static func isBlocked(_ text: String) -> Bool {
        var joined = ""
        joined.unicodeScalars.append(contentsOf: text.unicodeScalars.filter { $0.value != 0x200C && $0.value != 0x200D })
        let folded = fold(joined)
        for variant in Set([folded, unLeet(folded)]) {
            let words = tokens(variant)
            for word in words where matches(word) { return true }
            // Spelled out letter by letter ("f u c k").
            var run = ""
            for word in words + [""] {
                if word.count == 1 {
                    run += word
                } else {
                    if run.count > 1, matches(run) { return true }
                    run = ""
                }
            }
            // Phrases ("sieg heil").
            for phrase in blockedPhrases where words.count >= phrase.count {
                for start in 0...(words.count - phrase.count) where Array(words[start..<(start + phrase.count)]) == phrase {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - Matching

    /// Lower case, no accents, "ß" → "ss", full-width letters as normal ones.
    static func fold(_ text: String) -> String {
        text.replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "ẞ", with: "ss")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
    }

    /// Digits and signs used as letters: "sh1t" → "shit", "@ss" → "ass", "$hit" → "shit".
    static func unLeet(_ text: String) -> String {
        let map: [Character: Character] = ["0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "8": "b", "@": "a", "$": "s", "!": "i"]
        return String(text.map { map[$0] ?? $0 })
    }

    /// Words: runs of letters and digits.
    static func tokens(_ text: String) -> [String] {
        var words: [String] = []
        var current = ""
        for scalar in text.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                current.unicodeScalars.append(scalar)
            } else if !current.isEmpty {
                words.append(current)
                current = ""
            }
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    /// A blocked word, also with stretched letters ("fuuuck"), or a word containing a blocked stem.
    static func matches(_ word: String) -> Bool {
        if blockedWords.contains(word) { return true }
        if blockedStems.contains(where: { word.contains($0) }) { return true }
        for squeezed in [squeeze(word, to: 1), squeeze(word, to: 2)] where squeezed != word {
            if blockedWords.contains(squeezed) || blockedStems.contains(where: { squeezed.contains($0) }) { return true }
        }
        return false
    }

    /// Runs of three or more of the same letter cut to `count`.
    static func squeeze(_ word: String, to count: Int) -> String {
        var result = ""
        var last: Character?
        var run = 0
        var buffer = ""
        func flush() {
            result += run >= 3 ? String(repeating: buffer.first.map(String.init) ?? "", count: count) : buffer
        }
        for character in word {
            if character == last {
                run += 1
                buffer.append(character)
            } else {
                flush()
                last = character
                run = 1
                buffer = String(character)
            }
        }
        flush()
        return result
    }

    static func isLineBreak(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029: return true
        default: return false
        }
    }

    /// Invisible characters that can hide or reorder text: every format character (zero-width space,
    /// word joiners, the byte order mark, soft hyphen, the bidirectional controls …) except the two
    /// joiners emoji and some scripts need (U+200C, U+200D) and the tags of flag emoji; and the blank
    /// "letters" and symbols that would make a name look empty (Hangul fillers, the blank Braille
    /// pattern, the grapheme joiner, Khmer's invisible vowels).
    static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        if hidden.contains(scalar.value) { return true }
        guard scalar.properties.generalCategory == .format else { return false }
        return scalar.value != 0x200C && scalar.value != 0x200D && !(0xE0020...0xE007F).contains(scalar.value)
    }

    static let hidden: Set<UInt32> = [0x00AD, 0x034F, 0x061C, 0x115F, 0x1160, 0x17B4, 0x17B5, 0x180E, 0x200B, 0x200E, 0x200F,
                                      0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2060, 0x2061, 0x2062, 0x2063, 0x2064, 0x2066,
                                      0x2067, 0x2068, 0x2069, 0x2800, 0x3164, 0xFEFF, 0xFFA0]

    /// Stacking marks (accents, signs above and below) one character may carry: Vietnamese needs two,
    /// Tibetan stacks and Indic conjuncts three; a keycap emoji has two.
    static let maxMarks = 4

    static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .enclosingMark: return true
        default: return false
        }
    }

    // MARK: - The list

    // Folded (lower case, no accents, ß as ss). Whole words only, so ordinary words that contain one
    // ("Dickinson", "Barsch", "Scunthorpe") pass; words that are also first names or surnames
    // ("Dick", "Fick", "Penner") are left out.
    static let blockedWords: Set<String> = [
        // English
        "fuck", "fucker", "fucking", "fucked", "fuk", "fck", "motherfucker", "shit", "shitty", "bullshit", "shithead",
        "cunt", "cunts", "dickhead", "cocksucker", "pussy", "bitch", "bitches", "bastard", "asshole", "arsehole", "arse",
        "wanker", "twat", "slut", "whore", "prick", "piss", "porn", "rape", "rapist", "retard", "retarded", "faggot",
        "nigger", "nigga", "nazi", "nazis", "dumbass", "jackass",
        // German
        "arsch", "arschloch", "arschgesicht", "scheisse", "scheiss", "scheisskerl", "kacke", "ficken", "ficker",
        "fickt", "wichser", "wixer", "wixxer", "fotze", "hure", "huren", "hurensohn", "schlampe", "nutte", "missgeburt",
        "spast", "spasti", "schwuchtel", "neger", "kanake", "pisser", "drecksau", "vollidiot", "mistkerl",
    ]

    /// Stems that only ever appear in insults, also inside a word ("fuckface", "Scheißverein").
    static let blockedStems = ["fuck", "scheiss", "arschloch", "hurensohn", "wichser", "nigger", "hitler"]

    static let blockedPhrases: [[String]] = [["sieg", "heil"], ["heil", "hitler"], ["white", "power"]]
}
