import SwiftUI
import BinisoftKit
import GeorgeCore

/// George's brand for the finish screen, the share picture and the routine PDF – the Unison Buddy
/// handbook's colours (docs/PLAN-1.6.md §2): George's orange family, the handbook's navy and paper,
/// and gold for records. Decoration and printed matter: in the app itself words and controls take
/// `Ink`, `Tone` and the accent, and the brand orange is never text or a button fill there.
enum BrandPalette {
    // MARK: George's orange

    /// The brand colour: glows, bars and dots – never text (3.8 : 1 on white).
    static let brand = Color(hex: "#D85D30")
    /// George's highlight: soft washes and sparks only.
    static let peach = Color(hex: "#FFB07A")
    /// The deep orange that carries white words (5.9 : 1): printed bands, badges, the Orange share
    /// picture. Also orange words on white paper.
    static let deep = Color(hex: "#AE4018")
    /// One step darker (7.9 : 1 with white): the far end of a deep orange band.
    static let burnt = Color(hex: "#8F3414")
    /// The headband's cream: a light wash; orange words (#AE4018) keep 5.3 : 1 on it.
    static let cream = Color(hex: "#FFF1E6")
    /// Pale peach words on the deep orange (4.9 : 1 and up).
    static let blush = Color(hex: "#FFE6D6")

    // MARK: Navy and paper

    /// The handbook's navy ground and its card.
    static let navy = Color(hex: "#111727")
    static let navyCard = Color(hex: "#1B2438")
    /// Words on navy: primary and secondary (10 : 1 and up).
    static let snow = Color(hex: "#F5F7FC")
    static let mist = Color(hex: "#B8C2D6")
    /// Words on paper: the handbook's ink and its secondary (6.3 : 1 on white).
    static let ink = Color(hex: "#17213B")
    static let slate = Color(hex: "#526078")
    /// The orange action colour on navy (#FFB38C, 8.9 : 1 on the navy card).
    static let peachText = Color(hex: "#FFB38C")

    // MARK: Records

    static let gold = Color(hex: "#FFD15C")
    /// Gold words: a deep gold on light grounds (5.5 : 1 on white), the bright gold on navy.
    static let goldOnPaper = Color(hex: "#8A6100")
    static let recordInk = Color.dynamic(light: "#8A6100", dark: "#FFD15C")

    // MARK: Body maps

    /// A body on a navy ground: the slate a step above the navy card (the body map's own dark
    /// base), muscles a shade lighter – a sculpture, not an X-ray.
    static let bodyOnDark = Color(hex: "#36425C")
    static let restingMuscleOnDark = Color(hex: "#45526E")
    /// The same body on the deep orange share picture: a darker orange, muscles glowing to cream.
    static let bodyOnEmber = Color(hex: "#7E2E11")
    static let restingMuscleOnEmber = Color(hex: "#953A17")

    /// Muscles on a dark ground: a heat ramp from glowing copper to amber-gold, solid.
    static func muscleOnDark(_ t: Double) -> Color {
        guard t > 0 else { return restingMuscleOnDark }
        return mix(Color.RGB(r: 186, g: 78, b: 38), Color.RGB(r: 255, g: 200, b: 98), min(1, max(0, t)), floor: 1)
    }

    /// Muscles on a light ground: pale peach → George's deep orange.
    static func muscleOnLight(_ t: Double) -> Color {
        guard t > 0 else { return Color(hex: "#ECE5DF") }
        return mix(Color.RGB(r: 255, g: 201, b: 168), Color.RGB(r: 174, g: 64, b: 24), min(1, max(0, t)), floor: 1)
    }

    /// Muscles on the deep orange share picture: peach → cream, the busiest the lightest.
    static func muscleOnEmber(_ t: Double) -> Color {
        guard t > 0 else { return restingMuscleOnEmber }
        return mix(Color.RGB(r: 242, g: 135, b: 73), Color.RGB(r: 255, g: 241, b: 230), min(1, max(0, t)), floor: 1)
    }

    private static func mix(_ a: Color.RGB, _ b: Color.RGB, _ t: Double, floor: Double) -> Color {
        Color(red: (a.r + (b.r - a.r) * t) / 255, green: (a.g + (b.g - a.g) * t) / 255, blue: (a.b + (b.b - a.b) * t) / 255)
            .opacity(floor + (1 - floor) * min(1, t * 1.6))
    }
}

extension Color {
    struct RGB {
        let r: Double
        let g: Double
        let b: Double
    }
}

