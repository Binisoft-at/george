import SwiftUI
import SwiftData
import BinisoftKit
import GeorgeCore

/// A program's plan: every week with its days, kind and the cardio minutes of each workout (with the
/// week's total), the current week highlighted, the review days at the end – and the intensity guide
/// (zone label, RPE and heart-rate guide per phase kind), the one place it is edited.
struct WeekPlanView: View {
    let programID: UUID
    @Environment(GeorgeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Query private var programs: [Program]
    /// Worked out when the screen opens (every template's weeks).
    @State private var weeks: [WeekEntry] = []
    /// The intensity guide as typed, written with Done; `loadedDrafts` as it was when the screen opened.
    @State private var drafts: [PhaseKind: ZoneDraft] = [:]
    @State private var loadedDrafts: [PhaseKind: ZoneDraft] = [:]
    @State private var didLoad = false

    init(programID: UUID) {
        self.programID = programID
        _programs = Query(filter: #Predicate<Program> { $0.id == programID })
    }

    /// One week of the plan.
    private struct WeekEntry: Identifiable {
        var id: Int { week }
        var week: Int
        var dates: String?
        var badge: String?
        var titles: [String]
        /// "FULL BODY A 45 · FULL BODY B 42 · FULL BODY C 38 · 125 min cardio".
        var cardio: String?
        var isCurrent: Bool
    }

    /// A row of the intensity guide as typed.
    fileprivate struct ZoneDraft: Equatable {
        var zone = ""
        var rpe = ""
        var heartRate = ""

        init() {}

        init(_ guide: ZoneGuide?) {
            zone = guide?.zone ?? ""
            rpe = guide?.rpe?.text ?? ""
            heartRate = guide?.heartRate?.text ?? ""
        }

        /// A range typed that can't be read ("7 to", "fast").
        var isInvalid: Bool {
            [rpe, heartRate].contains { text in
                let trimmed = text.trimmingCharacters(in: .whitespaces)
                return !trimmed.isEmpty && IntensityRange(parsing: trimmed) == nil
            }
        }

        func guide(for kind: PhaseKind) -> ZoneGuide? {
            let label = zone.trimmingCharacters(in: .whitespacesAndNewlines)
            let rpe = IntensityRange(parsing: rpe)
            let heartRate = IntensityRange(parsing: heartRate)
            guard !label.isEmpty || rpe != nil || heartRate != nil else { return nil }
            return ZoneGuide(kind: kind, zone: label.isEmpty ? nil : label, rpe: rpe, heartRate: heartRate)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let program = programs.first, let plan = program.plan {
                    planList(program, plan: plan)
                } else {
                    ContentUnavailableView("No Plan", systemImage: "calendar",
                                           description: Text("Import a program with weeks to see its plan here."))
                }
            }
            .navigationTitle("Plan")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { saveAndClose() }
                        .fontWeight(.semibold)
                        .disabled(drafts.values.contains(where: \.isInvalid))
                }
            }
        }
        .macSheet(width: 600, height: 720)
        .onAppear(perform: load)
    }

    private func planList(_ program: Program, plan: ProgramPlan) -> some View {
        GroundedList {
            Section {
                Text(PlanText.programLine(plan: plan, on: Date(), calendar: store.calendar))
                    .font(.headline)
            } footer: {
                if !program.orderedTemplates.isEmpty {
                    Text("Cardio minutes are planned minutes per workout, from the plan's week versions.")
                }
            }
            Section("Weeks") {
                ForEach(weeks) { entry in
                    weekRow(entry)
                        // The current week in a neutral shade: marked, without spending the accent.
                        .listRowBackground(entry.isCurrent ? AnyView(Ground.card.overlay(Tone.selected.opacity(0.06))) : AnyView(Ground.card))
                }
                if let review = PlanText.reviewDays(of: plan, calendar: store.calendar) {
                    HStack {
                        Text("Review")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(PlanText.dayRange(review, calendar: store.calendar))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            intensitySection(plan)
        }
        .groupedList()
    }

    private func weekRow(_ entry: WeekEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Space.xs) {
                Text("Week \(entry.week)")
                    .font(.subheadline.weight(.semibold))
                if let badge = entry.badge {
                    Chip(text: badge, tint: Tone.infoText)
                }
                if entry.isCurrent {
                    Chip(text: "This week", systemImage: "calendar", tint: .secondary)
                }
                Spacer(minLength: Space.xxs)
                if let dates = entry.dates {
                    Text(dates)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !entry.titles.isEmpty {
                Text(entry.titles.joined(separator: " · "))
                    .font(.caption)
                    .italic()
                    .foregroundStyle(.secondary)
            }
            if let cardio = entry.cardio {
                Label(cardio, systemImage: "bicycle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, Space.xxs)
        .accessibilityElement(children: .combine)
    }

    // MARK: Intensity guide

    private func intensitySection(_ plan: ProgramPlan) -> some View {
        Section {
            ForEach(PhaseKind.allCases, id: \.self) { kind in
                ZoneGuideRow(kind: kind, draft: binding(for: kind))
            }
            .disabled(plan.isNewerFormat)
        } header: {
            Text("Intensity guide")
        } footer: {
            Text(plan.isNewerFormat
                 ? "A newer George wrote this plan – update George on this device to edit it."
                 : "Shown on every cardio phase of this program's workouts from now on. Heart rate is a guide, never a target; planned workouts keep the guide they were made with.")
        }
    }

    private func binding(for kind: PhaseKind) -> Binding<ZoneDraft> {
        Binding(get: { drafts[kind] ?? ZoneDraft() }, set: { drafts[kind] = $0 })
    }

    // MARK: Data

    private func load() {
        guard !didLoad, let program = programs.first, let plan = program.plan else { return }
        didLoad = true
        let calendar = store.calendar
        var current: Int?
        if case .week(let week)? = plan.position(on: Date(), calendar: calendar) { current = week }
        let templates = program.orderedTemplates.filter(\.isPlannable)
        let overviews = templates.map { template in (name: template.name, rows: template.content.weekOverview(plan: plan)) }
        let count = plan.weekCount ?? overviews.map { overview in overview.rows.count }.max() ?? 0
        weeks = (count > 0 ? Array(1...count) : []).map { week in
            let rows = overviews.map { overview in (name: overview.name, row: overview.rows.first { row in row.week == week }) }
            var titles: [String] = []
            for title in rows.flatMap({ entry in entry.row?.versionTitles ?? [] }) where !titles.contains(title) {
                titles.append(title)
            }
            let cardio = rows.map { entry in (name: entry.name, seconds: entry.row?.cardioSeconds ?? 0) }
            return WeekEntry(week: week, dates: plan.dates(ofWeek: week, calendar: calendar).map { PlanText.dayRange($0, calendar: calendar) },
                             badge: PlanText.weekBadge(week: week, plan: plan), titles: titles,
                             cardio: PlanText.cardioLine(cardio), isCurrent: week == current)
        }
        drafts = Dictionary(uniqueKeysWithValues: PhaseKind.allCases.map { ($0, ZoneDraft(plan.guide(for: $0))) })
        loadedDrafts = drafts
    }

    /// Writes the rows of the intensity guide that were edited (new workouts take them; made ones keep
    /// theirs). The others stay as stored – also when the plan changed meanwhile (a sync, an import).
    private func saveAndClose() {
        defer { dismiss() }
        let edited = Set(PhaseKind.allCases.filter { drafts[$0] != loadedDrafts[$0] })
        guard !edited.isEmpty, let program = programs.first, let plan = program.plan, !plan.isNewerFormat else { return }
        let guides = edited.compactMap { kind in (drafts[kind] ?? ZoneDraft()).guide(for: kind) }
        program.plan = plan.replacingGuides(of: edited, with: guides)
        store.save()
    }
}

/// One phase kind of the intensity guide: zone label, RPE range and heart-rate guide.
private struct ZoneGuideRow: View {
    let kind: PhaseKind
    @Binding var draft: WeekPlanView.ZoneDraft

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(kind.displayName)
                .font(.subheadline.weight(.semibold))
            HStack(spacing: Space.xs) {
                field("Zone", text: $draft.zone, width: 60)
                field("RPE", text: $draft.rpe, width: 70)
                field("HR guide", text: $draft.heartRate, width: 100)
            }
            if draft.isInvalid {
                Text("Use a number or a range like 3–4.")
                    .font(.caption)
                    .foregroundStyle(Tone.badText)
            }
        }
        .padding(.vertical, Space.xxs)
    }

    private func field(_ title: String, text: Binding<String>, width: CGFloat) -> some View {
        TextField(title, text: text)
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: width)
            .font(.callout)
            .accessibilityLabel("\(kind.displayName) \(title)")
    }
}
