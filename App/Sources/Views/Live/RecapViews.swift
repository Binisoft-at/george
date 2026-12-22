import SwiftUI
import BinisoftKit
import GeorgeCore

/// Everything the finish screen, the workout overview and the share card show about one workout.
struct WorkoutRecap: Identifiable, Equatable {
    struct Highlight: Identifiable, Equatable {
        var id: String { name }
        let name: String
        let detail: String
    }

    let id: UUID
    let title: String
    let date: Date
    let kind: WorkoutKind
    let duration: Double
    let completedSets: Int
    let totalSets: Int
    /// Working volume (no warm-ups, × 2 for each-side moves) – the number Progress and the exercise chart show.
    let volumeKg: Double
    /// Done sets without warm-ups (the share card's "SETS", like Progress).
    let workingSets: Int
    /// Done cardio phases: the share card shows them instead of "0 SETS" for a workout of phases only.
    let donePhases: Int
    let energyKcal: Double
    /// Measured (Apple Health, from the Watch) rather than George's estimate.
    let energyIsMeasured: Bool
    let averageHeartRate: Double?
    let effort: Int
    let energyBefore: Int
    let records: [PersonalRecord]
    let muscleSets: [MuscleGroup: Double]
    let highlights: [Highlight]
    let streakWeeks: Int
    let weekDays: Int
    let weekGoal: Int
    let unit: WeightUnit

    var completion: Double { Double(completedSets) / Double(max(1, totalSets)) }

    /// The calories as shown ("406 kcal", or "≈318 kcal" for George's estimate); nil without any.
    var energy: EnergyDisplay? { energyKcal > 0 ? EnergyDisplay(kcal: energyKcal, isMeasured: energyIsMeasured) : nil }

    /// The best line for the top: a record beats a full workout beats "stopped early".
    var headline: String {
        if !records.isEmpty { return records.count == 1 ? "New personal record" : "\(records.count) new personal records" }
        if completedSets >= totalSets && totalSets > 0 { return "Every set done" }
        if (1...2).contains(energyBefore) { return "Showed up on a low day" }
        return "Workout done"
    }

    var subline: String {
        if (1...2).contains(energyBefore) {
            // Praise for showing up and adjusting, never for pushing through.
            return "You started at “\(EnergyEntry.label(for: energyBefore))” and still logged \(completedSets) sets."
        }
        if streakWeeks >= 2 { return "\(streakWeeks)-week streak." }
        return "\(completedSets) sets in \(Format.minutes(duration))."
    }

    /// The same words as Progress → Records (e1RM rounded in the display unit).
    func recordText(_ record: PersonalRecord) -> String {
        record.detail(unit: unit)
    }

