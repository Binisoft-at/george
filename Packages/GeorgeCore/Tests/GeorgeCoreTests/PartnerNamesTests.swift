import XCTest
@testable import GeorgeCore

/// The name filter for display names and circle names (App Review 1.2): one line, 1–30 characters,
/// no hidden characters, no insults or slurs – whole words, folded.
final class PartnerNamesTests: XCTestCase {
    func ok(_ raw: String, file: StaticString = #filePath, line: UInt = #line) -> String? {
        let result = PartnerNames.check(raw)
        XCTAssertNil(result.problem, "\(raw) was rejected", file: file, line: line)
        return result.name
    }

    func problem(_ raw: String) -> PartnerNames.Problem? { PartnerNames.check(raw).problem }

    func testNamesAreTrimmedAndSpacesFolded() {
        XCTAssertEqual(ok("  Sam  "), "Sam")
        XCTAssertEqual(ok("Gym   crew\u{00A0}Linz"), "Gym crew Linz", "runs of spaces (no-break too) become one")
        XCTAssertEqual(ok("\n Alex \t"), "Alex", "line breaks and tabs at the ends are trimmed")
        XCTAssertEqual(ok("Zoë"), "Zoë")
        XCTAssertEqual(ok("Jürgen Groß"), "Jürgen Groß")
        XCTAssertEqual(ok("李小龍"), "李小龍")
        XCTAssertEqual(ok("Team 💪"), "Team 💪")
        XCTAssertEqual(ok("👨‍👩‍👧"), "👨‍👩‍👧", "an emoji with joiners is one character and allowed")
    }

    func testLengthIsOneToThirtyCharacters() {
        XCTAssertEqual(problem(""), .empty)
        XCTAssertEqual(problem("   "), .empty)
        XCTAssertEqual(problem("\u{200D}"), .empty, "a lone joiner shows nothing")
        XCTAssertEqual(problem("..."), .empty, "only dots tell nobody apart")
        XCTAssertEqual(ok("A.J."), "A.J.")
        XCTAssertEqual(ok("7"), "7")
        XCTAssertEqual(ok("A"), "A")
        XCTAssertEqual(ok(String(repeating: "a", count: 30))?.count, 30)
        XCTAssertEqual(problem(String(repeating: "a", count: 31)), .tooLong)
        XCTAssertEqual(ok(String(repeating: "💪", count: 30))?.count, 30, "characters, not bytes")
        XCTAssertEqual(problem(String(repeating: "💪", count: 31)), .tooLong)
        XCTAssertEqual(ok("  " + String(repeating: "b", count: 30) + "  ")?.count, 30, "trimmed before counting")
    }

    func testOneLineWithoutHiddenCharacters() {
        XCTAssertEqual(problem("Sam\nSmith"), .lineBreaks)
        XCTAssertEqual(problem("Sam\r\nSmith"), .lineBreaks)
        XCTAssertEqual(problem("Sam\u{2028}Smith"), .lineBreaks)
        XCTAssertEqual(problem("Sam\tSmith"), .hiddenCharacters)
        XCTAssertEqual(problem("Sam\u{0007}"), .hiddenCharacters)
        XCTAssertEqual(problem("Sa\u{200B}m"), .hiddenCharacters, "zero-width space")
        XCTAssertEqual(problem("\u{202E}maS"), .hiddenCharacters, "right-to-left override")
        XCTAssertEqual(problem("Sam\u{FEFF}"), .hiddenCharacters)
        XCTAssertEqual(PartnerNames.Problem.lineBreaks.text, "Use one line, without line breaks.")
        XCTAssertEqual(PartnerNames.check("Sam\n2").reason, "Use one line, without line breaks.")
        XCTAssertNil(PartnerNames.check("Sam").reason)
    }

