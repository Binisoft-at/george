import SwiftUI
import SwiftData
import BinisoftKit
import GeorgeCore

/// Welcome & setup in five pages: George himself (your gym buddy), what he does and how — each page
/// has a small demo to try — then the weekly goal, units, Apple Health and how to start. Shown on
/// first launch and from Settings → Help & Tour. It ends by offering the hands-on tour (BinisoftKit
/// tour engine, `TourView`).
struct WelcomeView: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(HealthKitManager.self) private var health
    @Environment(Router.self) private var router
    @Environment(SyncMonitor.self) private var sync
    @Environment(PartnerStore.self) private var partners
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.didOnboard) private var didOnboard = false
    @AppStorage(Prefs.welcomeVersion) private var welcomeVersion = 0
    @AppStorage(Prefs.healthAsked) private var healthAsked = false
    /// Programs as they arrive from iCloud (a new device finds the other devices' plans here).
    @Query private var programs: [Program]
    @State private var page: TutorialPage = .welcome
    @State private var goal = 3
    @State private var unit: WeightUnit = .kg
    /// Only what was picked here is written – never this page's defaults over synced settings.
    @State private var goalEdited = false
    @State private var unitEdited = false
    @State private var sample: GeorgeStore.SampleProgram = .gym
    /// "Start fresh anyway" shows after a while of looking for iCloud data; tapped, the start options show.
    @State private var canStartFresh = false
    /// Optional: the name partners see (Settings → Profile & Partners later).
    @State private var partnerName = ""
    @State private var startFresh = false

    var body: some View {
        ZStack {
            BrandBackdrop()
            VStack(spacing: 0) {
                topBar
                pager
                bottomBar
            }
        }
        .onAppear(perform: loadSettings)
        // Settings that arrive from iCloud meanwhile show here (unless changed on this page).
        .onChange(of: store.revision) { _, _ in loadSettings() }
        .task {
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            canStartFresh = true
        }
    }

    private func loadSettings() {
        if !goalEdited { goal = store.settings.weeklyGoal }
        if !unitEdited { unit = store.settings.unit }
    }

    /// A new device (or a reinstall) whose iCloud data hasn't arrived yet: the start options wait,
    /// so a sample program or an empty one isn't added next to the plans already in iCloud.
    private var lookingForICloudData: Bool {
        guard !didOnboard, !startFresh, programs.isEmpty, sync.state.mode.isSynced, !store.cloudImportSeen else { return false }
        let account = sync.state.account
        return account != .noAccount && account != .restricted && sync.state.lastError == nil
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 0) {
                ForEach(TutorialPage.allCases) { item in
                    // A button per page, each with a full 44-pt target around its small dot.
                    Button {
                        withAnimation(.snappy) { page = item }
                    } label: {
                        Capsule()
                            .fill(item.rawValue <= page.rawValue ? Tone.selected : Color.secondary.opacity(0.25))
                            .frame(width: item == page ? 22 : 8, height: 8)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Page \(item.rawValue + 1) of \(TutorialPage.allCases.count)")
                    .accessibilityAddTraits(item == page ? .isSelected : [])
                }
            }
            .padding(.leading, -Space.s)
            .animation(.snappy, value: page)
            Spacer()
            if page != .setup {
                Button("Skip") { withAnimation(.snappy) { page = .setup } }
                    .buttonStyle(.glass)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .frame(height: 56)
    }

    @ViewBuilder
    private var pager: some View {
        #if os(iOS)
        TabView(selection: $page) {
            ForEach(TutorialPage.allCases) { item in
                ScrollView {
                    pageView(item)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 8)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .tag(item)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        #else
        ScrollView {
            pageView(page)
                .padding(.horizontal, 28)
                .padding(.vertical, 8)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .id(page)
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
        }
        #endif
    }

    @ViewBuilder
    private var bottomBar: some View {
        if page != .setup {
            HStack(spacing: 12) {
                if page != .welcome {
                    Button {
                        go(-1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.headline)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Back")
                }
                Button {
                    go(1)
                } label: {
                    Text(page == .welcome ? "Show me around" : "Continue")
                        .font(.headline)
                        .onAccentLabel()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                // A floating control: glass, in the action colour (`primaryActionStyle`).
                .primaryActionStyle()
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
        }
    }

    private func go(_ delta: Int) {
        let next = TutorialPage(rawValue: page.rawValue + delta) ?? page
        withAnimation(.snappy) { page = next }
        Haptics.tap()
    }

    // MARK: Pages

    @ViewBuilder
    private func pageView(_ item: TutorialPage) -> some View {
        switch item {
        case .welcome:
            WelcomeIntro()
        case .planTrain:
            TutorialPageLayout(
                title: "Plan it, then train it",
                message: "A program is a folder of templates – reusable workouts like UPPER or LOWER. Start one and George names today's workout, then trains with you: big check-offs, last time's weights, a rest timer that starts by itself and a voice coach. Your Apple Watch follows along.",
                hint: "Try it: tap a template"
            ) {
                PlanDemo()
            }
        case .adapt:
            TutorialPageLayout(
                title: "Change anything, anytime",
                message: "Machine taken? Swap the exercise. Feeling strong? Add a set. Build supersets, reorder or skip – even mid-workout – and save the changes back to the template.",
                hint: "Try it: Swap, + Set, Superset"
            ) {
                AdaptDemo()
            }
        case .streakAndMuscles:
            TutorialPageLayout(
                title: "Streaks that forgive",
                message: "Set a weekly goal, not a daily one – two good weeks earn a save that protects your streak. From the sets you log, George shows how recovered each muscle is and warns you before you train a tired one.",
                hint: "Try it: tap the days or a muscle"
            ) {
                VStack(spacing: Space.s) {
                    StreakDemo()
                    MusclesDemo(compact: true)
                }
            }
        case .setup:
            setupPage
        }
    }

    private var setupPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Let's set you up")
                    .font(.display)
                    .foregroundStyle(Ink.primary)
                Text("You can change all of this later in Settings.")
                    .foregroundStyle(Ink.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                Label("Workout days per week", systemImage: "flame.fill")
                    .font(.headline)
                HStack(spacing: 8) {
                    ForEach(1...7, id: \.self) { day in
                        Button {
                            goal = day
                            goalEdited = true
                            Haptics.tap()
                        } label: {
                            // A choice, not an action: inverted, not the accent.
                            Text("\(day)")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .foregroundStyle(goal == day ? Tone.selectedLabel : Ink.primary)
                                .background(Circle().fill(goal == day ? Tone.selected : Ground.raised))
                        }
                        .buttonStyle(.plain)
                        // The chosen goal is shown by colour only: said for VoiceOver.
                        .accessibilityLabel("\(day) day\(day == 1 ? "" : "s") per week")
                        .accessibilityAddTraits(goal == day ? .isSelected : [])
                    }
                }
                Text(goalHint)
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
            .padding(16)
            .surface(Radius.card)

            VStack(alignment: .leading, spacing: 10) {
                Label("Weights in", systemImage: "scalemass.fill")
                    .font(.headline)
                Picker("Units", selection: Binding(get: { unit }, set: { unit = $0; unitEdited = true })) {
                    Text("Kilograms").tag(WeightUnit.kg)
                    Text("Pounds").tag(WeightUnit.lb)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .padding(16)
            .surface(Radius.card)

            if health.isAvailable {
                healthCard
            }

            if !store.settings.extras.hasPartnerProfile {
                partnerNameCard
            }

            if lookingForICloudData {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Looking for your workouts in iCloud…")
                            .font(.headline)
                    }
                    Text("If you use George on another device, your programs and settings arrive in a moment.")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                    if canStartFresh {
                        Button("Start Fresh Anyway") {
                            withAnimation(.snappy) { startFresh = true }
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(16)
                .surface(Radius.card)
            } else if programs.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("How do you want to start?", systemImage: "sparkles")
                        .font(.headline)
                    StartOption(title: "Try a sample program", subtitle: sample.detail, symbol: "wand.and.stars", isPrimary: true) {
                        store.loadSampleProgram(sample)
                        finish { router.startTour() }
                    }
                    Picker("Sample", selection: $sample) {
                        ForEach(GeorgeStore.SampleProgram.allCases) { Text($0.shortTitle).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    // These two skip the tour: it would otherwise open by itself at the next launch –
                    // maybe at the gym. It stays in Settings → Help & Tour.
                    StartOption(title: "Import a plan (CSV)", subtitle: "From a spreadsheet – or ask an AI to write one", symbol: "square.and.arrow.down", isPrimary: false) {
                        TourSchedule().markSeen(GeorgeTour.catalog)
                        finish { router.showImport = true }
                    }
                    StartOption(title: "Start from scratch", subtitle: "Create your first program and template", symbol: "plus", isPrimary: false) {
                        TourSchedule().markSeen(GeorgeTour.catalog)
                        finish { router.showNewProgram = true }
                    }
                }
            } else {
                VStack(spacing: 10) {
                    if !didOnboard {
                        // A new device: the plans came from iCloud.
                        Label("Welcome back – \(programs.count) program\(programs.count == 1 ? "" : "s") from iCloud", systemImage: "checkmark.icloud")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Ink.secondary)
                    }
                    Button {
                        finish { router.startTour() }
                    } label: {
                        Label("Take the 2-minute tour", systemImage: "graduationcap")
                            .font(.headline)
                            .onAccentLabel()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .primaryActionStyle()
                    .keyboardShortcut(.defaultAction)
                    Button("Not now") {
                        TourSchedule().markSeen(GeorgeTour.catalog)
                        finish()
                    }
                    .buttonStyle(.borderless)
                }
            }

            Label("Syncs through your own iCloud – no account, no George servers.", systemImage: "icloud")
                .font(.footnote)
                .foregroundStyle(Ink.secondary)
                .frame(maxWidth: .infinity)
        }
        .padding(.top, 8)
    }

    /// Workouts and calories to Apple Health, asked here once – the same request as in Settings.
    private var healthCard: some View {
        HStack(spacing: 12) {
            IconTile(symbol: "heart.fill", tint: .pink, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("Apple Health")
                    .font(.headline)
                Text(healthStatus)
                    .font(.caption)
                    .foregroundStyle(health.isAuthorizedToShare ? Tone.goodText : Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if health.isAuthorizedToShare {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Tone.goodText)
                    .accessibilityHidden(true)
            } else {
                Button("Connect") {
                    Task {
                        await health.requestAuthorization()
                        healthAsked = true
                    }
                }
                .buttonStyle(.georgeSecondary)
            }
        }
        .padding(16)
        .surface(Radius.card)
    }

    /// "Your name for partners" – optional; only needed to train with friends in a circle.
    private var partnerNameCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Your name for partners", systemImage: "person.2.fill")
                .font(.headline)
            TextField("Optional – a first name or nickname", text: $partnerName)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.done)
            Text(partnerNameHint)
                .font(.caption)
                .foregroundStyle(partnerNameProblem == nil ? Ink.secondary : Tone.badText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .surface(Radius.card)
    }

    private var partnerNameProblem: String? {
        let trimmed = partnerName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return PartnerNames.check(trimmed).reason
    }

    private var partnerNameHint: String {
        partnerNameProblem ?? "Only friends in your circles see it. Skip it if you train alone – Settings → Profile & Partners has it later."
    }

    private var healthStatus: String {
        if health.isAuthorizedToShare { return "Connected – your workouts and calories go to Health" }
        return healthAsked ? "Not allowed – Health app → Sharing → Apps → George" : "Save workouts and calories, and count your other sports"
    }

    private var goalHint: String {
        switch goal {
        case 1: return "A gentle start – one good session a week keeps the streak alive."
        case 2...3: return "A solid, sustainable rhythm for most people."
        case 4...5: return "Ambitious – rest days still count as part of the plan."
        default: return "Almost daily. Mix in mobility and easy days."
        }
    }

    private func finish(then action: (@MainActor () -> Void)? = nil) {
        // Only what was picked on this page is written: on a new device the goal and units from
        // iCloud (maybe still on their way) aren't overwritten by this page's defaults.
        let current = store.settings
        let firstGoal = goalEdited && current.goalHistory.isEmpty
        let changedGoal = goalEdited && !firstGoal && current.weeklyGoal != goal
        let changedUnit = unitEdited && current.unit != unit
        if firstGoal || changedGoal || changedUnit {
            let calendar = store.calendar
            let pickedGoal = goal
            let pickedUnit = unit
            store.updateSettings { settings in
                if firstGoal {
                    // The whole history is judged by the goal chosen at setup.
                    settings.weeklyGoal = pickedGoal
                    settings.goalHistory = [GoalChange(effectiveFrom: .distantPast, daysPerWeek: pickedGoal)]
                } else if changedGoal {
                    settings.setWeeklyGoal(pickedGoal, calendar: calendar)
                }
                if changedUnit { settings.unit = pickedUnit }
            }
        }
        let pickedName = partnerName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pickedName.isEmpty, PartnerNames.check(pickedName).name != nil, !store.settings.extras.hasPartnerProfile {
            // Through the partner store: an invitation that waited for a name (an invite link opened
            // George for the first time) is accepted now, and the profile reaches the circles.
            partners.saveProfile(name: pickedName, avatar: partners.avatar)
        }
        didOnboard = true
        welcomeVersion = Prefs.currentWelcomeVersion
        Haptics.success()
        dismiss()
        if let action { router.afterDismiss(action) }
    }
}

enum TutorialPage: Int, CaseIterable, Identifiable {
    case welcome, planTrain, adapt, streakAndMuscles, setup
    var id: Int { rawValue }
}

/// Demo on top, title and text below, optional "try it" hint.
private struct TutorialPageLayout<Demo: View>: View {
    let title: String
    let message: String
    let hint: String?
    @ViewBuilder let demo: () -> Demo
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 22) {
            demo()
                .frame(maxWidth: .infinity)
                .frame(minHeight: 280)
            VStack(spacing: Space.s) {
                Text(title)
                    .font(.display)
                    .foregroundStyle(Ink.primary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(.body)
                    .foregroundStyle(Ink.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let hint {
                    // "Try it": a pill, so it reads as an invitation, not as more text. The tint as light
                    // as `.georgeSecondary(prominent:)` has it, so the orange words keep 4.5 : 1.
                    Label(hint, systemImage: "hand.tap.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, Space.s)
                        .padding(.vertical, 7)
                        .background(Color.accentColor.opacity(colorScheme == .dark ? 0.14 : 0.08), in: Capsule())
                        .padding(.top, Space.xxs)
                }
            }
        }
        .padding(.top, 8)
    }
}

private struct StartOption: View {
    let title: String
    let subtitle: String
    let symbol: String
    let isPrimary: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconTile(symbol: symbol, tint: .accentColor, size: 40, filled: isPrimary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(Ink.primary)
                    Text(subtitle).font(.caption).foregroundStyle(Ink.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Ink.tertiary)
            }
            .padding(12)
            .surface(Radius.tile)
            .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

// MARK: - Demos

/// The first page: George himself, large – his name, his role and what he's for (the handbook's full
/// presence). Static: no loop, no glow, never mirrored or recoloured; a soft contact shadow only. In
/// Quiet the words stay and the figure goes.
private struct WelcomeIntro: View {
    @AppStorage(Prefs.buddyPresence) private var presence: BuddyPresence = .standard
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: Space.section) {
            if presence.showsFigure {
                // The tile itself, larger than `BuddyAvatar` goes (it stops at 120 pt).
                Image(decorative: "GeorgeBuddy")
                    .renderingMode(.original)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: figureHeight * BuddyAvatar.aspectRatio, height: figureHeight)
                    .flipsForRightToLeftLayoutDirection(false)
                    .shadow(color: .black.opacity(0.10), radius: 14, x: 0, y: 8)
                    .accessibilityHidden(true)
            }
            VStack(spacing: Space.xs) {
                Text("George")
                    .font(.display)
                    .foregroundStyle(Ink.primary)
                    .accessibilityAddTraits(.isHeader)
                Text(BuddyCopy.role)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Ink.secondary)
                Text(BuddyCopy.promise)
                    .font(.body)
                    .foregroundStyle(Ink.primary)
                    .padding(.top, Space.xs)
                Text("Plans like Notes – on iPhone, Apple Watch and Mac.")
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Space.xl)
    }

    /// 120 pt, the top of the handbook's range and as large as the ≈300 px source stays sharp;
    /// smaller at the largest text sizes, so the words keep the room.
    private var figureHeight: CGFloat {
        typeSize.isAccessibilitySize ? 88 : 120
    }
}

private struct PlanDemo: View {
    @Environment(GeorgeStore.self) private var store
    @State private var started: String?

    private let templates: [(name: String, focus: String, symbol: String)] = [
        ("UPPER", "Chest, back, shoulders", "dumbbell.fill"),
        ("LOWER", "Legs and glutes", "figure.strengthtraining.traditional"),
        ("MOBILITY", "Hips, shoulders, wrists", "figure.cooldown"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                // The program's own colour, as on the Programs page: the accent stays the ▶︎.
                IconTile(symbol: "folder.fill", tint: Color(hex: "#5E5CE6"), size: 36, filled: true)
                VStack(alignment: .leading, spacing: 0) {
                    Text("PROGRAM").font(.caption2.weight(.bold)).foregroundStyle(Ink.secondary)
                    Text("Gym – Strength Block").font(.headline)
                }
                Spacer()
            }
            ForEach(templates, id: \.name) { template in
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                        started = store.title(for: template.name, on: Date())
                    }
                    Haptics.success()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: template.symbol)
                            .foregroundStyle(Ink.secondary)
                            .frame(width: 34, height: 34)
                            .background(Ground.card, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(template.name).font(.subheadline.weight(.semibold))
                            Text(template.focus).font(.caption).foregroundStyle(Ink.secondary)
                        }
                        Spacer()
                        Image(systemName: "play.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)
                    }
                    .padding(10)
                    .background(Ground.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            if let started {
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Started").font(.caption).foregroundStyle(Ink.secondary)
                        Text(started).font(.subheadline.weight(.semibold))
                    }
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Tone.goodText)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(16)
        .surface(Radius.hero)
    }
}

private struct AdaptDemo: View {
    @State private var nameIndex = 0
    @State private var sets = 3
    @State private var superset = false

    private let names = ["Barbell Row", "Seated Cable Row", "Band Row", "Dumbbell Row"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                exerciseRow(name: names[nameIndex], detail: "\(sets) × 10", sets: sets)
                if superset {
                    exerciseRow(name: "Face Pull", detail: "\(sets) × 15", sets: sets)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .padding(12)
            .overlay(alignment: .leading) {
                if superset {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.accentColor)
                        .frame(width: 3)
                        .padding(.vertical, 12)
                }
            }
            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            if superset {
                Label("Superset A · \(sets) rounds", systemImage: "link")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
            HStack(spacing: 8) {
                Button {
                    withAnimation(.snappy) { nameIndex = (nameIndex + 1) % names.count }
                    Haptics.tap()
                } label: {
                    Text("Swap").frame(maxWidth: .infinity)
                }
                Button {
                    withAnimation(.snappy) { sets = sets >= 6 ? 3 : sets + 1 }
                    Haptics.tap()
                } label: {
                    Text("+ Set").frame(maxWidth: .infinity)
                }
                Button {
                    withAnimation(.snappy) { superset.toggle() }
                    Haptics.tap()
                } label: {
                    Text(superset ? "Ungroup" : "Superset").frame(maxWidth: .infinity)
                }
            }
            // Content buttons on a card: George's quiet capsules, not glass. Words only, so three fit
            // side by side.
            .buttonStyle(.georgeSecondary)
        }
        .padding(16)
        .surface(Radius.hero)
    }

    private func exerciseRow(name: String, detail: String, sets: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(name)
                    .font(.headline)
                    .contentTransition(.opacity)
                    .id(name)
                    .transition(.push(from: .trailing))
                Spacer()
                Text(detail).font(.subheadline).foregroundStyle(Ink.secondary).monospacedDigit()
            }
            HStack(spacing: 6) {
                ForEach(0..<sets, id: \.self) { index in
                    Text("\(index + 1)")
                        .font(.caption.weight(.bold))
                        .frame(width: 24, height: 24)
                        .foregroundStyle(Color.accentColor)
                        .background(Circle().fill(Color.accentColor.opacity(0.15)))
                        .transition(.scale.combined(with: .opacity))
                }
            }
        }
    }
}

private struct StreakDemo: View {
    /// Two past weeks already reached the goal; the current week starts with one workout.
    @State private var thisWeek: Set<Int> = [0]
    private let goal = 3
    private let letters = ["M", "T", "W", "T", "F", "S", "S"]

    var body: some View {
        let reached = thisWeek.count >= goal
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "flame.fill")
                    .font(.title)
                    .foregroundStyle(LinearGradient(colors: [Tone.flameGlow, Tone.flame], startPoint: .top, endPoint: .bottom))
                    .symbolEffect(.bounce, value: reached)
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(reached ? 3 : 2) week streak")
                        .font(.title3.weight(.bold))
                        .contentTransition(.numericText())
                    Text(reached ? "Goal reached – streak extended!" : "\(goal - thisWeek.count) more this week")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
                Spacer()
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { index in
                        Image(systemName: index < (reached ? 2 : 1) ? "shield.fill" : "shield")
                            .foregroundStyle(index < (reached ? 2 : 1) ? Color.cyan : Color.secondary.opacity(0.5))
                    }
                }
                .font(.subheadline)
            }
            weekRow(title: "2 weeks ago", days: [0, 2, 4], interactive: false)
            weekRow(title: "Last week", days: [1, 3, 5], interactive: false)
            weekRow(title: "This week", days: thisWeek, interactive: true)
            if reached {
                Label("Two good weeks in a row earn a save", systemImage: "shield.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.cyan)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(16)
        .surface(Radius.hero)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: thisWeek)
    }

    private func weekRow(title: String, days: Set<Int>, interactive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Ink.secondary)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { day in
                    let isOn = days.contains(day)
                    VStack(spacing: 3) {
                        Text(letters[day]).font(.caption2).foregroundStyle(Ink.secondary)
                        ZStack {
                            Circle().fill(isOn ? Tone.flame : Color.secondary.opacity(0.15))
                            if isOn {
                                Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
                            }
                        }
                        .frame(width: 24, height: 24)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard interactive else { return }
                        if thisWeek.contains(day) { thisWeek.remove(day) } else { thisWeek.insert(day) }
                        Haptics.tap()
                    }
                }
            }
            .opacity(interactive ? 1 : 0.75)
        }
    }
}