    @MainActor
    static func make(session: WorkoutSession, store: GeorgeStore, muscles: MuscleAnalytics, health: HealthKitManager,
                     records: [PersonalRecord]? = nil, energyKcal: Double? = nil, averageHeartRate: Double? = nil) -> WorkoutRecap {
        let content = session.content
        let record = session.record()
        // The shared history index (kept between changes of the log), not a fresh decode of every workout.
        let found = records ?? StatsEngine.newRecords(in: record, comparedTo: SessionHistory.shared.records(store))
        // Kept on this device for the whole workout (none for one part of a continued one).
        let metrics = store.measuredNumbers(for: session)
        // The streak as of when this workout ended – an old workout doesn't show today's streak.
        let streak = store.streakSummary(healthEntries: health.externalWorkouts, now: session.endedAt ?? session.date)
        // Exercises only: cardio phases are summed up by the cardio recap, not listed as highlights.
        let highlights: [Highlight] = content.exerciseItems
            .filter { $0.completedSets > 0 }
            .map { item -> (WorkoutItem, Double) in
                let volume = item.sets.filter(\.isDone).reduce(0.0) { $0 + Double($1.effectiveReps ?? 0) * ($1.effectiveWeight ?? 0) }
                return (item, volume)
            }
            .sorted { $0.1 > $1.1 }
            .prefix(4)
            .map { item, _ in
                let top = item.sets.filter(\.isDone).max { ($0.effectiveWeight ?? 0, $0.effectiveReps ?? 0) < ($1.effectiveWeight ?? 0, $1.effectiveReps ?? 0) }
                let best = top.map { $0.label(mode: item.mode, unit: store.unit) } ?? ""
                // A bodyweight set's label is its bare count: "best 8 reps", not "best 8".
                let bestText = !best.isEmpty && best.allSatisfy(\.isNumber) ? (best == "1" ? "1 rep" : "\(best) reps") : best
                let sets = item.completedSets == 1 ? "1 set" : "\(item.completedSets) sets"
                return Highlight(name: item.name, detail: bestText.isEmpty ? sets : "\(sets) · best \(bestText)")
            }
        // Measured on this device (Watch) when there is a value, else George's estimate – the same
        // numbers the workout's tiles, the lists and Today show. The values passed in (the finish
        // screen) count until stored ones exist: the watch's final numbers may have replaced them
        // since Finish (also the whole of a continued workout).
        let heartRate = metrics?.averageHeartRate ?? averageHeartRate
        let measuredEnergy = metrics?.activeEnergy ?? 0
        let shownEnergy = EnergyDisplay.choose(measured: measuredEnergy, estimated: session.energyKcal)
        let energy = measuredEnergy > 0 ? measuredEnergy : (energyKcal ?? shownEnergy?.kcal ?? 0)
        let energyIsMeasured = measuredEnergy > 0
        return WorkoutRecap(
            id: session.id, title: session.title, date: session.startedAt ?? session.date, kind: session.kind,
            duration: session.durationSeconds, completedSets: content.completedSets, totalSets: content.totalSets,
            volumeKg: content.workingVolumeKg(workoutKind: session.kind), workingSets: content.workingSets, donePhases: content.donePhases,
            energyKcal: energy,
            energyIsMeasured: energyIsMeasured,
            averageHeartRate: (heartRate ?? 0) > 0 ? heartRate : nil,
            effort: session.effort, energyBefore: session.energyBefore, records: found,
            muscleSets: muscles.plannedSets(content, completedOnly: true, kind: session.kind),
            highlights: Array(highlights), streakWeeks: streak.currentWeeks,
            weekDays: streak.thisWeek.effectiveDays, weekGoal: streak.thisWeek.goal, unit: store.unit
        )
    }
}

// MARK: - Hero

/// The big top of a recap: ring of sets done, headline, the sets.
struct RecapHero: View {
    let recap: WorkoutRecap
    var animated = true
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Gold for a record; otherwise the accent, which marks "done".
    private var ringTint: Color {
        recap.records.isEmpty ? Tone.accent : Tone.record
    }

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                ProgressRing(progress: recap.completion * shown, tint: ringTint, lineWidth: 12)
                VStack(spacing: 0) {
                    Image(systemName: recap.records.isEmpty ? "checkmark.seal.fill" : "trophy.fill")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(ringTint.gradient)
                        .accessibilityHidden(true)
                    Text("\(Int((Double(recap.completedSets) * shown).rounded()))/\(recap.totalSets)")
                        .font(.headline)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("sets")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
            }
            .frame(width: 140, height: 140)
            Text(recap.headline)
                .font(.heroTitle)
                .foregroundStyle(Ink.primary)
                .multilineTextAlignment(.center)
            Text(recap.subline)
                .font(.subheadline)
                .foregroundStyle(Ink.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            guard animated && !reduceMotion else { shown = 1; return }
            withAnimation(.easeOut(duration: 0.6)) { shown = 1 }
        }
    }
}

// MARK: - Share card

/// The share picture's look: George's deep orange, the handbook's navy, or light paper. The raw
/// values are 1.5's, so a style chosen then stays chosen.
enum ShareCardStyle: String, CaseIterable, Identifiable {
    case ember, midnight, clean
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ember: "Orange"
        case .midnight: "Navy"
        case .clean: "Light"
        }
    }
}

/// Feed post (4:5) or story (9:16).
enum ShareCardFormat: String, CaseIterable, Identifiable {
    case post, story
    var id: String { rawValue }
    var title: String { self == .post ? "Post 4:5" : "Story 9:16" }
    /// Points; rendered at 3× → 1080 × 1350 / 1080 × 1920 pixels.
    var size: CGSize { self == .post ? CGSize(width: 360, height: 450) : CGSize(width: 360, height: 640) }
}

/// The workout as a picture for Messages, Instagram & co. Only takes plain data, so it renders
/// off-screen with `ImageRenderer`. One colour family per style (George's orange, the navy, light
/// paper; gold only for records, the flame only for the streak), numbers big, everything else
/// quiet. Every word keeps at least 4.5 : 1 on its ground; the brand orange is never text.
struct ShareCardView: View {
    let recap: WorkoutRecap
    var style: ShareCardStyle = .ember
    var format: ShareCardFormat = .post

