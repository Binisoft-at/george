import SwiftUI
import UniformTypeIdentifiers
import BinisoftKit
import GeorgeCore

extension GeorgeStore {
    /// One template as a George CSV file (anyone with George can import it): its week versions and
    /// alternatives, without the program's values and zone rows – each cardio phase carries its
    /// intensity guide instead.
    func exportCSV(for template: WorkoutTemplate) -> String {
        let plan = template.program?.plan
        let workout = ProgramCSV.ExportWorkout(
            name: template.name, subtitle: template.subtitle, kind: template.kind, order: 1,
            scheduleDays: template.scheduleDays, notes: template.notes, tags: template.tags,
            content: template.content.applyingZoneGuides(plan?.zones ?? []), key: Self.workoutKey(of: template, in: plan)
        )
        return ProgramCSV.export(ProgramCSV.ExportProgram(name: template.program?.name ?? template.name, workouts: [workout]), unit: unit)
    }
}

/// Everything the routine sheet shows – plain data, so it renders off-screen into a PDF. A long or
/// structured workout keeps its sections and circuits (owner correction 2); a plan template prints
/// the week chosen (its versions resolved), not the base.
struct RoutineSheetData {
    struct Row: Identifiable {
        let id: UUID
        /// "3", or "A2" for an exercise of a superset/circuit.
        let badge: String
        let name: String
        let prescription: String
        let steps: [String]
        let muscles: String
    }

    /// Exercises done together: one exercise, or a superset/circuit with its rounds ("Circuit A ·
    /// 4 rounds · rest 1:00").
    struct Group: Identifiable {
        let id: UUID
        let header: String?
        let rows: [Row]
    }

    /// A part or section of the workout ("CONDITIONING · circuit 3 × 4 rounds · ~12 min").
    struct Section: Identifiable {
        let id: String
        let title: String?
        let detail: String?
        let groups: [Group]
    }

    let title: String
    let subtitle: String
    /// "Week 9 of 12" for a plan template.
    let weekLabel: String?
    let minutes: Int
    let sections: [Section]

    var rows: [Row] { sections.flatMap { $0.groups.flatMap(\.rows) } }

    /// `week`: the plan week to print (nil: the base workout).
    @MainActor
    static func make(template: WorkoutTemplate, library: ExerciseLibrary, unit: WeightUnit, week: Int? = nil) -> RoutineSheetData {
        let stored = template.content
        let programPlan = template.program?.plan
        let planned = stored.hasPlan && week != nil
        // Cardio phases read with the program's intensity guide ("Hard · 4 × 4:00 · RPE 7–8").
        let content = (planned ? WorkoutContent(blocks: stored.prescription(forWeek: week)) : stored)
            .applyingZoneGuides(programPlan?.zones ?? [])
        let seconds = planned ? stored.estimatedSeconds(forWeek: week) : content.estimatedSeconds()
        let weekCount = programPlan?.weekCount
        let weekLabel = planned ? week.map { w in "Week \(w)" + (weekCount.map { " of \($0)" } ?? "") } : nil
        return RoutineSheetData(title: template.name, subtitle: template.subtitle, weekLabel: weekLabel,
                                minutes: max(1, Int((Double(seconds) / 60).rounded())),
                                sections: sections(of: content, library: library, unit: unit))
    }

    /// One section per outline row of a structured workout, else a single untitled one.
    @MainActor
    private static func sections(of content: WorkoutContent, library: ExerciseLibrary, unit: WeightUnit) -> [Section] {
        let outline = content.outline()
        let structured = content.wantsOutline || outline.contains { $0.title != "EXERCISES" }
        let runs = structured ? outline : [OutlineRow(id: "all", title: "", detail: "", blockIndices: Array(content.blocks.indices))]
        var number = 0
        var letter = 0
        return runs.map { run in
            let groups = run.blockIndices.filter { content.blocks.indices.contains($0) }.compactMap { index -> Group? in
                let block = content.blocks[index]
                guard !block.items.isEmpty else { return nil }
                let grouped = block.style.isGrouped && block.items.count > 1
                let groupLetter = String(Character(UnicodeScalar(65 + letter % 26) ?? "A"))
                if grouped { letter += 1 }
                let rows = block.items.enumerated().map { offset, item -> Row in
                    let badge: String
                    if grouped {
                        badge = groupLetter + String(offset + 1)
                    } else {
                        number += 1
                        badge = String(number)
                    }
                    // A cardio phase has no how-to or muscles of its own.
                    let match = item.isExerciseItem ? library.exercise(for: item) : nil
                    return Row(id: item.id, badge: badge, name: item.name, prescription: item.prescription(unit: unit),
                               steps: Array((match?.steps ?? []).prefix(3)),
                               muscles: item.isExerciseItem ? library.muscles(for: item).prefix(3).joined(separator: ", ") : "")
                }
                return Group(id: block.id, header: grouped ? groupHeader(block, letter: groupLetter) : nil, rows: rows)
            }
            return Section(id: run.id, title: structured ? run.title : nil, detail: structured ? run.detail : nil, groups: groups)
        }
    }

