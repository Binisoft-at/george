import XCTest
@testable import GeorgeCore

/// Testing notes: the notes file, the export for Claude (NOTES.md, the text to paste, the zip's
/// picture names), the button's rule and its resting spot, and the zip itself.
final class TestingNotesTests: XCTestCase {
    static let vienna = TimeZone(identifier: "Europe/Vienna") ?? TimeZone(secondsFromGMT: 3600)!
    /// 2026-12-29 13:32:00 UTC = 14:32 in Vienna.
    static let now = Date(timeIntervalSince1970: 1_798_551_120)
    static let current = TestingNote.Context(appVersion: "2.0.0 (120)", platform: "iPhone", device: "iPhone17,1",
                                             system: "iOS 26.2", appearance: "Light", textSize: "Large", language: "de-AT")

    private func note(_ minutesAgo: Double, _ kind: TestingNote.Kind = .bug, text: String = "Words", place: String? = "Today",
                      images: [String] = [], sent: Bool = false, context: TestingNote.Context = current) -> TestingNote {
        TestingNote(createdAt: Self.now.addingTimeInterval(-minutesAgo * 60), kind: kind, text: text, place: place,
                    context: context, images: images, exportedAt: sent ? Self.now : nil)
    }

    // MARK: The file

    func testNotesRoundTripThroughTheFile() throws {
        let notes = [note(10, images: ["a.jpg"]), note(5, .idea, text: "Ä ö ü – ✓", place: nil, sent: true)]
        let data = try TestingNotesFile.encode(notes)
        XCTAssertEqual(TestingNotesFile.decode(data), notes)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"v\" : 1"))
    }

    func testABrokenNoteIsSkippedNotTheWholeFile() throws {
        let good = note(3)
        let json = String(decoding: try TestingNotesFile.encode([good]), as: UTF8.self)
        // A note without an id and one with a kind a newer build added.
        let newer = """
        {"id":"\(UUID().uuidString)","createdAt":"2026-12-29T13:00:00Z","kind":"wish","text":"Later"}
        """
        let broken = json.replacingOccurrences(of: "\"notes\" : [", with: "\"notes\" : [{\"text\":\"no id\"}, \(newer), ")
        let read = TestingNotesFile.decode(Data(broken.utf8))
        XCTAssertEqual(read.count, 2)
        XCTAssertEqual(read.first?.kind, .note, "an unknown kind reads as a note")
        XCTAssertEqual(read.first?.text, "Later")
        XCTAssertEqual(read.first?.context.appVersion, "?")
        XCTAssertEqual(read.last, good)
        XCTAssertEqual(TestingNotesFile.decode(Data("nonsense".utf8)), [])
        // A damaged file is not an empty one (the app then keeps the pictures).
        XCTAssertNil(TestingNotesFile.decodeIfValid(Data("nonsense".utf8)))
        XCTAssertNil(TestingNotesFile.decodeIfValid(Data()))
        XCTAssertEqual(TestingNotesFile.decodeIfValid(Data(#"{"v":1,"notes":[]}"#.utf8)), [])
        XCTAssertEqual(TestingNotesFile.decodeIfValid(Data(broken.utf8))?.count, 2)
    }

    // MARK: The export

    func testPackageReadsLikeATypedMessage() throws {
        let older = note(30, .bug, text: "  The rest timer jumps when I tick the last set.\n", place: "Live workout · Deadlift",
                         images: ["A1.jpg", "A2.jpg"],
                         context: .init(appVersion: "2.0.0 (119)", platform: "iPhone", device: "iPhone17,1", system: "iOS 26.2",
                                        appearance: "Dark", textSize: "Accessibility XL", language: "de-AT"))
        let newer = note(2, .idea, text: "Show the week on the watch.", place: nil)
        let package = try XCTUnwrap(TestingNotesExport.package([newer, older], includeSent: false, current: Self.current,
                                                               at: Self.now, timeZone: Self.vienna))
        XCTAssertEqual(package.notes.map(\.id), [older.id, newer.id], "oldest first")
        XCTAssertEqual(package.pictures.map(\.path), ["images/01-1.jpg", "images/01-2.jpg"])
        XCTAssertEqual(package.pictures.map(\.file), ["A1.jpg", "A2.jpg"])
        XCTAssertEqual(package.fileName, "George-Testing-2026-12-29-1432.zip")
        XCTAssertEqual(package.markdown, """
        # George testing notes

        2.0.0 (120) · iPhone · iPhone17,1 · iOS 26.2 · exported 29 Dec 2026, 14:32
        2 notes · 2 screenshots in the images folder

        ## 1 · Bug · Live workout · Deadlift
        29 Dec, 14:02 · 2.0.0 (119) · Dark · Text size Accessibility XL

        The rest timer jumps when I tick the last set.

        Screenshots: images/01-1.jpg, images/01-2.jpg

        ## 2 · Idea
        29 Dec, 14:30 · Light

        Show the week on the watch.

        """)
        XCTAssertTrue(package.text.contains("2 notes · 2 screenshots – only in the zip, not in this text"))
        XCTAssertTrue(package.text.contains("2 screenshots in the zip"))
        XCTAssertFalse(package.text.contains("images/"))
    }

    func testOnlyUnsentNotesWithSomethingInThem() throws {
        let sent = note(20, text: "Old", sent: true)
        let empty = note(10, text: "  \n ")
        let pictureOnly = note(5, text: "", images: ["shot.PNG"])
        let package = try XCTUnwrap(TestingNotesExport.package([sent, empty, pictureOnly], includeSent: false,
                                                               current: Self.current, at: Self.now, timeZone: Self.vienna))
        XCTAssertEqual(package.notes.map(\.id), [pictureOnly.id])
        XCTAssertTrue(package.markdown.contains("(No words – see the screenshots.)"))
        XCTAssertTrue(package.markdown.contains("1 note · 1 screenshot in the images folder"))
        let all = try XCTUnwrap(TestingNotesExport.package([sent, empty, pictureOnly], includeSent: true,
                                                           current: Self.current, at: Self.now, timeZone: Self.vienna))
        XCTAssertEqual(all.notes.map(\.id), [sent.id, pictureOnly.id])
        XCTAssertEqual(all.pictures.map(\.path), ["images/02-1.png"], "the stored file's extension, in lower case")
        XCTAssertNil(TestingNotesExport.package([sent, empty], includeSent: false, current: Self.current, at: Self.now))
        XCTAssertNil(TestingNotesExport.package([], includeSent: true, current: Self.current, at: Self.now))
    }

    func testFileNameIsLocalTimeWithoutSpaces() {
        XCTAssertEqual(TestingNotesExport.fileName(at: Self.now, timeZone: TimeZone(identifier: "UTC")!),
                       "George-Testing-2026-12-29-1332.zip")
    }

    func testTheZipHoldsTheNotesAndPictures() throws {
        let package = try XCTUnwrap(TestingNotesExport.package([note(1, images: ["x.jpg"])], includeSent: false,
                                                               current: Self.current, at: Self.now, timeZone: Self.vienna))
        let picture = Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3])
        var files: [(path: String, data: Data)] = [(TestingNotesExport.notesFileName, Data(package.markdown.utf8))]
        files += package.pictures.map { ($0.path, picture) }
        let zip = try ZipWriter.archive(files, modified: Self.now, timeZone: Self.vienna)
        let entries = try TinyZipReader.read(zip)
        XCTAssertEqual(entries.map(\.name), ["NOTES.md", "images/01-1.jpg"])
        XCTAssertEqual(entries.last?.data, picture)
        XCTAssertEqual(String(decoding: entries[0].data, as: UTF8.self), package.markdown)
    }

    // MARK: The button

    func testButtonShowsInTestBuildsUnlessTurnedOff() {
        XCTAssertTrue(TestingButtonRule.shows(choice: nil, build: .testFlight))
        XCTAssertTrue(TestingButtonRule.shows(choice: nil, build: .development))
        XCTAssertFalse(TestingButtonRule.shows(choice: nil, build: .appStore))
        XCTAssertFalse(TestingButtonRule.shows(choice: false, build: .testFlight))
        XCTAssertTrue(TestingButtonRule.shows(choice: true, build: .appStore))
        XCTAssertFalse(TestingButtonRule.offersNotes(choice: nil, build: .appStore, hasNotes: false))
        XCTAssertTrue(TestingButtonRule.offersNotes(choice: nil, build: .appStore, hasNotes: true))
        XCTAssertTrue(TestingButtonRule.offersNotes(choice: false, build: .testFlight, hasNotes: false))
        // A build for App Review: off in TestFlight too, unless switched on; Xcode builds keep it.
        XCTAssertFalse(TestingButtonRule.shows(choice: nil, build: .testFlight, onInTestBuilds: false))
        XCTAssertTrue(TestingButtonRule.shows(choice: true, build: .testFlight, onInTestBuilds: false))
        XCTAssertTrue(TestingButtonRule.shows(choice: nil, build: .development, onInTestBuilds: false))
        // There, the Mac (no switch) has no Help items or Settings row; iPhone and iPad keep the row for the switch.
        XCTAssertFalse(TestingButtonRule.offersNotes(choice: nil, build: .testFlight, hasNotes: false, onInTestBuilds: false, hasSwitch: false))
        XCTAssertTrue(TestingButtonRule.offersNotes(choice: nil, build: .testFlight, hasNotes: false, onInTestBuilds: false, hasSwitch: true))
        XCTAssertTrue(TestingButtonRule.offersNotes(choice: nil, build: .testFlight, hasNotes: true, onInTestBuilds: false, hasSwitch: false))
        XCTAssertTrue(TestingButtonRule.offersNotes(choice: nil, build: .testFlight, hasNotes: false, hasSwitch: false))
        XCTAssertTrue(TestingButtonRule.offersNotes(choice: nil, build: .development, hasNotes: false, onInTestBuilds: false, hasSwitch: false))
    }

    func testAChoiceLikeTheStandardIsNotRemembered() {
        // Off and on again in TestFlight: nothing kept, so the App Store build installed over it has no button.
        XCTAssertNil(TestingButtonRule.choice(for: true, build: .testFlight))
        XCTAssertEqual(TestingButtonRule.choice(for: false, build: .testFlight), false)
        XCTAssertEqual(TestingButtonRule.choice(for: true, build: .appStore), true)
        XCTAssertNil(TestingButtonRule.choice(for: false, build: .appStore))
        XCTAssertEqual(TestingButtonRule.choice(for: true, build: .testFlight, onInTestBuilds: false), true)
        XCTAssertFalse(TestingButtonRule.shows(choice: TestingButtonRule.choice(for: true, build: .testFlight), build: .appStore))
    }

    func testAnEditedNoteDiffersInContentNotInItsDate() {
        let original = note(10, images: ["a.jpg"], sent: true)
        var edited = original
        edited.exportedAt = nil
        XCTAssertFalse(edited.differsInContent(from: original))
        edited.text += "!"
        XCTAssertTrue(edited.differsInContent(from: original))
        edited = original
        edited.images = []
        XCTAssertTrue(edited.differsInContent(from: original))
        edited = original
        edited.kind = .idea
        XCTAssertTrue(edited.differsInContent(from: original))
    }

    func testButtonSnapsToTheNearerEdge() {
        let left = TestingButtonSpot.dropped(x: 80, y: 300, width: 400, top: 100, bottom: 700)
        XCTAssertEqual(left, TestingButtonSpot(side: .leading, height: 1.0 / 3))
        let right = TestingButtonSpot.dropped(x: 390, y: 900, width: 400, top: 100, bottom: 700)
        XCTAssertEqual(right, TestingButtonSpot(side: .trailing, height: 1), "below the usable area: its bottom")
        let center = right.center(width: 400, top: 100, bottom: 700, inset: 30)
        XCTAssertEqual(center.x, 370)
        XCTAssertEqual(center.y, 700)
        XCTAssertEqual(TestingButtonSpot.dropped(x: 10, y: 50, width: 400, top: 100, bottom: 100).height, 0.5)
        XCTAssertEqual(TestingButtonSpot.standard.side, .trailing)
    }

    // MARK: The zip writer (copied from Nina)

    func testCRCOfTheCheckString() {
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF4_3926)
        XCTAssertEqual(CRC32.checksum(Data()), 0)
    }

    func testZipRoundTripAndNames() throws {
        let files: [(path: String, data: Data)] = [
            ("NOTES.md", Data("# Hello\n".utf8)),
            ("images/01-1.jpg", Data((0..<70_000).map { UInt8(truncatingIfNeeded: $0 * 31) })),
            ("Müsli & Übung.txt", Data()),
        ]
        let archive = try ZipWriter.archive(files, modified: Self.now, timeZone: Self.vienna)
        let entries = try TinyZipReader.read(archive)
        XCTAssertEqual(entries.map(\.name), files.map(\.path))
        XCTAssertEqual(entries.map(\.data), files.map(\.data))
        XCTAssertTrue(entries.allSatisfy { $0.method == 0 && $0.flags & 0x0800 != 0 })
        XCTAssertEqual(try ZipWriter.archive(files, modified: Self.now, timeZone: Self.vienna), archive, "same input, same bytes")
        XCTAssertEqual(try ZipWriter.archive([], modified: Self.now).count, 22)
    }

    func testZipRefusesBadNames() throws {
        let writer = ZipWriter(modified: Self.now) { _ in }
        for name in ["", "/etc/passwd", "a/../b", "a//b", "./a", "a\\b", "folder/"] {
            XCTAssertThrowsError(try writer.add(name, data: Data()), name) { error in
                XCTAssertEqual(error as? ZipWriter.Failure, .badName(name))
            }
        }
        try writer.add("a.txt", data: Data("x".utf8))
        XCTAssertThrowsError(try writer.add("a.txt", data: Data()))
        try writer.finish()
        XCTAssertThrowsError(try writer.add("b.txt", data: Data()))
    }
}