    private var dark: Bool { style != .clean }

    /// Titles and numbers.
    private var primary: Color {
        switch style {
        case .ember: .white
        case .midnight: BrandPalette.snow
        case .clean: BrandPalette.ink
        }
    }

    /// Captions and the date: white at 88 % on the deep orange (4.9 : 1 and up), the handbook's
    /// secondary on navy and on paper.
    private var secondary: Color {
        switch style {
        case .ember: .white.opacity(0.88)
        case .midnight: BrandPalette.mist
        case .clean: BrandPalette.slate
        }
    }

    /// The headline and the stat captions: blush on the orange, peach on navy, deep orange on paper.
    private var accent: Color {
        switch style {
        case .ember: BrandPalette.blush
        case .midnight: BrandPalette.peachText
        case .clean: BrandPalette.deep
        }
    }

    private var hairline: Color { dark ? .white.opacity(0.16) : BrandPalette.ink.opacity(0.1) }

    /// Behind the stats row: a darker band on the orange (the words gain contrast), a faint lift on
    /// navy, the headband's cream on paper.
    private var panel: Color {
        switch style {
        case .ember: .black.opacity(0.14)
        case .midnight: .white.opacity(0.06)
        case .clean: BrandPalette.cream
        }
    }

    /// The trophy: gold on the orange and navy, a deeper gold on paper (3 : 1 and up).
    private var trophy: Color { style == .clean ? Color(hex: "#B07D00") : BrandPalette.gold }

    /// A record's number: gold words where gold reads (navy, paper), white on the orange.
    private var recordWords: Color {
        switch style {
        case .ember: .white
        case .midnight: BrandPalette.gold
        case .clean: BrandPalette.goldOnPaper
        }
    }

    /// The streak's flame: its own orange-red, a lighter glow on the orange ground.
    private var flame: Color { style == .ember ? Tone.flameGlow : Tone.flame }