    func testInvisibleLettersAndFormatCharactersAreRefused() {
        // Blank "letters" and symbols would make a name look empty.
        for raw in ["\u{3164}", "\u{115F}", "\u{FFA0}", "\u{2800}", "Sam\u{3164}"] {
            XCTAssertEqual(problem(raw), .hiddenCharacters, raw.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: " "))
        }
        // Every other format character too (deprecated controls, annotations, isolates).
        for raw in ["Sam\u{206A}", "Sam\u{FFF9}x", "Sa\u{2066}m", "Sam\u{00AD}", "Sa\u{034F}m"] {
            XCTAssertEqual(problem(raw), .hiddenCharacters, raw)
        }
        // The joiners emoji and some scripts need, and the tags of flag emoji, stay.
        XCTAssertNotNil(ok("a\u{200C}b"))
        XCTAssertNotNil(ok("Team 🏴\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}"))
        XCTAssertNotNil(ok("Squad 1️⃣"), "a keycap has two marks")
        // … but they can't split a blocked word.
        XCTAssertEqual(problem("fu\u{200C}ck"), .notAllowed)
        XCTAssertEqual(problem("Scheis\u{200D}se"), .notAllowed)
    }

    func testMarksStackedOnOneLetterAreRefused() {
        XCTAssertEqual(problem("Z" + String(repeating: "\u{0301}", count: 12) + "algo"), .tooManyMarks)
        XCTAssertEqual(PartnerNames.Problem.tooManyMarks.text, "Use fewer accents or marks on one letter.")
        XCTAssertEqual(ok("Nguyễn"), "Nguyễn")
        XCTAssertNotNil(ok("Nguye\u{0302}\u{0303}n"), "decomposed Vietnamese: two marks")
        XCTAssertNotNil(ok("कृष्ण"))
    }

    func testOtherLengthsAndShownNames() {
        let title = "Most workout days · 4 weeks – the long one"
        XCTAssertEqual(PartnerNames.check(title).problem, .tooLong)
        XCTAssertEqual(PartnerNames.check(title, maxLength: 60).name, title)
        XCTAssertEqual(PartnerNames.check("Scheiße", maxLength: 60).problem, .notAllowed)
        XCTAssertEqual(PartnerNames.shown("  Sam  ", fallback: "A partner"), "Sam")
        XCTAssertEqual(PartnerNames.shown("bitch", fallback: "A partner"), "A partner")
        XCTAssertEqual(PartnerNames.shown("", fallback: PartnerNames.circleFallback), "Circle")
        XCTAssertEqual(PartnerNames.memberFallback, "A partner")
    }

    func testBlockedWordsInEnglishAndGerman() {
        for raw in ["Fuck", "shit happens", "Big Bitch", "asshole", "Wanker crew", "Arschloch", "Scheiße", "SCHEISSE", "Scheisse",
                    "du Wichser", "Hurensohn", "Fotze", "Schlampe", "Missgeburt"] {
            XCTAssertEqual(problem(raw), .notAllowed, raw)
        }
        XCTAssertEqual(PartnerNames.Problem.notAllowed.text, "Please choose a different name.", "the word is never repeated")
    }

    func testFoldingCatchesSimpleDisguises() {
        for raw in ["SHİT", "Shït", "sh1t", "$hit", "@sshole", "f.u.c.k", "f u c k", "fuuuuck", "shiiit", "Ｆｕｃｋ", "Scheißverein",
                    "fuckface", "sieg heil", "Sieg-Heil!"] {
            XCTAssertEqual(problem(raw), .notAllowed, raw)
        }
    }

    func testOrdinaryWordsThatContainOnePass() {
        for raw in ["Scunthorpe Lifters", "Barsch", "Dickinson", "Hancock", "Assistant coach", "Class of 2026", "Glasshouse",
                    "Grape crew", "Matthias Fick", "Dick", "Penner", "Shiitake", "Sam 01", "Team 4 Life", "Hitlist"] {
            XCTAssertNotNil(ok(raw), raw)
        }
    }

    func testCirclePresetsPass() {
        XCTAssertFalse(PartnerNames.circlePresets.isEmpty)
        for preset in PartnerNames.circlePresets { XCTAssertEqual(ok(preset), preset) }
    }

    func testSqueezeAndTokens() {
        XCTAssertEqual(PartnerNames.squeeze("fuuuck", to: 1), "fuck")
        XCTAssertEqual(PartnerNames.squeeze("scheissse", to: 2), "scheisse")
        XCTAssertEqual(PartnerNames.squeeze("good", to: 1), "good", "doubles stay")
        XCTAssertEqual(PartnerNames.tokens("gym-crew, Linz!"), ["gym", "crew", "Linz"])
        XCTAssertEqual(PartnerNames.fold("Straße ÄÖÜ"), "strasse aou")
    }
}
