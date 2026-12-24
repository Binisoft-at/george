import Foundation

// Competitions inside a circle: 7 days or 4 weeks, on workout days, minutes, hard sets, workouts or
// volume, or as a team "everyone hits their goal". Scores come from the members' `GDay`s,
// each on their own calendar days, so nobody can claim more than their own training. Ties are allowed.

public enum PartnerChallenge {
    public enum Metric: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
        case workoutDays, minutes, sets, sessions, volume, teamGoal

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .workoutDays: return "Most workout days"
            case .minutes: return "Most minutes"
            case .sets: return "Most hard sets"
            case .sessions: return "Most workouts"
            case .volume: return "Most volume"
            case .teamGoal: return "Everyone hits their goal"
            }
        }

        /// One number for the whole circle together instead of a ranking.
        public var isTeam: Bool { self == .teamGoal }

        /// Only members who share their volume take part (it is on by default; it favours bigger
        /// bodies, so the challenge editor says so).
        public var isOptIn: Bool { self == .volume }

        /// "4 workout days", "1 workout", "45 min", "12 hard sets", "8.4k kg".
        public func valueText(_ value: Double, unit: WeightUnit = .kg) -> String {
            let count = Int(value.rounded())
            func plural(_ word: String) -> String { count == 1 ? "1 \(word)" : "\(count) \(word)s" }
            switch self {
            case .workoutDays: return plural("workout day")
            case .minutes: return "\(count) min"
            case .sets: return plural("hard set")
            case .sessions: return plural("workout")
            case .volume: return Format.volume(value, unit: unit)
            case .teamGoal: return plural("day")
            }
        }
    }

    public enum Window: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
        case week = "7d"
        case fourWeeks = "4w"

        public var id: String { rawValue }
        public var days: Int { self == .week ? 7 : 28 }
        public var title: String { self == .week ? "7 days" : "4 weeks" }
    }

    /// "Most workout days · 7 days" – stored with the challenge.
    public static func title(metric: Metric, window: Window) -> String {
        metric.title + " · " + window.title
    }

    /// One participant's place. Codable, so the app can keep the last standings it saw (device-only)
    /// and tell who overtook the person after a relaunch (`overtakers`).
    public struct Standing: Codable, Hashable, Sendable, Identifiable {
        public var user: String
        /// The metric's total over the window (whole kg for volume).
        public var value: Double
        /// 1-based, shared by ties (1, 1, 3); nil for someone who doesn't share the metric.
        public var rank: Int?
        public var isTied: Bool
        public var shares: Bool

        public var id: String { user }

        public init(user: String, value: Double, rank: Int?, isTied: Bool = false, shares: Bool = true) {
            self.user = user
            self.value = value
            self.rank = rank
            self.isTied = isTied
            self.shares = shares
        }
    }

    /// Where a challenge is, as seen on the viewer's calendar day.
    public enum Phase: Hashable, Sendable {
        case upcoming(daysToStart: Int)
        /// `day` 1…`of`.
        case running(day: Int, of: Int)
        /// The viewer's last day is over; partners in other time zones and late syncs may still add
        /// to it. Results are final the day after.
        case wrappingUp
        case finished

        public var isOver: Bool { self == .finished }
        public var counts: Bool {
            switch self {
            case .running, .wrappingUp: return true
            case .upcoming, .finished: return false
            }
        }
    }

    /// The team challenge: each member's weekly goal for every 7 days of the window.
    public struct TeamMember: Hashable, Sendable, Identifiable {
        public var id: String { user }
        public var user: String
        /// Workout days that count: per 7 days at most that week's goal.
        public var achieved: Int
        public var target: Int
        public var shares: Bool
        public var hit: Bool { shares && achieved >= target }
    }

    public struct Team: Hashable, Sendable {
        public var members: [TeamMember]
        public var hitCount: Int { members.filter(\.hit).count }
        public var sharingCount: Int { members.filter(\.shares).count }
        public var everyoneHit: Bool { sharingCount > 0 && hitCount == sharingCount }
        /// 0…1 over every sharing member's target.
        public var progress: Double {
            let shared = members.filter(\.shares)
            let target = shared.reduce(0) { $0 + $1.target }
            guard target > 0 else { return shared.isEmpty ? 0 : 1 }
            return min(1, Double(shared.reduce(0) { $0 + min($1.achieved, $1.target) }) / Double(target))
        }
    }

    public struct State: Hashable, Sendable {
        public var challenge: PartnerRecords.Challenge
        public var phase: Phase
        /// Best first; members who don't share the metric last, without a rank. Empty for the team challenge.
        public var standings: [Standing]
        public var team: Team?
        /// Once finished: everyone ranked first with more than 0 – or, for the team challenge, the
        /// whole team when everyone hit their goal.
        public var winners: [String]

        public var leaders: [Standing] { standings.filter { $0.rank == 1 } }
        public func standing(of user: String) -> Standing? { standings.first { $0.user == user } }
    }

    // MARK: - Evaluating

    /// The phase on the viewer's day `today` ("2026-12-24").
    public static func phase(of challenge: PartnerRecords.Challenge, today: String) -> Phase {
        guard let toStart = PartnerRecords.days(from: today, to: challenge.startDay),
              let pastEnd = PartnerRecords.days(from: challenge.endDay, to: today),
              let length = PartnerRecords.days(from: challenge.startDay, to: challenge.endDay) else { return .finished }
        if toStart > 0 { return .upcoming(daysToStart: toStart) }
        if pastEnd <= 0 { return .running(day: -toStart + 1, of: length + 1) }
        return pastEnd == 1 ? .wrappingUp : .finished
    }

    /// The standings of `participants` (those who are in, `PartnerCircleContent.participants(in:)`) from
    /// their day records inside the window. `members` say who shares the metric.
    public static func evaluate(_ challenge: PartnerRecords.Challenge, participants: [String], days: [PartnerRecords.Day],
                                members: [String: PartnerRecords.Member], today: String) -> State {
        let phase = phase(of: challenge, today: today)
        // A metric a newer app added: nothing this version can score (never workout days instead).
        guard let metric = challenge.metric else {
            return State(challenge: challenge, phase: phase, standings: [], team: nil, winners: [])
        }
        let users = Array(Set(participants)).sorted()
        let window = days.filter { $0.day >= challenge.startDay && $0.day <= challenge.endDay }
        var byUser: [String: [PartnerRecords.Day]] = [:]
        // One record per member and day (a copy synced twice counts once: the later one).
        var seen: [String: PartnerRecords.Day] = [:]
        for day in window where users.contains(day.user) {
            let key = day.user + "|" + day.day
            seen[key] = seen[key].map { PartnerRecords.merge(local: $0, remote: day) } ?? day
        }
        for day in seen.values { byUser[day.user, default: []].append(day) }

        if metric.isTeam {
            let team = Team(members: users.map { teamMember($0, days: byUser[$0] ?? [], member: members[$0], challenge: challenge) })
            let winners = phase.isOver && team.everyoneHit ? team.members.filter(\.shares).map(\.user) : []
            return State(challenge: challenge, phase: phase, standings: [], team: team, winners: winners)
        }

        var shared: [(user: String, value: Double)] = []
        var notShared: [String] = []
        for user in users {
            let list = byUser[user] ?? []
            let shares = members[user].map { $0.sharing.shares(metric) } ?? list.contains { value(of: metric, in: $0) != nil }
            guard shares else {
                notShared.append(user)
                continue
            }
            let total = list.reduce(0.0) { $0 + (value(of: metric, in: $1) ?? 0) }
            shared.append((user, (total * 10).rounded() / 10))
        }
        shared.sort { ($0.value, $1.user) > ($1.value, $0.user) }
        var standings: [Standing] = []
        for (index, entry) in shared.enumerated() {
            let rank = index > 0 && shared[index - 1].value == entry.value ? standings[index - 1].rank ?? index + 1 : index + 1
            standings.append(Standing(user: entry.user, value: entry.value, rank: rank, isTied: false, shares: true))
        }
        for index in standings.indices {
            standings[index].isTied = standings.filter { $0.rank == standings[index].rank }.count > 1
        }
        standings += notShared.map { Standing(user: $0, value: 0, rank: nil, isTied: false, shares: false) }
        let winners = phase.isOver ? standings.filter { $0.rank == 1 && $0.value > 0 }.map(\.user) : []
        return State(challenge: challenge, phase: phase, standings: standings, team: nil, winners: winners)
    }

    /// `evaluate` with a circle's accepted records.
    public static func evaluate(_ challenge: PartnerRecords.Challenge, in content: PartnerCircleContent, today: String) -> State {
        evaluate(challenge, participants: content.participants(in: challenge.id), days: content.days,
                 members: content.members, today: today)
    }

    /// The members who passed `me` since `previous`: behind or level before, ahead now. Nothing while
    /// `me` has nothing yet or doesn't share the metric.
    public static func overtakers(previous: [Standing], current: [Standing], me: String) -> [String] {
        guard let mineNow = current.first(where: { $0.user == me }), mineNow.shares, mineNow.value > 0 else { return [] }
        let mineBefore = previous.first { $0.user == me && $0.shares }?.value ?? 0
        return current.filter { other in
            guard other.user != me, other.shares, other.value > mineNow.value else { return false }
            let before = previous.first { $0.user == other.user && $0.shares }?.value ?? 0
            return before <= mineBefore
        }.map(\.user).sorted()
    }

    /// A day's number for `metric`; nil when the record doesn't carry it (not shared).
    static func value(of metric: Metric, in day: PartnerRecords.Day) -> Double? {
        switch metric {
        case .workoutDays, .teamGoal: return day.workoutDay.map { $0 ? 1 : 0 }
        case .minutes: return day.minutes.map(Double.init)
        case .sets: return day.hardSets.map(Double.init)
        case .sessions: return day.sessions.map(Double.init)
        case .volume: return day.volumeKg
        }
    }

    /// Per 7 days of the window: workout days up to that week's goal (the latest goal in the member's
    /// day records of those 7 days, else their member record's).
    static func teamMember(_ user: String, days: [PartnerRecords.Day], member: PartnerRecords.Member?,
                           challenge: PartnerRecords.Challenge) -> TeamMember {
        let shares = member.map { $0.sharing.shares(.teamGoal) } ?? days.contains { $0.workoutDay != nil && $0.goal != nil }
        guard shares, let length = PartnerRecords.days(from: challenge.startDay, to: challenge.endDay) else {
            return TeamMember(user: user, achieved: 0, target: 0, shares: false)
        }
        var achieved = 0
        var target = 0
        var sliceStart = 0
        var sharesAnyGoal = false
        while sliceStart <= length {
            guard let first = BinisoftExchange.day(challenge.startDay, adding: sliceStart),
                  let last = BinisoftExchange.day(challenge.startDay, adding: min(length, sliceStart + 6)) else { break }
            let slice = days.filter { $0.day >= first && $0.day <= last }.sorted { $0.day < $1.day }
            let goal = slice.last(where: { $0.goal != nil })?.goal?.goal ?? member?.weeklyGoal
            if let goal {
                sharesAnyGoal = true
                let trained = slice.filter { $0.workoutDay == true }.count
                achieved += min(trained, max(0, goal))
                target += max(0, goal)
            }
            sliceStart += 7
        }
        return TeamMember(user: user, achieved: achieved, target: target, shares: sharesAnyGoal)
    }
}