    /// "Circuit A · 4 rounds · rest 1:00".
    private static func groupHeader(_ block: WorkoutBlock, letter: String) -> String {
        var parts = ["\(block.style.displayName) \(letter)", "\(block.roundCount) rounds"]
        if let rest = block.restAfterRoundSeconds, rest > 0 {
            parts.append("rest \(Format.shortDuration(rest))" + (block.roundRest == .betweenRounds ? " between rounds" : ""))
        }
        return parts.joined(separator: " · ")
    }

    /// "Morning Stretch (12 min)\n1. Cat-Cow – 2 × 45s …"
    var text: String {
        var lines = ["\(title) (about \(minutes) min)"]
        if !subtitle.isEmpty { lines.append(subtitle) }
        if let weekLabel { lines.append(weekLabel) }
        for section in sections {
            lines.append("")
            if let title = section.title { lines.append([title, section.detail].compactMap { $0 }.joined(separator: " · ")) }
            for group in section.groups {
                if let header = group.header { lines.append(header) }
                for row in group.rows {
                    lines.append("\(row.badge). \(row.name) – \(row.prescription)")
                    for step in row.steps { lines.append("   • \(step)") }
                }
            }
        }
        lines.append("")
        lines.append("Made with George – your gym buddy")
        return lines.joined(separator: "\n")
    }
}

/// The printable routine: George's deep orange header band, then numbered exercises with how long
/// or how many, the muscles and the key cues. A4 width, white paper, the share picture's orange
/// family (`BrandPalette`); every word keeps 4.5 : 1 – white only on the deep orange, never on the
/// brand or body orange.
struct RoutineSheetView: View {
    let data: RoutineSheetData

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 18) {
                ForEach(data.sections) { section in
                    if let title = section.title {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title)
                                .font(.system(size: 13, weight: .heavy))
                                .tracking(1.5)
                                .foregroundStyle(BrandPalette.ink)
                            if let detail = section.detail {
                                Text(detail)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(BrandPalette.slate)
                            }
                        }
                        .padding(.top, 6)
                    }
                    ForEach(section.groups) { group in
                        if let header = group.header {
                            Label(header, systemImage: "arrow.triangle.2.circlepath")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(BrandPalette.deep)
                        }
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(group.rows) { row in
                                rowView(row)
                            }
                        }
                        .padding(.leading, group.header == nil ? 0 : 10)
                        .overlay(alignment: .leading) {
                            if group.header != nil {
                                Rectangle().fill(BrandPalette.brand).frame(width: 3)
                            }
                        }
                    }
                }
                HStack(spacing: 6) {
                    buddy(height: 20)
                    Text("Made with George – your gym buddy")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(BrandPalette.slate)
                .padding(.top, 8)
            }
            .padding(36)
        }
        .frame(width: 595, alignment: .leading)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private func rowView(_ row: RoutineSheetData.Row) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(row.badge)
                .font(.system(size: row.badge.count > 2 ? 12 : 15, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(BrandPalette.deep))
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(row.name)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(BrandPalette.ink)
                    Spacer(minLength: 8)
                    Text(row.prescription)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(BrandPalette.deep)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(BrandPalette.cream, in: Capsule())
                }
                if !row.muscles.isEmpty {
                    Text(row.muscles.uppercased())
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(1)
                        .foregroundStyle(BrandPalette.slate)
                }
                ForEach(row.steps, id: \.self) { step in
                    HStack(alignment: .top, spacing: 6) {
                        Circle().fill(BrandPalette.brand).frame(width: 5, height: 5).padding(.top, 6)
                        Text(step)
                            .font(.system(size: 13))
                            .foregroundStyle(BrandPalette.ink.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                buddy(height: 28)
                Text("GEORGE · ROUTINE")
                    .font(.system(size: 11, weight: .heavy))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.9))
            }
            Text(data.title)
                .font(.system(size: 32, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
            if !data.subtitle.isEmpty {
                Text(data.subtitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(BrandPalette.blush)
            }
            Text(([data.weekLabel].compactMap { $0 } + ["\(data.rows.count) exercises", "about \(data.minutes) min"]).joined(separator: " · "))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
        }
        .padding(36)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            // Deep orange to burnt: white keeps 5.9 : 1 and more across the band.
            LinearGradient(colors: [BrandPalette.deep, BrandPalette.burnt], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }

    /// George's tile as the mark (the same in every presence, like the app icon): never mirrored,
    /// never recoloured, decorative.
    private func buddy(height: CGFloat) -> some View {
        Image("GeorgeBuddy")
            .renderingMode(.original)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: height * BuddyAvatar.aspectRatio, height: height)
            .flipsForRightToLeftLayoutDirection(false)
            .accessibilityHidden(true)
    }
}

