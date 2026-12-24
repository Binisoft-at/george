#if !os(watchOS)
import Foundation
import SwiftData
import CloudKit
import Observation
import BinisoftKit
import GeorgeCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// One circle as the screens show it: its accepted records (`PartnerCircleContent`) and whether this
/// user made it.
struct PartnerCircle: Identifiable, Hashable {
    let id: UUID
    var ref: PartnerZoneRef
    var content: PartnerCircleContent
    /// This user made it: they invite, remove members and can end it.
    var isOwner: Bool
    /// Changes made here that iCloud hasn't confirmed yet.
    var pending: Int
    /// Every record name in the zone (also ones that weren't read) – for leaving and retention.
    var recordNames: [String]

    var name: String {
        content.circle.map { PartnerNames.shown($0.name, fallback: PartnerNames.circleFallback) } ?? PartnerNames.circleFallback
    }

    /// The viewer's calendar with the circle's week.
    var calendar: Calendar { content.circle?.calendar() ?? .training() }

    /// Members, the viewer first, then by name.
    func memberIDs(me: String?) -> [String] {
        content.members.keys.sorted { a, b in
            if a == me { return true }
            if b == me { return false }
            return content.name(of: a, me: me ?? "") < content.name(of: b, me: me ?? "")
        }
    }
}

/// Accountability partners (docs/PLAN-2.0.md §4): small circles of friends who see each other's
/// George training – never anything from Apple Health. Owns the CloudKit sync (`PartnerSync`), turns
/// George's own workouts into day and workout records (`PartnerSummary`), and posts the circle's news
/// as local notifications. Demo: a made-up circle of three (`demo: true`).
@MainActor @Observable
final class PartnerStore {
    enum Availability: Equatable {
        case starting
        case ready
        /// No iCloud account on this device (or George can't reach it).
        case noAccount
        /// The store isn't syncing through iCloud (on this device only, or temporary).
        case needsICloud
        case demo
    }

    private(set) var availability: Availability
    private(set) var circles: [PartnerCircle] = []
    /// This user's CloudKit user record name.
    private(set) var me: String?
    /// An operation (create, invite, join, leave …) is running.
    private(set) var isWorking = false
    /// The last thing that went wrong, in plain words; cleared by `clearProblem()`.
    private(set) var problem: String?
    /// An invitation arrived before the profile had a name: the screen asks for one first.
    private(set) var needsProfileForInvitation = false
    /// The circle joined last (the screen opens it).
    private(set) var justJoined: UUID?
    /// Moves when an invitation tapped outside George (an iCloud link) was accepted or waits for a
    /// name: the app brings up Partners. George's own Join with a Link doesn't move it – Partners is on
    /// screen there already.
    private(set) var outsideInvitations = 0
    /// Members whose news and cheers this device doesn't show ("<zone>|<user>", device-only).
    private(set) var muted: Set<String>

    @ObservationIgnored let store: GeorgeStore
    @ObservationIgnored let scores: FitnessScoreModel
    @ObservationIgnored let isDemo: Bool
    @ObservationIgnored private(set) var sync: PartnerSync?
    @ObservationIgnored private weak var library: ExerciseLibrary?
    @ObservationIgnored private weak var syncMonitor: SyncMonitor?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var publishTask: Task<Void, Never>?
    @ObservationIgnored private var wantsFullPublish = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// Invitations waiting for a profile name, and whether each came from outside George.
    @ObservationIgnored private var waitingInvitations: [(metadata: CKShare.Metadata, fromOutside: Bool)] = []
    /// The circles as the last snapshot showed them (what news are compared with).
    @ObservationIgnored var previous: [String: PartnerCircleContent] = [:]
    @ObservationIgnored private var reportedProblem = false
    /// The George-only score partners were last given (`shareableScore`): a new one is published soon after.
    @ObservationIgnored private var sharedScore: Int?

    /// George's support address for reports (App Review 1.2). Nil: the report goes to a mail the
    /// person addresses (the address is on George's App Store page). Kept nil until the owner names one.
    static let supportAddress: String? = nil

    init(store: GeorgeStore, scores: FitnessScoreModel, demo: Bool = false) {
        self.store = store
        self.scores = scores
        isDemo = demo
        muted = Set(UserDefaults.standard.stringArray(forKey: Keys.muted) ?? [])
        availability = demo ? .demo : .starting
        if demo { loadDemo() }
    }

