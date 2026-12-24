import SwiftUI
import BinisoftKit
import GeorgeCore

/// The sex choice of the score's tables: "Not set" by default.
struct FitnessSexChoice: Hashable, Identifiable {
    let sex: FitnessScore.Sex?

    init(_ sex: FitnessScore.Sex?) { self.sex = sex }

    var id: String { sex?.rawValue ?? "unset" }

    var title: String {
        switch sex {
        case .female?: return "Female"
        case .male?: return "Male"
        case nil: return "Not set"
        }
    }

    static let all = [FitnessSexChoice(nil), FitnessSexChoice(.female), FitnessSexChoice(.male)]
}

/// Fitness Score → Your Body: height, waist and body fat typed in George, and the sex for the score's tables.
/// They sync with George's settings but count only in your full score on this device – never in the shared
/// George-only score. A value from Apple Health that is newer wins.
struct BodyInputsSheet: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(FitnessScoreModel.self) private var fitness
    @Environment(\.dismiss) private var dismiss

    @State private var sex = FitnessSexChoice(nil)
    @State private var values: [FitnessScore.BodyField: Double] = [:]
    @State private var loaded = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            GroundedForm {
                Section {
                    Picker("Sex", selection: $sex) {
                        ForEach(FitnessSexChoice.all) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                } footer: {
                    Text("Only for the score's tables (cardio fitness, strength, body fat). Not set: George uses values between the men's and women's tables, or the one in Apple Health.")
                }

                Section {
                    ForEach(FitnessScore.BodyField.allCases) { field in
                        LabeledContent {
                            HStack(spacing: Space.xxs) {
                                NumberField(placeholder: placeholder(field), value: binding(field), allowsDecimal: true, width: 90)
                                    .multilineTextAlignment(.trailing)
                                Text(field.unit)
                                    .foregroundStyle(Ink.secondary)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(field.title)
                                if let typed = store.settings.extras.typedBody(field), let date = typed.date {
                                    Text("Typed \(date.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption)
                                        .foregroundStyle(Ink.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Your body values")
                } footer: {
                    Text("They count only in your full score on this device – never in the score Thalia or partners see. When Apple Health has a newer value, that one counts. Leave a field empty to remove it.")
                }

                if let problem {
                    Section {
                        Label(problem, systemImage: "exclamationmark.circle")
                            .foregroundStyle(Tone.cautionText)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Your Body")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
            .onAppear(perform: load)
        }
        .macSheet(width: 520, height: 560)
    }

    private func placeholder(_ field: FitnessScore.BodyField) -> String {
        "\(Int(field.validRange.lowerBound))–\(Int(field.validRange.upperBound))"
    }

    private func binding(_ field: FitnessScore.BodyField) -> Binding<Double?> {
        Binding(
            get: { values[field] },
            set: { newValue in values[field] = newValue }
        )
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let extras = store.settings.extras
        sex = FitnessSexChoice(extras.fitnessSex)
        for field in FitnessScore.BodyField.allCases {
            if let typed = extras.typedBody(field) { values[field] = typed.value }
        }
    }

    private func save() {
        var changes: [FitnessScore.BodyField: Double?] = [:]
        for field in FitnessScore.BodyField.allCases {
            let value = values[field]
            if let value, !field.validRange.contains(value) {
                problem = "\(field.title) needs a value from \(Format.number(field.validRange.lowerBound)) to \(Format.number(field.validRange.upperBound)) \(field.unit)."
                return
            }
            changes[field] = .some(value)
        }
        guard fitness.saveBodyInputs(sex: sex.sex, values: changes) else {
            problem = "One of the values is outside what the score takes."
            return
        }
        dismiss()
    }
}
