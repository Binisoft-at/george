#if !os(watchOS)
import Foundation
import CloudKit
import GeorgeCore

// Partner circles in CloudKit (docs/PLAN-2.0.md §4, handbook: CKSyncEngine): one zone per circle,
// "circle-<UUID>", in its creator's private database with a zone-wide share; members reach it in their
// shared database. Every record carries its JSON payload as encrypted bytes plus `modifiedAt` and
// `schemaVersion` (cloudkit/schema.ckdb). Nothing here ever touches SwiftData's own zone.

/// A circle's zone as the sync keeps it: in this user's private database (a circle they made) or in
/// the shared database (a circle they joined).
struct PartnerZoneRef: Hashable, Codable, Sendable {
    var zoneName: String
    /// `CKRecordZone.ID.ownerName`: `CKCurrentUserDefaultName` for the user's own circles.
    var ownerName: String
    var isShared: Bool

    var zoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: zoneName, ownerName: ownerName) }
    var circleID: UUID? { PartnerRecords.Zone.circleID(fromZoneName: zoneName) }
    /// The cache's key: the same zone name can't be in both databases, but the owner tells them apart anyway.
    var key: String { (isShared ? "shared" : "private") + "|" + ownerName + "|" + zoneName }

    init(zoneName: String, ownerName: String, isShared: Bool) {
        self.zoneName = zoneName
        self.ownerName = ownerName
        self.isShared = isShared
    }

    init(_ zoneID: CKRecordZone.ID, isShared: Bool) {
        self.init(zoneName: zoneID.zoneName, ownerName: zoneID.ownerName, isShared: isShared)
    }

    /// A circle this user made (private database).
    static func own(_ circleID: UUID) -> PartnerZoneRef {
        PartnerZoneRef(zoneName: PartnerRecords.Zone.name(for: circleID), ownerName: CKCurrentUserDefaultName, isShared: false)
    }
}

/// One record as this device keeps it between launches (device-only JSON, `PartnerSyncCache`).
struct PartnerCachedRecord: Codable, Hashable, Sendable {
    var recordType: String
    var payload: Data
    var modifiedAt: Date
    /// `creatorUserRecordID?.recordName` / `lastModifiedUserRecordID?.recordName` as CloudKit said
    /// (this user's own records: the user's record name until the server answered).
    var creator: String?
    var lastModifier: String?
    /// `CKRecord.encodeSystemFields` of the last server version (its change tag); nil until saved.
    var systemFields: Data?
    /// Changed here and not yet confirmed by the server.
    var isPending: Bool

    /// The CloudKit-free form `PartnerCircleContent.assemble` reads.
    func raw(named name: String) -> PartnerRawRecord {
        PartnerRawRecord(recordType: recordType, recordName: name, payload: payload, creator: creator, lastModifier: lastModifier)
    }
}

/// A zone with its records and who is in its share.
struct PartnerCachedZone: Codable, Hashable, Sendable {
    var ref: PartnerZoneRef
    var records: [String: PartnerCachedRecord] = [:]
    /// Accepted participants of the zone's share (user record names, the owner included); nil until
    /// the share record was read.
    var participants: [String]?
}

/// What the sync knows on this device: engine states, the user, every circle's records. Device-only
/// (Application Support, excluded from backups) – the shared records are other people's data.
struct PartnerSyncCache: Codable, Sendable {
    var version = 1
    /// The iCloud user's record name (`CKContainer.userRecordID()`).
    var user: String?
    var privateState: CKSyncEngine.State.Serialization?
    var sharedState: CKSyncEngine.State.Serialization?
    var zones: [String: PartnerCachedZone] = [:]
}

/// A payload ready to save: its CloudKit record type and name, the JSON and its time.
struct PartnerOutgoing: Hashable, Sendable {
    var recordType: String
    var recordName: String
    var payload: Data
    var modifiedAt: Date

    init<P: PartnerPayload>(_ payload: P) throws {
        recordType = P.recordType.rawValue
        recordName = payload.recordName
        self.payload = try PartnerRecords.encode(payload)
        modifiedAt = PartnerRecords.normalized(payload.modifiedAt)
    }
}

/// What the store sees of one circle after a sync.
struct PartnerZoneSnapshot: Hashable, Sendable, Identifiable {
    var ref: PartnerZoneRef
    var records: [PartnerRawRecord]
    var participants: Set<String>?
    /// Records saved here that the server hasn't confirmed yet.
    var pending: Int

    var id: String { ref.key }
}

struct PartnerSyncSnapshot: Sendable {
    var user: String?
    var zones: [PartnerZoneSnapshot]
    /// A fetch finished since launch: news before it are the first sync's (stay quiet).
    var hasFetched: Bool
}

/// Copies between `CKRecord` and the cache.
enum PartnerCloudRecords {
    static let payloadKey = "payload"
    static let modifiedAtKey = "modifiedAt"
    static let schemaVersionKey = "schemaVersion"

    /// The cached form of a fetched or saved record; nil for anything that isn't George's
    /// (the share record, unknown types, a record without payload).
    static func cached(from record: CKRecord) -> PartnerCachedRecord? {
        guard PartnerRecords.RecordType(rawValue: record.recordType) != nil,
              let payload = record.encryptedValues[payloadKey] as? Data else { return nil }
        let modifiedAt = (record[modifiedAtKey] as? Date) ?? record.modificationDate ?? .distantPast
        return PartnerCachedRecord(recordType: record.recordType, payload: payload, modifiedAt: modifiedAt,
                                   creator: record.creatorUserRecordID?.recordName,
                                   lastModifier: record.lastModifiedUserRecordID?.recordName,
                                   systemFields: systemFields(of: record), isPending: false)
    }

    /// The record to send: the last server version's system fields (so the change tag matches) with
    /// the cached payload, or a new record.
    static func record(from cached: PartnerCachedRecord, id: CKRecord.ID) -> CKRecord {
        let record = cached.systemFields.flatMap(restored(from:)) ?? CKRecord(recordType: cached.recordType, recordID: id)
        record.encryptedValues[payloadKey] = cached.payload
        record[modifiedAtKey] = cached.modifiedAt as NSDate
        record[schemaVersionKey] = NSNumber(value: PartnerRecords.schemaVersion)
        return record
    }

    static func systemFields(of record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    static func restored(from systemFields: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: systemFields) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }

    /// Who is in a share: the owner and everyone who accepted (user record names).
    static func participants(of share: CKShare) -> [String] {
        share.participants.compactMap { participant in
            guard participant.role == .owner || participant.acceptanceStatus == .accepted else { return nil }
            return participant.userIdentity.userRecordID?.recordName
        }.sorted()
    }
}

enum PartnerSyncError: LocalizedError {
    case notAvailable
    case noShare
    case noLink
    case notACircle

    var errorDescription: String? {
        switch self {
        case .notAvailable: return "Partners need iCloud. Sign in to iCloud in Settings and turn on iCloud for George."
        case .noShare: return "George couldn't set up sharing for this circle. Try again in a moment."
        case .noLink: return "George couldn't make an invite link. Try again in a moment."
        case .notACircle: return "This link isn't a George circle."
        }
    }
}
#endif