    // MARK: Start

    /// Starts the sync – only when the store syncs through iCloud and this isn't a demo or preview
    /// (a `CKContainer` for a container the build isn't entitled to traps). `library` gives exercise
    /// names from George's library; `monitor` shows partner sync problems with iCloud's.
    func start(mode: StorageMode, library: ExerciseLibrary? = nil, monitor: SyncMonitor? = nil) {
        guard !started else { return }
        started = true
        self.library = library
        syncMonitor = monitor
        guard !isDemo else { return }
        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        guard case .iCloud(container: let containerID) = mode, !LaunchOptions.current.isDemo, !isPreview else {
            availability = .needsICloud
            return
        }
        let sync = PartnerSync(containerID: containerID)
        self.sync = sync
        PartnerShareInbox.shared.onArrival = { [weak self] in self?.drainInbox() }
        updatesTask = Task { [weak self] in
            for await snapshot in sync.updates {
                guard let self else { return }
                self.apply(snapshot)
            }
        }
        Task { [weak self] in
            await sync.start()
            let user = await sync.currentUser
            guard let self else { return }
            self.availability = user == nil ? .noAccount : .ready
            self.drainInbox()
            self.schedulePublish(full: false, after: .seconds(6))
        }
        observeStore()
        sharedScore = shareableScore
        observeScore()
        observeNotifications()
    }

    /// Fetches now (pull to refresh, the screen opening).
    func refresh() async {
        guard let sync else { return }
        await sync.fetchNow()
        schedulePublish(full: false, after: .milliseconds(300))
    }

    func clearProblem() { problem = nil }

    // MARK: Profile and sharing

    var displayName: String? { store.settings.extras.profileDisplayName }
    var avatar: ProfileAvatar { store.settings.extras.profileAvatar }
    var sharing: PartnerSharing { store.settings.extras.partnerSharing }
    var hasProfile: Bool { store.settings.extras.hasPartnerProfile }

    /// Saves the name partners see and the avatar (synced to the person's devices); nil when taken,
    /// else why not (the old name stays). An invitation that waited for a name is accepted now.
    @discardableResult
    func saveProfile(name: String, avatar: ProfileAvatar) -> PartnerNames.Problem? {
        let result = PartnerNames.check(name)
        guard let clean = result.name else { return result.problem }
        store.updateSettings { settings in
            var extras = settings.extras
            extras.setProfileDisplayName(clean)
            extras.profileAvatar = avatar
            settings.extras = extras
        }
        schedulePublish(full: false, after: .milliseconds(400))
        if needsProfileForInvitation {
            needsProfileForInvitation = false
            let waiting = waitingInvitations
            waitingInvitations = []
            for entry in waiting { Task { await self.accept(entry.metadata, fromOutside: entry.fromOutside) } }
        }
        return nil
    }

    /// Turns one sharing choice on or off; everything partners keep is rebuilt (12 weeks).
    func setSharing(_ choice: PartnerSharing.Choice, _ isOn: Bool) {
        store.updateSettings { settings in
            var extras = settings.extras
            var sharing = extras.partnerSharing
            sharing[choice] = isOn
            extras.partnerSharing = sharing
            settings.extras = extras
        }
        schedulePublish(full: true, after: .milliseconds(800))
    }

    // MARK: Circles

    func circle(id: UUID) -> PartnerCircle? { circles.first { $0.id == id } }

    /// Makes a circle with a preset or typed name (`PartnerNames`). Returns its id.
    func createCircle(name: String) async -> UUID? {
        let check = PartnerNames.check(name)
        guard let clean = check.name else {
            problem = check.reason
            return nil
        }
        if isDemo { return circles.first?.id }
        guard let sync, let me else {
            problem = PartnerSyncError.notAvailable.errorDescription
            return nil
        }
        guard let member = memberRecord(me: me, joinedAt: Date(), existing: nil) else {
            problem = "Choose the name partners see first."
            return nil
        }
        let id = UUID()
        let now = Date()
        let circle = PartnerRecords.Circle(id: id, name: clean, createdBy: me, createdAt: now, firstWeekday: store.calendar.firstWeekday)
        let ref = PartnerZoneRef.own(id)
        let done = await perform {
            try await sync.createCircle(ref, title: clean, records: [PartnerOutgoing(circle), PartnerOutgoing(member)])
        }
        guard done else { return nil }
        AppLog.info("Partners: circle made", category: "partners")
        await publish(full: true, only: ref)
        _ = await PartnerNotifications.requestPermission()
        return id
    }