/// George's orange glow behind his figure on the finish screen – the screen's one gradient; the
/// cards below stand on the plain page. Static: nothing loops in the background.
private struct BuddyGlow: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        RadialGradient(
            colors: [BrandPalette.brand.opacity(dark ? 0.30 : 0.20), BrandPalette.peach.opacity(dark ? 0.08 : 0.12), .clear],
            center: .center, startRadius: 4, endRadius: 150
        )
        .frame(width: 320, height: 320)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The finish, once the workout is saved: George with "Your workout is saved." and his one short
/// lift, anything still missing a value, the numbers, how it compares with last time, the template
/// offer, records in gold, the muscles worked and the cool-down – then Share and Done.
///
/// Calm by the handbook (docs/PLAN-1.6.md §3): everything shows at once, on plain cards; the only
/// movement is George's lift after the confirmed save (none in Quiet, with Reduce Motion or with
/// celebrations off). A record is one the saved workout's done sets set (`StatsEngine.newRecords`).
struct FinishCelebrationView: View {
    let summary: LiveWorkoutController.FinishSummary
    @Environment(GeorgeStore.self) private var store
    @Environment(MuscleAnalytics.self) private var muscles
    @Environment(HealthKitManager.self) private var health
    @Environment(Router.self) private var router
    @Environment(LiveWorkoutController.self) private var live
    @Environment(ExerciseLibrary.self) private var library
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Prefs.motivation) private var motivationRaw = MotivationStyle.full.rawValue
    @AppStorage(Prefs.buddyPresence) private var presence: BuddyPresence = .standard
    @State private var templateUpdated = false
    @State private var templateSaved = false
    /// What "Update Template" would change: heavier loads only, and everything (sets, exercises).
    @State private var loadLines: [String] = []
    @State private var allLines: [String] = []
    /// A plan template takes loads only ("Save Loads to Plan", into every week version).
    @State private var loadsOnly = false
    @State private var confirmAllChanges = false
    @State private var templateUndo: (() -> Void)?
    @State private var recap: WorkoutRecap?
    /// The finished workout was found in the store (Finish wrote it before this screen came up).
    @State private var stored = false
    /// The screen has settled (live mode's crossfade into it is over): George's lift waits for it,
    /// so it isn't lost in the transition. The words say "saved" from the start.
    @State private var settled = false
    /// The finished workout and its cardio part's phases once one ran: the cardio recap with the
    /// optional "Add details", saved into the workout.
    @State private var finished = WorkoutContent()
    @State private var cardioSteps: [PhaseStep] = []

    private var motivation: MotivationStyle { MotivationStyle(rawValue: motivationRaw) ?? .full }

    /// The saved workout's id once the save is confirmed: it is in the store and the store's last
    /// save went through. Nil before that or while saving fails – then nothing says "saved" and
    /// George doesn't move.
    private var savedID: UUID? {
        guard stored, store.lastSaveError == nil else { return nil }
        return summary.sessionID
    }

    /// Done sets without their main value (reps, a time or a distance): they can be added or left open.
    private var missingCount: Int { BuddyCopy.setsMissingAValue(in: finished) }

    /// George's review card, for scrolling to it.
    private static let reviewID = "george-review"
    private static let lastTimeID = "finish-last-time"

    /// `-Demo -DemoScreen finish-review`: the demo review is on its card (the screen scrolls to it).
    private var demoReviewWritten: Bool {
        guard let ai, ai.isDemo, LaunchOptions.current.screen == "finish-review" else { return false }
        return ai.review(for: summary.sessionID) != nil
    }

    var body: some View {
        ZStack {
            Ground.page.ignoresSafeArea()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: Space.m) {
                        if let recap {
                            hero(recap)
                                .padding(.bottom, Space.xs)
                            statusCards
                            stats(recap)
                            resultCards(recap)
                            viewWorkoutButton
                            details
                        }
                    }
                    .padding(.horizontal, Space.l)
                    .padding(.top, Space.xs)
                    .padding(.bottom, Space.section)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                // Bars, not insets or an overlay: the cards scroll under them with the system scroll-edge
                // effect, and never under the ✕ (it sat on the review's cards once scrolled).
                .safeAreaBar(edge: .top) { closeBar }
                .safeAreaBar(edge: .bottom) { bottomBar }
                // The demo's finish-review screen shows the review it is named for, with "vs. last time"
                // above it whole, right under the ✕ bar; a real finish stays at the top.
                .task(id: demoReviewWritten) {
                    guard demoReviewWritten else { return }
                    try? await Task.sleep(for: .milliseconds(400))
                    let target = summary.comparison != nil ? Self.lastTimeID : Self.reviewID
                    withAnimation(.snappy) { proxy.scrollTo(target, anchor: .top) }
                }
            }
        }
        .task {
            load()
            try? await Task.sleep(for: .milliseconds(350))
            settled = true
        }
    }

    /// The ✕ at the top right, in a bar of its own.
    private var closeBar: some View {
        HStack {
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(Ink.primary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    // MARK: Parts

    /// George and the saved state, the workout's name, the streak and George's one line.
    private func hero(_ recap: WorkoutRecap) -> some View {
        let saved = savedID != nil
        let symbol = saved ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
        let symbolTint = saved ? Tone.goodText : Tone.badText
        return VStack(spacing: Space.s) {
            if presence.showsFigure {
                // One short lift after the confirmed save – never before, never twice.
                BuddyAvatar(height: presence == .full ? 108 : 88)
                    .completionFeedback(trigger: settled && motivation != .off ? savedID : nil)
                    .background { BuddyGlow() }
                    .padding(.bottom, Space.xxs)
            } else {
                // Quiet: the plain fact, no figure.
                Image(systemName: symbol)
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(symbolTint)
                    .accessibilityHidden(true)
            }
            VStack(spacing: Space.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // The state in a symbol and in words, never in colour alone.
                    if presence.showsFigure {
                        Image(systemName: symbol)
                            .foregroundStyle(symbolTint)
                            .accessibilityHidden(true)
                    }
                    Text(saved ? BuddyCopy.workoutSaved : "Saving didn't work")
                        .foregroundStyle(Ink.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.heroTitle)
                .multilineTextAlignment(.center)
                Text(recap.title)
                    .font(.headline)
                    .foregroundStyle(Ink.secondary)
                    .multilineTextAlignment(.center)
                if recap.streakWeeks > 0 {
                    Chip(text: "\(recap.streakWeeks)-week streak", systemImage: "flame.fill", tint: Tone.flame)
                        .padding(.top, Space.xxs)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            // George's one line – only once the workout is saved, and not in Quiet.
            if saved && presence.speaks {
                Text(quote(recap))
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Space.xxs)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// What needs a look first: a save that didn't go through, sets missing a value.
    @ViewBuilder
    private var statusCards: some View {
        if savedID == nil && store.lastSaveError != nil { saveFailedCard }
        if let line = BuddyCopy.missingValues(count: missingCount) { missingValuesCard(line) }
    }

    /// The cardio part, last time, the template offer, records, muscles and the cool-down.
    @ViewBuilder
    private func resultCards(_ recap: WorkoutRecap) -> some View {
        if !cardioSteps.isEmpty { cardioCard }
        if let comparison = summary.comparison { comparisonCard(comparison).id(Self.lastTimeID) }
        // George AI's review of the saved workout (hidden without an Anthropic key).
        if savedID != nil { GeorgeReviewCard(sessionID: summary.sessionID).id(Self.reviewID) }
        templateCard
        // A record shows once the workout it is in is saved – never an unconfirmed one.
        if !recap.records.isEmpty && savedID != nil { records(recap) }
        if !recap.muscleSets.isEmpty { musclesCard(recap) }
        if let routine = summary.coolDown { coolDownCard(routine) }
    }

    private func quote(_ recap: WorkoutRecap) -> String {
        let context = FinishQuote.Context(
            hasRecord: !recap.records.isEmpty, energyBefore: recap.energyBefore, streakWeeks: recap.streakWeeks,
            completion: recap.completion, minutes: Int(recap.duration / 60)
        )
        return FinishQuote.pick(context, seed: summary.sessionID.hashValue)
    }

    /// The save didn't go through: the workout is still on this device, and saving can be tried again.
    private var saveFailedCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Tone.badText)
                    .accessibilityHidden(true)
                Text("Your workout is still here. You can try saving it again.")
                    .foregroundStyle(Ink.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
            Button {
                store.save()
            } label: {
                Label("Save Again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.georgeSecondary(prominent: true))
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    /// "2 sets are missing a value. You can add them or leave them open." – Add Values opens the
    /// workout in Edit; leaving them open needs nothing.
    private func missingValuesCard(_ line: String) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(Tone.cautionText)
                    .accessibilityHidden(true)
                Text(line)
                    .foregroundStyle(Ink.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
            Button(action: addMissingValues) {
                Label(BuddyCopy.addMissingValues, systemImage: "square.and.pencil")
            }
            .buttonStyle(.georgeSecondary(prominent: true))
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    /// How the cardio part went ("Cardio done", "ended early") and its optional details – the same
    /// card as on the live phase page, written into the finished workout.
    private var cardioCard: some View {
        CardioRecapCard(steps: cardioSteps, content: finished) { change in
            guard let session = store.session(id: summary.sessionID) else { return }
            var content = session.content
            change(&content)
            guard session.storeContent(content) else { return }
            store.save()
            finished = content
        }
        .padding(Space.m)
        .surface()
    }

    private func comparisonCard(_ comparison: SessionComparison) -> some View {
        let rising = comparison.exercises.filter { $0.direction == .up }
        let lines = Array((rising.isEmpty ? comparison.exercises : rising).prefix(3))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text("vs. last time · \(comparison.previousDate.formatted(.dateTime.day().month(.abbreviated)))")
                        .foregroundStyle(Ink.primary)
                } icon: {
                    // Up only when something went up: a match is level, not progress.
                    Image(systemName: rising.isEmpty ? "equal" : "arrow.up.right")
                        .foregroundStyle(rising.isEmpty ? Ink.secondary : Tone.goodText)
                }
                .font(.headline)
                Spacer(minLength: 8)
                Text(rising.isEmpty ? "Matched last time" : "\(comparison.up) up · \(comparison.same) same")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Ink.secondary)
            }
            ForEach(lines) { line in
                HStack {
                    Text(line.exerciseName)
                        .foregroundStyle(Ink.primary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(line.change(unit: store.unit))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(line.direction == .up ? Tone.goodText : Ink.secondary)
                }
                .font(.subheadline)
            }
            if abs(comparison.volumeDelta) >= 1 {
                Text("\(comparison.volumeDelta > 0 ? "+" : "−")\(RowFormat.volume(abs(comparison.volumeDelta), unit: store.unit)) lifted vs. last time")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
        .accessibilityElement(children: .combine)
    }

    /// "You went heavier" saves only the heavier loads; "You changed this workout" saves sets and
    /// exercises too. Drop sets and warm-ups added during the workout never go into the template.
    private var offersLoads: Bool { !loadLines.isEmpty }

    /// Update the template (changes or heavier loads), or keep a template-less workout as one.
    @ViewBuilder
    private var templateCard: some View {
        if summary.canUpdateTemplate && !templateUpdated && (offersLoads || !allLines.isEmpty) {
            let lines = offersLoads ? loadLines : allLines
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text(offersLoads ? "You went heavier" : "You changed this workout").foregroundStyle(Ink.primary)
                } icon: {
                    Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(Ink.secondary)
                }
                .font(.subheadline.weight(.bold))
                ForEach(lines.prefix(4), id: \.self) { line in
                    Text(line)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Ink.primary)
                }
                if lines.count > 4 {
                    Text("and \(lines.count - 4) more").font(.caption).foregroundStyle(Ink.secondary)
                }
                Text(loadsOnly
                     ? "Save these loads into every week of “\(summary.templateName)”? The plan's sets, reps and weeks stay as they are."
                     : (offersLoads
                        ? "Save these loads into “\(summary.templateName)”? Sets and reps stay as planned."
                        : "Save these changes into “\(summary.templateName)” so next time starts from here?"))
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    updateTemplate(offersLoads ? .loads : .everything)
                } label: {
                    Label(loadsOnly ? "Save Loads to Plan" : (offersLoads ? "Update Loads" : "Update Template"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.georgeSecondary(.rounded, prominent: true))
                if offersLoads && !allLines.isEmpty {
                    Button {
                        confirmAllChanges = true
                    } label: {
                        Text("Save All Changes…")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Tone.accent)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface()
            .confirmationDialog("Save all changes?", isPresented: $confirmAllChanges, titleVisibility: .visible) {
                Button("Save All Changes") { updateTemplate(.everything) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(allLines.prefix(6).joined(separator: "\n"))
            }
        } else if templateUpdated {
            HStack {
                Label("Template updated", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Tone.goodText)
                Spacer()
                if let undo = templateUndo {
                    Button("Undo") {
                        undo()
                        templateUndo = nil
                        templateUpdated = false
                        Haptics.tap()
                    }
                    .buttonStyle(.georgeSecondary)
                }
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .surface()
        } else if summary.canSaveAsTemplate && !templateSaved {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text("Keep this as a template?").foregroundStyle(Ink.primary)
                } icon: {
                    Image(systemName: "square.on.square").foregroundStyle(Ink.secondary)
                }
                .font(.subheadline.weight(.bold))
                Text("Start it again with one tap next time.")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
                Button {
                    if let session = store.session(id: summary.sessionID) {
                        let template = store.saveAsTemplate(session, into: session.program)
                        template.name = suggestedTemplateName
                        session.templateID = template.id
                        session.templateName = template.name
                        store.save()
                        templateSaved = true
                        Haptics.success()
                    }
                } label: {
                    Label("Save as “\(suggestedTemplateName)”", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.georgeSecondary(.rounded, prominent: true))
            }
            .padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface()
        } else if templateSaved {
            Label("Saved as a template", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Tone.goodText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.s)
                .surface()
        }
    }

    /// "Upper Body", "Lower Body", "Core" or "Full Body" from the sets per body region
    /// (`MuscleGroup.workoutName`), otherwise the kind of workout.
    private var suggestedTemplateName: String {
        MuscleGroup.workoutName(for: recap?.muscleSets ?? [:]) ?? summary.kind.displayName
    }

    private func coolDownCard(_ routine: Routine) -> some View {
        Button {
            let template = store.templateForRoutine(routine, catalog: library.catalog).template
            dismiss()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 500_000_000)
                live.requestStart(.template(template))
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: routine.symbol)
                    .font(.title3)
                    .foregroundStyle(Ink.secondary)
                    .frame(width: 40, height: 40)
                    .background(Ground.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cool down · \(routine.name)")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Ink.primary)
                    Text("\(routine.subtitle) · about \(Format.minutes(Double(routine.content(using: library.catalog).estimatedSeconds())))")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill")
                    .foregroundStyle(Tone.accent)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func stats(_ recap: WorkoutRecap) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible(), spacing: Space.s)], spacing: Space.s) {
            statTile("Time", "clock", Format.minutes(recap.duration))
            statTile("Sets", "checklist", "\(recap.completedSets)/\(recap.totalSets)")
            if recap.volumeKg > 0 {
                // "2 t", as the workout's row and page say it.
                statTile("Volume", "scalemass", RowFormat.volume(recap.volumeKg, unit: recap.unit))
            }
            if let energy = recap.energy {
                // "≈" marks George's estimate; Watch-measured energy shows as is. "Calories", not
                // "Energy": that's the daily check-in.
                statTile(energy.isMeasured ? "Calories" : "Calories (est.)", "bolt.heart", energy.text)
            }
            if let hr = recap.averageHeartRate {
                statTile("Avg heart rate", "heart.fill", "\(Int(hr)) bpm")
            }
            if recap.effort > 0 {
                statTile("Effort", "gauge.with.dots.needle.67percent", "\(recap.effort)/10")
            }
        }
    }

    private func statTile(_ title: String, _ symbol: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // The words in the ink; the icon quiet, the heart red.
            Label {
                Text(title).foregroundStyle(Ink.secondary)
            } icon: {
                Image(systemName: symbol).foregroundStyle(symbol == "heart.fill" ? Color.red : Ink.secondary)
            }
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Text(value)
                .font(.metric(.title))
                .foregroundStyle(Ink.primary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.m)
        .surface(Radius.tile)
        .accessibilityElement(children: .combine)
    }

    /// Records the saved workout's done sets set – gold for the trophy and the title, the numbers in
    /// the ink so they read on every ground.
    private func records(_ recap: WorkoutRecap) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(recap.records.count == 1 ? "New personal record" : "\(recap.records.count) new personal records")
                    .foregroundStyle(BrandPalette.recordInk)
            } icon: {
                Image(systemName: "trophy.fill").foregroundStyle(Tone.record)
            }
            .font(.headline)
            ForEach(recap.records) { record in
                HStack {
                    Text(record.exerciseName)
                        .foregroundStyle(Ink.primary)
                        .lineLimit(1)
                    Spacer()
                    Text(recap.recordText(record))
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(Ink.primary)
                }
                .font(.subheadline)
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Ground.card)
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Tone.record.opacity(0.10)))
        }
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Tone.record.opacity(0.40)))
        .accessibilityElement(children: .combine)
    }

    private func musclesCard(_ recap: WorkoutRecap) -> some View {
        let maxSets = max(1, recap.muscleSets.values.max() ?? 1)
        let palette: (Double) -> Color = scheme == .dark ? BrandPalette.muscleOnDark : BrandPalette.muscleOnLight
        // Most sets first; ties in the muscles' own order, so the list is the same on every launch.
        let top: [MuscleGroup] = recap.muscleSets.filter { $0.value > 0 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(5).map { $0.key }
        return HStack(spacing: 16) {
            BodyMapPair(fill: { palette((recap.muscleSets[$0] ?? 0) / maxSets) }, spacing: 4)
                .frame(height: 150)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Muscles worked")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Ink.primary)
                ForEach(top) { group in
                    let sets = recap.muscleSets[group] ?? 0
                    HStack(spacing: 6) {
                        Circle().fill(palette(sets / maxSets)).frame(width: 8, height: 8)
                        Text(group.displayName).font(.caption).foregroundStyle(Ink.primary)
                        Spacer(minLength: 4)
                        Text("\(Format.number((sets * 10).rounded() / 10)) sets").font(.caption).foregroundStyle(Ink.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Space.m)
        .surface()
    }

    private var viewWorkoutButton: some View {
        Button(action: openWorkout) {
            Text("View Workout")
        }
        .buttonStyle(.georgeSecondary(.rounded))
    }

    @ViewBuilder
    private var details: some View {
        if summary.savedToHealth {
            Label {
                Text(summary.healthNote ?? "Saved to Apple Health").foregroundStyle(Ink.secondary)
            } icon: {
                Image(systemName: "heart.text.square.fill").foregroundStyle(.pink)
            }
            .font(.footnote)
            .multilineTextAlignment(.center)
        }
    }

    /// Done is the one primary; Share is clear glass beside it.
    @ViewBuilder
    private var bottomBar: some View {
        if let recap {
            HStack(spacing: 12) {
                // The share picture names records ("New personal record"): only once the save went
                // through, never for an unconfirmed one.
                if savedID != nil {
                    ShareRecapButton(recap: recap, secondary: true)
                }
                Button {
                    dismiss()
                } label: {
                    Text("Done")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .onAccentLabel()
                }
                .primaryActionStyle()
            }
            .padding(.horizontal, Space.l)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            // The scroll-edge effect plus a fade into the page behind the buttons: the cards
            // scrolling underneath fade away instead of showing through the glass.
            .background {
                LinearGradient(colors: [Ground.page.opacity(0), Ground.page.opacity(0.94)], startPoint: .top, endPoint: .bottom)
                    .padding(.top, -40)
                    .ignoresSafeArea(edges: .bottom)
                    // Reaches above the band: taps there still go to the cards underneath.
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: Actions

    private func openWorkout() {
        router.open(.session(summary.sessionID))
        dismiss()
    }

    /// The workout's page, opened in Edit, where the missing values can be typed in.
    private func addMissingValues() {
        SessionEditRequest.request(summary.sessionID)
        openWorkout()
    }

    /// Saves the workout into its template and keeps an Undo on the card.
    private func updateTemplate(_ mode: TemplateUpdateMode) {
        guard let session = store.session(id: summary.sessionID) else { return }
        templateUndo = store.updateTemplate(from: session, mode: mode)
        guard templateUndo != nil else { return }
        templateUpdated = true
        Haptics.success()
    }

    /// Everything at once: the recap of the saved workout and what the template offer would write.
    private func load() {
        guard let session = store.session(id: summary.sessionID) else { return }
        stored = true
        recap = WorkoutRecap.make(session: session, store: store, muscles: muscles, health: health,
                                  records: summary.records, energyKcal: summary.energyKcal, averageHeartRate: summary.averageHeartRate)
        finished = session.content
        cardioSteps = finished.finishRecapSteps()
        if summary.canUpdateTemplate {
            // The exact lines the update would write (heavier loads; all changes when the sets or
            // exercises changed) – the card shows them before anything is saved. A plan template
            // takes loads only: never "Save all changes".
            let modes = store.templateUpdateModes(for: session)
            loadsOnly = !modes.contains(.everything)
            loadLines = summary.loadChanges.isEmpty || !modes.contains(.loads) ? [] : store.templateChanges(from: session, mode: .loads)
            allLines = modes.contains(.everything) && store.sessionDiffersFromTemplate(session)
                ? store.templateChanges(from: session, mode: .everything) : []
        }
    }
}
