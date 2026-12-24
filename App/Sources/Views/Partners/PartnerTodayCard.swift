import SwiftUI
import BinisoftKit
import GeorgeCore

/// Today's partner card: who in your circles trained today, a running challenge and a cheer that
/// came in. Hidden without circles. `onOpen` opens Partners (or the one circle).
struct PartnerTodayCard: View {
    @Environment(PartnerStore.self) private var partners
    var onOpen: (UUID?) -> Void

    var body: some View {
        if let circle = partners.circles.first(where: { $0.content.members.count > 1 }) ?? partners.circles.first {
            let me = partners.me ?? ""
            let calendar = circle.calendar
            let today = PartnerRecords.dayKey(for: Date(), calendar: calendar)
            let trainedToday = circle.content.days
                .filter { $0.day == today && $0.workoutDay == true && $0.user != me && !partners.isMuted($0.user, in: circle.id) }
                .map(\.user)
            let challenge = circle.content.challenges.first { PartnerChallenge.phase(of: $0, today: today).counts }
            let state = challenge.map { PartnerChallenge.evaluate($0, in: circle.content, today: today) }
            Button {
                onOpen(partners.circles.count == 1 ? circle.id : nil)
            } label: {
                VStack(alignment: .leading, spacing: Space.s) {
                    CardHeader(title: circle.name, eyebrow: "Partners", chevron: true)
                    HStack(spacing: Space.s) {
                        HStack(spacing: -Space.s) {
                            ForEach(circle.memberIDs(me: me).prefix(4), id: \.self) { user in
                                PartnerAvatarView(avatar: circle.content.members[user]?.avatar ?? .default, size: 32)
                                    // Outside the avatar, so the colour ring of a George avatar stays visible.
                                    .overlay(Circle().strokeBorder(Ground.card, lineWidth: 2).padding(-2))
                            }
                        }
                        Text(todayText(trainedToday, circle: circle, me: me))
                            .font(.subheadline)
                            .foregroundStyle(Ink.primary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let challenge, let state {
                        Label(challengeText(challenge, state: state, circle: circle, me: me), systemImage: "flag.checkered")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Ink.secondary)
                            .lineLimit(2)
                    }
                }
                .padding(Space.m)
                .surface(Radius.card)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
        }
    }

    private func todayText(_ users: [String], circle: PartnerCircle, me: String) -> String {
        if users.isEmpty {
            return circle.content.members.count <= 1 ? "Invite a friend to train together." : "Nobody trained yet today."
        }
        let names = users.map { circle.content.name(of: $0, me: me) }
        return PartnerCopy.list(names) + " trained today."
    }

    private func challengeText(_ challenge: PartnerRecords.Challenge, state: PartnerChallenge.State,
                               circle: PartnerCircle, me: String) -> String {
        if let team = state.team {
            return challenge.title + ": \(team.hitCount) of \(team.sharingCount) on their goal"
        }
        guard let mine = state.standing(of: me), let rank = mine.rank else {
            return challenge.title + " is running – join in the circle."
        }
        if rank == 1 { return challenge.title + (mine.isTied ? ": you share the lead" : ": you lead") }
        let leaders = state.leaders.map { circle.content.name(of: $0.user, me: me) }
        return challenge.title + ": " + PartnerCopy.list(leaders) + (leaders.count == 1 ? " leads" : " lead") + ", you're \(Self.ordinal(rank))"
    }

    private static func ordinal(_ number: Int) -> String {
        let suffix: String
        switch number % 100 {
        case 11, 12, 13: suffix = "th"
        default:
            switch number % 10 {
            case 1: suffix = "st"
            case 2: suffix = "nd"
            case 3: suffix = "rd"
            default: suffix = "th"
            }
        }
        return "\(number)\(suffix)"
    }
}