    /// A one-time invite link for a circle this user made.
    func inviteLink(for circleID: UUID) async -> URL? {
        if isDemo { return Self.demoInviteURL }
        guard let sync, let circle = circle(id: circleID), circle.isOwner else { return nil }
        var url: URL?
        _ = await perform { url = try await sync.inviteLink(for: circle.ref, title: circle.name) }
        return url
    }

    /// "Join with a link": the link a friend sent (pasted, or typed from the QR code's text).
    func join(link text: String) async -> Bool {
        guard let url = Self.inviteURL(from: text) else {
            problem = "That doesn't look like an invite link. Paste the whole iCloud link your friend sent – it starts with https://"
            return false
        }
        if isDemo { return true }
        guard let sync else {
            problem = PartnerSyncError.notAvailable.errorDescription
            return false
        }
        var metadata: CKShare.Metadata?
        guard await perform({ metadata = try await sync.metadata(for: url) }), let metadata else { return false }
        return await accept(metadata)
    }

    /// Accepts an invitation (a tapped link or a pasted one). Without a profile name it waits for one.
    /// `fromOutside`: a link tapped outside George (the app brings up Partners, `outsideInvitations`).
    @discardableResult
    func accept(_ metadata: CKShare.Metadata, fromOutside: Bool = false) async -> Bool {
        guard hasProfile else {
            waitingInvitations.append((metadata: metadata, fromOutside: fromOutside))
            needsProfileForInvitation = true
            if fromOutside { outsideInvitations += 1 }
            return false
        }
        guard let sync else {
            problem = PartnerSyncError.notAvailable.errorDescription
            return false
        }
        var joined: PartnerZoneRef?
        guard await perform({ joined = try await sync.accept(metadata) }) else { return false }
        guard let ref = joined else { return true }
        if ref.isShared, let me, let member = memberRecord(me: me, joinedAt: Date(), existing: nil),
           let outgoing = try? PartnerOutgoing(member) {
            await sync.save([outgoing], in: ref)
        }
        AppLog.info("Partners: joined a circle", category: "partners")
        await publish(full: true, only: ref)
        justJoined = ref.circleID
        if fromOutside { outsideInvitations += 1 }
        _ = await PartnerNotifications.requestPermission()
        return true
    }

    func clearJustJoined() { justJoined = nil }

    /// Leaves a circle someone else made (this user's records there are deleted first).
    func leave(_ circleID: UUID) async -> Bool {
        if isDemo { return true }
        guard let sync, let me, let circle = circle(id: circleID), !circle.isOwner else { return false }
        let mine = PartnerRetention.recordNames(authoredBy: me, in: circle.content, allNames: circle.recordNames)
        return await perform { try await sync.leave(circle.ref, ownNames: mine) }
    }

    /// Ends a circle this user made, for everyone.
    func end(_ circleID: UUID) async -> Bool {
        if isDemo { return true }
        guard let sync, let circle = circle(id: circleID), circle.isOwner else { return false }
        return await perform { try await sync.end(circle.ref) }
    }

    /// Removes a member from a circle this user made; their records there go too.
    func remove(_ user: String, from circleID: UUID) async -> Bool {
        if isDemo { return true }
        guard let sync, let me, user != me, let circle = circle(id: circleID), circle.isOwner else { return false }
        let theirs = PartnerRetention.recordNames(authoredBy: user, in: circle.content, allNames: circle.recordNames)
        return await perform { try await sync.remove(user, from: circle.ref, theirNames: theirs) }
    }

    // MARK: Mute and report

    func isMuted(_ user: String, in circleID: UUID) -> Bool {
        guard let circle = circle(id: circleID) else { return false }
        return muted.contains(Self.muteKey(circle.ref, user))
    }

    /// Mutes a member on this device: no notifications about them, their cheers hidden.
    func setMuted(_ isMuted: Bool, _ user: String, in circleID: UUID) {
        guard let circle = circle(id: circleID) else { return }
        let key = Self.muteKey(circle.ref, user)
        if isMuted { muted.insert(key) } else { muted.remove(key) }
        UserDefaults.standard.set(muted.sorted(), forKey: Keys.muted)
    }

