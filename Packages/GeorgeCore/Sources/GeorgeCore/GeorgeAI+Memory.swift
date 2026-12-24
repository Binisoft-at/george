import Foundation
import BinisoftKitCore

// "What George remembers": short notes the person confirmed – an injury to work around, the
// equipment at home, the days that work, a preference, a goal. This is how George learns: the AI
// proposes a note (`propose_memory_note`), the person taps Add, and every chat's context lists the
// notes. They sync in `SettingsExtras` (`SettingsExtras+AI.swift`), so they are the same on every
// device, and Settings → George AI shows them to edit or delete. A note can expire (a trip, a
// short injury); expired notes leave the context and are swept.

extension GeorgeAI {
    /// One note George remembers.
    public struct MemoryNote: Codable, Equatable, Hashable, Sendable, Identifiable {
        public enum Category: String, CaseIterable, Codable, Sendable, Identifiable {
            case injury, preference, equipment, schedule, goal, other

            public var id: String { rawValue }

            public var title: String {
                switch self {
                case .injury: return "Injury or pain"
                case .preference: return "Preference"
                case .equipment: return "Equipment"
                case .schedule: return "Schedule"
                case .goal: return "Goal"
                case .other: return "Other"
                }
            }

            public var symbol: String {
                switch self {
                case .injury: return "bandage"
                case .preference: return "heart"
                case .equipment: return "dumbbell"
                case .schedule: return "calendar"
                case .goal: return "target"
                case .other: return "note.text"
                }
            }
        }

        /// Characters per note.
        public static let maxLength = 200
        /// Notes kept; the oldest go first when a new one would be one too many.
        public static let maxNotes = 40

        public var id: String
        public var note: String
        public var category: Category
        public var createdAt: Date
        /// Nil: until deleted.
        public var expiresAt: Date?

        public init(id: String = UUID().uuidString, note: String, category: Category, createdAt: Date = Date(), expiresAt: Date? = nil) {
            self.id = id
            self.note = String(GeorgeAI.cell(note).prefix(Self.maxLength))
            self.category = category
            self.createdAt = createdAt
            self.expiresAt = expiresAt
        }

        public func isActive(at date: Date) -> Bool {
            expiresAt.map { $0 > date } ?? true
        }

        /// The same words, whatever the case, spacing or full stop.
        public func sameText(as other: MemoryNote) -> Bool {
            Self.folded(note) == Self.folded(other.note)
        }

        static func folded(_ text: String) -> String {
            GeorgeAI.cell(text).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".!"))
        }

        /// `propose_memory_note`'s input; `expires_days` counts calendar days from `now` in `timeZone`
        /// (a day across a clock change is 23 or 25 hours, so the note still ends at the same time of day).
        public static func parse(from input: AIJSON, now: Date = Date(), id: String = UUID().uuidString,
                                 timeZone: TimeZone = .current) -> Result<MemoryNote, InputProblems> {
            guard let text = GeorgeAI.text(input, "note") else { return .failure(InputProblems("note: one short sentence.")) }
            guard text.count <= maxLength else { return .failure(InputProblems("note: at most \(maxLength) characters.")) }
            guard let category = Category(rawValue: GeorgeAI.text(input, "category")?.lowercased() ?? "") else {
                return .failure(InputProblems("category: write injury, preference, equipment, schedule, goal or other."))
            }
            let expires = input["expires_days"]?.intValue.map { min(max($0, 1), 365) }
            let calendar = Calendar.training(timeZone: timeZone)
            return .success(MemoryNote(id: id, note: text, category: category, createdAt: now,
                                       expiresAt: expires.map { calendar.addingDays($0, to: now) }))
        }
    }

    /// The notes after adding `note`: a note with the same words is replaced (its id kept), and the
    /// oldest go when there would be more than `MemoryNote.maxNotes`.
    public static func adding(_ note: MemoryNote, to notes: [MemoryNote]) -> [MemoryNote] {
        var result = notes
        if let index = result.firstIndex(where: { $0.sameText(as: note) }) {
            var replaced = note
            replaced.id = result[index].id
            result[index] = replaced
        } else {
            result.append(note)
        }
        result.sort { $0.createdAt < $1.createdAt }
        if result.count > MemoryNote.maxNotes { result.removeFirst(result.count - MemoryNote.maxNotes) }
        return result
    }

    /// The notes still active at `date`, oldest first.
    public static func active(_ notes: [MemoryNote], at date: Date) -> [MemoryNote] {
        notes.filter { $0.isActive(at: date) }.sorted { $0.createdAt < $1.createdAt }
    }

    /// The context's section: "- Injury or pain: Left knee: no deep lunges." per active note; nil without any.
    public static func memorySection(_ notes: [MemoryNote], at date: Date) -> String? {
        let lines = active(notes, at: date).map { "- \($0.category.title): \($0.note)" }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// `get_memory`: every active note with id, category, text, the day it was added and when it expires.
    public static func memoryResult(_ notes: [MemoryNote], at date: Date, timeZone: TimeZone = .current) -> AIJSON {
        let rows: [AIJSON] = active(notes, at: date).map { note in
            .object([
                AIJSON.Member("id", .string(note.id)),
                AIJSON.Member("category", .string(note.category.rawValue)),
                AIJSON.Member("note", .string(note.note)),
                AIJSON.Member("added", .string(ExchangeDate.day(note.createdAt, timeZone: timeZone))),
                AIJSON.Member("expires", note.expiresAt.map { .string(ExchangeDate.day($0, timeZone: timeZone)) } ?? .null),
            ])
        }
        return .object([AIJSON.Member("notes", .array(rows)), AIJSON.Member("count", .number(Double(rows.count)))])
    }
}
