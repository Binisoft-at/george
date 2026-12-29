import Foundation

/// Testing notes as one package for Claude: `NOTES.md` (every note, oldest first, as if typed into
/// the chat) and the screenshots in `images/` – or the same text alone, to paste. The app writes the
/// zip (`ZipWriter`); this decides what goes in and how it reads.
public enum TestingNotesExport {
    public static let notesFileName = "NOTES.md"

    /// One picture in the package: the stored file and its name in the zip.
    public struct Picture: Equatable, Sendable {
        public let noteID: UUID
        /// The file in the notes folder.
        public let file: String
        /// "images/01-2.jpg": the note's number, then the picture's.
        public let path: String
    }

    public struct Package: Equatable, Sendable {
        /// The notes in it, oldest first.
        public let notes: [TestingNote]
        public let pictures: [Picture]
        /// `NOTES.md` in the zip.
        public let markdown: String
        /// The same notes to paste, without the pictures.
        public let text: String
        /// "George-Testing-2026-12-29-1432.zip".
        public let fileName: String
    }

    /// The package of `notes` – the unsent ones, or all with `includeSent` – made at `date` on a
    /// device described by `current`. Nil when there is nothing to send.
    public static func package(_ notes: [TestingNote], includeSent: Bool, current: TestingNote.Context,
                               at date: Date, timeZone: TimeZone = .current) -> Package? {
        let chosen = notes
            .filter { (includeSent || !$0.isSent) && $0.hasContent }
            .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
        guard !chosen.isEmpty else { return nil }
        var pictures: [Picture] = []
        var paths: [UUID: [String]] = [:]
        for (index, note) in chosen.enumerated() {
            for (number, file) in note.images.enumerated() {
                let path = "images/\(twoDigits(index + 1))-\(number + 1).\(fileExtension(file))"
                pictures.append(Picture(noteID: note.id, file: file, path: path))
                paths[note.id, default: []].append(path)
            }
        }
        let clock = Clock(timeZone: timeZone)
        func document(withPaths: Bool) -> String {
            var lines = ["# George testing notes", ""]
            lines.append(([current.appVersion] + [current.platform, current.device, current.system].compactMap { $0 }
                          + ["exported \(clock.long(date))"]).joined(separator: " · "))
            let count = chosen.count == 1 ? "1 note" : "\(chosen.count) notes"
            switch pictures.count {
            case 0: lines.append(count)
            case let n where withPaths: lines.append("\(count) · \(screenshots(n)) in the images folder")
            case let n: lines.append("\(count) · \(screenshots(n)) – only in the zip, not in this text")
            }
            for (index, note) in chosen.enumerated() {
                lines.append("")
                lines.append("## " + ([String(index + 1), note.kind.title] + [place(note)].compactMap { $0 }).joined(separator: " · "))
                lines.append(meta(note, current: current, clock: clock))
                lines.append("")
                let words = note.text.trimmingCharacters(in: .whitespacesAndNewlines)
                lines.append(words.isEmpty ? "(No words – see the screenshots.)" : words)
                if let own = paths[note.id], !own.isEmpty {
                    lines.append("")
                    lines.append(withPaths ? "Screenshots: " + own.joined(separator: ", ") : "\(screenshots(own.count)) in the zip")
                }
            }
            return lines.joined(separator: "\n") + "\n"
        }
        return Package(notes: chosen, pictures: pictures, markdown: document(withPaths: true),
                       text: document(withPaths: false), fileName: fileName(at: date, timeZone: timeZone))
    }

    /// "George-Testing-2026-12-29-1432.zip" – no spaces, so it survives every share target.
    public static func fileName(at date: Date, timeZone: TimeZone = .current) -> String {
        let p = Clock(timeZone: timeZone).parts(date)
        return "George-Testing-\(p.year)-\(twoDigits(p.month))-\(twoDigits(p.day))-\(twoDigits(p.hour))\(twoDigits(p.minute)).zip"
    }

    // MARK: Pieces

    private static func place(_ note: TestingNote) -> String? {
        guard let place = note.place?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty else { return nil }
        return place
    }

    /// "29 Dec, 14:05 · 2.0.0 (118) · Dark · Text size Accessibility XL": the time, then only what
    /// differs from now or from the defaults.
    private static func meta(_ note: TestingNote, current: TestingNote.Context, clock: Clock) -> String {
        var parts = [clock.short(note.createdAt)]
        let context = note.context
        if context.appVersion != current.appVersion { parts.append(context.appVersion) }
        if let device = context.device, device != current.device { parts.append(device) }
        if let system = context.system, system != current.system { parts.append(system) }
        if let appearance = context.appearance { parts.append(appearance) }
        if let size = context.textSize, size != "Large" { parts.append("Text size \(size)") }
        if let language = context.language, language != current.language { parts.append("Language \(language)") }
        return parts.joined(separator: " · ")
    }

    private static func screenshots(_ count: Int) -> String {
        count == 1 ? "1 screenshot" : "\(count) screenshots"
    }

    private static func fileExtension(_ file: String) -> String {
        let ext = (file as NSString).pathExtension.lowercased()
        return ext.isEmpty ? "jpg" : ext
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }

    /// Dates in English, the same on every device ("29 Dec 2026, 14:32").
    private struct Clock {
        let calendar: Calendar
        static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

        init(timeZone: TimeZone) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            self.calendar = calendar
        }

        func parts(_ date: Date) -> (year: Int, month: Int, day: Int, hour: Int, minute: Int) {
            let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            return (c.year ?? 2000, c.month ?? 1, c.day ?? 1, c.hour ?? 0, c.minute ?? 0)
        }

        func short(_ date: Date) -> String {
            let p = parts(date)
            return "\(p.day) \(Self.months[max(0, min(11, p.month - 1))]), \(TestingNotesExport.twoDigits(p.hour)):\(TestingNotesExport.twoDigits(p.minute))"
        }

        func long(_ date: Date) -> String {
            let p = parts(date)
            return "\(p.day) \(Self.months[max(0, min(11, p.month - 1))]) \(p.year), \(TestingNotesExport.twoDigits(p.hour)):\(TestingNotesExport.twoDigits(p.minute))"
        }
    }
}