    /// A mail to report a member (App Review 1.2): circle, member and date only – the person adds
    /// what happened.
    func reportMail(about user: String, in circleID: UUID) -> URL? {
        guard let circle = circle(id: circleID) else { return nil }
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = Self.supportAddress ?? ""
        components.queryItems = [
            URLQueryItem(name: "subject", value: PartnerCopy.reportSubject),
            URLQueryItem(name: "body", value: PartnerCopy.reportBody(circleName: circle.name,
                                                                     memberName: circle.content.name(of: user, me: me ?? ""), now: Date())),
        ]
        return components.url
    }

    // MARK: Cheers and challenges

    func canCheer(_ kind: PartnerCheer.Kind, to user: String, in circleID: UUID) -> Bool {
        guard let me, user != me, let circle = circle(id: circleID) else { return false }
        if isDemo { return true }
        return PartnerCheer.canSend(kind, from: me, to: user, sent: circle.content.cheers, now: Date(), calendar: circle.calendar)
    }

    func sendCheer(_ kind: PartnerCheer.Kind, to user: String, in circleID: UUID) async -> Bool {
        guard canCheer(kind, to: user, in: circleID), let me, let circle = circle(id: circleID) else { return false }
        if isDemo { return true }
        let now = Date()
        let cheer = PartnerRecords.Cheer(from: me, to: user, kind: kind, sentAt: now,
                                         day: PartnerRecords.dayKey(for: now, calendar: circle.calendar))
        return await save([cheer], in: circle.ref)
    }

    /// Starts a challenge today or tomorrow, with this user in it.
    func startChallenge(_ metric: PartnerChallenge.Metric, window: PartnerChallenge.Window, startsTomorrow: Bool,
                        in circleID: UUID) async -> Bool {
        guard let me, let circle = circle(id: circleID) else { return false }
        if isDemo { return true }
        let calendar = circle.calendar
        let now = Date()
        let start = startsTomorrow ? calendar.addingDays(1, to: calendar.startOfDay(for: now)) : now
        let challenge = PartnerRecords.Challenge(metric: metric, window: window,
                                                 startDay: PartnerRecords.dayKey(for: start, calendar: calendar),
                                                 createdBy: me, createdAt: now)
        guard challenge.isValid else { return false }
        let entry = PartnerRecords.Entry(challengeID: challenge.id, user: me, joinedAt: now)
        do {
            await sync?.save([try PartnerOutgoing(challenge), try PartnerOutgoing(entry)], in: circle.ref)
            await sync?.sendNow()
            return true
        } catch {
            problem = "George couldn't start the challenge."
            return false
        }
    }

    /// "I'm in" / "I'm out" for a challenge.
    func setTakingPart(_ isIn: Bool, challenge challengeID: UUID, in circleID: UUID) async -> Bool {
        guard let me, let circle = circle(id: circleID) else { return false }
        if isDemo { return true }
        let now = Date()
        let existing = circle.content.entries.first { $0.challengeID == challengeID && $0.user == me }
        var entry = existing ?? PartnerRecords.Entry(challengeID: challengeID, user: me, isIn: isIn, joinedAt: now)
        entry.isIn = isIn
        entry.modifiedAt = now
        return await save([entry], in: circle.ref)
    }

    /// The metrics this user may start a challenge on: the ones they share.
    func challengeMetrics() -> [PartnerChallenge.Metric] {
        PartnerChallenge.Metric.allCases.filter { sharing.shares($0) }
    }

    // MARK: Workouts

    /// Sends one template to the circle (`to` nil) or to one member. The receiver adds it through
    /// the import preview.
    func send(_ template: WorkoutTemplate, to user: String?, in circleID: UUID) async -> Bool {
        guard let me, let circle = circle(id: circleID), user != me else { return false }
        if isDemo { return true }
        let shared = PartnerRecords.SharedWorkout(from: me, to: user,
                                                  title: PartnerNames.shown(template.name, fallback: "Workout",
                                                                            maxLength: PartnerNames.workoutNameLength),
                                                  kind: template.kind, exerciseCount: template.content.exerciseItems.count,
                                                  csv: store.exportCSV(for: template), createdAt: Date())
        guard shared.isValid else {
            problem = "This workout is too large to send."
            return false
        }
        return await save([shared], in: circle.ref)
    }

