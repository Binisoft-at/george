import SwiftUI
import BinisoftKit
import SwiftData
import GeorgeCore

/// Today's first block: the hero – or, with nothing to start yet and nothing done, the first-run
/// checklist in its place. Until the first workout is done, the checklist follows the hero (until it
/// is dismissed).
struct TodayHeroBlock: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(MuscleAnalytics.self) private var muscles
    @Environment(LiveWorkoutController.self) private var live
    @Environment(HealthKitManager.self) private var health
    @AppStorage(ChecklistPrefs.dismissed) private var checklistDismissed = false

    var body: some View {
        // Saved changes (workouts, templates) move the revision; a running workout's sets don't. Sets
        // of a workout on another device move `liveRevision` (the "On your Mac" hero).
        let _ = (store.revision, store.liveRevision)
        // Worked out once per redraw from cached reads (GeorgeStore+Today).
        let hero = store.todayHero(live: live, muscles: muscles, healthEntries: health.externalWorkouts)
        let hasPerformed = store.gettingStarted().hasPerformed
        VStack(alignment: .leading, spacing: Space.l) {
            if case .start = hero, !hasPerformed {
                GetStartedChecklist(isHero: true)
            } else {
                // `.start` after workouts were done (no program, or none with exercises): a free start.
                UpNextCard(state: hero)
                if !checklistDismissed && !hasPerformed {
                    GetStartedChecklist(isHero: false)
                }
            }
        }
    }
}

/// The hero: what the day is about (eyebrow), the workout large, its facts, one line with George
/// beside it and one Start – with every other way to train behind ⋯. Running, on another device,
/// planned today, done today, a rest day or the program's suggestion (`GeorgeStore.TodayHero`).
/// A running workout comes first and has no line: its Continue is all there is to say.
struct UpNextCard: View {
    let state: GeorgeStore.TodayHero

    @Environment(GeorgeStore.self) private var store
    @Environment(MuscleAnalytics.self) private var muscles
    @Environment(LiveWorkoutController.self) private var live
    @Environment(Router.self) private var router
    @Environment(HealthKitManager.self) private var health
    @Environment(ExerciseLibrary.self) private var library
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(Prefs.buddyPresence) private var presence: BuddyPresence = .standard
    @State private var showPlanWeek = false

