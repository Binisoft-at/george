import Foundation
import BinisoftKit
import GeorgeCore

/// George AI's chats on this device: one JSON file per chat in Application Support/George/Chats,
/// excluded from iCloud and device backups. Never the synced store – a chat holds the person's own
/// words and, with "Share Apple Health values" on, values from Apple Health (docs/PLAN-2.0.md §3).
///
/// The demo and the tour pass `folder: nil`: nothing is read or written.
@MainActor
struct CoachChatFiles {
    /// nil: keep nothing (demo, previews).
    let folder: URL?

    /// The real folder (made on first use, excluded from backup).
    static func device() -> CoachChatFiles {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let folder = support?.appendingPathComponent("George", isDirectory: true).appendingPathComponent("Chats", isDirectory: true)
        return CoachChatFiles(folder: folder)
    }

    /// Nothing on disk.
    static let none = CoachChatFiles(folder: nil)

    nonisolated private func fileURL(for id: UUID) -> URL? {
        folder?.appendingPathComponent(id.uuidString + ".json", isDirectory: false)
    }

    /// Makes the folder and marks it (and so every chat file in it) as not for backups.
    private func prepareFolder() -> URL? {
        guard var folder else { return nil }
        let manager = FileManager.default
        if !manager.fileExists(atPath: folder.path) {
            do {
                try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            } catch {
                AppLog.warning("George AI: chat folder couldn't be made: \(error.localizedDescription)", category: "ai")
                return nil
            }
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return folder
    }

    /// Writes the chat (atomically, excluded from backup). An empty chat isn't kept.
    func save(_ chat: GeorgeAI.Chat) {
        guard !chat.items.isEmpty, prepareFolder() != nil, var url = fileURL(for: chat.id) else { return }
        do {
            let data = try GeorgeAI.encodeChat(chat)
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: url, options: .atomic)
            #endif
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        } catch {
            AppLog.warning("George AI: chat couldn't be saved: \(error.localizedDescription)", category: "ai")
        }
    }

    /// One chat, or nil when it's gone or unreadable.
    nonisolated func chat(_ id: UUID) -> GeorgeAI.Chat? {
        guard let url = fileURL(for: id), let data = try? Data(contentsOf: url) else { return nil }
        return try? GeorgeAI.decodeChat(data)
    }

    /// Every readable chat's row, newest first. Decodes every file: call it off the main thread.
    nonisolated func summaries() -> [GeorgeAI.ChatSummary] {
        guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        var rows: [GeorgeAI.ChatSummary] = []
        for name in names where name.hasSuffix(".json") {
            guard let id = UUID(uuidString: String(name.dropLast(5))), let chat = self.chat(id) else { continue }
            rows.append(chat.summary)
        }
        return rows.sorted { $0.updatedAt > $1.updatedAt }
    }

    func delete(_ id: UUID) {
        guard let url = fileURL(for: id) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Every chat on this device.
    func deleteAll() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// How many chats are kept, and their size on disk ("12 chats · 340 KB").
    func usage() -> (count: Int, bytes: Int) {
        guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return (0, 0) }
        var count = 0
        var bytes = 0
        for name in names where name.hasSuffix(".json") {
            count += 1
            let file = folder.appendingPathComponent(name, isDirectory: false)
            bytes += (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return (count, bytes)
    }
}
