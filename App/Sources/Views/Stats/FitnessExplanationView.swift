import SwiftUI
import BinisoftKit
import GeorgeCore

/// "How it's calculated": GeorgeCore's `FitnessScore.explanation` in plain words – what each part measures,
/// what it uses, which tables are George's own estimates, how much it weighs for each goal (yours marked) and
/// the sources. Switches between the full score (this device) and the shared George-only score.
struct FitnessExplanationView: View {
    @Environment(FitnessScoreModel.self) private var fitness
    @State private var variant: FitnessScore.Variant = .full

    var body: some View {
        let explanation = FitnessScore.explanation(goal: fitness.goal, variant: variant, includesBody: fitness.includesBody)
        GroundedList {
            Section {
                Picker("Score", selection: $variant) {
                    Text("Your score").tag(FitnessScore.Variant.full)
                    Text("Shared score").tag(FitnessScore.Variant.georgeOnly)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(explanation.intro)
                    .font(.subheadline)
                    .foregroundStyle(Ink.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(explanation.sections) { section in
                Section {
                    FitnessExplanationSection(section: section)
                } header: {
                    if let part = section.part {
                        Label(section.title, systemImage: FitnessLook.symbol(part))
                    } else {
                        Text(section.title)
                    }
                }
            }

            Section {
                Text(explanation.disclaimer)
                    .font(.footnote)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Formula \(explanation.version)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Ink.tertiary)
            }
        }
        .groupedList()
        .navigationTitle("How It's Calculated")
        .inlineTitle()
    }
}

private struct FitnessExplanationSection: View {
    let section: FitnessScore.Explanation.Section

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(section.summary)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Ink.primary)
                .fixedSize(horizontal: false, vertical: true)
            if !section.uses.isEmpty {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ForEach(Array(section.uses.enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                            Text("•")
                                .foregroundStyle(Ink.tertiary)
                                .accessibilityHidden(true)
                            Text(line)
                                .font(.subheadline)
                                .foregroundStyle(Ink.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            // Which tables are George's own estimates: always in view, not behind Sources.
            if let estimate = section.estimate {
                Label {
                    Text(estimate)
                        .font(.footnote)
                        .foregroundStyle(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(Ink.secondary)
                }
            }
            if !section.weights.isEmpty {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    // What the chips mean: the part's share of the whole score for each goal, yours checked.
                    Text("How much \(section.title.lowercased()) counts in the score, by goal – yours is checked.")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    FlowLayout(spacing: Space.xs) {
                        ForEach(section.weights, id: \.goal) { weight in
                            Chip(text: "\(weight.goal.title) \(weight.percent) %",
                                 systemImage: weight.isCurrent ? "checkmark" : nil,
                                 tint: weight.isCurrent ? Tone.accent : Ink.tertiary)
                                .monospacedDigit()
                                .accessibilityLabel("\(weight.goal.title): \(weight.percent) percent\(weight.isCurrent ? ", your goal" : "")")
                        }
                    }
                }
            }
            if !section.sources.isEmpty {
                DisclosureGroup("Sources") {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        ForEach(Array(section.sources.enumerated()), id: \.offset) { _, source in
                            Text(source)
                                .font(.caption)
                                .foregroundStyle(Ink.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.top, Space.xxs)
                }
                .font(.subheadline)
                .tint(Ink.secondary)
            }
        }
        .padding(.vertical, Space.xxs)
    }
}
