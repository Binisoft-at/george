import Foundation

// George AI's synced settings (no schema change: `SettingsExtras` is one JSON field): what George
// remembers, the coach language and the opt-ins for automatic coaching. What may be *sent* stays
// per device and is not here – the "Share Apple Health values", "Share Nina data" and "Share Thalia
// goals" switches live in the device's own defaults (`GeorgeAI.DeviceKey`), like the kit's consent.

extension SettingsExtras.Key {
    /// "What George remembers": the confirmed notes (an array of objects, see `aiMemoryNotes`).
    public static let aiMemory = "ai.memory"
    /// Settings → George AI → Coach language: automatic (default), english or german.
    public static let aiReplyLanguage = "ai.replyLanguage"
    /// Live: the automatic cues George may ask for (an array of `GeorgeAI.CueTrigger` raw values; default none).
    public static let aiLiveCues = "ai.live.cues"
    /// A review after Finish (default off).
    public static let aiPostWorkoutReview = "ai.postWorkoutReview"
}

extension SettingsExtras {
    /// What George remembers, oldest first (unreadable entries are left out).
    public var aiMemoryNotes: [GeorgeAI.MemoryNote] {
        get {
            guard case .array(let items)? = self[Key.aiMemory] else { return [] }
            return items.compactMap(Self.memoryNote).sorted { $0.createdAt < $1.createdAt }
        }
        set {
            if newValue.isEmpty {
                remove(Key.aiMemory)
            } else {
                self[Key.aiMemory] = .array(newValue.map(Self.value))
            }
        }
    }

    /// Adds a note the person confirmed (a note with the same words is replaced, see `GeorgeAI.adding`).
    public mutating func addMemoryNote(_ note: GeorgeAI.MemoryNote) {
        aiMemoryNotes = GeorgeAI.adding(note, to: aiMemoryNotes)
    }

    /// Changes a note's words, category or end (Settings → What George remembers); false when it's gone.
    @discardableResult
    public mutating func updateMemoryNote(_ note: GeorgeAI.MemoryNote) -> Bool {
        var notes = aiMemoryNotes
        guard let index = notes.firstIndex(where: { $0.id == note.id }) else { return false }
        notes[index] = note
        aiMemoryNotes = notes
        return true
    }

    /// Removes a note; returns it (for Undo).
    @discardableResult
    public mutating func removeMemoryNote(id: String) -> GeorgeAI.MemoryNote? {
        var notes = aiMemoryNotes
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = notes.remove(at: index)
        aiMemoryNotes = notes
        return removed
    }

    /// Removes the notes that expired by `date`; returns them.
    @discardableResult
    public mutating func removeExpiredMemoryNotes(now date: Date = Date()) -> [GeorgeAI.MemoryNote] {
        let notes = aiMemoryNotes
        let expired = notes.filter { !$0.isActive(at: date) }
        guard !expired.isEmpty else { return [] }
        aiMemoryNotes = notes.filter { $0.isActive(at: date) }
        return expired
    }

    /// The notes still active at `date`.
    public func activeMemoryNotes(at date: Date = Date()) -> [GeorgeAI.MemoryNote] {
        GeorgeAI.active(aiMemoryNotes, at: date)
    }

    /// The coach language (Automatic unless chosen).
    public var aiReplyLanguage: GeorgeAI.ReplyLanguage {
        get { string(Key.aiReplyLanguage).flatMap(GeorgeAI.ReplyLanguage.init(rawValue:)) ?? .automatic }
        set {
            if newValue == .automatic { remove(Key.aiReplyLanguage) } else { self.set(newValue.rawValue, for: Key.aiReplyLanguage) }
        }
    }

    /// The automatic live cues turned on (none unless chosen).
    public var aiLiveCueTriggers: Set<GeorgeAI.CueTrigger> {
        get {
            guard case .array(let items)? = self[Key.aiLiveCues] else { return [] }
            return Set(items.compactMap { item in
                if case .string(let raw) = item { return GeorgeAI.CueTrigger(rawValue: raw) }
                return nil
            })
        }
        set {
            if newValue.isEmpty {
                remove(Key.aiLiveCues)
            } else {
                self[Key.aiLiveCues] = .array(newValue.map(\.rawValue).sorted().map(Value.string))
            }
        }
    }

    /// Whether Finish asks George for a review (off unless turned on).
    public var aiPostWorkoutReview: Bool {
        get { bool(Key.aiPostWorkoutReview) ?? false }
        set { self.set(newValue, for: Key.aiPostWorkoutReview) }
    }

    static func value(_ note: GeorgeAI.MemoryNote) -> Value {
        var object: [String: Value] = [
            "id": .string(note.id),
            "note": .string(note.note),
            "category": .string(note.category.rawValue),
            "created": .number(note.createdAt.timeIntervalSinceReferenceDate),
        ]
        if let expires = note.expiresAt { object["expires"] = .number(expires.timeIntervalSinceReferenceDate) }
        return .object(object)
    }

    static func memoryNote(_ value: Value) -> GeorgeAI.MemoryNote? {
        guard case .object(let object) = value, case .string(let id)? = object["id"], case .string(let text)? = object["note"],
              !text.isEmpty, case .number(let created)? = object["created"] else { return nil }
        var category = GeorgeAI.MemoryNote.Category.other
        if case .string(let raw)? = object["category"], let known = GeorgeAI.MemoryNote.Category(rawValue: raw) { category = known }
        var expires: Date?
        if case .number(let seconds)? = object["expires"] { expires = Date(timeIntervalSinceReferenceDate: seconds) }
        return GeorgeAI.MemoryNote(id: id, note: text, category: category, createdAt: Date(timeIntervalSinceReferenceDate: created),
                                   expiresAt: expires)
    }
}
