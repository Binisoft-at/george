import Foundation

// A challenge in plain English for the circle card and its detail. `name` gives a member's display
// name and "You" for the viewer (`PartnerCircleContent.name(of:me:)`).

public extension PartnerChallenge.State {
    /// "Day 3 of 7", "Starts tomorrow", "Starts in 3 days", "Final results tomorrow", "Finished".
    var dayText: String {
        switch phase {
        case .upcoming(let days): return days == 1 ? "Starts tomorrow" : "Starts in \(days) days"
        case .running(let day, let total): return day == total ? "Last day" : "Day \(day) of \(total)"
        case .wrappingUp: return "Final results tomorrow"
        case .finished: return "Finished"
        }
    }

    /// Who leads or won, and where the viewer is: "You lead with 4 workout days", "Alex leads with
    /// 5 workout days – you have 3", "You won with 5 workout days", "2 of 3 have hit their goal".
    func progressText(me: String, name: (String) -> String, unit: WeightUnit = .kg) -> String {
        guard let metric = challenge.metric else { return "Update George to see the standings" }
        if let team { return teamText(team, me: me) }
        let ranked = standings.filter(\.shares)
        guard !ranked.isEmpty else {
            return standings.isEmpty ? "Nobody is in yet" : "Nobody taking part shares \(PartnerChallenge.shareWord(metric))"
        }
        if case .upcoming = phase {
            return ranked.count == 1 ? "1 is in" : "\(ranked.count) are in"
        }
        let top = ranked.filter { $0.rank == 1 }
        let best = top.first?.value ?? 0
        let amount = metric.valueText(best, unit: unit)
        let mine = standing(of: me)
        let iLead = top.contains { $0.user == me }
        let others = top.filter { $0.user != me }.map { name($0.user) }

        if phase.isOver {
            guard best > 0 else { return "Nobody scored this time" }
            if iLead && top.count == 1 { return ranked.count == 1 ? "You finished with \(amount)" : "You won with \(amount)" }
            if iLead { return "You tied for first with \(amount)" }
            let who = PartnerCopy.list(others)
            let verb = top.count == 1 ? "won" : "tied for first"
            return "\(who) \(verb) with \(amount)" + yours(mine, metric: metric, unit: unit, past: true)
        }

        guard best > 0 else { return "Nobody has scored yet" }
        if iLead && top.count == 1 {
            let next = ranked.first { $0.rank != 1 }
            guard let next else { return "You lead with \(amount)" }
            return "You lead with \(amount) – \(PartnerChallenge.gapText(best - next.value, metric: metric, unit: unit)) ahead"
        }
        if iLead { return "You're tied for first with \(amount)" }
        let who = PartnerCopy.list(others)
        let verb = top.count == 1 ? "leads" : "lead"
        return "\(who) \(verb) with \(amount)" + yours(mine, metric: metric, unit: unit, past: false)
    }

    private func yours(_ mine: PartnerChallenge.Standing?, metric: PartnerChallenge.Metric, unit: WeightUnit, past: Bool) -> String {
        guard let mine else { return "" }
        guard mine.shares else { return " – you don't share \(PartnerChallenge.shareWord(metric))" }
        // Nothing yet is no news, and never a reproach.
        guard mine.value > 0 else { return "" }
        return " – you " + (past ? "had " : "have ") + metric.valueText(mine.value, unit: unit)
    }

    private func teamText(_ team: PartnerChallenge.Team, me: String) -> String {
        let total = team.sharingCount
        guard total > 0 else { return team.members.isEmpty ? "Nobody is in yet" : "Nobody taking part shares their weekly goal" }
        if case .upcoming = phase { return total == 1 ? "1 is in" : "\(total) are in" }
        let hit = team.hitCount
        if phase.isOver {
            if team.everyoneHit {
                guard total > 1 else { return team.members.first { $0.hit }?.user == me ? "You hit your goal" : "Goal hit" }
                return "Everyone hit their goal – well done, team"
            }
            return "\(hit) of \(total) hit their goal"
        }
        if team.everyoneHit { return total == 1 ? "Goal hit" : "Everyone has hit their goal" }
        return "\(hit) of \(total) have hit their goal so far"
    }
}

extension PartnerChallenge {
    /// What a member would have to share: "workout days", "minutes", "hard sets", "workouts", "volume".
    static func shareWord(_ metric: Metric) -> String {
        switch metric {
        case .workoutDays: return "workout days"
        case .minutes: return "minutes"
        case .sets: return "hard sets"
        case .sessions: return "workouts"
        case .volume: return "volume"
        case .teamGoal: return "their weekly goal"
        }
    }

    /// "1 day", "15 min", "2 sets" – the lead.
    static func gapText(_ gap: Double, metric: Metric, unit: WeightUnit) -> String {
        let count = Int(gap.rounded())
        switch metric {
        case .workoutDays, .teamGoal: return count == 1 ? "1 day" : "\(count) days"
        case .minutes: return "\(count) min"
        case .sets: return count == 1 ? "1 set" : "\(count) sets"
        case .sessions: return count == 1 ? "1 workout" : "\(count) workouts"
        case .volume: return Format.volume(gap, unit: unit)
        }
    }
}
