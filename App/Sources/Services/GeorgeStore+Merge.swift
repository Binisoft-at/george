import Foundation
import SwiftData
import BinisoftKit
import GeorgeCore

/// Records two devices created before they synced. iCloud (CloudKit) can't keep anything unique, so
/// a new Mac and the iPhone may each make settings, an exercise's personal notes, a break week or the
/// "Stretch & Yoga" folder. They are merged here – at launch and after every iCloud import – the
/// same way on every device, so all devices end up with the same single record.
extension GeorgeStore {
    func resolveDuplicates() {
        var merged: [String] = []
        // Copies no rule tells apart – a backup restored on two devices – are merged by one device only
        // (`DuplicateMerge.leaseStep`), asked at most once per pass and only when there are some.
        var leaseStep: DuplicateMerge.LeaseStep?
        let mayMergeTwins = { () -> Bool in
            if leaseStep == nil { leaseStep = self.idMergeLeaseStep() }
            return leaseStep == .merge
        }
        // Merging isn't something ⌘Z should take back.
        saveWithoutUndo(bumping: false) {
            if mergeSettingsCopies() { merged.append("settings") }
            if mergeUserExerciseCopies(mayMergeTwins: mayMergeTwins) { merged.append("exercise notes") }
            if mergeExcusedWeekCopies(mayMergeTwins: mayMergeTwins) { merged.append("break weeks") }
            if mergeRoutinePrograms() { merged.append("Stretch & Yoga") }
            if mergeSameIDCopies(mayMergeTwins: mayMergeTwins) { merged.append("records restored twice") }
            if leaseStep == .merge, !merged.isEmpty { renewIDMergeLease() }
        }
        guard !merged.isEmpty else { return }
        bump()
        AppLog.info("Merged copies from two devices: \(merged.joined(separator: ", "))", category: "sync")
    }

    // MARK: Settings

