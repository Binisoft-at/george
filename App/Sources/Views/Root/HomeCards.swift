import SwiftUI
import BinisoftKit
import SwiftData
import GeorgeCore

/// Compact weekly-streak card at the top of the sidebar.
struct StreakCard: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(HealthKitManager.self) private var health
    @Environment(Router.self) private var router
    @Environment(LiveWorkoutController.self) private var live
    @Environment(ToastCenter.self) private var toasts
    @State private var showRescue = false

    var body: some View {
        let summary = store.streakSummary(healthEntries: health.externalWorkouts)
        // Saved changes move the revision (a running workout's sets don't: no refetch on every tick).
        let _ = store.revision
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .center, spacing: Space.s) {
                let burning = summary.currentWeeks > 0
                Image(systemName: "flame.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(burning
                        ? AnyShapeStyle(LinearGradient(colors: [Tone.flameGlow, Tone.flame], startPoint: .top, endPoint: .bottom))
                        : AnyShapeStyle(Color.secondary))
                    .symbolEffect(.bounce, value: summary.currentWeeks)
                    .frame(width: 48, height: 48)
                    .background((burning ? Tone.flame : Color.secondary).opacity(0.13), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("\(summary.currentWeeks)")
                            .font(.metric(.largeTitle))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(summary.currentWeeks == 1 ? "week" : "weeks")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    if summary.thisWeek.status == .onBreak {
                        // A break week: calm, nothing to chase.
                        Label(summary.headline, systemImage: "bed.double.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    } else {
                        // On the Mac (no Apple Health) no alarm the iPhone wouldn't raise.
                        Text(MacHealth.headline(summary, store: store))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                SavesBadge(credits: summary.credits, max: summary.maxCredits)
            }
            WeekDotsView(week: summary.thisWeek, marks: store.dayMarks(for: summary.thisWeek)) { date, templateID in
                plan(templateID, on: date)
            }
            // The active program's plan: its week's gym and cardio units ("Week 9 · Gym 2 of 3 · Cardio 1 of 3").
            if let units = store.programWeekUnitsLine() {
                Label(units, systemImage: "calendar")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            MacHealthNote(topic: .streak)
            if summary.thisWeek.status == .rescueAvailable && !live.isActive && MacHealth.offersRescue(store) {
                Button {
                    showRescue = true
                } label: {
                    Label("Rescue workout · \(store.settings.rescueMinutes) min", systemImage: "lifepreserver")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(.orange)
            }
        }
        .padding(Space.l)
        .surface(Radius.card)
        .contentShape(Rectangle())
        .onTapGesture { router.show(.streak) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .sheet(isPresented: $showRescue) {
            RescueSheet()
        }
    }

    /// A tap on a coming day's letter plans the template scheduled for it.
    private func plan(_ templateID: UUID, on date: Date) {
        guard let template = store.template(id: templateID) else { return }
        let session = store.makeSession(from: template, date: date, start: false)
        Haptics.success()
        toasts.show("Planned \(template.name) for \(store.shortDay(date))", symbol: "calendar.badge.checkmark") {
            store.removePlanned([session])
        }
    }
}

struct SavesBadge: View {
    let credits: Int
    let max: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<Swift.max(max, 1), id: \.self) { index in
                Image(systemName: index < credits ? "shield.fill" : "shield")
                    .font(.caption)
                    .foregroundStyle(index < credits ? Color.cyan : Color.secondary.opacity(0.5))
            }
        }
        .accessibilityLabel("\(credits) streak saves")
    }
}

