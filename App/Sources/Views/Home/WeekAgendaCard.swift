import SwiftUI
import BinisoftKit
import GeorgeCore

/// Today's "This Week": the streak (its own button to the streak screen) and saves, how the week
/// stands, the seven days – a tap on a day shows what it holds below the strip, without leaving
/// Today – and Plan Week, last week's missed plans, the rescue and the energy dip. It replaces the
/// streak, Coming Up and missed-plans cards; the Mac's Today shows the same card.
struct WeekAgendaCard: View {
    /// Wide layouts (Mac, iPad): every day that holds something is listed under the strip.
    var expanded = false

    @Environment(GeorgeStore.self) private var store
    @Environment(HealthKitManager.self) private var health
    @Environment(Router.self) private var router
    @Environment(LiveWorkoutController.self) private var live
    @Environment(ToastCenter.self) private var toasts
    /// The day shown under the strip (an index into the week); nil: today.
    @State private var selection: Int?
    @State private var showPlanWeek = false
    /// Plan Week opened from the energy hint: the low day starts out lighter.
    @State private var planLighter = false
    @State private var showMissed = false
    @State private var showRescue = false

    var body: some View {
        // Saved changes move the revision (a running workout's sets don't: no refetch on every tick).
        let _ = store.revision
        let summary = store.streakSummary(healthEntries: health.externalWorkouts)
        let week = summary.thisWeek
        let agenda = store.todayWeek(for: week)
        let todayIndex = agenda.days.firstIndex(where: \.isToday) ?? 0
        let selected = min(max(selection ?? todayIndex, 0), max(agenda.days.count - 1, 0))
        let status = store.weekStatusLine(healthEntries: health.externalWorkouts)
        VStack(alignment: .leading, spacing: Space.m) {
            CardHeader(title: "This Week") {
                HStack(spacing: Space.xs) {
                    streakButton(summary.currentWeeks)
                    SavesBadge(credits: summary.credits, max: summary.maxCredits)
                }
            }
            statusRow(status.long, week: week)
            WeekStrip(days: cells(agenda.days, week: week),
                      selection: Binding<Int?>(get: { selected }, set: { selection = $0 }))
            if expanded {
                allDays(agenda)
            } else if agenda.days.indices.contains(selected) {
                let day = agenda.days[selected]
                // Today with nothing on it is said by the hero above; the strip doesn't repeat it.
                if !(day.isToday && day.entries.isEmpty && agenda.scheduled[store.calendar.startOfDay(for: day.date)] == nil) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Eyebrow(text: dayTitle(day))
                        dayRows(day, agenda: agenda)
                    }
                }
            }
            footer(week)
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Radius.card)
        .sheet(isPresented: $showPlanWeek, onDismiss: { planLighter = false }) {
            PlanWeekSheet(preferLighter: planLighter)
        }
        .sheet(isPresented: $showMissed) {
            MissedLastWeekSheet(weekStart: week.weekStart)
        }
        .sheet(isPresented: $showRescue) {
            RescueSheet()
        }
    }

    // MARK: Header and status

    /// The streak as its own button: the card's other parts do their own thing.
    private func streakButton(_ weeks: Int) -> some View {
        Button {
            router.show(.streak)
        } label: {
            HStack(spacing: Space.xxs) {
                Image(systemName: "flame.fill")
                    .foregroundStyle(weeks > 0
                        ? AnyShapeStyle(LinearGradient(colors: [Tone.flameGlow, Tone.flame], startPoint: .top, endPoint: .bottom))
                        : AnyShapeStyle(Ink.secondary))
                    .symbolEffect(.bounce, value: weeks)
                Text("\(weeks) wk")
                    .monospacedDigit()
                    .foregroundStyle(Ink.primary)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, Space.s)
            .padding(.vertical, Space.xxs)
            .background(Capsule().fill((weeks > 0 ? Tone.flame : Color.secondary).opacity(0.13)))
            // The capsule stays compact; the hit area is a full 44 pt.
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Streak: \(weeks) week\(weeks == 1 ? "" : "s")")
        .accessibilityHint("Opens the streak")
    }

    private func statusRow(_ text: String, week: CurrentWeek) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(spacing: Space.s) {
                Text(text)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if week.status != .onBreak && week.goal > 0 {
                    flameBar(week.progress)
                }
            }
            // The active program's plan: its week's gym and cardio units ("Week 9 · Gym 2 of 3 · Cardio 1 of 3").
            if let units = store.programWeekUnitsLine() {
                Label(units, systemImage: "calendar")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            MacHealthNote(topic: .streak)
        }
    }

    /// The week's goal as a slim flame bar.
    private func flameBar(_ progress: Double) -> some View {
        Capsule()
            .fill(Color.secondary.opacity(0.16))
            .frame(width: 96, height: 6)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(colors: [Tone.flameGlow, Tone.flame], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 96 * min(1, max(0, progress)), height: 6)
            }
            .accessibilityHidden(true)
    }

    // MARK: Days

    /// GeorgeCore's week as the strip's cells: the streak's letters, a planned day's ring in its
    /// workout's colour.
    private func cells(_ days: [WeekAgenda.Day], week: CurrentWeek) -> [DayCell.Model] {
        let calendar = store.calendar
        return days.map { day in
            let letter = week.dots.first { calendar.isDate($0.date, inSameDayAs: day.date) }?.letter
                ?? day.date.formatted(.dateTime.weekday(.narrow))
            return DayCell.Model(weekdayLetter: letter, dayNumber: calendar.component(.day, from: day.date), mark: Self.mark(day.mark),
                                 isToday: day.isToday, lowEnergy: day.isLowEnergy, accessibilityText: day.accessibilityText)
        }
    }

    private static func mark(_ mark: WeekAgenda.Mark) -> DayCell.Mark {
        switch mark {
        case .done: return .done
        case .planned(let colorHex, let initial): return .planned(tint: colorHex.map { Color(hex: $0) } ?? Color.secondary, initial: initial)
        case .scheduled(let initial): return .scheduled(initial: initial)
        case .missed: return .missed
        case .none: return DayCell.Mark.none
        }
    }

    /// "Today", "Wed 18".
    private func dayTitle(_ day: WeekAgenda.Day) -> String {
        day.isToday ? "Today" : day.date.formatted(.dateTime.weekday(.abbreviated).day())
    }

    /// Wide layouts: today and every day that holds something, one after the other.
    private func allDays(_ agenda: GeorgeStore.TodayWeek) -> some View {
        let calendar = store.calendar
        return VStack(alignment: .leading, spacing: Space.s) {
            ForEach(agenda.days) { day in
                if day.isToday || !day.entries.isEmpty || agenda.scheduled[calendar.startOfDay(for: day.date)] != nil {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Eyebrow(text: dayTitle(day))
                        dayRows(day, agenda: agenda)
                    }
                }
            }
        }
    }

    /// What a day holds: workouts done (open them), planned (▶ starts), missed (do today, start,
    /// skip), the program's template for it (Plan) – or nothing.
    @ViewBuilder
    private func dayRows(_ day: WeekAgenda.Day, agenda: GeorgeStore.TodayWeek) -> some View {
        let calendar = store.calendar
        let dayStart = calendar.startOfDay(for: day.date)
        let isPast = dayStart < calendar.startOfDay(for: Date())
        let scheduled = agenda.scheduled[dayStart]
        if day.entries.isEmpty && scheduled == nil {
            Text(isPast ? "No workout" : "Nothing planned")
                .font(.subheadline)
                .foregroundStyle(Ink.secondary)
                .frame(minHeight: 44, alignment: .leading)
        }
        ForEach(day.entries) { entry in
            if let session = agenda.sessions[entry.id] {
                switch entry.state {
                case .done:
                    doneRow(entry, session: session)
                case .planned:
                    if isPast {
                        MissedPlanRow(session: session)
                    } else {
                        plannedRow(entry, session: session)
                    }
                }
            }
        }
        if let scheduled {
            scheduledRow(scheduled, on: dayStart)
        }
    }

    private func doneRow(_ entry: WeekAgenda.Entry, session: WorkoutSession) -> some View {
        Button {
            router.open(.session(session.id))
        } label: {
            HStack(spacing: Space.s) {
                KindIcon(kind: session.kind, colorHex: session.displayColorHex, size: 28)
                rowText(entry.title, detail: session.summaryLine(energy: store.displayEnergy(for: session)))
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Ink.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the workout")
    }

    private func plannedRow(_ entry: WeekAgenda.Entry, session: WorkoutSession) -> some View {
        HStack(spacing: Space.s) {
            Button {
                router.open(.session(session.id))
            } label: {
                HStack(spacing: Space.s) {
                    KindIcon(kind: session.kind, colorHex: session.displayColorHex, size: 28)
                    // From a plan: its week and minutes ("W9 · FULL BODY C · ~110 min").
                    rowText(entry.title, detail: store.plannedLine(for: session) ?? session.summaryLine)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the workout")
            Button {
                live.requestStart(.session(session))
            } label: {
                Label("Start \(entry.title)", systemImage: "play.fill")
            }
            .buttonStyle(.georgeIcon)
        }
    }

    /// The program's template on a coming day, not planned yet: Plan puts it on the day.
    private func scheduledRow(_ template: WorkoutTemplate, on day: Date) -> some View {
        HStack(spacing: Space.s) {
            Button {
                router.open(.template(template.id))
            } label: {
                HStack(spacing: Space.s) {
                    KindIcon(kind: template.kind, colorHex: template.displayColorHex, size: 28)
                    rowText(template.name, detail: "Scheduled · not planned yet")
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the template")
            Button("Plan") {
                plan(template, on: day)
            }
            .buttonStyle(.georgeSecondary)
            .accessibilityLabel("Plan \(template.name) for \(store.shortDay(day))")
        }
    }

    private func rowText(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Ink.primary)
                .lineLimit(1)
            Text(detail)
                .font(.caption)
                .foregroundStyle(Ink.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Plans the template scheduled for a coming day; Undo removes it again.
    private func plan(_ template: WorkoutTemplate, on date: Date) {
        let session = store.makeSession(from: template, date: date, start: false)
        Haptics.success()
        toasts.show("Planned \(template.name) for \(store.shortDay(date))", symbol: "calendar.badge.checkmark") {
            store.removePlanned([session])
        }
    }

    // MARK: Footer

    @ViewBuilder
    private func footer(_ week: CurrentWeek) -> some View {
        // Last week's plans that weren't done (this week's show on their day).
        let missed = store.overdueSessions(limit: 10).filter { store.plannedDay(of: $0) < week.weekStart }.count
        // Never where Apple Health workouts are missing (the Mac): the week may be done on iPhone.
        let rescue = week.status == .rescueAvailable && !live.isActive && MacHealth.offersRescue(store)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.xs) { footerButtons(missed: missed, rescue: rescue) }
            VStack(alignment: .leading, spacing: Space.xs) { footerButtons(missed: missed, rescue: rescue) }
        }
        if live.session == nil, let low = store.expectedLowEnergyDay(within: 3) {
            Button {
                planLighter = true
                showPlanWeek = true
            } label: {
                // A tendency, not a forecast: "Energy often dips Wed – plan it lighter?"
                Label("Energy often dips \(store.shortDay(low)) – plan it lighter?", systemImage: "battery.25percent")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Tone.cautionText)
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func footerButtons(missed: Int, rescue: Bool) -> some View {
        Button {
            planLighter = false
            showPlanWeek = true
        } label: {
            Label("Plan Week", systemImage: "calendar.badge.plus")
        }
        .buttonStyle(.georgeSecondary)
        if missed > 0 {
            Button {
                showMissed = true
            } label: {
                HStack(spacing: Space.xxs) {
                    Text("\(missed) missed last week")
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.georgeSecondary)
        }
        if rescue {
            Button {
                showRescue = true
            } label: {
                // The streak's flame colour on the symbol only (a rescue saves the streak); the
                // accent stays the Start.
                Label {
                    Text("Rescue · \(store.settings.rescueMinutes) min")
                } icon: {
                    Image(systemName: "lifepreserver")
                        .foregroundStyle(Tone.flame)
                }
            }
            .buttonStyle(.georgeSecondary)
        }
    }
}

/// Last week's planned workouts that weren't done: move one to today, start it or skip it. Closes
/// itself once none is left.
private struct MissedLastWeekSheet: View {
    let weekStart: Date
    @Environment(GeorgeStore.self) private var store
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let missed = store.overdueSessions(limit: 10).filter { store.plannedDay(of: $0) < weekStart }
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(missed.enumerated()), id: \.element.id) { index, session in
                        if index > 0 { Divider() }
                        MissedPlanRow(session: session, startsAfterDismiss: true)
                            .padding(.vertical, Space.xs)
                    }
                }
                .padding(.horizontal, Space.m)
                .surface(Radius.card)
                .padding(Space.m)
            }
            .background(Ground.page)
            .navigationTitle("Missed Last Week")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .macSheet(width: 520, height: 480)
        // Do today's and Skip's Undo show above the sheet, not behind it.
        .toasts(toasts, bottomPadding: Space.l)
        .onChange(of: missed.isEmpty) { _, isEmpty in
            if isEmpty { dismiss() }
        }
    }
}
