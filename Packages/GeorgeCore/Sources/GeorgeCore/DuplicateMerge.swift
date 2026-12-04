import Foundation

/// Rules for records that two devices created before they synced (settings, an exercise's personal
/// notes, a break week, the "Stretch & Yoga" program). iCloud can't keep records unique, so the app
/// merges the copies afterwards; these are the pure parts of that merge.
public enum DuplicateMerge {
    /// When a copy was created and last changed.
    public struct Stamp: Equatable, Sendable {
        public var createdAt: Date
        public var updatedAt: Date
        public init(createdAt: Date, updatedAt: Date) {
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }

        /// Changed after it was made – not just fresh defaults (a new device makes those before its
        /// first sync).
        public var wasEdited: Bool { updatedAt.timeIntervalSince(createdAt) > DuplicateMerge.editSlack }
    }

    /// How much later than its creation a change must be to count as an edit.
    public static let editSlack: TimeInterval = 2

    /// Which copy to keep (the oldest, so every device keeps the same one) and whose values it takes:
    /// the copy edited last. A copy nobody edited never wins over an edited one; with no edited copy
    /// the oldest keeps its own values.
    public static func plan(_ stamps: [Stamp]) -> (keep: Int, source: Int)? {
        guard !stamps.isEmpty else { return nil }
        let indices = Array(stamps.indices)
        let keep = indices.min { lhs, rhs in
            stamps[lhs].createdAt != stamps[rhs].createdAt ? stamps[lhs].createdAt < stamps[rhs].createdAt : lhs < rhs
        } ?? 0
        let edited = indices.filter { stamps[$0].wasEdited }
        let source = edited.max { lhs, rhs in
            stamps[lhs].updatedAt != stamps[rhs].updatedAt ? stamps[lhs].updatedAt < stamps[rhs].updatedAt : lhs > rhs
        } ?? keep
        return (keep, source)
    }

    /// Two copies of one item where `kept` stays (e.g. the routine in the kept "Stretch & Yoga"):
    /// whether the other copy's version moves into it – it was edited, and later than `kept` was. Fresh
    /// copies both devices made never replace an edit.
    public static func prefersOther(_ other: Stamp, over kept: Stamp) -> Bool {
        other.wasEdited && (!kept.wasEdited || other.updatedAt > kept.updatedAt)
    }

    /// What happens to an item both copies have (a routine in two "Stretch & Yoga" folders).
    public enum Outcome: Equatable, Sendable {
        /// The kept copy stays as it is; the other goes.
        case keepKept
        /// The kept copy takes the other version; the other goes.
        case takeOther
        /// Both stay, the other under a new name: each was edited on its own device, and taking either
        /// version would lose the other's edit.
        case keepBoth
    }

    /// Both copies edited, and they differ: both stay. Otherwise the kept copy stays, taking the other
    /// version when that one was edited later (`prefersOther`). Every device decides the same, so the
    /// merge ends the same everywhere.
    public static func outcome(other: Stamp, kept: Stamp, sameContent: Bool) -> Outcome {
        if other.wasEdited && kept.wasEdited && !sameContent { return .keepBoth }
        return prefersOther(other, over: kept) ? .takeOther : .keepKept
    }

    /// The synced extras of two settings copies as one: the values of `newer` (the copy changed last),
    /// and keys only `older` has stay.
    public static func mergedExtras(_ newer: SettingsExtras, over older: SettingsExtras) -> SettingsExtras {
        SettingsExtras(older.values.merging(newer.values) { _, new in new })
    }

    /// One setting while merging: the value of the copy changed last – unless that copy still has
    /// the default there and the other one chose something (the newer copy may be a new device that
    /// only changed one thing before its first sync).
    public static func pick<T: Equatable>(_ newest: T, over older: T, default value: T) -> T {
        newest != value ? newest : older
    }

    /// Notes from several copies: each different text once (compared without surrounding spaces),
    /// in the order given, joined by a blank line.
    public static func joinedNotes(_ notes: [String]) -> String {
        var seen = Set<String>()
        var parts: [String] = []
        for note in notes {
            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            parts.append(trimmed)
        }
        return parts.joined(separator: "\n\n")
    }

