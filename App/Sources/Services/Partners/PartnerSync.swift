#if !os(watchOS)
import Foundation
import CloudKit
import BinisoftKit
import GeorgeCore

/// Partner circles over CloudKit: two `CKSyncEngine`s – the private database for the circles this
/// user made (fetches leave out SwiftData's `com.apple.coredata.cloudkit.zone`, so it is never read;
/// any other zone that isn't a circle is ignored), the shared database for the circles they joined.
/// Records are last writer wins by `modifiedAt`; who wrote what is checked when reading
/// (`PartnerCircleContent.assemble`). The engine states and every circle's records stay on this device
/// (Application Support, no backup).
///
/// Only made when the store syncs through iCloud (`StorageMode.iCloud`): a `CKContainer` for a
/// container the build isn't entitled to traps (handbook lesson 15).
actor PartnerSync: CKSyncEngineDelegate {
    /// A new state after every change, fetch or send – the latest one only.
    nonisolated let updates: AsyncStream<PartnerSyncSnapshot>
    private let continuation: AsyncStream<PartnerSyncSnapshot>.Continuation

    private let container: CKContainer
    private var privateEngine: CKSyncEngine?
    private var sharedEngine: CKSyncEngine?
    /// Read from the file at the first use – on the actor, not on the main thread while the app launches.
    private lazy var cache: PartnerSyncCache = Self.loadCache(from: fileURL)
    private let fileURL: URL?
    private var saveTask: Task<Void, Never>?
    private var hasFetched = false

    init(containerID: String) {
        container = CKContainer(identifier: containerID)
        fileURL = Self.cacheURL()
        let (stream, continuation) = AsyncStream.makeStream(of: PartnerSyncSnapshot.self, bufferingPolicy: .bufferingNewest(1))
        updates = stream
        self.continuation = continuation
    }

    deinit {
        continuation.finish()
    }

    // MARK: Start

    /// Learns the iCloud user, starts both engines and fetches once. Does nothing the second time.
    func start() async {
        guard privateEngine == nil else { return }
        await refreshUser()
        makeEngines()
        publish()
        await fetchNow()
    }

    private func makeEngines() {
        let privateConfiguration = CKSyncEngine.Configuration(database: container.privateCloudDatabase,
                                                              stateSerialization: cache.privateState, delegate: self)
        let sharedConfiguration = CKSyncEngine.Configuration(database: container.sharedCloudDatabase,
                                                             stateSerialization: cache.sharedState, delegate: self)
        privateEngine = CKSyncEngine(privateConfiguration)
        sharedEngine = CKSyncEngine(sharedConfiguration)
    }

    /// The iCloud user's record name; a different one than last time drops the old account's circles.
    private func refreshUser() async {
        do {
            let id = try await container.userRecordID()
            if let known = cache.user, known != id.recordName {
                AppLog.notice("Partners: another iCloud account – this device's partner data is cleared", category: "partners")
                dropEverything()
            }
            cache.user = id.recordName
            scheduleSave()
        } catch {
            AppLog.warning("Partners: no iCloud user (\(error.localizedDescription))", category: "partners")
        }
    }

    /// SwiftData's zone in the private database: never fetched by the partner engine. Everything else is
    /// in scope (`.allExcluding`), so a circle made on another of this user's devices comes in by itself.
    private static let swiftDataZone = CKRecordZone.ID(zoneName: "com.apple.coredata.cloudkit.zone", ownerName: CKCurrentUserDefaultName)

    /// Invite links nobody used yet that a circle keeps besides the new one (`inviteLink`).
    private static let unusedInviteLinks = 9

    /// Fetches both databases now (everything but SwiftData's zone in the private one).
    func fetchNow() async {
        do {
            try await privateEngine?.fetchChanges(CKSyncEngine.FetchChangesOptions(scope: .allExcluding([Self.swiftDataZone])))
        } catch {
            AppLog.warning("Partners: fetching own circles failed (\(error.localizedDescription))", category: "partners")
        }
        do {
            try await sharedEngine?.fetchChanges()
        } catch {
            AppLog.warning("Partners: fetching joined circles failed (\(error.localizedDescription))", category: "partners")
        }
        hasFetched = true
        publish()
    }

    /// Sends what is waiting now (after a workout, so a partner sees it without waiting for the engine).
    func sendNow() async {
        // Each on its own: a full iCloud (own circles) mustn't hold back the joined circles, or the other way round.
        do {
            try await privateEngine?.sendChanges()
        } catch {
            AppLog.warning("Partners: sending to own circles failed (\(error.localizedDescription))", category: "partners")
        }
        do {
            try await sharedEngine?.sendChanges()
        } catch {
            AppLog.warning("Partners: sending to joined circles failed (\(error.localizedDescription))", category: "partners")
        }
    }

    var currentUser: String? { cache.user }

    func snapshot() -> PartnerSyncSnapshot {
        PartnerSyncSnapshot(user: cache.user, zones: cache.zones.values.map(Self.snapshot(of:)).sorted { $0.ref.key < $1.ref.key },
                            hasFetched: hasFetched)
    }

    // MARK: Changes from the app

    /// Saves payloads into a circle (here at once, to the server by the engine).
    func save(_ outgoing: [PartnerOutgoing], in ref: PartnerZoneRef) {
        guard !outgoing.isEmpty, var zone = cache.zones[ref.key] else { return }
        var changes: [CKSyncEngine.PendingRecordZoneChange] = []
        for item in outgoing {
            var record = zone.records[item.recordName]
                ?? PartnerCachedRecord(recordType: item.recordType, payload: item.payload, modifiedAt: item.modifiedAt,
                                       creator: cache.user, lastModifier: cache.user, systemFields: nil, isPending: true)
            record.recordType = item.recordType
            record.payload = item.payload
            record.modifiedAt = item.modifiedAt
            record.isPending = true
            if record.creator == nil { record.creator = cache.user }
            record.lastModifier = cache.user
            zone.records[item.recordName] = record
            changes.append(.saveRecord(CKRecord.ID(recordName: item.recordName, zoneID: ref.zoneID)))
        }
        cache.zones[ref.key] = zone
        engine(for: ref)?.state.add(pendingRecordZoneChanges: changes)
        publish()
        scheduleSave()
    }

    /// Deletes records of a circle by name (this user's own, or anything in a circle they own).
    func delete(_ names: [String], in ref: PartnerZoneRef) {
        guard !names.isEmpty, var zone = cache.zones[ref.key] else { return }
        let ids = names.map { CKRecord.ID(recordName: $0, zoneID: ref.zoneID) }
        for name in names { zone.records[name] = nil }
        cache.zones[ref.key] = zone
        engine(for: ref)?.state.add(pendingRecordZoneChanges: ids.map { .deleteRecord($0) })
        publish()
        scheduleSave()
    }

    // MARK: Circles

    /// Makes a circle: its zone and zone-wide share (private, read-write participants only) in the
    /// private database, then the circle and member records.
    func createCircle(_ ref: PartnerZoneRef, title: String, records: [PartnerOutgoing]) async throws {
        let database = container.privateCloudDatabase
        let zoneResults = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: ref.zoneID)], deleting: [])
        if let result = zoneResults.saveResults[ref.zoneID] { _ = try result.get() }
        let share = CKShare(recordZoneID: ref.zoneID)
        share.publicPermission = .none
        share[CKShare.SystemFieldKey.title] = title as CKRecordValue
        let shareResults = try await database.modifyRecords(saving: [share], deleting: [])
        var participants: [String]?
        if let result = shareResults.saveResults[share.recordID], let saved = try result.get() as? CKShare {
            participants = PartnerCloudRecords.participants(of: saved)
        }
        cache.zones[ref.key] = PartnerCachedZone(ref: ref, records: [:], participants: participants)
        save(records, in: ref)
        await sendNow()
    }

    /// A one-time invite link for a circle this user made: a new read-write participant on the
    /// zone's share (CloudKit's one-time URL, iOS and macOS 26); the share's own URL if CloudKit has no
    /// one-time link for it.
    func inviteLink(for ref: PartnerZoneRef, title: String) async throws -> URL {
        let database = container.privateCloudDatabase
        let share = try await zoneShare(in: ref, database: database) ?? {
            let fresh = CKShare(recordZoneID: ref.zoneID)
            fresh.publicPermission = .none
            return fresh
        }()
        share[CKShare.SystemFieldKey.title] = title as CKRecordValue
        // Each Invite makes a one-time link, and a share holds 100 participants at most: links nobody used
        // (pending – George only ever adds one-time links) are kept for the last nine, older ones go.
        let unused = share.participants
            .filter { $0.role != .owner && $0.acceptanceStatus == .pending }
            .sorted { ($0.dateAddedToShare ?? .distantPast) < ($1.dateAddedToShare ?? .distantPast) }
        for old in unused.dropLast(Self.unusedInviteLinks) { share.removeParticipant(old) }
        let invitee = CKShare.Participant.oneTimeURLParticipant()
        invitee.permission = .readWrite
        share.addParticipant(invitee)
        let results = try await database.modifyRecords(saving: [share], deleting: [])
        guard let result = results.saveResults[share.recordID], let saved = try result.get() as? CKShare else {
            throw PartnerSyncError.noShare
        }
        cache.zones[ref.key]?.participants = PartnerCloudRecords.participants(of: saved)
        scheduleSave()
        let oneTime: URL? = saved.oneTimeURL(for: invitee.participantID)
        if let url = oneTime ?? saved.url { return url }
        throw PartnerSyncError.noLink
    }

    /// The circle behind a pasted or scanned link (`Join with a link`).
    func metadata(for url: URL) async throws -> CKShare.Metadata {
        try await container.shareMetadata(for: url)
    }

    /// Accepts an invitation (a tapped link, or one pasted into George) and fetches the circle.
    /// Returns its zone; nil when it isn't a George circle.
    func accept(_ metadata: CKShare.Metadata) async throws -> PartnerZoneRef? {
        let zoneID = metadata.share.recordID.zoneID
        guard PartnerRecords.Zone.isCircleZone(zoneID.zoneName) else { throw PartnerSyncError.notACircle }
        if metadata.participantStatus != .accepted {
            _ = try await container.accept(metadata)
        }
        // The owner opening their own link: the circle is already theirs.
        guard metadata.participantRole != .owner else { return cache.zones.values.first { $0.ref.zoneName == zoneID.zoneName }?.ref }
        let ref = PartnerZoneRef(zoneID, isShared: true)
        if cache.zones[ref.key] == nil {
            cache.zones[ref.key] = PartnerCachedZone(ref: ref, records: [:], participants: nil)
        }
        scheduleSave()
        await fetchNow()
        return ref
    }

    /// Leaves a circle someone else made: deletes this user's records there, then the share from the
    /// shared database (CloudKit then removes the participant).
    func leave(_ ref: PartnerZoneRef, ownNames: [String]) async throws {
        let database = container.sharedCloudDatabase
        let ids = ownNames.map { CKRecord.ID(recordName: $0, zoneID: ref.zoneID) }
        if !ids.isEmpty {
            let results = try await database.modifyRecords(saving: [], deleting: ids, atomically: false)
            try Self.check(results.deleteResults)
        }
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: ref.zoneID)
        let results = try await database.modifyRecords(saving: [], deleting: [shareID])
        try Self.check(results.deleteResults)
        dropZone(ref)
    }

    /// Ends a circle this user made: the zone goes, with the share and everyone's records.
    func end(_ ref: PartnerZoneRef) async throws {
        let results = try await container.privateCloudDatabase.modifyRecordZones(saving: [], deleting: [ref.zoneID])
        if let result = results.deleteResults[ref.zoneID] {
            do { try result.get() } catch let error as CKError where error.code == .zoneNotFound {}
        }
        dropZone(ref)
    }

    /// Removes a member from a circle this user made: out of the share, and their records deleted.
    func remove(_ user: String, from ref: PartnerZoneRef, theirNames: [String]) async throws {
        let database = container.privateCloudDatabase
        guard let share = try await zoneShare(in: ref, database: database) else { throw PartnerSyncError.noShare }
        let normalized = { (name: String?) in PartnerAuthorship.normalize(name, currentUser: self.cache.user ?? "") }
        for participant in share.participants where participant.role != .owner
            && normalized(participant.userIdentity.userRecordID?.recordName) == user {
            share.removeParticipant(participant)
        }
        let ids = theirNames.map { CKRecord.ID(recordName: $0, zoneID: ref.zoneID) }
        // Not atomic: a record already gone (unknownItem) must not keep the member in the share.
        let results = try await database.modifyRecords(saving: [share], deleting: ids, atomically: false)
        if let result = results.saveResults[share.recordID], let saved = try result.get() as? CKShare {
            cache.zones[ref.key]?.participants = PartnerCloudRecords.participants(of: saved)
        }
        try Self.check(results.deleteResults)
        for name in theirNames { cache.zones[ref.key]?.records[name] = nil }
        publish()
        scheduleSave()
    }

    /// Everything for "Delete partner data": own circles end, joined ones are left (after deleting this
    /// user's records there), the device's partner cache is emptied. Stops at the first failure.
    func deleteEverything(ownNamesByZone: [String: [String]]) async throws {
        for zone in cache.zones.values.sorted(by: { $0.ref.key < $1.ref.key }) {
            if zone.ref.isShared {
                try await leave(zone.ref, ownNames: ownNamesByZone[zone.ref.key] ?? [])
            } else {
                try await end(zone.ref)
            }
        }
        dropEverything()
    }

    // MARK: CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        // An engine replaced by `dropEverything()` may still report: its old state must not come back.
        guard isCurrent(syncEngine) else { return }
        let shared = syncEngine.database.databaseScope == .shared
        switch event {
        case .stateUpdate(let update):
            if shared { cache.sharedState = update.stateSerialization } else { cache.privateState = update.stateSerialization }
            scheduleSave()
        case .accountChange(let change):
            handleAccountChange(change)
        case .fetchedDatabaseChanges(let changes):
            handleDatabaseChanges(changes, shared: shared)
        case .fetchedRecordZoneChanges(let changes):
            handleRecordChanges(changes, shared: shared)
        case .sentRecordZoneChanges(let sent):
            handleSentRecords(sent, shared: shared, engine: syncEngine)
        case .sentDatabaseChanges(let sent):
            for failure in sent.failedZoneSaves {
                AppLog.warning("Partners: a circle couldn't be saved (\(failure.error.localizedDescription))", category: "partners")
            }
        case .didFetchChanges:
            hasFetched = true
            publish()
        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext,
                                   syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard isCurrent(syncEngine) else { return nil }
        let shared = syncEngine.database.databaseScope == .shared
        let scope = context.options.scope
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        var records: [CKRecord.ID: CKRecord] = [:]
        var missing: [CKSyncEngine.PendingRecordZoneChange] = []
        for change in changes {
            guard case .saveRecord(let id) = change else { continue }
            let key = PartnerZoneRef(id.zoneID, isShared: shared).key
            if let cached = cache.zones[key]?.records[id.recordName] {
                records[id] = PartnerCloudRecords.record(from: cached, id: id)
            } else {
                missing.append(change)
            }
        }
        if !missing.isEmpty { syncEngine.state.remove(pendingRecordZoneChanges: missing) }
        let sending = changes.filter { !missing.contains($0) }
        guard !sending.isEmpty else { return nil }
        let provided = records
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: sending) { id in provided[id] }
    }

    /// The private database: everything but SwiftData's zone (circle zones only are read).
    func nextFetchChangesOptions(_ context: CKSyncEngine.FetchChangesContext,
                                 syncEngine: CKSyncEngine) async -> CKSyncEngine.FetchChangesOptions {
        var options = context.options
        if !isCurrent(syncEngine) {
            // A replaced engine (another account, "Delete partner data") fetches nothing.
            options.scope = .zoneIDs([])
        } else if syncEngine.database.databaseScope == .private {
            options.scope = .allExcluding([Self.swiftDataZone])
        }
        return options
    }

    // MARK: Events

    private func handleAccountChange(_ change: CKSyncEngine.Event.AccountChange) {
        switch change.changeType {
        case .signIn(let user):
            if let known = cache.user, known != user.recordName { dropEverything() }
            cache.user = user.recordName
        case .signOut:
            dropEverything()
            cache.user = nil
        case .switchAccounts(_, let user):
            dropEverything()
            cache.user = user.recordName
        @unknown default:
            break
        }
        AppLog.info("Partners: iCloud account changed", category: "partners")
        scheduleSave()
        publish()
    }

    private func handleDatabaseChanges(_ changes: CKSyncEngine.Event.FetchedDatabaseChanges, shared: Bool) {
        for modification in changes.modifications where PartnerRecords.Zone.isCircleZone(modification.zoneID.zoneName) {
            let ref = PartnerZoneRef(modification.zoneID, isShared: shared)
            if cache.zones[ref.key] == nil {
                cache.zones[ref.key] = PartnerCachedZone(ref: ref, records: [:], participants: nil)
            }
        }
        for deletion in changes.deletions where PartnerRecords.Zone.isCircleZone(deletion.zoneID.zoneName) {
            let ref = PartnerZoneRef(deletion.zoneID, isShared: shared)
            if case .encryptedDataReset = deletion.reason, !shared {
                // The user reset their iCloud keychain: the zone is gone with its records, the share
                // too. This user's own records are uploaded again (handbook lesson 13); partners need
                // a new invite.
                reupload(ref)
            } else {
                cache.zones[ref.key] = nil
            }
        }
        publish()
        scheduleSave()
    }

    private func handleRecordChanges(_ changes: CKSyncEngine.Event.FetchedRecordZoneChanges, shared: Bool) {
        for modification in changes.modifications {
            let record = modification.record
            let zoneID = record.recordID.zoneID
            guard PartnerRecords.Zone.isCircleZone(zoneID.zoneName) else { continue }
            let ref = PartnerZoneRef(zoneID, isShared: shared)
            var zone = cache.zones[ref.key] ?? PartnerCachedZone(ref: ref, records: [:], participants: nil)
            if let share = record as? CKShare {
                zone.participants = PartnerCloudRecords.participants(of: share)
            } else if let incoming = PartnerCloudRecords.cached(from: record) {
                let name = record.recordID.recordName
                if let local = zone.records[name], local.isPending, local.modifiedAt > incoming.modifiedAt {
                    // Ours is newer and still on its way: keep it, with the server's change tag.
                    zone.records[name]?.systemFields = incoming.systemFields
                } else {
                    zone.records[name] = incoming
                }
            }
            cache.zones[ref.key] = zone
        }
        for deletion in changes.deletions {
            let zoneID = deletion.recordID.zoneID
            let ref = PartnerZoneRef(zoneID, isShared: shared)
            if deletion.recordID.recordName == CKRecordNameZoneWideShare {
                cache.zones[ref.key]?.participants = nil
            } else {
                cache.zones[ref.key]?.records[deletion.recordID.recordName] = nil
            }
        }
        publish()
        scheduleSave()
    }

    private func handleSentRecords(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, shared: Bool, engine: CKSyncEngine) {
        for record in sent.savedRecords {
            let ref = PartnerZoneRef(record.recordID.zoneID, isShared: shared)
            let name = record.recordID.recordName
            guard var cached = cache.zones[ref.key]?.records[name] else { continue }
            cached.systemFields = PartnerCloudRecords.systemFields(of: record)
            cached.creator = record.creatorUserRecordID?.recordName ?? cached.creator
            cached.lastModifier = record.lastModifiedUserRecordID?.recordName ?? cached.lastModifier
            if let saved = record[PartnerCloudRecords.modifiedAtKey] as? Date, saved >= cached.modifiedAt { cached.isPending = false }
            cache.zones[ref.key]?.records[name] = cached
        }
        var retry: [CKSyncEngine.PendingRecordZoneChange] = []
        for failure in sent.failedRecordSaves {
            let id = failure.record.recordID
            let ref = PartnerZoneRef(id.zoneID, isShared: shared)
            switch failure.error.code {
            case .serverRecordChanged:
                guard let server = failure.error.serverRecord, let incoming = PartnerCloudRecords.cached(from: server) else { break }
                if let local = cache.zones[ref.key]?.records[id.recordName], local.modifiedAt > incoming.modifiedAt {
                    cache.zones[ref.key]?.records[id.recordName]?.systemFields = incoming.systemFields
                    retry.append(.saveRecord(id))
                } else {
                    cache.zones[ref.key]?.records[id.recordName] = incoming
                }
            case .unknownItem:
                // Deleted on the server meanwhile: sent again as a new record.
                cache.zones[ref.key]?.records[id.recordName]?.systemFields = nil
                retry.append(.saveRecord(id))
            case .zoneNotFound, .userDeletedZone:
                // The circle ended (or this user was removed): its records go here too.
                AppLog.info("Partners: a circle is gone", category: "partners")
                dropZone(ref)
            case .permissionFailure, .participantMayNeedVerification:
                AppLog.warning("Partners: no permission to save in a circle (\(failure.error.code.rawValue))", category: "partners")
                cache.zones[ref.key]?.records[id.recordName] = nil
            case .operationCancelled:
                // Not among the errors CKSyncEngine retries by itself: back on the list (it drops duplicates).
                retry.append(.saveRecord(id))
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .notAuthenticated,
                 .requestRateLimited, .accountTemporarilyUnavailable:
                // The engine tries these again by itself (its documented list).
                break
            default:
                AppLog.warning("Partners: a record couldn't be saved (\(failure.error.code.rawValue))", category: "partners")
            }
        }
        if !retry.isEmpty { engine.state.add(pendingRecordZoneChanges: retry) }
        for (id, error) in sent.failedRecordDeletes where error.code != .unknownItem {
            AppLog.warning("Partners: \(id.recordName.prefix(8))… couldn't be deleted (\(error.code.rawValue))", category: "partners")
        }
        publish()
        scheduleSave()
    }

    // MARK: Parts

    private func engine(for ref: PartnerZoneRef) -> CKSyncEngine? {
        ref.isShared ? sharedEngine : privateEngine
    }

    private func isCurrent(_ engine: CKSyncEngine) -> Bool {
        engine === privateEngine || engine === sharedEngine
    }

    private func zoneShare(in ref: PartnerZoneRef, database: CKDatabase) async throws -> CKShare? {
        let id = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: ref.zoneID)
        do {
            return try await database.record(for: id) as? CKShare
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    /// The zone again after an encryption reset: created anew, this user's records sent again.
    private func reupload(_ ref: PartnerZoneRef) {
        guard var zone = cache.zones[ref.key] else { return }
        let user = cache.user
        var mine: [CKSyncEngine.PendingRecordZoneChange] = []
        for (name, record) in zone.records {
            let author = PartnerAuthorship.normalize(record.creator, currentUser: user ?? "")
            if author == user, user != nil {
                zone.records[name]?.systemFields = nil
                zone.records[name]?.isPending = true
                mine.append(.saveRecord(CKRecord.ID(recordName: name, zoneID: ref.zoneID)))
            } else {
                zone.records[name] = nil
            }
        }
        zone.participants = nil
        cache.zones[ref.key] = zone
        privateEngine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: ref.zoneID))])
        privateEngine?.state.add(pendingRecordZoneChanges: mine)
    }

    private func dropZone(_ ref: PartnerZoneRef) {
        cache.zones[ref.key] = nil
        if let engine = engine(for: ref) {
            let stale = engine.state.pendingRecordZoneChanges.filter { change in
                switch change {
                case .saveRecord(let id), .deleteRecord(let id): return id.zoneID == ref.zoneID
                @unknown default: return false
                }
            }
            if !stale.isEmpty { engine.state.remove(pendingRecordZoneChanges: stale) }
        }
        publish()
        scheduleSave()
    }

    /// Another account, a sign-out, "Delete partner data": nothing of the old state stays.
    private func dropEverything() {
        cache.zones = [:]
        cache.privateState = nil
        cache.sharedState = nil
        if privateEngine != nil {
            makeEngines()
        }
        publish()
        scheduleSave()
    }

    private static func check(_ results: [CKRecord.ID: Result<Void, Error>]) throws {
        for (_, result) in results {
            do {
                try result.get()
            } catch let error as CKError where error.code == .unknownItem {
                continue
            }
        }
    }

    private static func snapshot(of zone: PartnerCachedZone) -> PartnerZoneSnapshot {
        PartnerZoneSnapshot(ref: zone.ref,
                            records: zone.records.map { $0.value.raw(named: $0.key) }.sorted { $0.recordName < $1.recordName },
                            participants: zone.participants.map(Set.init),
                            pending: zone.records.values.filter(\.isPending).count)
    }

    private func publish() {
        continuation.yield(snapshot())
    }

    // MARK: Cache file

    /// Application Support/George/Partners/partners.json – this device only, excluded from backups.
    private static func cacheURL() -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return support.appendingPathComponent(AppInfo.name, isDirectory: true)
            .appendingPathComponent("Partners", isDirectory: true)
            .appendingPathComponent("partners.json")
    }

    private static func loadCache(from url: URL?) -> PartnerSyncCache {
        guard let url, let data = try? Data(contentsOf: url),
              let cache = try? JSONDecoder().decode(PartnerSyncCache.self, from: data) else { return PartnerSyncCache() }
        return cache
    }

    /// Written a moment after the last change (bursts of events end in one write).
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self.writeCache()
        }
    }

    private func writeCache() {
        guard let fileURL else { return }
        do {
            let folder = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var excluded = folder
            try? excluded.setResourceValues(values)
            try JSONEncoder().encode(cache).write(to: fileURL, options: .atomic)
        } catch {
            AppLog.warning("Partners: couldn't keep the circles on this device (\(error.localizedDescription))", category: "partners")
        }
    }

    /// Removes the device's partner cache file (after "Delete partner data").
    func removeCacheFile() {
        saveTask?.cancel()
        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
    }
}
#endif
