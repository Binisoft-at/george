import SwiftUI
import BinisoftKit
import SwiftData
import TipKit
import GeorgeCore

/// Home: what to do now, this week at a glance, how your muscles are doing, and recent workouts.
struct TodayView: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(LiveWorkoutController.self) private var live
    @Environment(HealthKitManager.self) private var health
    @AppStorage(Prefs.energyCheckIn) private var energyCheckIn = true
    @State private var showPlanWeek = false
    /// 840 pt or wider (Mac, iPad): two columns. Read from the screen's width.
    @State private var isWide = PlatformInfo.isMac
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Saved changes (workouts, templates) move the revision; a running workout's sets don't, so
        // Today isn't fetched and laid out again on every tick.
        let _ = store.revision
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                VStack(alignment: .leading, spacing: 0) {
                    #if os(iOS)
                    // Not saving or not syncing: says so at the top (the Mac shows it in the sidebar).
                    SyncHealthBanner()
                    #endif
                    // A workout left running for hours: finish it at the last set, or carry on.
                    StillTrainingBanner()
                    Eyebrow(text: Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .padding(.horizontal, Space.xxs)
                }
                .reveal(0)

                if isWide {
                    // Mac and iPad: what to do on the left, how you're doing on the right.
                    HStack(alignment: .top, spacing: Space.l) {
                        VStack(alignment: .leading, spacing: Space.m) {
                            nowCards.reveal(1)
                            quickActions.reveal(2)
                            plannedSection.reveal(3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: Space.m) {
                            statusCards.reveal(2)
                            bodySection.reveal(3)
                            recentSection.reveal(4)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    nowCards.reveal(1)
                    statusCards.reveal(2)
                    quickActions.reveal(3)
                    plannedSection.reveal(4)
                    bodySection.reveal(5)
                    recentSection.reveal(6)
                }
            }
            .padding(.horizontal)
            .padding(.top, Space.xxs)
            .padding(.bottom, Space.xl + Space.s)
            .frame(maxWidth: isWide ? 1100 : 720)
            .frame(maxWidth: .infinity)
        }
        // 840: an 11" iPad in landscape with the sidebar shown still gets two columns.
        .onGeometryChange(for: Bool.self) { $0.size.width >= 840 } action: { isWide = $0 }
        .background(BrandBackdrop())
        .navigationTitle("Today")
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    router.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Settings")
            }
            #endif
            ToolbarItem(placement: .georgeTrailing) {
                Button {
                    router.showCreate = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Create")
                .help("Create")
                .popoverTip(GeorgeTips.CreateTip())
            }
        }
        .refreshable {
            await health.refresh()
            await health.loadSignals()
            store.bump()
        }
        .sheet(isPresented: $showPlanWeek) {
            PlanWeekSheet()
        }
        .reminderScheduling()
        .onChange(of: health.latestBodyMassKg, initial: true) { _, mass in
            store.healthBodyMassKg = mass
        }
    }

    // MARK: Sections

    /// What to do now: the next workout, missed plans, what's new.
    @ViewBuilder
    private var nowCards: some View {
        UpNextCard()
        MissedPlansCard()
        WhatsNewCard()
    }

    /// The streak and today's energy check-in.
    @ViewBuilder
    private var statusCards: some View {
        StreakCard()
        if energyCheckIn {
            EnergyTodayCard()
        }
    }

    @ViewBuilder
    private var bodySection: some View {
        SectionHeader(title: "Body", subtitle: "Recovery and this week's load")
        MuscleFreshnessCard()
        MuscularLoadCard(openIn: .muscles)
    }

    private var quickActions: some View {
        LazyVGrid(columns: quickActionColumns, spacing: Space.s) {
            QuickAction(title: "Empty Workout", symbol: "bolt.fill", tint: .accentColor) {
                live.requestStart(.empty(program: store.activeProgram, kind: nil, rescue: false))
            }
            QuickAction(title: "Plan Week", symbol: "calendar.badge.plus", tint: .indigo) {
                showPlanWeek = true
            }
            QuickAction(title: "New Template", symbol: "square.on.square.fill", tint: .orange) {
                router.createStep = .newTemplate
                router.showCreate = true
            }
            QuickAction(title: "Log Past", symbol: "clock.arrow.circlepath", tint: .teal) {
                router.createStep = .logPast
                router.showCreate = true
            }
        }
    }

    /// Four in a row; two by two with the largest text sizes, so the words stay whole.
    private var quickActionColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Space.s), count: dynamicTypeSize.isAccessibilitySize ? 2 : 4)
    }

    /// Coming planned workouts – without the one Today's hero already shows.
    @ViewBuilder
    private var plannedSection: some View {
        let heroID = live.session == nil ? store.plannedToday().first?.id : nil
        let planned = Array(store.upcomingSessions(limit: 5).filter { $0.id != heroID }.prefix(4))
        if !planned.isEmpty {
            SectionHeader(title: "Coming Up")
            VStack(spacing: 0) {
                ForEach(Array(planned.enumerated()), id: \.element.id) { index, session in
                    if index > 0 { Divider().padding(.leading, 62) }
                    HStack(spacing: 12) {
                        Button {
                            router.open(.session(session.id))
                        } label: {
                            HStack(spacing: 12) {
                                DayBadge(date: session.plannedDate ?? session.date)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(session.subtitle.isEmpty ? session.summaryLine : session.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Button {
                            live.requestStart(.session(session))
                        } label: {
                            Image(systemName: "play.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 34, height: 34)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .accessibilityLabel("Start \(session.title)")
                    }
                    .padding(.horizontal, Space.m)
                    .padding(.vertical, Space.s)
                }
            }
            .surface(Radius.card)
        }
    }

    @ViewBuilder
    private var recentSection: some View {
        let recent = store.recentPerformed(limit: 3)
        if !recent.isEmpty {
            SectionHeader(title: "Recent", actionTitle: "See All") { router.show(.allSessions) }
            VStack(spacing: 0) {
                ForEach(Array(recent.enumerated()), id: \.element.id) { index, session in
                    if index > 0 { Divider().padding(.leading, 58) }
                    Button {
                        router.open(.session(session.id))
                    } label: {
                        SessionRow(session: session)
                            .padding(.horizontal, Space.m)
                            .padding(.vertical, Space.xs + 2)
                    }
                    .buttonStyle(.plain)
                }
                // Tennis, runs, classes from Apple Health (read-only; they count toward recovery).
                ForEach(recentHealthWorkouts) { workout in
                    Divider().padding(.leading, 58)
                    HStack(spacing: 12) {
                        IconTile(symbol: "heart.fill", tint: .pink, size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(workout.name).font(.subheadline.weight(.semibold))
                            Text("\(workout.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) · \(Format.minutes(workout.durationSeconds)) · Apple Health")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Space.m)
                    .padding(.vertical, Space.xs + 2)
                    .accessibilityElement(children: .combine)
                }
            }
            .surface(Radius.card)
        }
    }

    /// Other workouts from Apple Health in the last three days (at most two).
    private var recentHealthWorkouts: [ExternalWorkout] {
        let since = Date().addingTimeInterval(-3 * 86_400)
        return Array(health.healthWorkouts.filter { $0.start >= since }.sorted { $0.start > $1.start }.prefix(2))
    }
}

/// A quick action: its icon on a soft squircle above a short name, on a tile that gives way under
/// the finger.
private struct QuickAction: View {
    let title: String
    let symbol: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: Space.xs) {
                IconTile(symbol: symbol, tint: tint, size: 40)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Space.s + 2)
            .padding(.bottom, Space.s)
            .padding(.horizontal, Space.xxs)
            .surface(Radius.tile)
            .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

/// "FRI / 31" calendar badge.
struct DayBadge: View {
    let date: Date

    var body: some View {
        let isToday = Calendar.current.isDateInToday(date)
        VStack(spacing: 0) {
            Text(date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(isToday ? Color.white.opacity(0.9) : Color.accentColor)
            Text(date.formatted(.dateTime.day()))
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(isToday ? Color.white : Color.primary)
        }
        .frame(width: 38, height: 42)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isToday ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.accentColor.opacity(0.12)))
        )
    }
}

/// Grouped background with the brand's light at the top. Light mode: the accent from the leading
/// corner, a cooler violet from the trailing one – like the app icon. Dark mode: the warm ground lit
/// like dusk – amber and ember from the top, a quiet breath of the accent – never a cold glow.
struct BrandBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        ZStack(alignment: .top) {
            Ground.page
            RadialGradient(
                colors: [(dark ? BrandPalette.amber : Color.accentColor).opacity(dark ? 0.20 : 0.17), .clear],
                center: UnitPoint(x: 0.1, y: 0),
                startRadius: 10,
                endRadius: 420
            )
            .frame(height: 560)
            RadialGradient(
                colors: [(dark ? BrandPalette.ember : BrandPalette.violet).opacity(dark ? 0.18 : 0.10), .clear],
                center: UnitPoint(x: 0.95, y: 0.02),
                startRadius: 10,
                endRadius: 360
            )
            .frame(height: 480)
            if dark {
                RadialGradient(
                    colors: [Color.accentColor.opacity(0.08), .clear],
                    center: UnitPoint(x: 0.5, y: 0.35),
                    startRadius: 10,
                    endRadius: 300
                )
                .frame(height: 620)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