struct WeekDotsView: View {
    let week: CurrentWeek
    /// Coming days: the initial of the planned workout (accent) or of the template scheduled that day.
    var marks: [Date: GeorgeStore.DayMark] = [:]
    /// Tapping a scheduled (not yet planned) day plans its template.
    var onPlan: ((Date, UUID) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: 0) {
                ForEach(week.dots) { dot in
                    let mark = dot.didWorkout ? nil : marks[dot.date]
                    VStack(spacing: 6) {
                        Text(dot.letter)
                            .font(.caption2.weight(dot.isToday ? .heavy : .semibold))
                            .foregroundStyle(dot.isToday ? Color.primary : Color.secondary)
                        ZStack {
                            if dot.didWorkout {
                                Circle()
                                    .fill(LinearGradient(colors: [Tone.flameGlow, Tone.flame], startPoint: .top, endPoint: .bottom))
                                    .shadow(color: Tone.flame.opacity(0.35), radius: 4, y: 2)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .heavy))
                                    .foregroundStyle(.white)
                            } else {
                                Circle()
                                    .fill(fill(for: dot, mark: mark))
                                if let mark {
                                    Text(mark.initial)
                                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                                        .foregroundStyle(Color.accentColor.opacity(mark.isPlanned ? 1 : 0.55))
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
            HStack(spacing: Space.s) {
                Text("\(week.effectiveDays)/\(week.goal) days this week")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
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

    private func fill(for dot: DayDot, mark: GeorgeStore.DayMark?) -> Color {
        if dot.didWorkout { return .orange }
        if mark?.isPlanned == true { return Color.accentColor.opacity(0.16) }
        return Color.secondary.opacity(dot.isFuture ? 0.08 : 0.18)
    }

    private func accessibilityText(for dot: DayDot, mark: GeorgeStore.DayMark?) -> String {
        let day = dot.date.formatted(.dateTime.weekday(.wide))
        if dot.didWorkout { return "\(day): trained" }
        if let mark { return "\(day): \(mark.isPlanned ? "planned" : "scheduled") \(mark.initial)" }
        return day
    }
}

/// "Up next" card: continue the running workout, today's planned one, what was done today, a rest
/// day, or the rotation suggestion – plus the energy forecast when a low day is coming.
struct UpNextCard: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(MuscleAnalytics.self) private var muscles
    @Environment(LiveWorkoutController.self) private var live
    @Environment(Router.self) private var router
    @Environment(HealthKitManager.self) private var health
    @Environment(ExerciseLibrary.self) private var library
    @Environment(ToastCenter.self) private var toasts
    @State private var showPlanWeek = false
    /// Readiness numbers kept between redraws (`readinessInfo(for:)`).
    @State private var readinessCache = UpNextReadinessCache()

    var body: some View {
        // Saved changes (workouts, templates) move the revision; a running workout's sets don't. Sets
        // of a workout on another device move `liveRevision` (the "On your Mac" hero).
        let _ = (store.revision, store.liveRevision)
        // Worked out once per redraw: the content and the card's colour both follow it.
        let state = heroState()
        let heroLook = look(for: state)
        VStack(alignment: .leading, spacing: Space.m) {
            content(for: state)
            energyForecast
        }
        .padding(Space.l)
        .heroSurface(tint: heroLook.tint, symbol: heroLook.symbol)
        .animation(.snappy, value: heroLook.symbol)
        .sheet(isPresented: $showPlanWeek) {
            // Only the energy hint opens it here: the low day starts out lighter.
            PlanWeekSheet(preferLighter: true)
        }
    }

    /// What Today's hero shows, in order of importance.
    private enum HeroState {
        case running(WorkoutSession)
        /// Running on another iPhone, iPad or Mac (synced).
        case otherDevice(WorkoutSession)
        case planned(WorkoutSession)
        case done(WorkoutSession)
        case rest(reason: String, suggestion: WorkoutTemplate)
        case suggestion(WorkoutTemplate)
        case start
    }

    private func heroState() -> HeroState {
        if let session = live.session { return .running(session) }
        if let other = live.workoutOnOtherDevice { return .otherDevice(other) }
        if let planned = store.plannedToday().first { return .planned(planned) }
        if let done = store.performedToday().first { return .done(done) }
        if let suggestion = store.suggestedTemplate(in: store.activeProgram) {
            if let reason = restReason(for: suggestion) { return .rest(reason: reason, suggestion: suggestion) }
            return .suggestion(suggestion)
        }
        return .start
    }

    /// The hero's wash and watermark: the workout's own colour and symbol, calm colours otherwise.
    private func look(for state: HeroState) -> (tint: Color, symbol: String) {
        switch state {
        case .running(let session), .otherDevice(let session), .planned(let session):
            return (Color(hex: session.displayColorHex), session.kind.symbol)
        case .done:
            return (.green, "checkmark.seal.fill")
        case .rest:
            return (.indigo, "moon.zzz.fill")
        case .suggestion(let template):
            return (Color(hex: template.displayColorHex), template.kind.symbol)
        case .start:
            return (.accentColor, "sparkles")
        }
    }

    @ViewBuilder
    private func content(for state: HeroState) -> some View {
        switch state {
        case .running(let session):
            hero(
                eyebrow: "In progress", eyebrowSymbol: "waveform.path.ecg", eyebrowTint: Tone.goodText,
                title: session.title,
                subtitle: "\(live.content.completedSets) of \(live.content.totalSets) sets done" + (live.currentItem.map { " · next: \($0.name)" } ?? ""),
                progress: Double(live.content.completedSets) / Double(max(1, live.content.totalSets)),
                buttonTitle: "Continue Workout", symbol: "play.fill",
                onOpen: { live.isPresented = true }
            ) {
                live.isPresented = true
            }
        case .otherDevice(let other):
            // No second Start here – continue it here.
            hero(
                eyebrow: "On \(ThisDevice.ownerName(of: other))", eyebrowSymbol: "iphone.and.arrow.forward", eyebrowTint: Tone.goodText,
                title: other.title,
                subtitle: "\(other.content.completedSets) of \(other.content.totalSets) sets done · running there now",
                buttonTitle: "Continue Here", symbol: "play.fill",
                onOpen: { router.open(.session(other.id)) }
            ) {
                live.continueHere(other)
            }
        case .planned(let planned):
            hero(
                eyebrow: "Planned today", eyebrowSymbol: "calendar", eyebrowTint: .accentColor,
                title: planned.title,
                // From a plan: its week and minutes ("W9 · FULL BODY C · ~110 min").
                subtitle: store.plannedLine(for: planned) ?? (planned.subtitle.isEmpty ? planned.summaryLine : planned.subtitle),
                buttonTitle: "Start Workout", symbol: "play.fill",
                onOpen: { router.open(.session(planned.id)) }
            ) {
                live.requestStart(.session(planned))
            }
        case .done(let done):
            doneToday(done)
        case .rest(let reason, let suggestion):
            restDay(reason: reason, suggestion: suggestion)
        case .suggestion(let suggestion):
            hero(
                eyebrow: "Up next" + (suggestion.program.map { " · \($0.name)" } ?? ""), eyebrowSymbol: "sparkles", eyebrowTint: .accentColor,
                title: suggestion.name,
                // A plan template: the week a Start runs ("W9 · FULL BODY C · ~110 min").
                subtitle: store.startLine(for: suggestion)?.text
                    ?? (suggestion.subtitle.isEmpty ? suggestion.summaryLine : suggestion.subtitle),
                buttonTitle: "Start \(suggestion.name)", symbol: "play.fill",
                onOpen: { router.open(.template(suggestion.id)) }
            ) {
                store.requestStart(suggestion, live: live, toasts: toasts)
            }
            readiness(for: suggestion)
            otherTemplates(excluding: suggestion)
        case .start:
            getStarted
        }
    }

    @ViewBuilder
    private var getStarted: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            header("Get started", symbol: "sparkles", tint: .accentColor)
            Text("Set up your first program")
                .font(.title.weight(.bold))
                .padding(.top, Space.xxs)
            Text("Programs hold templates — reusable workouts like UPPER or LOWER. Create one, import a plan (e.g. written by an AI), or try a sample.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
            Button {
                router.showCreate = true
            } label: {
                Label("Create", systemImage: "plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            HStack {
                Button {
                    router.showImport = true
                } label: {
                    Label("Import CSV", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                }
                Menu {
                    ForEach(GeorgeStore.SampleProgram.allCases) { sample in
                        Button {
                            if let program = store.loadSampleProgram(sample) {
                                toasts.show("Added \u{201C}\(program.name)\u{201D}", symbol: "wand.and.stars")
                            }
                        } label: {
                            Label {
                                Text(sample.title)
                                Text(sample.detail)
                            } icon: {
                                Image(systemName: sample.symbol)
                            }
                        }
                    }
                } label: {
                    Label("Sample Program", systemImage: "wand.and.stars").frame(maxWidth: .infinity)
                }
                .menuStyle(.button)
            }
            .buttonStyle(.glass)
    }

    // MARK: Done today / rest day

    /// A workout was done today: what it was, what's next – and a quiet way to train again anyway.
    @ViewBuilder
    private func doneToday(_ done: WorkoutSession) -> some View {
        let next = store.nextUp()
        Button {
            router.open(.session(done.id))
        } label: {
            HStack(alignment: .center, spacing: Space.s) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    header("Done today", symbol: "checkmark.seal.fill", tint: Tone.goodText)
                    Text(store.displayName(of: done))
                        .font(.title.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                        .padding(.top, Space.xxs)
                    Text(doneLine(done))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                // The seal of a done day: a filled check that pops in once.
                Image(systemName: "checkmark")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(Color.green.gradient, in: Circle())
                    .shadow(color: .green.opacity(0.35), radius: 10, y: 4)
                    .symbolEffect(.bounce, value: done.id)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        // Same rule as the streak and the week dots: a short routine is done, but no training day yet.
        if !TrainingDays.isTrainingDay(Date(), in: store.trainingEntries(healthEntries: health.externalWorkouts), calendar: store.calendar) {
            Label("Doesn't count toward your streak yet (min \(store.settings.minimumMinutes) min)", systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if let next {
            HStack(spacing: 10) {
                Label(nextText(next), systemImage: "arrow.forward.circle")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Button("Start anyway") { start(next) }
                    .font(.subheadline)
                    .buttonStyle(.glass)
            }
        }
    }

    /// Goal met, nothing scheduled or tired muscles: a rest day, with a stretch routine instead.
    @ViewBuilder
    private func restDay(reason: String, suggestion: WorkoutTemplate) -> some View {
        let next = store.nextUp()
        VStack(alignment: .leading, spacing: Space.xs) {
            header("Recovery", symbol: "moon.zzz.fill", tint: Tone.calmText)
            Text("Rest day")
                .font(.title.weight(.bold))
                .padding(.top, Space.xxs)
            Text(next.map(nextText) ?? "Next: \(suggestion.name)")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(reason)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Space.xxs)
        }
        HStack(spacing: 8) {
            Button {
                stretchInstead()
            } label: {
                Label("Stretch instead", systemImage: "figure.flexibility")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .tint(.green)
            Button {
                store.requestStart(suggestion, live: live, toasts: toasts)
            } label: {
                Label("Start \(suggestion.name)", systemImage: "play.fill")
                    .font(.subheadline)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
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

    private func nextText(_ next: GeorgeStore.NextUp) -> String {
        "Next: \(next.name)" + (next.date.map { " · \(store.shortDay($0))" } ?? "")
    }

    private func start(_ next: GeorgeStore.NextUp) {
        if let session = next.session {
            live.requestStart(.session(session))
        } else if let template = next.template {
            store.requestStart(template, live: live, toasts: toasts)
        }
    }

    /// Why today is a rest day (nil: it isn't). Only when the week has room to spare.
    private func restReason(for suggestion: WorkoutTemplate) -> String? {
        let week = store.streakSummary(healthEntries: health.externalWorkouts).thisWeek
        if week.status == .onBreak { return "Break week – your streak is safe. Rest as long as you need." }
        if week.neededDays == 0 {
            return "Weekly goal met – \(week.effectiveDays) of \(week.goal) days. Rest is part of the plan."
        }
        let available = week.remainingDays - (week.workedOutToday ? 1 : 0)
        guard week.neededDays < available else { return nil }
        let more = "\(week.neededDays) more day\(week.neededDays == 1 ? "" : "s") this week"
        if store.isUnscheduledDay(in: store.activeProgram) {
            return "Nothing is scheduled today – \(more), with room to spare."
        }
        let info = readinessInfo(for: suggestion)
        if info.score < 0.7, !info.fatigued.isEmpty, info.fresher == nil {
            return "Muscles \(Int((info.score * 100).rounded())) % ready – recovery is training too (\(more))."
        }
        return nil
    }

    /// The suggestion's readiness, its tired muscles and a fresher template – worked out once per
    /// suggestion, saved change, change of the muscle analytics and quarter hour, not twice per redraw
    /// (with every template of the program decoded each time).
    private func readinessInfo(for suggestion: WorkoutTemplate) -> UpNextReadinessCache.Info {
        // At launch, until the history is in (read off the main thread), nothing is said about muscles.
        guard muscles.historyIsReady else { return UpNextReadinessCache.Info(score: 1, fatigued: [], fresher: nil) }
        let key = UpNextReadinessCache.Key(template: suggestion.id, revision: store.revision, engine: muscles.engineKey,
                                           quarterHour: Int(Date().timeIntervalSinceReferenceDate / 900))
        if let info = readinessCache.info(for: key) { return info }
        let content = suggestion.content
        let fatigued = muscles.fatiguedTargets(of: content, kind: suggestion.kind)
        let score = muscles.readiness(of: content, kind: suggestion.kind)
        // Only offered next to tired muscles.
        let fresher = fatigued.isEmpty ? nil : fresherAlternative(to: suggestion, score: score)
        let info = UpNextReadinessCache.Info(score: score, fatigued: fatigued, fresher: fresher)
        readinessCache.keep(info, for: key)
        return info
    }

    /// A short routine for the time of day, started like any template.
    private func stretchInstead() {
        let hour = Calendar.current.component(.hour, from: Date())
        let id = hour < 11 ? "morning-mobility" : (hour >= 19 ? "evening-wind-down" : "hip-openers")
        guard let routine = RoutineLibrary.routine(id: id) ?? RoutineLibrary.all.first else { return }
        let result = store.templateForRoutine(routine, catalog: library.catalog)
        live.requestStart(.template(result.template))
    }

    // MARK: Energy forecast

    @ViewBuilder
    private var energyForecast: some View {
        if live.session == nil, let low = store.expectedLowEnergyDay(within: 3) {
            Button {
                showPlanWeek = true
            } label: {
                // A tendency, not a forecast: "Energy often dips around Wed – plan it lighter?"
                let day = store.shortDay(low)
                let when = day == "today" || day == "tomorrow" ? day : "around \(day)"
                Label("Energy often dips \(when) – plan it lighter?", systemImage: "battery.25percent")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Tone.cautionText)
                    .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
        }
    }

    private func header(_ text: String, symbol: String, tint: Color) -> some View {
        Eyebrow(text: text, symbol: symbol, tint: tint)
    }

    /// The hero: what it is about (eyebrow), the workout's name large, a line on what it holds – and
    /// one big button. The card's colour and watermark come from the workout (`look(for:)`).
    private func hero(
        eyebrow: String, eyebrowSymbol: String, eyebrowTint: Color,
        title: String, subtitle: String, progress: Double? = nil,
        buttonTitle: String, symbol: String, onOpen: @escaping () -> Void, action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(alignment: .center) {
                        header(eyebrow, symbol: eyebrowSymbol, tint: eyebrowTint)
                        Spacer(minLength: Space.xs)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .background(Color.primary.opacity(0.06), in: Circle())
                            .accessibilityHidden(true)
                    }
                    Text(title)
                        .font(.title.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                        .padding(.top, Space.xxs)
                    Text(subtitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    if let progress {
                        // A running workout: how far it is, like live mode's bar.
                        ProgressBar(progress: progress)
                            .padding(.top, Space.xs)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityHint("Shows the details")
            Button(action: action) {
                Label(buttonTitle, systemImage: symbol)
                    .font(.headline)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent)
            .tint(.accentColor)
        }
    }

    /// Shown only when muscles the suggestion targets are still recovering, with a fresher alternative.
    @ViewBuilder
    private func readiness(for suggestion: WorkoutTemplate) -> some View {
        let info = readinessInfo(for: suggestion)
        if !info.fatigued.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ReadinessHint(fatigued: info.fatigued, readiness: info.score, compact: true)
                if let fresher = info.fresher {
                    Button {
                        store.requestStart(fresher.template, live: live, toasts: toasts)
                    } label: {
                        Label("Fresher: \(fresher.template.name) · \(Int((fresher.score * 100).rounded())) % ready", systemImage: "arrow.triangle.swap")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.glass)
                }
            }
        }
    }

    private func fresherAlternative(to suggestion: WorkoutTemplate, score: Double) -> (template: WorkoutTemplate, score: Double)? {
        let others = (store.activeProgram?.orderedTemplates ?? []).filter { $0.id != suggestion.id && $0.isPlannable }
        let scored = others.compactMap { template -> (template: WorkoutTemplate, score: Double)? in
            let content = template.content
            guard !muscles.plannedLoad(content, kind: template.kind).isEmpty else { return nil }
            return (template: template, score: muscles.readiness(of: content, kind: template.kind))
        }
        guard let best = scored.max(by: { $0.score < $1.score }), best.score >= score + 0.15 else { return nil }
        return best
    }

    /// Quick-start chips for the other templates of the active program.
    @ViewBuilder
    private func otherTemplates(excluding suggestion: WorkoutTemplate) -> some View {
        // Empty templates (just created) aren't offered as a quick start.
        let others = (store.activeProgram?.orderedTemplates ?? []).filter { $0.id != suggestion.id && $0.isPlannable }
        if !others.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(others) { template in
                        Button {
                            store.requestStart(template, live: live, toasts: toasts)
                        } label: {
                            Label(template.name, systemImage: "play.fill")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.glass)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }
}

/// Up next's readiness numbers, kept between redraws: the rest-day check and the readiness hint asked
/// for the same numbers on every redraw, decoding every template of the program each time.
final class UpNextReadinessCache {
    struct Key: Equatable {
        var template: UUID
        /// Saved changes (a template edited, the program changed).
        var revision: Int
        /// The muscle analytics (the log, the profile, other sports).
        var engine: MuscleAnalytics.EngineKey
        /// Muscles recover as time goes by: worked out again every quarter of an hour.
        var quarterHour: Int
    }

    struct Info {
        var score: Double
        var fatigued: [MuscleFreshness]
        var fresher: (template: WorkoutTemplate, score: Double)?
    }

    private var keptKey: Key?
    private var kept: Info?

    func info(for key: Key) -> Info? {
        guard key == keptKey, let kept else { return nil }
        // A fresher template deleted meanwhile is looked for again.
        if let template = kept.fresher?.template, template.modelContext == nil || template.isDeleted { return nil }
        return kept
    }

    func keep(_ info: Info, for key: Key) {
        keptKey = key
        kept = info
    }
}