    var body: some View {
        let maxSets = max(1, recap.muscleSets.values.max() ?? 1)
        VStack(alignment: .leading, spacing: format == .story ? 22 : 16) {
            header
            VStack(alignment: .leading, spacing: 4) {
                Text(recap.title)
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(primary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                Text(recap.headline)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
            }
            statsRow
            HStack(alignment: .center, spacing: 14) {
                BodyMapPair(fill: { group in
                    let t = (recap.muscleSets[group] ?? 0) / maxSets
                    switch style {
                    case .ember: return BrandPalette.muscleOnEmber(t)
                    case .midnight: return BrandPalette.muscleOnDark(t)
                    case .clean: return BrandPalette.muscleOnLight(t)
                    }
                }, spacing: 4, base: bodyBase)
                .frame(height: format == .story ? 200 : 150)
                VStack(alignment: .leading, spacing: 7) {
                    Text("TOP LIFTS")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(secondary)
                    ForEach(recap.highlights.prefix(format == .story ? 4 : 3)) { highlight in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(highlight.name)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Text(highlight.detail)
                                .font(.caption2)
                                .foregroundStyle(secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let record = recap.records.first {
                HStack(spacing: 8) {
                    Image(systemName: "trophy.fill")
                        .foregroundStyle(trophy)
                    Text("PR · \(record.exerciseName)")
                        .foregroundStyle(primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(recap.recordText(record))
                        .foregroundStyle(recordWords)
                        .monospacedDigit()
                }
                .font(.subheadline.weight(.bold))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(BrandPalette.gold.opacity(style == .clean ? 0.18 : 0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            Spacer(minLength: 0)
            footer
        }
        .padding(26)
        .frame(width: format.size.width, height: format.size.height, alignment: .topLeading)
        .background(background)
        .environment(\.colorScheme, dark ? .dark : .light)
    }

    /// The body's own colour: a darker orange on the orange, the navy body on navy, the light one on paper.
    private var bodyBase: Color? {
        switch style {
        case .ember: return BrandPalette.bodyOnEmber
        case .midnight: return BrandPalette.bodyOnDark
        case .clean: return nil
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            // George's tile is the mark – the same in every presence, like the app icon.
            BuddyAvatar(height: 30)
            Text("GEORGE")
                .font(.caption.weight(.heavy))
                .tracking(2)
                .foregroundStyle(primary)
            Spacer()
            Text(recap.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)).uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(1)
                .foregroundStyle(secondary)
        }
    }

    private var statsRow: some View {
        HStack(spacing: 0) {
            stat(Format.minutes(recap.duration), "TIME")
            divider
            if recap.workingSets == 0 && recap.donePhases > 0 {
                stat("\(recap.donePhases)", recap.donePhases == 1 ? "PHASE" : "PHASES")
            } else {
                stat("\(recap.workingSets)", "SETS")
            }
            if recap.volumeKg > 0 {
                divider
                stat(RowFormat.volume(recap.volumeKg, unit: recap.unit), "LIFTED")
            } else if let energy = recap.energy {
                divider
                stat(energy.number, "KCAL")
            }
        }
        .padding(.vertical, 12)
        .background(panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var divider: some View {
        Rectangle().fill(hairline).frame(width: 1, height: 34)
    }

    private func stat(_ value: String, _ caption: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(primary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(caption)
                .font(.caption2.weight(.heavy))
                .tracking(1)
                .foregroundStyle(accent)
        }
        .frame(maxWidth: .infinity)
    }

    private var footer: some View {
        HStack {
            if recap.streakWeeks > 0 {
                Label {
                    Text("\(recap.streakWeeks)-week streak").foregroundStyle(primary)
                } icon: {
                    Image(systemName: "flame.fill").foregroundStyle(flame)
                }
            }
            Spacer()
            Text(BuddyCopy.role)
                .foregroundStyle(secondary)
        }
        .font(.caption.weight(.semibold))
    }

    /// The one gradient: George's orange or the navy with a soft brand glow where nothing is read
    /// on its brightest part, or paper with a cream corner.
    @ViewBuilder
    private var background: some View {
        switch style {
        case .ember:
            ZStack {
                LinearGradient(colors: [BrandPalette.deep, BrandPalette.burnt], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [BrandPalette.brand.opacity(0.35), .clear], center: .bottomLeading, startRadius: 10, endRadius: 300)
            }
        case .midnight:
            ZStack {
                LinearGradient(colors: [BrandPalette.navy, BrandPalette.navyCard], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [BrandPalette.brand.opacity(0.28), .clear], center: .topTrailing, startRadius: 10, endRadius: 320)
            }
        case .clean:
            ZStack {
                Color.white
                RadialGradient(colors: [BrandPalette.cream, .white.opacity(0)], center: .topTrailing, startRadius: 10, endRadius: 340)
            }
        }
    }
}

/// Renders the share card and offers it through the share sheet.
struct ShareRecapButton: View {
    let recap: WorkoutRecap
    /// Full width and tall; false: a compact button.
    var prominent = true
    /// Clear glass instead of a tinted fill: the finish screen, where Done is the one accent.
    var secondary = false
    @State private var showPreview = false

    var body: some View {
        if secondary {
            button.buttonStyle(.glass)
        } else {
            button.buttonStyle(.glassProminent)
        }
    }

    private var button: some View {
        Button {
            showPreview = true
        } label: {
            Label("Share", systemImage: "square.and.arrow.up")
                .font(.headline)
                // The ink on clear glass; the label colour of an accent fill on the tinted one.
                .foregroundStyle(secondary ? Ink.primary : Tone.onAccent)
                .frame(maxWidth: prominent ? .infinity : nil, minHeight: prominent ? 44 : nil)
        }
        .sheet(isPresented: $showPreview) {
            ShareCardSheet(recap: recap)
                .presentationDetents([.large])
        }
    }
}

/// Pick format and style, see the picture, share it.
struct ShareCardSheet: View {
    let recap: WorkoutRecap
    @Environment(\.dismiss) private var dismiss
    @AppStorage("shareCardStyle") private var styleRaw = ShareCardStyle.ember.rawValue
    @AppStorage("shareCardFormat") private var formatRaw = ShareCardFormat.post.rawValue
    @State private var image: Image?

    private var style: ShareCardStyle { ShareCardStyle(rawValue: styleRaw) ?? .ember }
    private var format: ShareCardFormat { ShareCardFormat(rawValue: formatRaw) ?? .post }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Format", selection: $formatRaw) {
                        ForEach(ShareCardFormat.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Style", selection: $styleRaw) {
                        ForEach(ShareCardStyle.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    ShareCardView(recap: recap, style: style, format: format)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .shadow(color: .black.opacity(0.18), radius: 20, y: 10)
                        .scaleEffect(format == .story ? 0.82 : 0.92)
                        .frame(height: format.size.height * (format == .story ? 0.82 : 0.92))
                        .accessibilityElement(children: .combine)
                    if let image {
                        ShareLink(item: image, preview: SharePreview(recap.title, image: image)) {
                            Label("Share Picture", systemImage: "square.and.arrow.up")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .onAccentLabel()
                        }
                        .primaryActionStyle()
                    } else {
                        ProgressView()
                    }
                    Text("Only what's on the picture is shared – no account, no link to your data.")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
            }
            .groundedListBackground()
            .navigationTitle("Share Workout")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: styleRaw + formatRaw) { image = render() }
        }
        .macSheet(width: 560, height: 760)
    }

    @MainActor
    private func render() -> Image? {
        let renderer = ImageRenderer(content: ShareCardView(recap: recap, style: style, format: format))
        renderer.scale = 3
        #if os(iOS)
        return renderer.uiImage.map { Image(uiImage: $0) }
        #else
        return renderer.nsImage.map { Image(nsImage: $0) }
        #endif
    }
}

// MARK: - Overview section for a finished workout

/// Top of a finished workout's page: ring, headline, body map and records (Share is in the toolbar).
struct RecapOverviewSection: View {
    let session: WorkoutSession
    /// True under the page's own hero (a finished workout's `DetailHero`): no second ring and headline.
    var belowHero = false
    @Environment(GeorgeStore.self) private var store
    @Environment(MuscleAnalytics.self) private var muscles
    @Environment(HealthKitManager.self) private var health
    /// Built once per change of the workout, not on every redraw (it reads the whole history).
    @State private var recap: WorkoutRecap?
    @Environment(\.colorScheme) private var scheme
    /// An older workout opens on one compact row; "Show recap" brings the full one back.
    @State private var showsRecap = false

    /// What the recap is built from. Not the stored workout itself: a typed number that isn't done
    /// yet changes nothing here. The revision brings the rest (records of others, a finished edit).
    private struct RecapKey: Hashable {
        var revision: Int
        var doneSets: Int
        var volumeKg: Double
        var status: String
        var endedAt: Date?
        var effort: Int
        var energyKcal: Double
        var title: String
    }

    private var recapKey: RecapKey {
        RecapKey(revision: store.revision, doneSets: session.doneSetCount, volumeKg: session.volumeKg,
                 status: session.statusRaw, endedAt: session.endedAt, effort: session.effort,
                 energyKcal: session.energyKcal, title: session.title)
    }

    /// The celebration belongs to the day of the workout – opened later, the sets come first.
    private var finishedToday: Bool {
        store.calendar.isDateInToday(session.endedAt ?? session.date)
    }

    var body: some View {
        Section {
            if let recap {
                if belowHero && !hasDetail(recap) {
                    // Under the page's hero with no muscles or records: nothing left to show, not an empty card.
                    EmptyView()
                } else if finishedToday {
                    content(recap)
                } else {
                    compact(recap)
                    if showsRecap { content(recap) }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: finishedToday ? 120 : 44)
            }
        }
        .task(id: recapKey) {
            recap = WorkoutRecap.make(session: session, store: store, muscles: muscles, health: health)
        }
    }

    /// "12/14 sets · 52 min · ≈318 kcal" and Show recap – for a workout finished before today. Under
    /// the page's own hero it names what the recap holds instead: the hero already has time, sets
    /// and volume. Share is in the page's toolbar: no accent fill on a finished workout.
    private func compact(_ recap: WorkoutRecap) -> some View {
        Button {
            withAnimation(.snappy) { showsRecap.toggle() }
        } label: {
            HStack(spacing: 12) {
                // The workout's own colour for the done seal: the one accent stays for actions.
                Image(systemName: recap.records.isEmpty ? "checkmark.seal.fill" : "trophy.fill")
                    .font(.title3)
                    .foregroundStyle(recap.records.isEmpty ? Color(hex: session.displayColorHex) : Tone.record)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(belowHero ? detailLine(recap) : summaryLine(recap))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(2)
                    Text(showsRecap ? "Hide recap" : "Show recap")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Ink.secondary)
                    .rotationEffect(.degrees(showsRecap ? 0 : -90))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(showsRecap ? "Hides the recap" : "Shows the recap")
    }

    /// What the recap adds below the page's own hero: the muscle map and the records.
    private func hasDetail(_ recap: WorkoutRecap) -> Bool {
        !recap.muscleSets.isEmpty || !recap.records.isEmpty
    }

    /// Under the page's hero, what Show recap opens: "2 records · Muscles worked".
    private func detailLine(_ recap: WorkoutRecap) -> String {
        var parts: [String] = []
        if !recap.records.isEmpty { parts.append(recap.records.count == 1 ? "1 record" : "\(recap.records.count) records") }
        if !recap.muscleSets.isEmpty { parts.append("Muscles worked") }
        return parts.joined(separator: " · ")
    }

    private func summaryLine(_ recap: WorkoutRecap) -> String {
        var parts = ["\(recap.completedSets)/\(recap.totalSets) sets"]
        if recap.duration > 0 { parts.append(Format.minutes(recap.duration)) }
        if let energy = recap.energy { parts.append(energy.text) }
        return parts.joined(separator: " · ")
    }

    private func content(_ recap: WorkoutRecap) -> some View {
            VStack(spacing: 16) {
                if !belowHero {
                    RecapHero(recap: recap, animated: false)
                }
                if !recap.muscleSets.isEmpty {
                    WorkoutMuscleMap(sets: recap.muscleSets, title: "Muscles worked",
                                     palette: scheme == .dark ? BrandPalette.muscleOnDark : BrandPalette.muscleOnLight)
                }
                if !recap.records.isEmpty {
                    ForEach(recap.records) { record in
                        HStack {
                            Image(systemName: "trophy.fill").foregroundStyle(Tone.record)
                            Text(record.exerciseName)
                            Spacer()
                            Text(recap.recordText(record)).fontWeight(.semibold).monospacedDigit()
                        }
                        .font(.subheadline)
                    }
                }
            }
            .padding(.vertical, 8)
    }
}

// MARK: - Cardio recap

/// After a run of cardio phases: what was done ("30:05 · 4 of 4 phases · 4/4 hard") against the
/// planned minutes (shown as planned – never as measured zone minutes), and an optional "Add details"
/// (watts, resistance, cadence, heart rate, RPE). Nothing here is ever asked for. Shown on the live
/// phase page and on the finish screen; the caller gives it its card background.
struct CardioRecapCard: View {
    let steps: [PhaseStep]
    /// The workout the phases are in, and how a change to it is saved (live: through the controller;
    /// the finish screen: into the stored workout).
    let content: WorkoutContent
    let edit: ((inout WorkoutContent) -> Void) -> Void
    @State private var showDetails = false

    var body: some View {
        let sets = steps.compactMap { content.set(id: $0.setID) }
        VStack(alignment: .leading, spacing: 10) {
            heading(sets)
                .font(.headline)
                .foregroundStyle(Tone.accent)
            Text(summary(sets))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Text("Planned \(Format.minutes(Double(steps.reduce(0) { $0 + $1.seconds })))")
                .font(.caption)
                .foregroundStyle(Ink.secondary)
            if sets.contains(where: { $0.isDone || $0.outcome == .stopped }) {
                Button {
                    showDetails = true
                } label: {
                    Label(sets.contains { $0.cardio != nil || $0.rpe != nil } ? "Edit Details" : "Add Details (optional)",
                          systemImage: "square.and.pencil")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.georgeSecondary(.rounded))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $showDetails) {
            CardioDetailsSheet(steps: steps, content: content, edit: edit)
        }
    }

    /// Honest about how it ended: done only when every phase was done; skipped or stopped phases
    /// make it "ended early", none that ran "skipped".
    private func heading(_ sets: [WorkoutSet]) -> Label<Text, Image> {
        if !sets.isEmpty && sets.allSatisfy(\.isDone) { return Label("Cardio done", systemImage: "checkmark.seal.fill") }
        if sets.contains(where: { $0.isDone || ($0.outcome == .stopped && ($0.seconds ?? 0) > 0) }) {
            return Label("Cardio ended early", systemImage: "stop.circle")
        }
        return Label("Cardio skipped", systemImage: "forward.circle")
    }

    /// "30:05 · 4 of 4 phases · 4/4 hard".
    private func summary(_ sets: [WorkoutSet]) -> String {
        let seconds = zip(steps, sets).reduce(0) { total, pair in
            if pair.1.isDone { return total + (pair.1.seconds ?? pair.0.seconds) }
            return total + (pair.1.outcome == .stopped ? (pair.1.seconds ?? 0) : 0)
        }
        var parts = [Format.clock(seconds), "\(sets.filter(\.isDone).count) of \(steps.count) phases"]
        let hard = zip(steps, sets).filter { $0.0.kind.isHard }
        if !hard.isEmpty { parts.append("\(hard.filter { $0.1.isDone }.count)/\(hard.count) hard") }
        return parts.joined(separator: " · ")
    }
}

/// Optional extras of the phases just done: for every hard phase at once (every phase without hard
/// ones) or one phase. Saved on the phase sets (`cardio`, `rpe`).
struct CardioDetailsSheet: View {
    let steps: [PhaseStep]
    let content: WorkoutContent
    let edit: ((inout WorkoutContent) -> Void) -> Void
    @Environment(\.dismiss) private var dismiss
    /// nil: every hard phase (every phase when there are no hard ones).
    @State private var target: UUID?
    @State private var watts: Double?
    @State private var resistance = ""
    @State private var cadence: Double?
    @State private var heartRate: Double?
    @State private var rpe: Double?

    var body: some View {
        NavigationStack {
            GroundedForm {
                Section {
                    Picker("For", selection: $target) {
                        Text(worked.contains { $0.kind.isHard } ? "All hard phases" : "All phases").tag(UUID?.none)
                        ForEach(worked, id: \.setID) { step in
                            Text(label(step)).tag(Optional(step.setID))
                        }
                    }
                } footer: {
                    Text("Optional – the workout counts without any of this.")
                }
                Section("Details") {
                    LabeledContent("Watts") { NumberField(placeholder: "—", value: $watts) }
                    LabeledContent("Resistance or level") {
                        TextField("—", text: $resistance)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 140)
                    }
                    LabeledContent("Cadence (rpm)") { NumberField(placeholder: "—", value: $cadence, allowsDecimal: false) }
                    LabeledContent("Heart rate (bpm)") { NumberField(placeholder: "—", value: $heartRate, allowsDecimal: false) }
                    LabeledContent("RPE (1–10)") { NumberField(placeholder: "—", value: $rpe) }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Cardio Details")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear(perform: load)
            .onChange(of: target) { _, _ in load() }
        }
        .macSheet(width: 460, height: 560)
    }

    /// The phases that ran: done or stopped.
    private var worked: [PhaseStep] {
        steps.filter { step in
            guard let set = content.set(id: step.setID) else { return false }
            return set.isDone || set.outcome == .stopped
        }
    }

    private var targets: [UUID] {
        if let target { return [target] }
        let hard = worked.filter { $0.kind.isHard }
        return (hard.isEmpty ? worked : hard).map(\.setID)
    }

    /// "Hard · 2/4 · 0:16–0:20".
    private func label(_ step: PhaseStep) -> String {
        var parts = [step.title]
        if let round = step.round, let count = step.roundCount, count > 1 { parts.append("\(round)/\(count)") }
        parts.append("\(Format.clock(step.offset))–\(Format.clock(step.offset + step.seconds))")
        return parts.joined(separator: " · ")
    }

    /// What the first phase of the choice has already.
    private func load() {
        let set = targets.first.flatMap { content.set(id: $0) }
        watts = set?.cardio?.watts
        resistance = set?.cardio?.resistance ?? ""
        cadence = set?.cardio?.cadence.map(Double.init)
        heartRate = set?.cardio?.heartRate.map(Double.init)
        rpe = set?.rpe
    }

    private func save() {
        let trimmed = resistance.trimmingCharacters(in: .whitespacesAndNewlines)
        // Whole numbers in a sensible range only (a mistyped huge number must not crash the conversion).
        func whole(_ value: Double?) -> Int? { value.flatMap { $0 > 0 && $0 < 1_000 ? Int($0.rounded()) : nil } }
        let actuals = CardioActuals(watts: watts.flatMap { $0 > 0 ? $0 : nil }, resistance: trimmed.isEmpty ? nil : trimmed,
                                    cadence: whole(cadence), heartRate: whole(heartRate))
        let effort = rpe.map { min(10, max(1, $0)) }
        let ids = targets
        edit { workout in
            for id in ids {
                workout.updateSet(id: id) { set in
                    set.cardio = actuals.isEmpty ? nil : actuals
                    set.rpe = effort
                }
            }
        }
    }
}
