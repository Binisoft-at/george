#if !os(watchOS)
import Foundation
import UserNotifications
import BinisoftKit
import GeorgeCore

/// Local notifications about a circle (category `george.partner`, one thread per circle): posted
/// after a sync brought news – best effort, CloudKit's silent push wakes the sync engine. Nothing is
/// sent to a server; the text is made on this device.
enum PartnerNotifications {
    /// Asks once (after making or joining a circle); true when George may notify.
    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional:
            return true
        case .notDetermined:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound, .badge])
            } catch {
                AppLog.warning("Partners: notifications – \(error.localizedDescription)", category: "partners")
                return false
            }
        default:
            return false
        }
    }

    /// Posts one notice now. `id` keeps a notice from showing twice (the same cheer, the same recap).
    static func post(_ notice: PartnerNotice, id: String) {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.threadIdentifier = notice.threadID
        content.categoryIdentifier = PartnerNotice.category
        content.sound = .default
        let request = UNNotificationRequest(identifier: "george.partner." + id, content: content, trigger: nil)
        Task {
            do {
                try await UNUserNotificationCenter.current().add(request)
            } catch {
                AppLog.warning("Partners: a notification couldn't be shown (\(error.localizedDescription))", category: "partners")
            }
        }
    }
}

extension PartnerStore {
    /// News since the last snapshot, as notifications: a partner's finished workout and records,
    /// cheers and workouts sent to this user, a new or finished challenge, being overtaken, and the
    /// Monday recap (once a week, after 9:00). A circle seen for the first time stays quiet (the first
    /// sync after joining brings weeks of records); muted members never notify.
    func tellNews(old: [String: PartnerCircleContent], new: [PartnerCircle], hasFetched: Bool) {
        guard !isDemo, let me else { return }
        let defaults = UserDefaults.standard
        let now = Date()
        var told = defaults.stringArray(forKey: Keys.told) ?? []
        var toldSet = Set(told)
        var standings = loadStandings()
        var notices: [(id: String, notice: PartnerNotice)] = []
        func mark(_ id: String) -> Bool {
            guard !toldSet.contains(id) else { return false }
            toldSet.insert(id)
            told.append(id)
            return true
        }

        for circle in new {
            guard let info = circle.content.circle else { continue }
            let before = old[circle.ref.key]
            // Nothing known before (first launch with it, just joined): learn it quietly.
            let quiet = !hasFetched || before == nil || (before?.members.count ?? 0) <= 1 && (before?.days.isEmpty ?? true)
            let name = { (user: String) in circle.content.name(of: user, me: me) }
            let isMuted = { (user: String) in self.muted.contains(Self.muteKey(circle.ref, user)) }
            let calendar = circle.calendar
            let today = PartnerRecords.dayKey(for: now, calendar: calendar)
            let thread = circle.ref.zoneName

            if !quiet, let before {
                let oldDays = Dictionary(before.days.map { ($0.recordName, $0) }, uniquingKeysWith: { first, _ in first })
                for day in circle.content.days where day.user != me && !isMuted(day.user) {
                    let previousDay = oldDays[day.recordName]
                    if let previousDay, PartnerRecords.sameContent(previousDay, day) { continue }
                    for event in PartnerEvent.events(old: previousDay, new: day, today: today) {
                        notices.append((UUID().uuidString, PartnerCopy.notice(for: event, circle: info, name: name)))
                    }
                }
            }
            for cheer in circle.content.cheers where cheer.to == me && !isMuted(cheer.from) {
                guard mark("cheer|" + cheer.recordName), !quiet, let notice = PartnerCopy.notice(for: cheer, circle: info, name: name) else { continue }
                notices.append(("cheer." + cheer.id.uuidString, notice))
            }
            for workout in circle.content.workouts(for: me) where !isMuted(workout.from) {
                guard mark("workout|" + workout.recordName), !quiet,
                      let notice = PartnerCopy.notice(for: workout, me: me, circle: info, name: name) else { continue }
                notices.append(("workout." + workout.id.uuidString, notice))
            }
            for challenge in circle.content.challenges {
                let state = PartnerChallenge.evaluate(challenge, in: circle.content, today: today)
                let key = challenge.id.uuidString
                if challenge.createdBy != me, !state.phase.isOver, mark("started|" + key), !quiet, !isMuted(challenge.createdBy) {
                    notices.append(("started." + key, PartnerNotice(title: circle.name,
                                                                    body: PartnerCopy.challengeStarted(by: name(challenge.createdBy), title: challenge.title),
                                                                    threadID: thread)))
                }
                if state.phase.isOver {
                    standings[key] = nil
                    if mark("finished|" + key), !quiet, state.standing(of: me) != nil || state.team != nil {
                        notices.append(("finished." + key, PartnerNotice(title: circle.name,
                                                                         body: PartnerCopy.challengeFinished(state, me: me, name: name, unit: store.unit),
                                                                         threadID: thread)))
                    }
                } else if state.phase.counts, state.team == nil, state.standing(of: me) != nil {
                    // Compared with the standings this device saw last – never with none.
                    if let earlier = standings[key], !quiet {
                        let passed = PartnerChallenge.overtakers(previous: earlier, current: state.standings, me: me).filter { !isMuted($0) }
                        if !passed.isEmpty {
                            notices.append((UUID().uuidString, PartnerNotice(title: circle.name,
                                                                             body: PartnerCopy.overtaken(in: challenge.title, by: passed.map(name)),
                                                                             threadID: thread)))
                        }
                    }
                    standings[key] = state.standings
                }
            }
            // The Monday recap: once a week, from 9:00 on the circle's first weekday.
            let weekStart = calendar.weekStart(for: now)
            let delivery = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: weekStart) ?? weekStart
            if now >= delivery, !quiet, mark("recap|" + circle.ref.key + "|" + PartnerRecords.dayKey(for: weekStart, calendar: calendar)),
               let recap = PartnerRecap.lastWeek(days: circle.content.days, members: circle.content.members, me: me, now: now, calendar: calendar) {
                let body = recap.body(name: name)
                if !body.isEmpty {
                    notices.append(("recap." + circle.ref.zoneName, PartnerNotice(title: PartnerRecap.title(circleName: circle.name),
                                                                                  body: body, threadID: thread)))
                }
            }
        }

        // Standings of challenges that are gone are forgotten.
        let live = Set(new.flatMap { $0.content.challenges.map(\.id.uuidString) })
        standings = standings.filter { live.contains($0.key) }
        saveStandings(standings)
        defaults.set(Array(told.suffix(1500)), forKey: Keys.told)
        for item in notices.prefix(8) { PartnerNotifications.post(item.notice, id: item.id) }
    }

    private func loadStandings() -> [String: [PartnerChallenge.Standing]] {
        guard let data = UserDefaults.standard.data(forKey: Keys.standings),
              let decoded = try? JSONDecoder().decode([String: [PartnerChallenge.Standing]].self, from: data) else { return [:] }
        return decoded
    }

    private func saveStandings(_ standings: [String: [PartnerChallenge.Standing]]) {
        if let data = try? JSONEncoder().encode(standings) { UserDefaults.standard.set(data, forKey: Keys.standings) }
    }
}
#endif
