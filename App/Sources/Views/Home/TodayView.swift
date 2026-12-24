import SwiftUI
import BinisoftKit
import SwiftData
import TipKit
import GeorgeCore

/// Home: the hero (what to do now – or the first-run checklist), What's New when there is something,
/// This Week, George AI's coach card, the partners' week (only with a circle), energy and recovery at a
/// glance, the fitness score and the recent workouts. The date and how the week stands are in the
/// subtitle. Everything comes from cached store reads.
struct TodayView: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(HealthKitManager.self) private var health
    /// 840 pt or wider (Mac, iPad): two columns. Read from the screen's width.
    @State private var isWide = PlatformInfo.isMac
    /// George AI's card: where `-DemoScreen today-cards` scrolls to, so the 2.0 cards below the
    /// fold (George AI, partners, the glance, the fitness score) get a screenshot of their own.
    static let cardsAnchor = "today-cards"

    var body: some View {
        // Saved changes (workouts, templates) move the revision; a running workout's sets don't, so
        // Today isn't fetched and laid out again on every tick.
        let _ = store.revision
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    banners
                    if isWide {
                        // Mac and iPad: what to do on the left, how you're doing on the right.
                        HStack(alignment: .top, spacing: Space.l) {
                            VStack(alignment: .leading, spacing: Space.l) {
                                TodayHeroBlock().reveal(0)
                                WeekAgendaCard(expanded: true).reveal(1)
                                CoachTodayCard().reveal(2)
                                    .id(Self.cardsAnchor)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: .leading, spacing: Space.l) {
                                TodayGlanceRow().reveal(1)
                                FitnessScoreCard(onOpen: { router.show(.fitness) }).reveal(2)
                                WhatsNewCard().reveal(2)
                                PartnerTodayCard { _ in router.show(.partners) }.reveal(2)
                                recentBlock.reveal(2)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: Space.l) {
                            TodayHeroBlock().reveal(0)
                            WhatsNewCard().reveal(1)
                            WeekAgendaCard().reveal(1)
                            CoachTodayCard().reveal(2)
                                .id(Self.cardsAnchor)
                            PartnerTodayCard { _ in router.show(.partners) }.reveal(2)
                            TodayGlanceRow().reveal(2)
                            FitnessScoreCard(onOpen: { router.show(.fitness) }).reveal(3)
                            recentBlock.reveal(3)
                        }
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
            #if os(iOS)
            .navigationSubtitle(subtitle)
            // The Mac sidebar has its own Create menu.
            .toolbar {
                // George AI's coach (⌘J is Go → Ask George…).
                ToolbarItem(placement: .georgeTrailing) {
                    CoachToolbarButton()
                }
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
            #endif
            .refreshable {
                await health.refresh()
                await health.loadSignals()
                store.bump()
            }
            .onChange(of: health.latestBodyMassKg, initial: true) { _, mass in
                store.healthBodyMassKg = mass
            }
            .task { await scrollToCardsInDemo(proxy) }
        }
    }

    /// `-DemoScreen today-cards` only: George AI's card at the top. Twice – once the cards are laid
    /// out, and again once the reveal and the cards above it have settled.
    private func scrollToCardsInDemo(_ proxy: ScrollViewProxy) async {
        let launch = LaunchOptions.current
        guard launch.isDemo, launch.screen == "today-cards" else { return }
        for _ in 0..<2 {
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            guard !Task.isCancelled else { return }
            proxy.scrollTo(Self.cardsAnchor, anchor: .top)
        }
    }

    /// "Thu 17 Dec · 2 of 3 days".
    private var subtitle: String {
        let date = Date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return "\(date) · \(store.weekStatusLine(healthEntries: health.externalWorkouts).short)"
    }

    // MARK: Blocks

    /// A workout left running for hours, saving or syncing that doesn't work: above the hero, compact
    /// – and no room at all while all is well.
    @ViewBuilder
    private var banners: some View {
        #if os(iOS)
        // The Mac shows sync problems at the bottom of the sidebar.
        SyncHealthBanner()
        #endif
        StillTrainingBanner()
        #if os(macOS)
        // The Mac's Today has no subtitle under its title: the date and the week as an eyebrow.
        Eyebrow(text: subtitle)
            .padding(.horizontal, Space.xxs)
            .padding(.bottom, Space.s)
        #endif
    }

    /// The last three workouts, then up to two from Apple Health; See All opens History.
    @ViewBuilder
    private var recentBlock: some View {
        let recent = store.recentPerformedCached(limit: 3)
        let healthWorkouts = recentHealthWorkouts
        if !recent.isEmpty || !healthWorkouts.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                CardHeader(title: "Recent") {
                    Button {
                        router.show(.allSessions)
                    } label: {
                        HStack(spacing: Space.xxs) {
                            Text("See All")
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .accessibilityHidden(true)
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .tint(.accentColor)
                }
                .padding(.horizontal, Space.m)
                .padding(.top, Space.xxs)
                ForEach(recent) { session in
                    Divider().padding(.leading, Space.m)
                    Button {
                        router.open(.session(session.id))
                    } label: {
                        SessionRow(session: session)
                            .padding(.horizontal, Space.m)
                            .padding(.vertical, Space.xs)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                // Tennis, runs, classes from Apple Health (read-only; they count toward recovery).
                ForEach(healthWorkouts) { workout in
                    Divider().padding(.leading, Space.m)
                    HStack(spacing: Space.s) {
                        IconTile(symbol: "heart.fill", tint: .pink, size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(workout.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Ink.primary)
                            Text("\(workout.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) · \(Format.minutes(workout.durationSeconds)) · Apple Health")
                                .font(.caption)
                                .foregroundStyle(Ink.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Space.m)
                    .padding(.vertical, Space.xs)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.bottom, Space.xxs)
            .surface(Radius.card)
        }
    }

    /// Other workouts from Apple Health in the last three days (at most two).
    private var recentHealthWorkouts: [ExternalWorkout] {
        let since = Date().addingTimeInterval(-3 * 86_400)
        return Array(health.healthWorkouts.filter { $0.start >= since }.sorted { $0.start > $1.start }.prefix(2))
    }
}

/// "FRI / 31" calendar badge (Plan Week's days): today inverted in the primary colour, other days on
/// the raised ground – the accent stays the action. Grows with the text size.
struct DayBadge: View {
    let date: Date
    @ScaledMetric(relativeTo: .headline) private var width: CGFloat = 38
    @ScaledMetric(relativeTo: .headline) private var height: CGFloat = 42

    var body: some View {
        let isToday = Calendar.current.isDateInToday(date)
        VStack(spacing: 0) {
            Text(date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font(.caption2.weight(.bold))
                .foregroundStyle(isToday ? Tone.selectedLabel.opacity(0.8) : Ink.secondary)
            Text(date.formatted(.dateTime.day()))
                .font(.system(.headline, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(isToday ? Tone.selectedLabel : Ink.primary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(width: width, height: height)
        .background(
            RoundedRectangle(cornerRadius: width * 0.3, style: .continuous)
                .fill(isToday ? Tone.selected : Ground.raised)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
    }
}

/// The page behind Today, Progress, Create and Welcome: George's calm page ground (`Ground.page`,
/// warm off-white or navy). No brand glow any more – the Unison Buddy handbook keeps large surfaces
/// calm and background gradients to George's illustration.
struct BrandBackdrop: View {
    var body: some View {
        Ground.page
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}
