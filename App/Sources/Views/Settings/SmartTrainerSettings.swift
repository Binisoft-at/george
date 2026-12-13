import SwiftUI
import BinisoftKit
import UniformTypeIdentifiers
import GeorgeCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Settings → Smart Trainer: on or off, with the rule count.
struct SmartTrainerSettingsSection: View {
    @Environment(GeorgeStore.self) private var store

    var body: some View {
        let extras = store.settings.extras
        Section {
            NavigationLink {
                SmartTrainerView()
            } label: {
                LabeledContent {
                    Text(extras.smartTrainerEnabled ? "On" : "Off")
                } label: {
                    Label("Smart Trainer", systemImage: "sparkles")
                }
            }
        } footer: {
            Text("Before each exercise: the weight, reps, sets and set type that make the most of today for muscle growth – from rules the AI that wrote your program sends back.")
        }
    }
}

/// The Smart Trainer: switch it on, brief the AI that wrote the program, import its coach CSV and see
/// the rules (docs/SMART_TRAINER.md).
struct SmartTrainerView: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(MuscleAnalytics.self) private var analytics
    @Environment(LiveWorkoutController.self) private var live
    @State private var brief: SmartTrainerBriefText?
    @State private var showFilePicker = false
    @State private var outcome: ImportOutcome?
    @State private var confirmRemove = false

    struct ImportOutcome {
        var message: String
        var warnings: [String]
        var failed: Bool
    }

    var body: some View {
        let settings = store.settings
        let extras = settings.extras
        let rules = extras.coachRules
        GroundedForm {
            Section {
                Toggle(isOn: Binding(get: { extras.smartTrainerEnabled },
                                     set: { value in store.updateSettings { $0.extras.smartTrainerEnabled = value } })) {
                    Label("Smart Trainer", systemImage: "sparkles")
                }
            } footer: {
                Text("In a live workout, every exercise starts with a recommendation: the weight, reps, number of sets and set type that make the most of today – from your history, today's energy and how much your muscles already carry this week. Apply it with one tap or keep the plan. Deload and test weeks follow the plan.")
            }

            Section {
                Button {
                    brief = SmartTrainerBriefText(text: SmartTrainerBriefMaker.make(store: store, analytics: analytics, live: live))
                } label: {
                    Label("Create Brief for Your AI", systemImage: "doc.text")
                }
            } header: {
                Text("1 · Brief your AI")
            } footer: {
                Text("The brief holds the instructions for the AI, your active program, the last \(SmartTrainerBriefMaker.logWeeks) weeks of sets (without your workout notes), today's energy and muscular load, and the current rules. Paste it into the chat with the AI that wrote your program. It leaves George only when you copy or share it.")
            }

            Section {
                Button {
                    paste()
                } label: {
                    Label("Paste Coach CSV", systemImage: "doc.on.clipboard")
                }
                Button {
                    showFilePicker = true
                } label: {
                    Label("Choose File…", systemImage: "folder")
                }
                if let outcome {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(outcome.message, systemImage: outcome.failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(outcome.failed ? Tone.badText : Tone.goodText)
                            .font(.subheadline.weight(.semibold))
                        ForEach(outcome.warnings, id: \.self) { warning in
                            Text(warning)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("2 · Import its answer")
            } footer: {
                Text("The AI answers with a George coach CSV v1: per exercise its role, rep range, reps in reserve, how it progresses, how many sets, a set type for good days, and what to do after a stall, on a low-energy day or in a heavy week. Importing replaces the rules and turns the Smart Trainer on.")
            }

            if !rules.isEmpty {
                Section {
                    ForEach(rules.rules) { rule in
                        CoachRuleRow(rule: rule, unit: settings.unit)
                    }
                    Button(role: .destructive) {
                        confirmRemove = true
                    } label: {
                        Label("Remove Rules", systemImage: "trash")
                    }
                } header: {
                    Text("Rules (\(rules.rules.count))")
                } footer: {
                    Text(rulesFooter(importedAt: extras.coachRulesImportedAt))
                }
            }
        }
        .navigationTitle("Smart Trainer")
        .inlineTitle()
        .sheet(item: $brief) { brief in
            SmartTrainerBriefSheet(brief: brief)
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.commaSeparatedText, .plainText, .text, .data]) { result in
            switch result {
            case .success(let url): load(url)
            case .failure(let error): outcome = ImportOutcome(message: error.localizedDescription, warnings: [], failed: true)
            }
        }
        .confirmationDialog("Remove the coach rules?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove Rules", role: .destructive) {
                store.updateSettings { $0.extras.coachRules = CoachRules() }
                outcome = nil
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every exercise gets the general rule until you import new ones.")
        }
    }

    private func rulesFooter(importedAt: Date?) -> String {
        var text = ""
        if let importedAt { text = "Imported \(importedAt.formatted(date: .abbreviated, time: .shortened)). " }
        return text + "Exercises without a rule get the general one: double progression in the plan's rep range, 1–3 reps in reserve."
    }

    private func paste() {
        #if os(iOS)
        let pasted = UIPasteboard.general.string ?? ""
        #else
        let pasted = NSPasteboard.general.string(forType: .string) ?? ""
        #endif
        guard !pasted.isEmpty else {
            outcome = ImportOutcome(message: "The clipboard is empty.", warnings: [], failed: true)
            return
        }
        importRules(pasted)
    }

    private func load(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else {
            outcome = ImportOutcome(message: "Couldn't read the file as text.", warnings: [], failed: true)
            return
        }
        importRules(text)
    }

    private func importRules(_ text: String) {
        do {
            let result = try CoachRulesCSV.parse(text)
            store.updateSettings { settings in
                var extras = settings.extras
                extras.coachRules = result.rules
                extras.coachRulesImportedAt = Date()
                extras.smartTrainerEnabled = true
                settings.extras = extras
            }
            let count = result.rules.rules.count
            outcome = ImportOutcome(message: "Imported \(count) \(count == 1 ? "rule" : "rules") – the Smart Trainer is on.",
                                    warnings: result.warnings.map { "Line \($0.line): \($0.message)" }, failed: false)
            AppLog.info("Smart Trainer: imported \(count) coach rules, \(result.warnings.count) warnings", category: "import")
            Haptics.success()
        } catch CoachRulesCSV.ParseError.empty {
            outcome = ImportOutcome(message: "The coach CSV has no rules.", warnings: [], failed: true)
        } catch {
            outcome = ImportOutcome(message: "That's not a George coach CSV – it needs a header row with an exercise column.", warnings: [], failed: true)
        }
    }
}

/// One rule: the exercise and, in one line, what the coach decided.
private struct CoachRuleRow: View {
    let rule: CoachRule
    let unit: WeightUnit

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(rule.exercise)
                    .font(.body.weight(.semibold))
                if let key = rule.workoutKey, !key.isEmpty {
                    Text(key)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                        .accessibilityLabel("Only in workout \(key)")
                }
            }
            Text(summary)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let note = rule.note, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .italic()
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var summary: String {
        var parts: [String] = []
        if let useCase = rule.useCase { parts.append(useCase.title) }
        if let range = rule.repRange {
            parts.append(range.lowerBound == range.upperBound ? "\(range.lowerBound) reps" : "\(range.lowerBound)–\(range.upperBound) reps")
        }
        if let rir = rule.rir { parts.append(rir.low == rir.high ? "\(rir.low) RIR" : "\(rir.low)–\(rir.high) RIR") }
        parts.append(rule.progression.title)
        if let increment = rule.increment, increment > 0 { parts.append("+" + Format.weight(rule.incrementUnit.toKilograms(increment), unit: unit)) }
        if let low = rule.minSets, let high = rule.maxSets { parts.append("\(low)–\(high) sets") }
        else if let high = rule.maxSets { parts.append("up to \(high) sets") }
        if rule.intensifier != .none { parts.append(rule.intensifier.title) }
        return parts.joined(separator: " · ")
    }
}