    var body: some View {
        let heroLook = look(for: state)
        VStack(alignment: .leading, spacing: Space.m) {
            content
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .heroSurface(tint: heroLook.tint, symbol: heroLook.symbol)
        // Live mode zooms out of the hero and back into it, whatever state it shows.
        .liveZoomSource(.todayHero)
        .animation(.snappy, value: heroLook.symbol)
        .sheet(isPresented: $showPlanWeek) {
            PlanWeekSheet()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .running(let session):
            running(session)
        case .otherDevice(let other):
            otherDevice(other)
        case .planned(let planned):
            plannedToday(planned)
        case .done(let done):
            doneToday(done)
        case .rest(let reason, let suggestion):
            restDay(reason: reason, suggestion: suggestion)
        case .suggestion(let suggestion):
            upNext(suggestion)
        case .start:
            // Before the first workout `TodayHeroBlock` shows the checklist instead.
            freeStart()
        }
    }

    /// The hero's wash and watermark: the workout's own colour and symbol (still its colour once it
    /// is done – the seal carries "done"), calm teal on a rest day.
    private func look(for state: GeorgeStore.TodayHero) -> (tint: Color, symbol: String) {
        switch state {
        case .running(let session), .otherDevice(let session), .planned(let session):
            return (Color(hex: session.displayColorHex), session.kind.symbol)
        case .done(let session):
            return (Color(hex: session.displayColorHex), "checkmark.seal.fill")
        case .rest:
            return (Tone.rest, "moon.zzz.fill")
        case .suggestion(let template):
            return (Color(hex: template.displayColorHex), template.kind.symbol)
        case .start:
            return (Ink.secondary, "sparkles")
        }
    }

    // MARK: States

    @ViewBuilder
    private func running(_ session: WorkoutSession) -> some View {
        let done = live.content.completedSets
        let total = live.content.totalSets
        eyebrow(GlanceCopy.inProgress, kind: session.kind, colorHex: session.displayColorHex)
        titleBlock(store.displayName(of: session),
                   facts: "\(done) of \(total) sets" + (live.currentItem.map { " · next: \($0.name)" } ?? "")) {
            live.open(zoomingFrom: .todayHero) { live.isPresented = true }
        }
        // How far it is, like live mode's bar – in the workout's colour: the accent is the Continue.
        ProgressBar(progress: Double(done) / Double(max(1, total)), tint: Color(hex: session.displayColorHex))
        primaryButton("Continue Workout") { live.isPresented = true }
    }

    /// Running on another device: no second Start here – continue it here.
    @ViewBuilder
    private func otherDevice(_ other: WorkoutSession) -> some View {
        // The stored counts: the other device's content isn't decoded on every synced set.
        eyebrow("On \(ThisDevice.ownerName(of: other))", kind: other.kind, colorHex: other.displayColorHex)
        titleBlock(store.displayName(of: other), facts: "\(other.doneSetCount) of \(other.setCount) sets · running there now") {
            router.open(.session(other.id))
        }
        ProgressBar(progress: Double(other.doneSetCount) / Double(max(1, other.setCount)), tint: Color(hex: other.displayColorHex))
        primaryButton("Continue Here") { live.continueHere(other) }
    }

    @ViewBuilder
    private func plannedToday(_ planned: WorkoutSession) -> some View {
        let name = store.displayName(of: planned)
        let notes = store.heroNotes(for: planned, muscles: muscles, healthEntries: health.externalWorkouts)
        eyebrow(GlanceCopy.plannedToday, kind: planned.kind, colorHex: planned.displayColorHex, program: planned.program?.name)
        titleBlock(name, facts: store.heroFacts(for: planned), preview: Self.previewText(planned.previewNames(limit: 3))) {
            router.open(.session(planned.id))
        }
        heroLine(coach: notes.coach, fresher: notes.readiness?.fresher?.template, settled: notes.readiness != nil)
        HStack(spacing: Space.s) {
            primaryButton("Start \(name)") { live.requestStart(.session(planned)) }
            otherWorkoutMenu(template: planned.templateID, session: planned.id, fresher: notes.readiness?.fresher)
        }
    }

    @ViewBuilder
    private func upNext(_ suggestion: WorkoutTemplate) -> some View {
        let notes = store.heroNotes(for: suggestion, muscles: muscles, healthEntries: health.externalWorkouts)
        eyebrow(GlanceCopy.upNext, kind: suggestion.kind, colorHex: suggestion.displayColorHex, program: suggestion.program?.name)
        titleBlock(suggestion.name, facts: store.heroFacts(for: suggestion), preview: Self.previewText(suggestion.previewNames(limit: 3))) {
            router.open(.template(suggestion.id))
        }
        heroLine(coach: notes.coach, fresher: notes.readiness?.fresher?.template, settled: notes.readiness != nil)
        HStack(spacing: Space.s) {
            primaryButton("Start \(suggestion.name)") { store.requestStart(suggestion, live: live, toasts: toasts) }
            otherWorkoutMenu(template: suggestion.id, fresher: notes.readiness?.fresher)
        }
    }

    /// A workout was done today: what it was, the seal, George's "saved" line, what's next – training
    /// again is behind ⋯.
    @ViewBuilder
    private func doneToday(_ done: WorkoutSession) -> some View {
        let next = store.nextUpCached()
        eyebrow(GlanceCopy.doneToday, kind: done.kind, colorHex: done.displayColorHex)
        HStack(alignment: .center, spacing: Space.s) {
            titleBlock(store.displayName(of: done), facts: doneLine(done)) {
                router.open(.session(done.id))
            }
            DoneSeal(sessionID: done.id)
                .id(done.id)
        }
        // Same rule as the streak and the week strip: a short routine is done, but no training day yet.
        if !TrainingDays.isTrainingDay(Date(), in: store.trainingEntries(healthEntries: health.externalWorkouts), calendar: store.calendar) {
            Label("Doesn't count toward your streak yet (min \(store.settings.minimumMinutes) min)", systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(Ink.secondary)
        }
        heroLine()
        HStack(spacing: Space.s) {
            if let next {
                Label(nextText(next), systemImage: "arrow.forward.circle")
                    .font(Font.meta.weight(.semibold))
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
            otherWorkoutMenu(lead: MenuLead(title: "Train Again", symbol: "arrow.clockwise") { trainAgain(next) },
                             session: next?.session?.id)
        }
    }

    /// Goal met, nothing scheduled or tired muscles: a rest day – why, what's next and George's
    /// "recovery is part of training" – with a short stretch instead and the suggestion first behind
    /// ⋯. No accent fill.
    @ViewBuilder
    private func restDay(reason: String, suggestion: WorkoutTemplate) -> some View {
        let next = store.nextUpCached()
        HStack(spacing: Space.xs) {
            IconTile(symbol: "moon.zzz.fill", tint: Tone.rest, size: 20)
            // The title says "Rest day"; the eyebrow says when, as on the other states.
            Eyebrow(text: "Today")
        }
        // Why is a fact ("Goal met · 3 of 3 days"); the line is George's.
        titleBlock("Rest day", facts: reason, preview: next.map(nextText) ?? "Next: \(suggestion.name)")
        heroLine()
        HStack(spacing: Space.s) {
            if let routine = Self.stretchRoutine {
                Button {
                    let template = store.templateForRoutine(routine, catalog: library.catalog).template
                    live.requestStart(.template(template))
                } label: {
                    // 30 + the style's 2 × 10 = 50 pt, the ⋯ circle's height.
                    Label(stretchTitle(routine), systemImage: "figure.flexibility")
                        .frame(minHeight: 30)
                }
                .buttonStyle(.georgeSecondary(.rounded))
            } else {
                Spacer(minLength: 0)
            }
            otherWorkoutMenu(lead: MenuLead(title: "Start \(suggestion.name) Anyway", symbol: "play.fill", templateID: suggestion.id) {
                store.requestStart(suggestion, live: live, toasts: toasts)
            })
        }
    }

    /// No program workout to suggest, but workouts were done: an empty workout, everything else behind ⋯.
    @ViewBuilder
    private func freeStart() -> some View {
        HStack(spacing: Space.xs) {
            IconTile(symbol: "sparkles", tint: Ink.secondary, size: 20)
            Eyebrow(text: "Today")
        }
        titleBlock("Train your way", facts: "No program workout is up next")
        heroLine()
        HStack(spacing: Space.s) {
            primaryButton("Start Empty Workout", symbol: "bolt.fill") {
                live.requestStart(.empty(program: store.cachedActiveProgram(), kind: nil, rescue: false))
            }
            otherWorkoutMenu(showsEmpty: false)
        }
    }

    // MARK: Pieces

    /// The workout's kind icon and what the hero is about, in the secondary colour (the accent stays
    /// the action), with the program.
    private func eyebrow(_ text: String, kind: WorkoutKind, colorHex: String?, program: String? = nil) -> some View {
        HStack(spacing: Space.xs) {
            KindIcon(kind: kind, colorHex: colorHex, size: 20)
            Eyebrow(text: [text, program].compactMap { $0 }.joined(separator: " · "))
        }
    }

    /// The name large, its facts and the first exercises; a tap shows the details.
    @ViewBuilder
    private func titleBlock(_ title: String, facts: String?, preview: String? = nil, onOpen: (() -> Void)? = nil) -> some View {
        if let onOpen {
            Button(action: onOpen) {
                titleText(title, facts: facts, preview: preview)
            }
            .buttonStyle(.pressable)
            .accessibilityHint("Shows the details")
        } else {
            titleText(title, facts: facts, preview: preview)
        }
    }

    private func titleText(_ title: String, facts: String?, preview: String?) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            // Two lines, shrinking a little before anything is cut off.
            Text(title)
                .font(.heroTitle)
                .foregroundStyle(Ink.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .allowsTightening(true)
            if let facts, !facts.isEmpty {
                Text(facts)
                    .font(.meta)
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(2)
            }
            if let preview {
                Text(preview)
                    .font(.fact)
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// The hero's one sentence, with George beside it (none in Quiet): the data-backed coach line when
    /// it applies – tired muscles, low energy, a tight week, all recovered – else George's own line
    /// (`BuddyCopy`: ready when you are, back after a break, a rest day, done for today). A way back
    /// in after a long break goes before a plain "everything's recovered". Never two sentences.
    /// Quiet keeps the coach line (it's about your data) and drops George's.
    ///
    /// `settled` is false while the muscle engine is still being read at launch (no readiness yet):
    /// then no line at all, so George's line never flips to a coach line a moment later.
    @ViewBuilder
    private func heroLine(coach: TodayCoachLine.Line? = nil, fresher: WorkoutTemplate? = nil, settled: Bool = true) -> some View {
        let buddy = presence.speaks && settled ? store.todayBuddyLine(for: state, healthEntries: health.externalWorkouts) : nil
        if let coach, coach.tone != .good || buddy?.moment != .comeback {
            coachLine(coach, fresher: fresher)
        } else if let buddy {
            withGeorge {
                Text(buddy.text)
                    .font(.coach)
                    .foregroundStyle(Ink.primary)
            }
        }
    }

    /// The coach sentence: its tone colours the symbol only. A fresher workout gets its button on the
    /// same line when it fits.
    @ViewBuilder
    private func coachLine(_ line: TodayCoachLine.Line, fresher: WorkoutTemplate?) -> some View {
        let label = withGeorge {
            Label {
                Text(line.text)
                    .foregroundStyle(Ink.primary)
            } icon: {
                Image(systemName: Self.symbol(for: line.tone))
                    .foregroundStyle(Self.color(for: line.tone))
            }
            .font(.coach)
        }
        if let fresher, case .startFresher(let id)? = line.action, fresher.id == id {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s) {
                    label
                    Spacer(minLength: 0)
                    fresherButton(fresher)
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    label
                    fresherButton(fresher)
                }
            }
        } else {
            label
        }
    }

    /// George's figure leading the line (decorative, hidden from VoiceOver), centred on it; the words
    /// grow with the text size and are never cut off. Quiet: the words alone.
    private func withGeorge<Words: View>(@ViewBuilder _ words: () -> Words) -> some View {
        HStack(alignment: .center, spacing: Space.s) {
            if presence.showsFigure {
                BuddyAvatar(height: figureHeight)
            }
            words()
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 52 pt (72 in Full) – the figure shrinks first as the text grows, so the words keep the room.
    private var figureHeight: CGFloat {
        let full = presence == .full
        if typeSize.isAccessibilitySize { return full ? 44 : 36 }
        if typeSize >= .xLarge { return full ? 60 : 44 }
        return full ? 72 : 52
    }

    private func fresherButton(_ template: WorkoutTemplate) -> some View {
        Button {
            store.requestStart(template, live: live, toasts: toasts)
        } label: {
            Label("Do \(template.name) instead", systemImage: "arrow.triangle.swap")
        }
        .buttonStyle(.georgeSecondary)
    }

    /// The state's one primary: 52 pt, the accent, as wide as the row allows. A Start or Continue
    /// opens live mode zooming out of the card (iPhone, iPad).
    private func primaryButton(_ title: String, symbol: String = "play.fill", action: @escaping () -> Void) -> some View {
        Button {
            live.open(zoomingFrom: .todayHero, action)
        } label: {
            Label(title, systemImage: symbol)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .onAccentLabel()
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.xs)
        }
        .primaryActionStyle()
    }

    /// What ⋯ starts first in a state ("Train Again", "Start UPPER Anyway").
    private struct MenuLead {
        let title: String
        let symbol: String
        var templateID: UUID? = nil
        let action: () -> Void
    }

    /// ⋯ next to the primary: a fresher workout, the program's other templates, the planned ones, an
    /// empty workout, stretching, any template or planning the week. Every start asks first when a
    /// workout is already running (`requestStart`).
    private func otherWorkoutMenu(lead: MenuLead? = nil, template excluded: UUID? = nil, session excludedSession: UUID? = nil,
                                  fresher: (template: WorkoutTemplate, score: Double)? = nil, showsEmpty: Bool = true) -> some View {
        let program = store.cachedActiveProgram()
        let others = (program?.orderedTemplates ?? []).filter { template in
            // Empty templates (just created) aren't offered; neither is one the menu names already.
            template.isPlannable && template.id != excluded && template.id != fresher?.template.id && template.id != lead?.templateID
        }
        let planned = Array(store.upcomingSessions(limit: 6).filter { $0.id != excludedSession }.prefix(4))
        return Menu {
            if let lead {
                Button(action: lead.action) {
                    Label(lead.title, systemImage: lead.symbol)
                }
            }
            if let fresher {
                Button {
                    store.requestStart(fresher.template, live: live, toasts: toasts)
                } label: {
                    Label("Fresher: \(fresher.template.name) · \(Int((fresher.score * 100).rounded())) % ready", systemImage: "arrow.triangle.swap")
                }
            }
            if !others.isEmpty {
                Section {
                    ForEach(others) { template in
                        Button {
                            store.requestStart(template, live: live, toasts: toasts)
                        } label: {
                            Label(template.name, systemImage: template.kind.symbol)
                        }
                    }
                }
            }
            if !planned.isEmpty {
                Section("Planned") {
                    ForEach(planned) { session in
                        Button {
                            live.requestStart(.session(session))
                        } label: {
                            Label("\(store.displayName(of: session)) · \(store.shortDay(store.plannedDay(of: session)))", systemImage: "calendar")
                        }
                    }
                }
            }
            Section {
                if showsEmpty {
                    Button {
                        live.requestStart(.empty(program: program, kind: nil, rescue: false))
                    } label: {
                        Label("Empty Workout", systemImage: "bolt")
                    }
                }
                Button {
                    router.show(.routines)
                } label: {
                    Label("Stretch & Yoga…", systemImage: "figure.flexibility")
                }
                Button {
                    router.createStep = .start
                    router.showCreate = true
                } label: {
                    Label("Choose a Template…", systemImage: "square.on.square")
                }
                Button {
                    showPlanWeek = true
                } label: {
                    Label("Plan Week…", systemImage: "calendar.badge.plus")
                }
            }
        } label: {
            // `.georgeIcon`'s look drawn here: a menu's label doesn't take a custom button style on
            // every platform (the Mac draws a pop-up button), a plain one it does.
            Image(systemName: "ellipsis")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Ink.secondary)
                .frame(width: 50, height: 50)
                .background(Circle().fill(Ground.raised))
                .overlay(Circle().strokeBorder(Ink.primary.opacity(0.07), lineWidth: 1))
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel("Other workout")
        .help("Other workout")
    }

    // MARK: Text

    /// "Bench Press · Barbell Row · Squat +3"; nil without exercises.
    private static func previewText(_ preview: (names: [String], more: Int)) -> String? {
        guard !preview.names.isEmpty else { return nil }
        return preview.names.joined(separator: " · ") + (preview.more > 0 ? " +\(preview.more)" : "")
    }

    private func doneLine(_ session: WorkoutSession) -> String {
        var parts: [String] = []
        if session.durationSeconds > 0 { parts.append(Format.minutes(session.durationSeconds)) }
        if session.setCount > 0 {
            parts.append("\(session.doneSetCount)/\(session.setCount) sets")
        } else if let energy = store.displayEnergy(for: session) {
            // Measured when the Watch recorded it, else George's estimate ("≈").
            parts.append(energy.text)
        }
        return parts.isEmpty ? session.kind.displayName : parts.joined(separator: " · ")
    }

    /// "Next: UPPER tomorrow", "Next: LOWER · Sat", "Next: FULL" (the rotation, no day).
    private func nextText(_ next: GeorgeStore.NextUp) -> String {
        guard let date = next.date else { return "Next: \(next.name)" }
        let day = store.shortDay(date)
        return day == "tomorrow" ? "Next: \(next.name) tomorrow" : "Next: \(next.name) · \(day)"
    }

    /// Done today and going again: what's next, else the program's suggestion, else Create.
    private func trainAgain(_ next: GeorgeStore.NextUp?) {
        if let session = next?.session {
            live.requestStart(.session(session))
        } else if let template = next?.template ?? store.suggestedTemplate(in: store.cachedActiveProgram()) {
            store.requestStart(template, live: live, toasts: toasts)
        } else {
            router.showCreate = true
        }
    }

    /// A short routine for the time of day: mobility in the morning, a wind-down at night.
    private static var stretchRoutine: Routine? {
        let hour = Calendar.current.component(.hour, from: Date())
        let id = hour < 11 ? "morning-mobility" : (hour >= 19 ? "evening-wind-down" : "hip-openers")
        return RoutineLibrary.routine(id: id) ?? RoutineLibrary.all.first
    }

    /// "Stretch · 10 min" – the routine's minutes worked out once per routine, not on every redraw.
    private func stretchTitle(_ routine: Routine) -> String {
        if let minutes = StretchMinutes.byID[routine.id] { return "Stretch · \(minutes) min" }
        let seconds = routine.content(using: library.catalog).estimatedSeconds()
        // An empty catalog (still loading) has no minutes yet: asked again next time.
        guard seconds > 0 else { return "Stretch" }
        let minutes = max(1, Int((Double(seconds) / 60).rounded()))
        StretchMinutes.byID[routine.id] = minutes
        return "Stretch · \(minutes) min"
    }

    private static func symbol(for tone: TodayCoachLine.Tone) -> String {
        switch tone {
        case .caution: return "exclamationmark.circle.fill"
        case .calm: return "leaf.fill"
        case .good: return "checkmark.circle.fill"
        }
    }

    private static func color(for tone: TodayCoachLine.Tone) -> Color {
        switch tone {
        case .caution: return Tone.cautionText
        case .calm: return Tone.calmText
        case .good: return Tone.goodText
        }
    }
}

/// The ready-made routines' minutes (they never change while the app runs).
@MainActor
private enum StretchMinutes {
    static var byID: [String: Int] = [:]
}

/// Done today's seal: the accent check drawn on once per workout – not again on every return to Today.
/// A soft accent ring, not a fill: a done day has no accent fill (it has no primary either).
private struct DoneSeal: View {
    let sessionID: UUID
    @State private var drawn: Bool

    init(sessionID: UUID) {
        self.sessionID = sessionID
        _drawn = State(initialValue: DoneSealMemory.drawn.contains(sessionID))
    }

    var body: some View {
        ZStack {
            Circle().fill(Color.accentColor.opacity(0.14))
            Circle().strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 2)
            CheckGlyph(done: drawn, size: 24, tint: .accentColor)
        }
        .frame(width: 56, height: 56)
        .accessibilityHidden(true)
        .task(id: sessionID) {
            guard !drawn else { return }
            // A beat after the card shows, so the stroke is seen.
            try? await Task.sleep(nanoseconds: 300_000_000)
            DoneSealMemory.drawn.insert(sessionID)
            drawn = true
        }
    }
}

/// Workouts whose seal has drawn on since launch.
@MainActor
private enum DoneSealMemory {
    static var drawn = Set<UUID>()
}

// MARK: - Streak pieces (the streak screen)

struct SavesBadge: View {
    let credits: Int
    let max: Int
    var font: Font = .caption

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<Swift.max(max, 1), id: \.self) { index in
                Image(systemName: index < credits ? "shield.fill" : "shield")
                    .font(font)
                    .foregroundStyle(index < credits ? Color.cyan : Color.secondary.opacity(0.5))
            }
        }
        .accessibilityLabel("\(credits) streak saves")
    }
}