private struct MusclesDemo: View {
    /// Under the streak demo: a smaller body map, no legend.
    var compact = false
    @State private var selected: MuscleGroup? = .chest

    private let freshness: [MuscleGroup: Double] = [
        .chest: 0.45, .triceps: 0.55, .shoulders: 0.7, .quads: 0.92, .hamstrings: 0.85, .glutes: 0.88,
        .lats: 0.3, .biceps: 0.62, .upperBack: 0.5, .abs: 0.95, .calves: 1, .traps: 0.75,
    ]

    var body: some View {
        VStack(spacing: 12) {
            BodyMapPair(
                fill: { group in
                    guard let value = freshness[group] else { return MusclePalette.empty }
                    return status(value).color
                },
                selected: selected,
                onTap: { group in
                    withAnimation(.snappy) { selected = group }
                    Haptics.tap()
                },
                spacing: 16
            )
            .frame(height: compact ? 160 : 230)
            if let selected {
                let value = freshness[selected] ?? 1
                HStack {
                    Circle().fill(status(value).color).frame(width: 10, height: 10)
                    Text(selected.displayName).font(.headline)
                    Spacer()
                    Text("\(Int(value * 100)) % · \(status(value).displayName)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(status(value).color)
                }
                .padding(.horizontal, 6)
                .contentTransition(.numericText())
            }
            if !compact {
                HStack(spacing: 14) {
                    legend(.recovered)
                    legend(.fatigued)
                    legend(.depleted)
                }
                .font(.caption)
            }
        }
        .padding(16)
        .surface(Radius.hero)
    }

    private func status(_ value: Double) -> FreshnessStatus {
        if value >= MuscleEngine.recoveredThreshold { return .recovered }
        if value >= MuscleEngine.depletedThreshold { return .fatigued }
        return .depleted
    }

    private func legend(_ status: FreshnessStatus) -> some View {
        HStack(spacing: 4) {
            Circle().fill(status.color).frame(width: 8, height: 8)
            Text(status.displayName).foregroundStyle(Ink.secondary)
        }
    }
}
