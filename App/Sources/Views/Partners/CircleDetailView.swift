import SwiftUI
import BinisoftKit
import GeorgeCore

/// One circle: this week, challenges, workouts sent to you, the feed and cheers. The circle's maker
/// invites and can remove members; everyone can cheer, start a challenge, send a workout or leave.
struct CircleDetailView: View {
    @Environment(PartnerStore.self) private var partners
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    let circleID: UUID
    /// Demo screenshots: open with this sheet.
    var initialSheet: CircleSheet? = nil

    @State private var sheet: CircleSheet?
    @State private var cheerFor: String?
    @State private var confirmLeave = false
    @State private var confirmEnd = false
    @State private var importing = false
    @State private var shownInitial = false

    enum CircleSheet: Identifiable, Hashable {
        case invite, challenge, sendWorkout, report(String), sharing

        var id: String {
            switch self {
            case .invite: return "invite"
            case .challenge: return "challenge"
            case .sendWorkout: return "send"
            case .report(let user): return "report-" + user
            case .sharing: return "sharing"
            }
        }
    }

    var body: some View {
        Group {
            if let circle = partners.circle(id: circleID) {
                content(circle)
            } else {
                MessageView(title: "Circle not found", systemImage: "person.3",
                            message: "It may have ended, or you left it.")
            }
        }
        .background(Ground.page)
        .navigationTitle(partners.circle(id: circleID)?.name ?? "Circle")
        .inlineTitle()
        .toolbar { toolbar }
        .refreshable { await partners.refresh() }
        .sheet(item: $sheet) { item in
            NavigationStack { sheetContent(item) }
        }
        .sheet(isPresented: $importing) {
            NavigationStack { ImportView() }
        }
        .confirmationDialog(cheerTitle, isPresented: Binding(get: { cheerFor != nil }, set: { if !$0 { cheerFor = nil } }),
                            titleVisibility: .visible) {
            if let user = cheerFor {
                ForEach(PartnerCheer.Kind.allCases) { kind in
                    Button(kind.title) { cheer(kind, user) }
                        .disabled(!partners.canCheer(kind, to: user, in: circleID))
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Leave this circle?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave", role: .destructive) {
                Task { if await partners.leave(circleID) { toasts.show("You left the circle", symbol: "rectangle.portrait.and.arrow.right"); dismiss() } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("What you shared in it is deleted. You can join again with a new invite.")
        }
        .confirmationDialog("End this circle for everyone?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End Circle", role: .destructive) {
                Task { if await partners.end(circleID) { toasts.show("Circle ended", symbol: "person.3"); dismiss() } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything in it is deleted for all members.")
        }
        .onAppear {
            guard !shownInitial else { return }
            shownInitial = true
            if let initialSheet { sheet = initialSheet }
        }
    }

    private func content(_ circle: PartnerCircle) -> some View {
        let me = partners.me ?? ""
        let received = circle.content.cheers
            .filter { $0.to == me && !partners.isMuted($0.from, in: circleID) }
            .sorted { $0.sentAt > $1.sentAt }
        let sent = circle.content.workouts(for: me).filter { !partners.isMuted($0.from, in: circleID) }
        let challenges = circle.content.challenges.sorted { $0.startDay > $1.startDay }
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                header(circle, me: me)
                if circle.content.members.count <= 1 && circle.isOwner {
                    BuddyCard(.invitation, eyebrow: "Just you so far", title: "Invite a friend",
                              message: "Training is easier together. Send a link – it works for one person.",
                              primary: BuddyAction("Invite", systemImage: "person.badge.plus") { sheet = .invite })
                }
                CircleWeekCard(circle: circle, me: me) { cheerFor = $0 }.reveal(0)
                ForEach(challenges, id: \.recordName) { challenge in
                    ChallengeCard(circle: circle, challenge: challenge, me: me, unit: store.unit) { isIn in
                        Task { _ = await partners.setTakingPart(isIn, challenge: challenge.id, in: circleID) }
                    }
                    .reveal(1)
                }
                ForEach(sent.prefix(3), id: \.recordName) { workout in
                    SharedWorkoutCard(circle: circle, workout: workout, me: me) { add(workout) }
                        .reveal(1)
                }
                CircleFeedCard(circle: circle, me: me, unit: store.unit).reveal(2)
                if !received.isEmpty {
                    CheersCard(cheers: received, circle: circle, me: me).reveal(2)
                }
                membersCard(circle, me: me).reveal(3)
            }
            .padding(.horizontal)
            .padding(.vertical, Space.s)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }

    private func header(_ circle: PartnerCircle, me: String) -> some View {
        let count = circle.content.members.count
        let madeBy = circle.content.circle.map {
            $0.createdBy == me ? "Made by you" : "Made by " + circle.content.name(of: $0.createdBy, me: me)
        }
        return HStack(spacing: -Space.xs) {
            ForEach(circle.memberIDs(me: me).prefix(5), id: \.self) { user in
                // The cut-out ring sits just outside the avatar, so a George avatar's colour ring stays visible.
                PartnerAvatarView(avatar: circle.content.members[user]?.avatar ?? .default, size: 40)
                    .overlay(Circle().strokeBorder(Ground.page, lineWidth: 2).padding(-2))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(count == 1 ? "1 member" : "\(count) members")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Ink.primary)
                if let madeBy {
                    Text(madeBy)
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
            }
            .padding(.leading, Space.s + Space.xs)
            Spacer(minLength: 0)
            if circle.pending > 0 {
                Image(systemName: "icloud.and.arrow.up")
                    .foregroundStyle(Ink.tertiary)
                    .accessibilityLabel("Sending to iCloud")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func membersCard(_ circle: PartnerCircle, me: String) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            CardHeader(title: "Members")
            ForEach(circle.memberIDs(me: me), id: \.self) { user in
                HStack(spacing: Space.s) {
                    PartnerNameLabel(content: circle.content, user: user, me: me, size: 32)
                    if partners.isMuted(user, in: circleID) {
                        Image(systemName: "bell.slash")
                            .font(.caption)
                            .foregroundStyle(Ink.tertiary)
                            .accessibilityLabel("Muted")
                    }
                    Spacer(minLength: Space.xs)
                    if user != me {
                        Menu {
                            Button { cheerFor = user } label: { Label("Cheer", systemImage: "hand.raised.fill") }
                            Button {
                                partners.setMuted(!partners.isMuted(user, in: circleID), user, in: circleID)
                            } label: {
                                partners.isMuted(user, in: circleID)
                                    ? Label("Unmute", systemImage: "bell")
                                    : Label("Mute", systemImage: "bell.slash")
                            }
                            Button { sheet = .report(user) } label: { Label("Report or Remove…", systemImage: "exclamationmark.bubble") }
                        } label: {
                            Label("Options for \(circle.content.name(of: user, me: me))", systemImage: "ellipsis")
                        }
                        .buttonStyle(.georgeIcon(size: 36))
                    }
                }
            }
            Divider()
            if circle.isOwner {
                Button("End Circle for Everyone", role: .destructive) { confirmEnd = true }
                    .buttonStyle(.borderless)
            } else {
                Button("Leave Circle", role: .destructive) { confirmLeave = true }
                    .buttonStyle(.borderless)
            }
        }
        .padding(Space.m)
        .surface(Radius.card)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .georgeTrailing) {
            Menu {
                if partners.circle(id: circleID)?.isOwner == true {
                    Button { sheet = .invite } label: { Label("Invite a Partner", systemImage: "person.badge.plus") }
                }
                Button { sheet = .challenge } label: { Label("New Challenge", systemImage: "flag.checkered") }
                    .disabled(partners.challengeMetrics().isEmpty)
                Button { sheet = .sendWorkout } label: { Label("Send a Workout", systemImage: "paperplane") }
                Divider()
                Button { sheet = .sharing } label: { Label("What Partners See", systemImage: "eye") }
            } label: {
                Label("Circle", systemImage: "ellipsis.circle")
            }
        }
    }

    @ViewBuilder
    private func sheetContent(_ item: CircleSheet) -> some View {
        switch item {
        case .invite: InviteSheet(circleID: circleID)
        case .challenge: ChallengeEditor(circleID: circleID)
        case .sendWorkout: SendWorkoutSheet(circleID: circleID)
        case .report(let user): ReportSheet(circleID: circleID, user: user)
        case .sharing:
            SharingChoicesView()
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { sheet = nil } } }
        }
    }

    private var cheerTitle: String {
        guard let user = cheerFor, let circle = partners.circle(id: circleID) else { return "Cheer" }
        return "Cheer " + circle.content.name(of: user, me: partners.me ?? "")
    }

    private func cheer(_ kind: PartnerCheer.Kind, _ user: String) {
        let name = partners.circle(id: circleID)?.content.name(of: user, me: partners.me ?? "") ?? PartnerNames.memberFallback
        Task {
            if await partners.sendCheer(kind, to: user, in: circleID) {
                Haptics.success()
                toasts.show(kind.sentText(to: name), symbol: kind.symbol)
            } else {
                Haptics.warning()
                toasts.show("That's enough cheers for \(name) today", symbol: "hand.raised")
            }
        }
    }

    /// The workout opens in George's import preview; nothing is added until it's confirmed there.
    private func add(_ workout: PartnerRecords.SharedWorkout) {
        guard let url = partners.importFile(for: workout) else { return }
        router.importURL = url
        importing = true
    }
}