/// The brief as text (sheet item).
struct SmartTrainerBriefText: Identifiable {
    let id = UUID()
    let text: String
}

/// The brief to read, copy or share.
struct SmartTrainerBriefSheet: View {
    let brief: SmartTrainerBriefText
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(brief.text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .groundedListBackground()
            .navigationTitle("Brief for Your AI")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        copy()
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ShareLink(item: brief.text, preview: SharePreview("George training brief"))
                }
            }
        }
        .macSheet(width: 680, height: 720)
    }

    private func copy() {
        #if os(iOS)
        UIPasteboard.general.string = brief.text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(brief.text, forType: .string)
        #endif
        copied = true
        Haptics.success()
    }
}

/// Puts the brief together: the bundled prompt (docs/SMART_TRAINER_PROMPT.md), today's status, the
/// active program, the recent log and the current rules (`SmartTrainerBrief`).
@MainActor
enum SmartTrainerBriefMaker {
    static let logWeeks = 12

    static func make(store: GeorgeStore, analytics: MuscleAnalytics, live: LiveWorkoutController) -> String {
        let unit = store.settings.unit
        let since = store.calendar.date(byAdding: .day, value: -7 * logWeeks, to: Date()) ?? Date()
        let sessions = store.fetchPerformedSessions().filter { $0.date >= since }.sorted { $0.date < $1.date }
        let rules = store.settings.extras.coachRules
        return SmartTrainerBrief.compose(
            prompt: FormatGuideView.bundledText(named: "SMART_TRAINER_PROMPT") ?? "Write a George coach CSV v1 for the program below.",
            date: Date(), unit: unit, incrementKg: unit.toKilograms(unit.increment),
            status: status(store: store, analytics: analytics, live: live),
            programCSV: store.activeProgram.map { store.exportCSV(for: $0) },
            logCSV: store.exportLogCSV(sessions: sessions, withNotes: false), logWeeks: logWeeks,
            rules: rules.isEmpty ? nil : rules
        )
    }