struct WeekDotsView: View {
    let week: CurrentWeek
    /// Coming days: a dot for a planned workout (primary) or a scheduled template (secondary) – not
    /// the accent, which stays the action.
    var marks: [Date: GeorgeStore.DayMark] = [:]
    /// Tapping a scheduled (not yet planned) day plans its template.
    var onPlan: ((Date, UUID) -> Void)? = nil
    /// The "2/3 days this week" line with its flame bar (off where a headline says it already).
    var showsProgress = true

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: 0) {
                ForEach(week.dots) { dot in
                    let mark = dot.didWorkout ? nil : marks[dot.date]
                    VStack(spacing: 6) {
                        Text(dot.letter)
                            .font(.caption2.weight(dot.isToday ? .heavy : .semibold))
                            .foregroundStyle(dot.isToday ? Ink.primary : Ink.secondary)
                        ZStack {
                            if dot.didWorkout {
                                Circle()
                                    .fill(LinearGradient(colors: [Tone.flameGlow, Tone.flame], startPoint: .top, endPoint: .bottom))
                                    .shadow(color: Tone.flame.opacity(0.35), radius: 4, y: 2)
                                // Navy, as white wouldn't read on the flame's light glow.
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .heavy))
                                    .foregroundStyle(Color(hex: "#17213B"))
                            } else {
                                Circle()
                                    .fill(fill(for: dot, mark: mark))
                                if let mark {
                                    Circle()
                                        .fill(mark.isPlanned ? Ink.primary : Ink.secondary)
                                        .frame(width: 6, height: 6)
                                }
                            }
                        }
                        .frame(width: 28, height: 28)
                        .overlay {
                            if dot.isToday {
                                Circle().strokeBorder(Tone.flame, lineWidth: 2).padding(-3.5)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        TapGesture().onEnded {
                            if let onPlan, let templateID = mark?.templateID { onPlan(dot.date, templateID) }
                        },
                        // Only scheduled days take the tap; elsewhere it opens the streak as before.
                        including: onPlan != nil && mark?.templateID != nil ? .all : .subviews
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(accessibilityText(for: dot, mark: mark))
                }
            }
            if showsProgress {
                HStack(spacing: Space.s) {
                    Text("\(week.effectiveDays)/\(week.goal) days this week")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Ink.secondary)
                    Spacer(minLength: 0)
                    // The week's goal as a slim flame bar.
                    Capsule()
                        .fill(Color.secondary.opacity(0.16))
                        .frame(width: 96, height: 6)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(LinearGradient(colors: [Tone.flameGlow, Tone.flame], startPoint: .leading, endPoint: .trailing))
                                .frame(width: 96 * min(1, max(0, week.progress)), height: 6)
                        }
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private func fill(for dot: DayDot, mark: GeorgeStore.DayMark?) -> Color {
        if dot.didWorkout { return Tone.flame }
        if mark?.isPlanned == true { return Color.secondary.opacity(0.18) }
        return Color.secondary.opacity(dot.isFuture ? 0.08 : 0.18)
    }

    private func accessibilityText(for dot: DayDot, mark: GeorgeStore.DayMark?) -> String {
        let day = dot.date.formatted(.dateTime.weekday(.wide))
        if dot.didWorkout { return "\(day): trained" }
        if let mark { return "\(day): \(mark.isPlanned ? "planned" : "scheduled") \(mark.initial)" }
        return day
    }
}
