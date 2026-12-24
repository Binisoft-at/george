import SwiftUI
import BinisoftKit
import GeorgeCore

// The cards of a circle: this week, challenges, workouts sent to you, the workout feed and cheers.

/// This week per member: workout days against their goal and minutes – what they share.
struct CircleWeekCard: View {
    let circle: PartnerCircle
    let me: String
    var onCheer: (String) -> Void

    var body: some View {
        let calendar = circle.calendar
        let weekKey = PartnerRecords.dayKey(for: calendar.weekStart(for: Date()), calendar: calendar)
        let recap = PartnerRecap.week(starting: weekKey, days: circle.content.days, members: circle.content.members, me: me)
        VStack(alignment: .leading, spacing: Space.s) {
            CardHeader(title: "This week")
            ForEach(circle.memberIDs(me: me), id: \.self) { user in
                let line = recap?.lines.first { $0.user == user }
                HStack(spacing: Space.s) {
                    PartnerNameLabel(content: circle.content, user: user, me: me, size: 36)
                    Spacer(minLength: Space.xs)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(primaryText(line))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(line?.goalMet == true ? Tone.goodText : Ink.primary)
                        if let minutes = line?.minutes, minutes > 0 {
                            Text("\(minutes) min")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(Ink.secondary)
                        }
                    }
                    if user != me {
                        Button {
                            onCheer(user)
                        } label: {
                            Label("Cheer \(circle.content.name(of: user, me: me))", systemImage: "hand.raised.fill")
                        }
                        .buttonStyle(.georgeIcon(size: 36))
                    } else {
                        // Your own row keeps the cheer button's slot, so every value ends at the same x.
                        Color.clear
                            .frame(width: 36, height: 36)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(Space.m)
        .surface(Radius.card)
    }

    private func primaryText(_ line: PartnerRecap.Line?) -> String {
        guard let line else { return "No workouts yet" }
        if let days = line.days {
            if let goal = line.goal, goal > 0 { return line.goalMet ? "\(days) of \(goal) · goal met" : "\(days) of \(goal) days" }
            return days == 1 ? "1 day" : "\(days) days"
        }
        if let workouts = line.workouts { return workouts == 1 ? "1 workout" : "\(workouts) workouts" }
        return "Keeps it private"
    }
}

/// One challenge: what it is, where it stands, who leads – and "I'm in" for those not in yet.
struct ChallengeCard: View {
    let circle: PartnerCircle
    let challenge: PartnerRecords.Challenge
    let me: String
    let unit: WeightUnit
    var onTakePart: (Bool) -> Void

    var body: some View {
        let today = PartnerRecords.dayKey(for: Date(), calendar: circle.calendar)
        let state = PartnerChallenge.evaluate(challenge, in: circle.content, today: today)
        let isIn = circle.content.participants(in: challenge.id).contains(me)
        VStack(alignment: .leading, spacing: Space.s) {
            CardHeader(title: challenge.title, eyebrow: phaseText(state.phase)) {
                Image(systemName: challenge.metric?.isTeam == true ? "person.3.fill" : "flag.checkered")
                    .foregroundStyle(Tone.accent)
                    .accessibilityHidden(true)
            }
            if let team = state.team {
                ProgressView(value: team.progress)
                    .tint(Tone.work)
                Text(team.sharingCount == 0 ? "Nobody shares workout days yet."
                     : "\(team.hitCount) of \(team.sharingCount) on their goal")
                    .font(.subheadline)
                    .foregroundStyle(team.everyoneHit ? Tone.goodText : Ink.secondary)
            } else if state.standings.isEmpty {
                Text("Nobody is in yet.")
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
            } else {
                ForEach(state.standings) { standing in
                    HStack(spacing: Space.s) {
                        Text(standing.rank.map { "\($0)" } ?? "–")
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            // The leader's rank in the contrast-safe gold (words never use the bright `record`).
                            .foregroundStyle(standing.rank == 1 ? Tone.recordText : Ink.secondary)
                            .frame(minWidth: 20, alignment: .leading)
                        PartnerNameLabel(content: circle.content, user: standing.user, me: me, size: 28)
                        Spacer(minLength: Space.xs)
                        Text(standing.shares ? (challenge.metric?.valueText(standing.value, unit: unit) ?? "") : "Keeps it private")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(standing.shares ? Ink.primary : Ink.tertiary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if !state.phase.isOver {
                Button {
                    onTakePart(!isIn)
                } label: {
                    Label(isIn ? "I'm Out" : "I'm In", systemImage: isIn ? "xmark" : "hand.thumbsup.fill")
                }
                .buttonStyle(.georgeSecondary(prominent: !isIn))
            } else if !state.winners.isEmpty {
                Label {
                    Text(winnersText(state.winners))
                        .foregroundStyle(Tone.recordText)
                } icon: {
                    Image(systemName: "trophy.fill")
                        .foregroundStyle(Tone.record)
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .padding(Space.m)
        .surface(Radius.card)
    }

    private func phaseText(_ phase: PartnerChallenge.Phase) -> String {
        switch phase {
        case .upcoming(let days): return days == 1 ? "Starts tomorrow" : "Starts in \(days) days"
        case .running(let day, let of): return "Day \(day) of \(of)"
        case .wrappingUp: return "Results tomorrow"
        case .finished: return "Finished"
        }
    }

    private func winnersText(_ winners: [String]) -> String {
        let names = winners.map { circle.content.name(of: $0, me: me) }
        return PartnerCopy.list(names) + " won"
    }
}

/// A workout a partner sent: add it through the import preview.
struct SharedWorkoutCard: View {
    let circle: PartnerCircle
    let workout: PartnerRecords.SharedWorkout
    let me: String
    var onAdd: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: Space.s) {
            KindIcon(kind: workout.kind, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow(text: "From " + circle.content.name(of: workout.from, me: me), symbol: "paperplane.fill")
                Text(workout.shownTitle)
                    .font(.cardTitle)
                    .foregroundStyle(Ink.primary)
                    .lineLimit(2)
                Text(workout.factsText)
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
            Spacer(minLength: Space.xs)
            Button(action: onAdd) {
                Text("Add")
            }
            .buttonStyle(.georgeSecondary(prominent: true))
            .accessibilityLabel("Add \(workout.shownTitle) to your workouts")
        }
        .padding(Space.m)
        .surface(Radius.card)
    }
}

/// One finished workout in the feed; its exercises open below.
struct PartnerSessionRow: View {
    let circle: PartnerCircle
    let session: PartnerRecords.Session
    let me: String
    let unit: WeightUnit
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Button {
                withAnimation(.snappy) { expanded.toggle() }
            } label: {
                HStack(alignment: .top, spacing: Space.s) {
                    PartnerAvatarView(avatar: circle.content.members[session.user]?.avatar ?? .default, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(circle.content.name(of: session.user, me: me) + " · " + session.shownTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Ink.primary)
                            .lineLimit(2)
                        Text(DateLabel.short(session.startedAt) + " · " + session.factsText)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(Ink.secondary)
                        if let records = session.records, !records.isEmpty {
                            Label {
                                Text(records.count == 1 ? records[0].text : "\(records.count) new records")
                                    .foregroundStyle(Tone.recordText)
                            } icon: {
                                Image(systemName: "trophy.fill")
                                    .foregroundStyle(Tone.record)
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                    Spacer(minLength: 0)
                    if !session.exercises.isEmpty {
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Ink.tertiary)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(session.exercises.isEmpty)
            .accessibilityHint(session.exercises.isEmpty ? "" : (expanded ? "Hides the exercises" : "Shows the exercises"))

            if expanded {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    ForEach(Array(session.exercises.enumerated()), id: \.offset) { _, exercise in
                        HStack(alignment: .firstTextBaseline) {
                            Text(exercise.name)
                                .font(.footnote)
                                .foregroundStyle(Ink.primary)
                                .lineLimit(1)
                            Spacer(minLength: Space.xs)
                            Text(exerciseText(exercise))
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(Ink.secondary)
                        }
                    }
                    if let effort = session.effort {
                        Text("Effort \(effort)/10")
                            .font(.caption)
                            .foregroundStyle(Ink.secondary)
                    }
                }
                .padding(.leading, 36 + Space.s)
                .transition(.opacity)
            }
        }
    }

    private func exerciseText(_ exercise: PartnerExercise) -> String {
        let sets = exercise.setsDone == 1 ? "1 set" : "\(exercise.setsDone) sets"
        guard let best = exercise.best else { return sets }
        return sets + " · best " + best.text(unit: unit)
    }
}

/// The feed of the circle's last workouts, newest first.
struct CircleFeedCard: View {
    let circle: PartnerCircle
    let me: String
    let unit: WeightUnit
    var limit = 12

    var body: some View {
        let sessions = circle.content.sessions.sorted { $0.startedAt > $1.startedAt }.prefix(limit)
        VStack(alignment: .leading, spacing: Space.s) {
            CardHeader(title: "Workouts")
            if sessions.isEmpty {
                Text("Finished workouts show here – yours and your partners'.")
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
            }
            ForEach(Array(sessions), id: \.recordName) { session in
                PartnerSessionRow(circle: circle, session: session, me: me, unit: unit)
                if session.recordName != sessions.last?.recordName { Divider() }
            }
        }
        .padding(Space.m)
        .surface(Radius.card)
    }
}

/// Cheers you got lately (muted partners left out).
struct CheersCard: View {
    let cheers: [PartnerRecords.Cheer]
    let circle: PartnerCircle
    let me: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            CardHeader(title: "Cheers for you")
            ForEach(cheers.prefix(5), id: \.recordName) { cheer in
                if let kind = cheer.kind {
                    HStack(spacing: Space.s) {
                        IconTile(symbol: kind.symbol, tint: Tone.accent, size: 32)
                        Text(kind.receivedText(from: circle.content.name(of: cheer.from, me: me)))
                            .font(.subheadline)
                            .foregroundStyle(Ink.primary)
                        Spacer(minLength: Space.xs)
                        Text(DateLabel.short(cheer.sentAt))
                            .font(.caption)
                            .foregroundStyle(Ink.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(Space.m)
        .surface(Radius.card)
    }
}
