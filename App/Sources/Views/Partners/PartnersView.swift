import SwiftUI
import BinisoftKit
import GeorgeCore

/// Partners: your profile, your circles and the way into one (make a circle, join with a link).
/// Settings → Profile & Partners, the Mac sidebar and Today's partner card lead here.
struct PartnersView: View {
    @Environment(PartnerStore.self) private var partners
    @Environment(ToastCenter.self) private var toasts
    /// Demo screenshots: open with this sheet.
    var initialSheet: PartnersSheet? = nil

    @State private var sheet: PartnersSheet?
    @State private var newCircleName = PartnerNames.circlePresets[0]
    @State private var creating = false
    @State private var openCircle: UUID?
    @State private var shownInitial = false

    enum PartnersSheet: String, Identifiable {
        case profile, join, newCircle, sharing, nameForInvitation
        var id: String { rawValue }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                availabilityNote
                profileCard.reveal(0)
                if partners.circles.isEmpty {
                    BuddyEmptyState(title: "Train together",
                                    message: "Make a circle with a few friends: see each other's workouts, cheer and start friendly challenges. Nothing from Apple Health is shared.",
                                    systemImage: "person.3.fill",
                                    actionTitle: partners.hasProfile ? "Start a Circle" : "Choose Your Name",
                                    action: { sheet = partners.hasProfile ? .newCircle : .profile })
                        .reveal(1)
                } else {
                    VStack(alignment: .leading, spacing: Space.s) {
                        SectionHeader(title: "Your circles")
                        ForEach(partners.circles) { circle in
                            NavigationLink {
                                CircleDetailView(circleID: circle.id)
                            } label: {
                                CircleRow(circle: circle, me: partners.me ?? "")
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                    .reveal(1)
                }
                actions.reveal(2)
                Label("Partners see what you share from George – never anything from Apple Health. Circles sync through iCloud; Binisoft has no servers.",
                      systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal)
            .padding(.vertical, Space.s)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Ground.page)
        .navigationTitle("Partners")
        .refreshable { await partners.refresh() }
        .navigationDestination(isPresented: Binding(get: { openCircle != nil }, set: { if !$0 { openCircle = nil } })) {
            if let openCircle { CircleDetailView(circleID: openCircle) }
        }
        .sheet(item: $sheet) { item in
            NavigationStack { sheetContent(item) }
        }
        .onChange(of: partners.needsProfileForInvitation, initial: true) { _, needs in
            if needs { sheet = .nameForInvitation }
        }
        .onChange(of: partners.justJoined, initial: true) { _, joined in
            guard let joined else { return }
            partners.clearJustJoined()
            openCircle = joined
        }
        .onAppear {
            guard !shownInitial else { return }
            shownInitial = true
            if let initialSheet { sheet = initialSheet }
        }
        .task { await partners.refresh() }
    }

    @ViewBuilder
    private var availabilityNote: some View {
        switch partners.availability {
        case .needsICloud, .noAccount:
            BuddyCard(.needsInformation, eyebrow: "iCloud", title: "Partners need iCloud",
                      message: "Sign in to iCloud in Settings and turn on iCloud for George. Your circles sync through iCloud.")
        case .starting, .ready, .demo:
            EmptyView()
        }
    }

    private var profileCard: some View {
        Button {
            sheet = .profile
        } label: {
            HStack(spacing: Space.s) {
                PartnerAvatarView(avatar: partners.avatar, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow(text: "Your name for partners")
                    Text(partners.displayName ?? "Choose a name")
                        .font(.cardTitle)
                        .foregroundStyle(partners.displayName == nil ? Ink.secondary : Ink.primary)
                        .lineLimit(1)
                }
                Spacer(minLength: Space.xs)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Ink.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(Space.m)
            .surface(Radius.card)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityHint("Edit your name and avatar")
    }

    private var actions: some View {
        VStack(spacing: Space.xs) {
            if !partners.circles.isEmpty {
                Button {
                    sheet = partners.hasProfile ? .newCircle : .profile
                } label: {
                    Label("Start a Circle", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.georgeSecondary(.rounded, prominent: true))
            }
            Button {
                sheet = .join
            } label: {
                Label("Join with a Link", systemImage: "link")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.georgeSecondary(.rounded))
            Button {
                sheet = .sharing
            } label: {
                Label("What Partners See", systemImage: "eye")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.georgeSecondary(.rounded))
        }
    }

    @ViewBuilder
    private func sheetContent(_ item: PartnersSheet) -> some View {
        switch item {
        case .profile: ProfileEditorView()
        case .nameForInvitation: ProfileEditorView(forInvitation: true)
        case .join: JoinWithLinkView()
        case .newCircle: newCircleForm
        case .sharing:
            SharingChoicesView()
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { sheet = nil } } }
        }
    }

    private var newCircleForm: some View {
        GroundedForm {
            Section {
                TextField("Circle name", text: $newCircleName)
                    .onChange(of: newCircleName) { _, _ in partners.clearProblem() }
                FlowLayout(spacing: Space.xs) {
                    ForEach(PartnerNames.circlePresets, id: \.self) { preset in
                        FilterChip(title: preset, isSelected: newCircleName == preset) { newCircleName = preset }
                    }
                }
                .padding(.vertical, Space.xxs)
            } header: {
                Text("Name")
            } footer: {
                if let problem = partners.problem {
                    Label(problem, systemImage: "exclamationmark.circle")
                        .foregroundStyle(Tone.badText)
                } else {
                    Text("Everyone in the circle sees its name. You can invite people next.")
                }
            }
            Section {
                Button {
                    createCircle()
                } label: {
                    HStack {
                        Text("Start Circle")
                            .font(.headline)
                            .onAccentLabel()
                        if creating { ProgressView().padding(.leading, Space.xs) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .primaryActionStyle()
                .disabled(creating || newCircleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle("New Circle")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { sheet = nil } }
        }
        .macSheet(width: 480, height: 460)
    }

    private func createCircle() {
        creating = true
        let name = newCircleName
        Task {
            let id = await partners.createCircle(name: name)
            creating = false
            guard let id else {
                Haptics.warning()
                return
            }
            Haptics.success()
            toasts.show("Circle started", symbol: "person.3.fill")
            sheet = nil
            openCircle = id
        }
    }
}

/// A circle in the list: its name, members' avatars and how this week goes.
struct CircleRow: View {
    let circle: PartnerCircle
    let me: String

    var body: some View {
        let calendar = circle.calendar
        let weekKey = PartnerRecords.dayKey(for: calendar.weekStart(for: Date()), calendar: calendar)
        let recap = PartnerRecap.week(starting: weekKey, days: circle.content.days, members: circle.content.members, me: me)
        let together = recap?.workoutsTogether ?? 0
        let running = circle.content.challenges.filter {
            !PartnerChallenge.phase(of: $0, today: PartnerRecords.dayKey(for: Date(), calendar: calendar)).isOver
        }.count
        HStack(spacing: Space.s) {
            HStack(spacing: -Space.s) {
                ForEach(circle.memberIDs(me: me).prefix(3), id: \.self) { user in
                    // The cut-out ring sits just outside the avatar, so a George avatar's colour ring stays visible.
                    PartnerAvatarView(avatar: circle.content.members[user]?.avatar ?? .default, size: 36)
                        .overlay(Circle().strokeBorder(Ground.card, lineWidth: 2).padding(-2))
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(circle.name)
                    .font(.cardTitle)
                    .foregroundStyle(Ink.primary)
                    .lineLimit(1)
                CircleRowDetail(parts: detail(members: circle.content.members.count, together: together, running: running))
            }
            Spacer(minLength: Space.xs)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Ink.tertiary)
                .accessibilityHidden(true)
        }
        .padding(Space.m)
        .surface(Radius.card)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func detail(members: Int, together: Int, running: Int) -> [String] {
        var parts = [members == 1 ? "Just you" : "\(members) members"]
        if together > 0 { parts.append(together == 1 ? "1 workout this week" : "\(together) workouts this week") }
        if running > 0 { parts.append(running == 1 ? "1 challenge" : "\(running) challenges") }
        return parts
    }
}

/// A circle row's facts: on one line when they fit, else the members on the first line and the rest
/// on the second, else one fact per line – a "·" never ends a line.
private struct CircleRowDetail: View {
    let parts: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(parts.joined(separator: " · "))
                .lineLimit(1)
            if parts.count > 1 {
                VStack(alignment: .leading, spacing: 2) {
                    Text(parts[0])
                        .lineLimit(1)
                    Text(parts.dropFirst().joined(separator: " · "))
                        .lineLimit(1)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    Text(part)
                }
            }
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(Ink.secondary)
    }
}