    /// "Energy today: 4 of 5 (check-in)", "Chest: 12 hard sets in 7 days (usual week 10) – productive".
    static func status(store: GeorgeStore, analytics: MuscleAnalytics, live: LiveWorkoutController) -> [String] {
        var lines: [String] = []
        let calendar = Calendar.current
        if let checkIn = store.fetchEnergy().last(where: { calendar.isDateInToday($0.date) }) {
            lines.append("Energy today: \(checkIn.level) of 5 (check-in)")
        } else if live.session != nil {
            lines.append("Energy today: \(live.intensity.title.lowercased()) (set in the workout)")
        } else if store.expectedLowEnergyDay(within: 0) != nil {
            lines.append("Energy today: low expected (the energy rhythm)")
        } else {
            lines.append("Energy today: no check-in")
        }
        let whole = analytics.loadSummary(days: 1).current
        if whole.status != .calibrating || whole.acuteSets > 0 {
            lines.append("Whole body: \(sets(whole.acuteSets)) sets in 7 days (usual week \(sets(whole.usualSets))) – \(whole.status.rawValue)")
        }
        for group in MuscleGroup.allCases {
            let point = analytics.loadSummary(group: group, days: 1).current
            guard point.acuteSets >= 0.5 || point.usualSets >= 0.5 else { continue }
            lines.append("\(group.displayName): \(sets(point.acuteSets)) hard sets in 7 days (usual week \(sets(point.usualSets))) – \(point.status.rawValue)")
        }
        return lines
    }

    private static func sets(_ value: Double) -> String {
        let rounded = (value * 2).rounded() / 2
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }
}

extension GeorgeStore {
    /// Demo and CI screenshots only (`-DemoScreen smart-trainer`, `live-smart`): the Smart Trainer on,
    /// with example rules for the suggested workout's exercises.
    func enableDemoSmartTrainer() {
        guard let template = suggestedTemplate(in: activeProgram) else { return }
        let items = template.content.allItems.filter { $0.isExerciseItem && $0.mode == .reps }
        let rules = items.enumerated().map { index, item -> CoachRule in
            let working = item.sets.filter { $0.kind != .warmup }.count
            if index == 0 {
                return CoachRule(exercise: item.name, useCase: .mainLift, repRange: 6...10, rir: RIRRange(low: 1, high: 3),
                                 minSets: max(1, working - 1), maxSets: working + 1, intensifier: .backOff,
                                 note: "Brace before every rep")
            }
            let isolation = index.isMultiple(of: 2)
            return CoachRule(exercise: item.name, useCase: isolation ? .isolation : .compound,
                             repRange: isolation ? 10...15 : 8...12,
                             rir: isolation ? RIRRange(low: 0, high: 2) : RIRRange(low: 1, high: 2),
                             maxSets: working + 1, intensifier: index == 2 ? .dropSet : .none,
                             stallAction: isolation ? .addSet : .deload)
        }
        guard !rules.isEmpty else { return }
        updateSettings { settings in
            var extras = settings.extras
            extras.coachRules = CoachRules(rules)
            extras.coachRulesImportedAt = Date()
            extras.smartTrainerEnabled = true
            settings.extras = extras
        }
    }
}