/// A rendered PDF of the routine for the share sheet.
struct RoutinePDF: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { pdf in SentTransferredFile(pdf.url) }
    }

    @MainActor
    static func render(_ data: RoutineSheetData) -> RoutinePDF? {
        let safeName = data.title.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).pdf")
        let renderer = ImageRenderer(content: RoutineSheetView(data: data))
        var ok = false
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
            context.closePDF()
            ok = true
        }
        return ok ? RoutinePDF(url: url) : nil
    }
}

/// Template → Share: a PDF for anyone, a George file to import, or plain text.
struct RoutineShareSheet: View {
    let template: WorkoutTemplate
    /// The plan week to print; nil: the week the template would start now (`stageChoice`), the base
    /// for a template without a plan.
    var week: Int? = nil
    @Environment(GeorgeStore.self) private var store
    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var pdf: RoutinePDF?
    @State private var preview: CGImage?
    @State private var copied = false

    var body: some View {
        let data = RoutineSheetData.make(template: template, library: library, unit: store.unit,
                                         week: week ?? (template.content.hasPlan ? store.stageChoice(for: template).selection.stage : nil))
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // The actions first, above the fold; the PDF's preview below them.
                    VStack(spacing: 10) {
                        if let pdf {
                            ShareLink(item: pdf, preview: SharePreview("\(template.name).pdf")) {
                                Label("Share as PDF", systemImage: "doc.richtext")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .onAccentLabel()
                            }
                            .primaryActionStyle()
                        }
                        // Plain bars on the content, not glass: the PDF stays the one primary.
                        ShareLink(item: CSVDocument(text: store.exportCSV(for: template), name: template.name),
                                  preview: SharePreview("\(template.name).csv")) {
                            Label("Share as George File", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.georgeSecondary(.rounded))
                        Button {
                            Clipboard.copy(data.text)
                            copied = true
                        } label: {
                            Label(copied ? "Copied" : "Copy as Text", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(.georgeSecondary(.rounded))
                    }
                    Text("The PDF works for anyone. The George file opens straight in George (iPhone, iPad, Mac) as a template.")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                        .multilineTextAlignment(.center)
                    if let preview {
                        // The top of the page as a preview, not the whole long document. A short page
                        // that fits shows whole, without the fade.
                        Image(decorative: preview, scale: 2)
                            .resizable()
                            .scaledToFit()
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxHeight: 420, alignment: .top)
                            // Where the cap cuts a long page, it fades into its own white paper – never
                            // into the ground behind (a grey smear on navy), so the card's edge stays crisp.
                            .overlay {
                                GeometryReader { geo in
                                    if geo.size.height >= 419 {
                                        LinearGradient(colors: [Color.white.opacity(0), Color.white], startPoint: .top, endPoint: .bottom)
                                            .frame(height: geo.size.height * 0.3)
                                            .frame(maxHeight: .infinity, alignment: .bottom)
                                    }
                                }
                                .allowsHitTesting(false)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.primary.opacity(0.12)))
                            .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
                    } else {
                        ProgressView().frame(height: 200)
                    }
                }
                .padding()
            }
            .groundedListBackground()
            .navigationTitle("Share Routine")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task {
                pdf = RoutinePDF.render(data)
                let renderer = ImageRenderer(content: RoutineSheetView(data: data))
                renderer.scale = 2
                preview = renderer.cgImage
            }
        }
    }
}