    /// The CSV of a workout a partner sent, as a file for George's import preview.
    func importFile(for workout: PartnerRecords.SharedWorkout) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Partner workouts", isDirectory: true)
        let safe = String(workout.shownTitle.map { "/:\\".contains($0) ? "-" : $0 })
        let url = folder.appendingPathComponent(safe.isEmpty ? "Workout" : safe).appendingPathExtension("csv")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(workout.csv.utf8).write(to: url, options: .atomic)
            return url
        } catch {
            problem = "George couldn't open this workout."
            return nil
        }
    }

    // MARK: Delete partner data (5.1.1(v))

    /// Leaves every circle, ends the ones this user made, deletes their records in others' circles,
    /// clears the profile and sharing choices and this device's partner data.
    func deleteAllPartnerData() async -> Bool {
        if let sync, let me {
            var own: [String: [String]] = [:]
            for circle in circles where circle.ref.isShared {
                own[circle.ref.key] = PartnerRetention.recordNames(authoredBy: me, in: circle.content, allNames: circle.recordNames)
            }
            let done = await perform { try await sync.deleteEverything(ownNamesByZone: own) }
            guard done else { return false }
            await sync.removeCacheFile()
        }
        store.updateSettings { settings in
            settings.extras = settings.extras.removingPartnerProfile()
        }
        for key in Keys.deviceOnly { UserDefaults.standard.removeObject(forKey: key) }
        muted = []
        previous = [:]
        if isDemo || sync == nil { circles = [] }
        AppLog.info("Partners: partner data deleted", category: "partners")
        return true
    }

    /// The demo circle (`PartnerStore+Demo.swift`).
    func setDemo(me user: String, circles demo: [PartnerCircle]) {
        me = user
        circles = demo
        previous = Dictionary(demo.map { ($0.ref.key, $0.content) }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: Snapshots

    private func apply(_ snapshot: PartnerSyncSnapshot) {
        me = snapshot.user
        // Signed in (or out) of iCloud after launch: the screen follows without a relaunch.
        switch availability {
        case .noAccount, .ready: availability = snapshot.user == nil ? .noAccount : .ready
        case .starting: if snapshot.user != nil { availability = .ready }
        case .needsICloud, .demo: break
        }
        guard let user = snapshot.user else {
            circles = []
            return
        }
        let now = Date()
        let today = PartnerRecords.dayKey(for: now, calendar: store.calendar)
        var built: [PartnerCircle] = []
        for zone in snapshot.zones {
            guard let id = zone.ref.circleID else { continue }
            let content = PartnerCircleContent.assemble(zone.records, zoneName: zone.ref.zoneName, zoneOwner: zone.ref.ownerName,
                                                        currentUser: user, participants: zone.participants, today: today, now: now)
            for (name, why) in content.rejected where previous[zone.ref.key]?.rejected[name] == nil {
                AppLog.debug("Partners: a record wasn't read (\(why.rawValue))", category: "partners")
            }
            built.append(PartnerCircle(id: id, ref: zone.ref, content: content, isOwner: !zone.ref.isShared,
                                       pending: zone.pending, recordNames: zone.records.map(\.recordName)))
        }
        built.sort { ($0.name.lowercased(), $0.id.uuidString) < ($1.name.lowercased(), $1.id.uuidString) }
        let old = previous
        circles = built
        previous = Dictionary(built.map { ($0.ref.key, $0.content) }, uniquingKeysWith: { a, _ in a })
        if reportedProblem {
            reportedProblem = false
            syncMonitor?.recordSync(finished: Date(), succeeded: true, countsAsSync: false, kind: .setup)
        }
        tellNews(old: old, new: built, hasFetched: snapshot.hasFetched)
    }

    // MARK: Publishing George's own days

    /// Rebuilds what partners see after a change: the recent days, or all 12 weeks (`full`).
    func schedulePublish(full: Bool, after delay: Duration = .seconds(3)) {
        guard sync != nil else { return }
        wantsFullPublish = wantsFullPublish || full
        publishTask?.cancel()
        publishTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            let full = self.wantsFullPublish
            self.wantsFullPublish = false
            await self.publish(full: full, only: nil)
        }
    }

    /// Day and workout records, the member record and retention for every circle (or `only` one).
    private func publish(full: Bool, only: PartnerZoneRef?) async {
        guard let sync, !isDemo else { return }
        apply(await sync.snapshot())
        // No circle: nothing to rebuild (the whole history isn't read for nobody).
        guard let me, hasProfile, !circles.isEmpty else { return }
        let now = Date()
        let calendar = store.calendar
        let range = full ? PartnerSummary.fullRange(now: now, calendar: calendar) : PartnerSummary.recentRange(now: now, calendar: calendar)
        guard let keys = PartnerSummary.dayKeys(from: range.from, through: range.through, calendar: calendar, now: now) else { return }
        let input = partnerInput(now: now)
        let sharing = self.sharing
        let catalog = library?.catalog
        let libraryName: (String) -> String? = { id in catalog?.exercise(id: id)?.name }
        let days = PartnerSummary.days(input, user: me, sharing: sharing, from: range.from, through: range.through,
                                       calendar: calendar, now: now, libraryName: libraryName)
        let sessions = PartnerSummary.sessions(input, user: me, sharing: sharing, from: range.from, through: range.through,
                                               calendar: calendar, now: now, libraryName: libraryName)
        for circle in circles where only == nil || circle.ref == only {
            let dayChanges = PartnerSummary.changes(built: days, existing: circle.content.days, user: me,
                                                    firstDay: keys.first, lastDay: keys.last)
            let sessionChanges = PartnerSummary.sessionChanges(built: sessions, existing: circle.content.sessions, user: me,
                                                               firstDay: keys.first, lastDay: keys.last)
            var outgoing: [PartnerOutgoing] = []
            do {
                if let member = memberRecord(me: me, joinedAt: now, existing: circle.content.members[me]) {
                    outgoing.append(try PartnerOutgoing(member))
                }
                outgoing += try dayChanges.save.map { try PartnerOutgoing($0) }
                outgoing += try sessionChanges.save.map { try PartnerOutgoing($0) }
            } catch {
                AppLog.warning("Partners: a record couldn't be written (\(error.localizedDescription))", category: "partners")
            }
            let expired = PartnerRetention.recordNamesToDelete(in: circle.content, user: me, isZoneOwner: circle.isOwner)
            await sync.save(outgoing, in: circle.ref)
            await sync.delete(Array(Set(dayChanges.delete + sessionChanges.delete + expired)).sorted(), in: circle.ref)
        }
        await sync.sendNow()
    }

    /// The member record when it is new or changed (name, avatar, sharing, weekly goal); nil otherwise.
    private func memberRecord(me: String, joinedAt: Date, existing: PartnerRecords.Member?) -> PartnerRecords.Member? {
        let settings = store.settings
        guard let member = settings.extras.partnerMember(user: me, joinedAt: existing?.joinedAt ?? joinedAt,
                                                         weeklyGoal: settings.weeklyGoal, modifiedAt: PartnerRecords.normalized(Date())) else {
            return nil
        }
        if let existing, PartnerRecords.sameContent(member, existing) { return nil }
        return member
    }

    /// George's own performed workouts (never Apple Health's), the streak settings, break weeks and
    /// today's George-only score when it may leave the device.
    private func partnerInput(now: Date) -> PartnerSummary.Input {
        let history = SessionHistory.shared
        let records = history.records(store)
        let scalars = store.fetchPerformedSessions(scalarsOnly: true)
        let byID = Dictionary(scalars.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sessions = records.map { record -> PartnerSession in
            let stored = byID[record.id]
            let effort = history.effort(of: record.id)
            return PartnerSession(record: record, isRescue: stored?.isRescue ?? false,
                                  origin: stored?.recordedOnWatch == true ? .watch : .george,
                                  effort: effort > 0 ? effort : nil)
        }
        let settings = store.settings
        let breaks = Set(((try? store.context.fetch(FetchDescriptor<ExcusedWeek>())) ?? []).map(\.weekStart))
        var shownScores: [PartnerScore] = []
        if let value = shareableScore {
            shownScores.append(PartnerScore(basis: .georgeOnly, day: now, value: value))
        }
        sharedScore = shareableScore
        return PartnerSummary.Input(sessions: sessions, streak: settings.streakConfig, minimumMinutes: Double(settings.minimumMinutes),
                                    rescueMinutes: Double(settings.rescueMinutes), breakWeeks: breaks, scores: shownScores)
    }

    // MARK: Watching George's store

    /// Finished, edited and deleted workouts move `historyRevision`; settings (the weekly goal)
    /// `revision`. A running workout's sets move neither.
    private func observeStore() {
        withObservationTracking {
            _ = store.historyRevision
            _ = store.revision
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.schedulePublish(full: false)
                self?.observeStore()
            }
        }
    }

    /// Only the George-only score, and only when nothing from Apple Health or Hera went into it – the number this
    /// user sees themselves (`georgeOnlyScore`, the shown one). Nil otherwise: then partners get no score.
    private var shareableScore: Int? {
        guard let result = scores.georgeOnly, result.mayLeaveDevice else { return nil }
        return scores.georgeOnlyScore
    }

    /// The score is computed a few seconds after a change (and again when Health or a sister file moves), so a
    /// publish after a workout may have gone out before it: a new George-only score is published on its own,
    /// debounced with every other publish. Never anything Health-derived (`shareableScore`).
    private func observeScore() {
        withObservationTracking {
            _ = shareableScore
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let score = self.shareableScore
                if score != self.sharedScore {
                    self.sharedScore = score
                    self.schedulePublish(full: false, after: .seconds(5))
                }
                self.observeScore()
            }
        }
    }

    private func observeNotifications() {
        let center = NotificationCenter.default
        // An iCloud import may bring workouts from another device of this user: everything again.
        observers.append(center.addObserver(forName: CloudImportRefresher.didRefresh, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedulePublish(full: true, after: .seconds(5)) }
        })
        #if os(macOS)
        let foreground = NSApplication.didBecomeActiveNotification
        #else
        let foreground = UIApplication.willEnterForegroundNotification
        #endif
        for name in [foreground, Notification.Name.NSCalendarDayChanged, Notification.Name.NSSystemTimeZoneDidChange] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    Task { await self.refresh() }
                }
            })
        }
    }

    // MARK: Parts

    private func drainInbox() {
        guard sync != nil else { return }
        for metadata in PartnerShareInbox.shared.take() {
            Task { await self.accept(metadata, fromOutside: true) }
        }
    }

    private func save<P: PartnerPayload>(_ payloads: [P], in ref: PartnerZoneRef) async -> Bool {
        guard let sync else { return false }
        do {
            await sync.save(try payloads.map { try PartnerOutgoing($0) }, in: ref)
            await sync.sendNow()
            return true
        } catch {
            problem = "George couldn't save that. Try again in a moment."
            return false
        }
    }

    /// Runs a CloudKit operation with the working flag; a failure becomes `problem` (and shows with
    /// iCloud's status).
    private func perform(_ operation: () async throws -> Void) async -> Bool {
        isWorking = true
        defer { isWorking = false }
        do {
            try await operation()
            return true
        } catch {
            let text = Self.message(for: error)
            problem = text
            reportedProblem = true
            syncMonitor?.recordSync(finished: Date(), succeeded: false, countsAsSync: false, short: "Partners: " + text,
                                    full: error.localizedDescription, kind: .setup)
            AppLog.warning("Partners: \(error.localizedDescription)", category: "partners")
            return false
        }
    }

    static func message(for error: Error) -> String {
        if let known = error as? PartnerSyncError, let text = known.errorDescription { return text }
        if let ck = error as? CKError {
            switch ck.code {
            case .notAuthenticated: return PartnerSyncError.notAvailable.errorDescription ?? ""
            case .networkUnavailable, .networkFailure: return "No connection to iCloud. Try again when you're online."
            case .quotaExceeded: return "Your iCloud storage is full."
            case .unknownItem, .zoneNotFound: return "This circle doesn't exist any more."
            case .participantMayNeedVerification: return "iCloud needs to confirm it's you. Open the link again from Messages or Mail."
            case .alreadyShared, .tooManyParticipants: return "This circle is full."
            default: break
            }
        }
        return "Something went wrong with iCloud. Try again in a moment."
    }

    /// An iCloud share link (`https://www.icloud.com/…`) from pasted or scanned text.
    static func inviteURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Any https link on icloud.com: CloudKit checks the rest (`shareMetadata(for:)`, then `accept` that it's
        // a circle) – one-time links' exact form isn't documented.
        guard let url = URL(string: trimmed), url.scheme == "https", let host = url.host?.lowercased(),
              host == "icloud.com" || host.hasSuffix(".icloud.com") else { return nil }
        return url
    }

    static func muteKey(_ ref: PartnerZoneRef, _ user: String) -> String { ref.key + "|" + user }

    enum Keys {
        static let muted = "partners.muted"
        static let standings = "partners.standings"
        static let told = "partners.told"
        static let recap = "partners.recapWeek"
        static let deviceOnly = [muted, standings, told, recap]
    }
}
#endif
