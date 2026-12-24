import SwiftUI
import BinisoftKit
import GeorgeCore

/// Sends one of your workouts to the circle or to one partner. They see it in the circle and add
/// it to their own workouts through George's import preview – nothing changes for them until then.
struct SendWorkoutSheet: View {
    @Environment(PartnerStore.self) private var partners
    @Environment(GeorgeStore.self) private var store
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    let circleID: UUID

    @State private var templates: [WorkoutTemplate] = []
    @State private var selected: UUID?
    /// Nil: everyone in the circle.
    @State private var recipient: String?
    @State private var sending = false

    var body: some View {
        let circle = partners.circle(id: circleID)
        let me = partners.me ?? ""
        GroundedForm {
            Section("To") {
                Picker("To", selection: $recipient) {
                    Text("Everyone in \(circle?.name ?? "the circle")").tag(String?.none)
                    ForEach((circle?.memberIDs(me: me) ?? []).filter { $0 != me }, id: \.self) { user in
                        Text(circle?.content.name(of: user, me: me) ?? PartnerNames.memberFallback).tag(Optional(user))
                    }
                }
                .labelsHidden()
            }

            Section {
                if templates.isEmpty {
                    Text("You have no workouts to send yet.")
                        .foregroundStyle(Ink.secondary)
                }
                ForEach(templates) { template in
                    Button {
                        selected = template.id
                        Haptics.tap()
                    } label: {
                        HStack(spacing: Space.s) {
                            KindIcon(kind: template.kind, colorHex: template.colorHex, size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(template.name.isEmpty ? "Workout" : template.name)
                                    .foregroundStyle(Ink.primary)
                                    .lineLimit(1)
                                Text(template.exerciseCount == 1 ? "1 exercise" : "\(template.exerciseCount) exercises")
                                    .font(.caption)
                                    .foregroundStyle(Ink.secondary)
                            }
                            Spacer(minLength: 0)
                            if selected == template.id {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Tone.accent)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected == template.id ? .isSelected : [])
                }
            } header: {
                Text("Workout")
            } footer: {
                Text("They get the exercises, sets and targets – not your history or notes from past workouts.")
            }

            Section {
                Button(action: send) {
                    HStack {
                        Text("Send Workout")
                            .font(.headline)
                            .onAccentLabel()
                        if sending { ProgressView().padding(.leading, Space.xs) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .primaryActionStyle()
                .disabled(sending || selected == nil)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle("Send a Workout")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        }
        .onAppear {
            templates = store.fetchTemplates()
                .filter { $0.exerciseCount > 0 }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        .macSheet(width: 480, height: 620)
    }

    private func send() {
        guard let selected, let template = templates.first(where: { $0.id == selected }) else { return }
        sending = true
        let to = recipient
        Task {
            let done = await partners.send(template, to: to, in: circleID)
            sending = false
            if done {
                Haptics.success()
                toasts.show("Workout sent", symbol: "paperplane.fill")
                dismiss()
            } else {
                Haptics.warning()
            }
        }
    }
}