    /// The oldest record stays; it takes the values of the copy changed last (fresh defaults a new
    /// device made before its first sync never win over settings someone chose).
    private func mergeSettingsCopies() -> Bool {
        let all = (try? context.fetch(FetchDescriptor<SyncedSettings>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        guard all.count > 1,
              let plan = DuplicateMerge.plan(all.map { DuplicateMerge.Stamp(createdAt: $0.createdAt, updatedAt: $0.updatedAt) }) else { return false }
        let keep = all[plan.keep]
        if plan.source != plan.keep {
            copySettings(from: all[plan.source], to: keep)
        }
        for (index, extra) in all.enumerated() where index != plan.keep {
            context.delete(extra)
        }
        forgetCachedSettings()
        return true
    }

    /// Each setting from the copy changed last, unless it still has the default there and the older
    /// copy chose something: a new Mac that only picked a program before its first sync doesn't reset
    /// the iPhone's goal, units or profile.
    private func copySettings(from source: SyncedSettings, to target: SyncedSettings) {
        // Never inserted: only read for the defaults.
        let defaults = SyncedSettings()
        func pick<T: Equatable>(_ keyPath: ReferenceWritableKeyPath<SyncedSettings, T>) {
            target[keyPath: keyPath] = DuplicateMerge.pick(source[keyPath: keyPath], over: target[keyPath: keyPath], default: defaults[keyPath: keyPath])
        }
        // The goal and its history belong together.
        if source.goalHistoryData != nil || source.weeklyGoal != defaults.weeklyGoal {
            target.weeklyGoal = source.weeklyGoal
            target.goalHistoryData = source.goalHistoryData ?? target.goalHistoryData
        }
        pick(\.unitRaw)
        pick(\.defaultRestSeconds)
        pick(\.namingPattern)
        // A device without programs yet has no active one: the other device's choice stays.
        target.activeProgramID = source.activeProgramID ?? target.activeProgramID
        pick(\.autoUseSaves)
        pick(\.rescueCountsDouble)
        pick(\.rescueMinutes)
        pick(\.minimumMinutes)
        pick(\.countHealthWorkouts)
        pick(\.saveToHealth)
        pick(\.bodyMassKg)
        pick(\.weekStartsOn)
        pick(\.prefillFromLastTime)
        pick(\.askToUpdateTemplate)
        pick(\.birthYear)
        pick(\.experienceRaw)
        pick(\.goalRaw)
        // Settings without their own field ("Send to Thalia" …): key by key, keys only the kept copy has stay.
        let extras = DuplicateMerge.mergedExtras(source.extras, over: target.extras)
        if extras != target.extras { target.extrasData = extras.encoded() }
        target.updatedAt = max(source.updatedAt, target.updatedAt)
    }

    // MARK: Exercise notes and links

    /// One record per exercise: notes joined when they differ, links combined, a favourite on either
    /// device stays a favourite, everything else from the copy changed last. Copies restored twice
    /// (made at the same moment) wait for the lease holder: each device would keep its own.
    private func mergeUserExerciseCopies(mayMergeTwins: () -> Bool) -> Bool {
        let all = (try? context.fetch(FetchDescriptor<UserExercise>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let groups = DuplicateMerge.groups(all.map(\.key))
        guard !groups.isEmpty else { return false }
        var merged = false
        for group in groups {
            let copies = group.map { all[$0] }
            guard DuplicateMerge.keepIsDecided(copies.map(\.createdAt)) || mayMergeTwins(),
                  let plan = DuplicateMerge.plan(copies.map { DuplicateMerge.Stamp(createdAt: $0.createdAt, updatedAt: $0.updatedAt) }) else { continue }
            let keep = copies[plan.keep]
            let newest = copies.max { $0.updatedAt < $1.updatedAt } ?? keep
            let notes = DuplicateMerge.joinedNotes(copies.map(\.notes))
            let links = DuplicateMerge.unionLinks(copies.map(\.links))
            let favorite = copies.contains(where: \.isFavorite)
            let updated = newest.updatedAt
            if newest !== keep {
                if !newest.name.isEmpty { keep.name = newest.name }
                keep.kindRaw = newest.kindRaw
                keep.modeRaw = newest.modeRaw
                if !newest.musclesRaw.isEmpty { keep.musclesRaw = newest.musclesRaw }
                if !newest.equipment.isEmpty { keep.equipment = newest.equipment }
                if !newest.instructions.isEmpty { keep.instructions = newest.instructions }
                if !newest.imageURL.isEmpty { keep.imageURL = newest.imageURL }
                keep.isCustom = newest.isCustom
                keep.perSide = newest.perSide
            }
            keep.notes = notes
            keep.linksRaw = links.joined(separator: "\n")
            keep.isFavorite = favorite
            keep.updatedAt = updated
            for copy in copies where copy !== keep {
                context.delete(copy)
            }
            merged = true
        }
        return merged
    }

    // MARK: Break weeks

    /// One break per week (two devices may each have marked it); the oldest stays. Copies restored
    /// twice (made at the same moment) wait for the lease holder: each device would keep its own.
    private func mergeExcusedWeekCopies(mayMergeTwins: () -> Bool) -> Bool {
        let all = (try? context.fetch(FetchDescriptor<ExcusedWeek>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let cal = calendar
        let groups = DuplicateMerge.groups(all.map { cal.weekStart(for: $0.weekStart) })
        guard !groups.isEmpty else { return false }
        var merged = false
        for group in groups {
            let copies = group.map { all[$0] }
            guard DuplicateMerge.keepIsDecided(copies.map(\.createdAt)) || mayMergeTwins(),
                  let keep = copies.first else { continue }
            if keep.reason.isEmpty, let reason = copies.first(where: { !$0.reason.isEmpty })?.reason {
                keep.reason = reason
            }
            for copy in copies.dropFirst() {
                context.delete(copy)
            }
            merged = true
        }
        return merged
    }

    // MARK: "Stretch & Yoga"

    /// The routines folder made on two devices: its templates move into the oldest copy (a routine
    /// both added stays once, as edited last, and its workouts point at that one), and the other
    /// copies go. Copies sharing an id were restored twice: no device could tell which is the oldest,
    /// so the lease holder merges those first (`mergeSameIDCopies`).
    private func mergeRoutinePrograms() -> Bool {
        let copies = fetchPrograms().filter { isRoutineProgram($0) }.sorted { $0.createdAt < $1.createdAt }
        guard copies.count > 1, Set(copies.map(\.id)).count == copies.count, let keep = copies.first else { return false }
        var kept = keep.orderedTemplates
        let sessions = fetchSessions()
        for other in copies.dropFirst() {
            for template in other.orderedTemplates {
                if let same = kept.first(where: { $0.name == template.name }) {
                    let outcome = DuplicateMerge.outcome(other: DuplicateMerge.Stamp(createdAt: template.createdAt, updatedAt: template.updatedAt),
                                                         kept: DuplicateMerge.Stamp(createdAt: same.createdAt, updatedAt: same.updatedAt),
                                                         sameContent: Self.sameRoutine(template, same))
                    // Edited on both devices: both stay, the other one as "Morning Flow (2)", so neither edit is lost.
                    if outcome == .keepBoth {
                        template.name = ImportNaming.uniqueName(template.name, taken: kept.map(\.name))
                        template.program = keep
                        kept.append(template)
                        continue
                    }
                    // Edited on that device (and later than here): the kept routine takes that version.
                    if outcome == .takeOther {
                        same.subtitle = template.subtitle
                        same.kindRaw = template.kindRaw
                        same.notes = template.notes
                        same.colorHex = template.colorHex
                        same.tagsRaw = template.tagsRaw
                        same.priorityRaw = template.priorityRaw
                        same.scheduleRaw = template.scheduleRaw
                        // The bytes as they are – not re-encoded.
                        same.restoreContentData(template.contentData)
                        same.updatedAt = template.updatedAt
                    }
                    for session in sessions where session.templateID == template.id {
                        session.templateID = same.id
                    }
                    context.delete(template)
                } else {
                    template.program = keep
                    kept.append(template)
                }
            }
            for session in other.allSessions {
                session.program = keep
            }
            if settings.activeProgramID == other.id {
                settings.activeProgramID = keep.id
            }
            // The moves are saved first, so deleting the empty copy can't take its old templates
            // (cascade) or workouts (nullify) with it.
            try? context.save()
            context.delete(other)
        }
        keep.touch()
        return true
    }

    /// The same routine on both devices: everything the merge would copy is equal.
    private static func sameRoutine(_ lhs: WorkoutTemplate, _ rhs: WorkoutTemplate) -> Bool {
        lhs.contentData == rhs.contentData && lhs.subtitle == rhs.subtitle && lhs.kindRaw == rhs.kindRaw
            && lhs.notes == rhs.notes && lhs.colorHex == rhs.colorHex && lhs.tagsRaw == rhs.tagsRaw
            && lhs.priorityRaw == rhs.priorityRaw && lhs.scheduleRaw == rhs.scheduleRaw
    }

    // MARK: Records sharing an id

    /// Programs, templates, workouts and energy check-ins that exist twice with one id: a backup
    /// restored on two devices before they synced, or on one that was behind iCloud. Only one device
    /// merges them – the lease holder (`DuplicateMerge.leaseStep`); a device that may not would only
    /// risk deleting the copy the holder keeps. The copy changed last stays, and a program copy's
    /// templates and workouts move to the program copy that stays. Copies changed within the last hour
    /// wait (another device may be using one – a workout started there, a template edited – and its
    /// change may not be here yet), and so does a workout running anywhere. Of a workout, a performed
    /// copy stays before a planned one; two performed copies stay only when they are two workouts
    /// (`DuplicateMerge.sessionFates`) – the other one gets an id of its own.
    private func mergeSameIDCopies(mayMergeTwins: () -> Bool) -> Bool {
        // Only ids first: this runs after every iCloud import.
        var programIDs = FetchDescriptor<Program>()
        programIDs.propertiesToFetch = [\.id]
        var templateIDs = FetchDescriptor<WorkoutTemplate>()
        templateIDs.propertiesToFetch = [\.id]
        var sessionIDs = FetchDescriptor<WorkoutSession>()
        sessionIDs.propertiesToFetch = [\.id]
        var checkInIDs = FetchDescriptor<EnergyCheckIn>()
        checkInIDs.propertiesToFetch = [\.id]
        let programs = (try? context.fetch(programIDs)) ?? []
        let templates = (try? context.fetch(templateIDs)) ?? []
        let sessions = (try? context.fetch(sessionIDs)) ?? []
        let checkIns = (try? context.fetch(checkInIDs)) ?? []
        let programGroups = DuplicateMerge.groups(programs.map(\.id))
        let templateGroups = DuplicateMerge.groups(templates.map(\.id))
        let sessionGroups = DuplicateMerge.groups(sessions.map(\.id))
        let checkInGroups = DuplicateMerge.groups(checkIns.map(\.id))
        guard !programGroups.isEmpty || !templateGroups.isEmpty || !sessionGroups.isEmpty || !checkInGroups.isEmpty,
              mayMergeTwins() else { return false }

        func stamp(_ created: Date, _ updated: Date) -> DuplicateMerge.Stamp {
            DuplicateMerge.Stamp(createdAt: created, updatedAt: updated)
        }
        let now = Date()
        func settled(_ stamps: [DuplicateMerge.Stamp]) -> Bool {
            stamps.allSatisfy { now.timeIntervalSince($0.updatedAt) >= DuplicateMerge.leaseSettle }
        }
        var changed = 0
        var removedPrograms: [Program] = []
        for group in programGroups {
            let copies = group.map { programs[$0] }
            let stamps = copies.map { stamp($0.createdAt, $0.updatedAt) }
            guard settled(stamps), let index = DuplicateMerge.keeper(stamps) else { continue }
            let keep = copies[index]
            for other in copies where other !== keep {
                for template in other.templates ?? [] { template.program = keep }
                for session in other.sessions ?? [] { session.program = keep }
                removedPrograms.append(other)
            }
            changed += 1
        }
        // The moves are saved first, so deleting a program copy can't take its templates (cascade) or
        // workouts (nullify) with it.
        if !removedPrograms.isEmpty { try? context.save() }
        removedPrograms.forEach { context.delete($0) }

        for group in templateGroups {
            let copies = group.map { templates[$0] }
            let stamps = copies.map { stamp($0.createdAt, $0.updatedAt) }
            guard settled(stamps), let index = DuplicateMerge.keeper(stamps) else { continue }
            for (offset, copy) in copies.enumerated() where offset != index { context.delete(copy) }
            changed += 1
        }
        for group in sessionGroups {
            let copies = group.map { sessions[$0] }
            let stamps = copies.map { stamp($0.createdAt, $0.updatedAt) }
            guard settled(stamps), !copies.contains(where: { $0.status == .active }),
                  let fates = DuplicateMerge.sessionFates(copies.map {
                      DuplicateMerge.SessionCopy(stamp: stamp($0.createdAt, $0.updatedAt), isPerformed: $0.status.isPerformed,
                                                 startedAt: $0.startedAt, activeSeconds: $0.accumulatedSeconds)
                  }) else { continue }
            for (copy, fate) in zip(copies, fates) {
                switch fate {
                case .keep: break
                // Done twice from one restored copy (at another time, for another length): two workouts.
                case .ownID: copy.id = UUID()
                case .delete: context.delete(copy)
                }
            }
            changed += 1
        }
        for group in checkInGroups {
            let copies = group.map { checkIns[$0] }
            guard let index = DuplicateMerge.keeper(copies.map { stamp($0.date, $0.date) }) else { continue }
            for (offset, copy) in copies.enumerated() where offset != index { context.delete(copy) }
            changed += 1
        }

        guard changed > 0 else { return false }
        AppLog.info("Merged \(changed) record(s) restored twice", category: "sync")
        return true
    }

    /// This device's step for copies restored twice (`DuplicateMerge.leaseStep`); claims the lease in
    /// the synced settings when nobody holds it (the claim settles for an hour before it merges).
    private func idMergeLeaseStep() -> DuplicateMerge.LeaseStep {
        let now = Date()
        let lastImportSeconds = UserDefaults.standard.double(forKey: Prefs.lastCloudImport)
        let lastImport = lastImportSeconds > 0 ? Date(timeIntervalSinceReferenceDate: lastImportSeconds) : nil
        var extras = settings.extras
        let step = DuplicateMerge.leaseStep(extras.idMergeLease, me: ThisDevice.installID, now: now, lastImport: lastImport)
        if step == .claim {
            extras.idMergeLease = DuplicateMerge.MergeLease(holder: ThisDevice.installID, since: now, renewed: now)
            writeLease(extras)
            AppLog.info("Records restored twice found: this device merges them in an hour", category: "sync")
        }
        return step
    }

    /// The holder merged: the lease stays its own (`DuplicateMerge.leaseLifetime` from now) – written at
    /// most once a day.
    private func renewIDMergeLease() {
        var extras = settings.extras
        guard var lease = extras.idMergeLease, Date().timeIntervalSince(lease.renewed) > 24 * 60 * 60 else { return }
        lease.renewed = Date()
        extras.idMergeLease = lease
        writeLease(extras)
    }

    /// The lease isn't a setting someone chose: written without stamping the settings as changed, so
    /// it never makes this copy the one a settings merge takes its values from, nor refreshes what
    /// depends on settings.
    private func writeLease(_ extras: SettingsExtras) {
        settings.extrasData = extras.encoded()
    }
}

extension UserExercise {
    /// The record to show for an exercise while two devices' copies aren't merged yet: the one with
    /// notes or links, then the one changed last.
    static func preferred(_ entries: [UserExercise], key: String) -> UserExercise? {
        entries.filter { $0.key == key }.max { lhs, rhs in
            let lhsHasContent = !lhs.notes.isEmpty || !lhs.linksRaw.isEmpty
            let rhsHasContent = !rhs.notes.isEmpty || !rhs.linksRaw.isEmpty
            if lhsHasContent != rhsHasContent { return rhsHasContent }
            return lhs.updatedAt < rhs.updatedAt
        }
    }
}