/// Reads a STORED zip the way an unzip tool does (from Nina's zip tests).
enum TinyZipReader {
    struct Entry {
        let name: String
        let data: Data
        let method: UInt16
        let flags: UInt16
    }

    enum Problem: Error { case damaged(String) }

    static func read(_ zip: Data) throws -> [Entry] {
        let bytes = [UInt8](zip)
        func u16(_ at: Int) throws -> UInt16 {
            guard at + 2 <= bytes.count else { throw Problem.damaged("short at \(at)") }
            return UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8
        }
        func u32(_ at: Int) throws -> UInt32 {
            guard at + 4 <= bytes.count else { throw Problem.damaged("short at \(at)") }
            return UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24
        }
        guard bytes.count >= 22 else { throw Problem.damaged("too short") }
        var end = bytes.count - 22
        while end >= 0, try u32(end) != 0x0605_4B50 { end -= 1 }
        guard end >= 0 else { throw Problem.damaged("no end record") }
        let count = Int(try u16(end + 10))
        var at = Int(try u32(end + 16))
        var entries: [Entry] = []
        for _ in 0..<count {
            guard try u32(at) == 0x0201_4B50 else { throw Problem.damaged("directory header") }
            let flags = try u16(at + 8)
            let method = try u16(at + 10)
            let crc = try u32(at + 16)
            let size = Int(try u32(at + 20))
            let nameLength = Int(try u16(at + 28))
            let extra = Int(try u16(at + 30))
            let comment = Int(try u16(at + 32))
            let local = Int(try u32(at + 42))
            let nameBytes = Data(bytes[(at + 46)..<(at + 46 + nameLength)])
            guard try u32(local) == 0x0403_4B50 else { throw Problem.damaged("local header") }
            let start = local + 30 + nameLength + Int(try u16(local + 28))
            guard start + size <= bytes.count else { throw Problem.damaged("size") }
            let data = Data(bytes[start..<(start + size)])
            guard CRC32.checksum(data) == crc else { throw Problem.damaged("crc") }
            entries.append(Entry(name: String(decoding: nameBytes, as: UTF8.self), data: data, method: method, flags: flags))
            at += 46 + nameLength + extra + comment
        }
        return entries
    }
}