    /// Links from several copies, each once, in the order given.
    public static func unionLinks(_ lists: [[String]]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for link in lists.joined() {
            let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    /// Copies made closer together than this can't be told apart by when they were made: a record
    /// restored from one backup on two devices has the backup's `createdAt` on both (iCloud may round
    /// it to the millisecond).
    public static let sameMoment: TimeInterval = 1

    /// Whether every device keeps the same copy when the oldest stays (`plan`, break weeks): no other
    /// copy was made at the same moment. Copies restored twice share it, and each device would keep
    /// the copy it restored itself and delete the other's – both would be gone. Those are merged by the
    /// lease holder only (`leaseStep`).
    public static func keepIsDecided(_ created: [Date]) -> Bool {
        guard let oldest = created.min() else { return true }
        return created.filter { $0.timeIntervalSince(oldest) < sameMoment }.count <= 1
    }

    /// Indices of the records that share a key, for every key that appears more than once (first
    /// appearance order).
    public static func groups<Key: Hashable>(_ keys: [Key]) -> [[Int]] {
        var order: [Key] = []
        var byKey: [Key: [Int]] = [:]
        for (index, key) in keys.enumerated() {
            if byKey[key] == nil { order.append(key) }
            byKey[key, default: []].append(index)
        }
        return order.compactMap { key in
            guard let indices = byKey[key], indices.count > 1 else { return nil }
            return indices
        }
    }
}

// MARK: - Records sharing an id

/// A record restored from a backup exists twice when two devices restored the same backup before they
/// synced, or a device restored while it hadn't received everything from iCloud yet. The copies share
/// an id and usually every value, so no rule lets two devices agree which one to delete: each could
/// delete the other's and both would be gone. So only one device merges them – the holder of a lease
/// in the synced settings – and the others leave the copies alone.
extension DuplicateMerge {
    /// The device that merges records sharing an id.
    public struct MergeLease: Equatable, Sendable {
        /// Its install id (`ThisDevice.installID`), never a device name.
        public var holder: String
        /// When it claimed the lease.
        public var since: Date
        /// When it last claimed or merged.
        public var renewed: Date

        public init(holder: String, since: Date, renewed: Date) {
            self.holder = holder
            self.since = since
            self.renewed = renewed
        }
    }

    /// A lease whose holder hasn't merged for this long is free again (that device may be gone).
    public static let leaseLifetime: TimeInterval = 7 * 24 * 60 * 60
    /// How long a claim waits before its holder merges: time for another device's claim, made at the
    /// same moment, to arrive (iCloud keeps the one written last, and that device merges).
    public static let leaseSettle: TimeInterval = 60 * 60

    public enum LeaseStep: Equatable, Sendable {
        /// Write a lease for this device (nobody holds one, or its holder stopped merging).
        case claim
        /// Leave the copies: another device merges them, or this device's claim is still settling.
        case wait
        /// Merge them here.
        case merge
    }

    /// What this device does while records share an id. `lastImport`: this device's last iCloud import –
    /// a claim counts only once an import came in after it (so a competing claim had its chance to
    /// arrive).
    public static func leaseStep(_ lease: MergeLease?, me: String, now: Date, lastImport: Date?) -> LeaseStep {
        guard let lease, now.timeIntervalSince(max(lease.since, lease.renewed)) <= leaseLifetime else { return .claim }
        guard lease.holder == me else { return .wait }
        guard now.timeIntervalSince(lease.since) >= leaseSettle, let lastImport, lastImport > lease.since else { return .wait }
        return .merge
    }

    /// Which of the copies sharing an id stays: a workout running now; otherwise the copy changed last,
    /// the first given on a tie (only the lease holder merges, so any of identical copies will do).
    /// nil: more than one copy is running – nothing is touched.
    public static func keeper(_ stamps: [Stamp], running: [Bool] = []) -> Int? {
        guard !stamps.isEmpty else { return nil }
        let runningIndices = stamps.indices.filter { running.indices.contains($0) && running[$0] }
        if runningIndices.count > 1 { return nil }
        if let only = runningIndices.first { return only }
        return stamps.indices.max { lhs, rhs in
            stamps[lhs].updatedAt != stamps[rhs].updatedAt ? stamps[lhs].updatedAt < stamps[rhs].updatedAt : lhs > rhs
        }
    }

    // MARK: A workout restored twice

    /// One copy of a workout that shares its id with another (restored twice).
    public struct SessionCopy: Equatable, Sendable {
        public var stamp: Stamp
        public var isPerformed: Bool
        public var startedAt: Date?
        public var activeSeconds: Double

        public init(stamp: Stamp, isPerformed: Bool, startedAt: Date?, activeSeconds: Double) {
            self.stamp = stamp
            self.isPerformed = isPerformed
            self.startedAt = startedAt
            self.activeSeconds = activeSeconds
        }
    }

    public enum CopyFate: Equatable, Sendable {
        case keep
        case delete
        /// A separate workout: it stays, with an id of its own.
        case ownID
    }

    /// More apart than this in start and active time, two performed copies are two workouts.
    public static let separateStart: TimeInterval = 10 * 60
    public static let separateActive: TimeInterval = 60

    /// Two performed copies of one restored workout are two workouts only when they were done at
    /// different times for a different length. An edit on one device (a weight fixed, the date moved)
    /// keeps the duration: one workout, the copy changed last stays.
    public static func areSeparateWorkouts(_ a: SessionCopy, _ b: SessionCopy) -> Bool {
        guard a.isPerformed, b.isPerformed, let start = a.startedAt, let otherStart = b.startedAt else { return false }
        return abs(start.timeIntervalSince(otherStart)) > separateStart && abs(a.activeSeconds - b.activeSeconds) > separateActive
    }

    /// What happens to each copy of a workout restored twice: a performed copy stays before a planned
    /// one (done on one device, only touched on the other), then the copy changed last. Every other
    /// copy goes, unless it is a separate workout from each copy that stays – it gets an id of its own.
    public static func sessionFates(_ copies: [SessionCopy]) -> [CopyFate]? {
        let performed = copies.indices.filter { copies[$0].isPerformed }
        let pool = performed.isEmpty ? Array(copies.indices) : performed
        guard let pick = keeper(pool.map { copies[$0].stamp }) else { return nil }
        var fates = Array(repeating: CopyFate.delete, count: copies.count)
        var kept = [pool[pick]]
        fates[pool[pick]] = .keep
        for index in performed where index != pool[pick] {
            guard kept.allSatisfy({ areSeparateWorkouts(copies[index], copies[$0]) }) else { continue }
            fates[index] = .ownID
            kept.append(index)
        }
        return fates
    }
}
