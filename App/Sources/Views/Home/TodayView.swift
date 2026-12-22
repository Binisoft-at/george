import SwiftUI
import BinisoftKit
import SwiftData
import TipKit
import GeorgeCore

/// Home in at most five blocks: the hero (what to do now – or the first-run checklist), What's New
/// when there is something, This Week, energy and recovery at a glance, and the recent workouts. The
/// date and how the week stands are in the subtitle. Everything comes from cached store reads.
struct TodayView: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(HealthKitManager.self) private var health
    /// 840 pt or wider (Mac, iPad): two columns. Read from the screen's width.
    @State private var isWide = PlatformInfo.isMac

    var body: some View {
        // Saved changes (workouts, templates) move the revision; a running workout's sets don't, so
        // Today isn't fetched and laid out again on every tick.
        let _ = store.revision
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                banners
                if isWide {
                    // Mac and iPad: what to do on the left, how you're doing on the right.
                    HStack(alignment: .top, spacing: Space.l) {
                        VStack(alignment: .leading, spacing: Space.l) {
                            TodayHeroBlock().reveal(0)
                            WeekAgendaCard(expanded: true).reveal(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: Space.l) {
                            TodayGlanceRow().reveal(1)
                            WhatsNewCard().reveal(2)
                            recentBlock.reveal(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    VStack(alignment: .leading, spacing: Space.l) {
                        TodayHeroBlock().reveal(0)
                        WhatsNewCard().reveal(1)
                        WeekAgendaCard().reveal(1)
                        TodayGlanceRow().reveal(2)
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
        #endif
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
        .onChange(of: health.latestBodyMassKg, initial: true) { _, mass in
            store.healthBodyMassKg = mass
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
                            Text(workout.name).font(.subheadline.weight(.semibold))
                            Text("\(workout.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) · \(Format.minutes(workout.durationSeconds)) · Apple Health")
                                .font(.caption)
                                .foregroundStyle(.secondary)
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
                .foregroundStyle(isToday ? Tone.selectedLabel.opacity(0.8) : Color.secondary)
            Text(date.formatted(.dateTime.day()))
                .font(.system(.headline, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(isToday ? Tone.selectedLabel : Color.primary)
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
