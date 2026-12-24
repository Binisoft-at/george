import SwiftUI
import BinisoftKit
import GeorgeCore

/// Starts a friendly challenge in a circle: what counts, for how long, from today or tomorrow.
/// Only what you share can be a challenge; partners join with "I'm in".
struct ChallengeEditor: View {
    @Environment(PartnerStore.self) private var partners
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    let circleID: UUID

    @State private var metric: PartnerChallenge.Metric = .workoutDays
    @State private var window: PartnerChallenge.Window = .week
    @State private var startsTomorrow = false
    @State private var starting = false

    var body: some View {
        let metrics = partners.challengeMetrics()
        GroundedForm {
            Section {
                Picker("Challenge", selection: $metric) {
                    ForEach(metrics) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("What counts")
            } footer: {
                Text(note(for: metric))
            }

            Section("How long") {
                Picker("How long", selection: $window) {
                    ForEach(PartnerChallenge.Window.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Toggle("Start tomorrow", isOn: $startsTomorrow)
            }

            Section {
                Button(action: start) {
                    HStack {
                        Text("Start Challenge")
                            .font(.headline)
                            .onAccentLabel()
                        if starting { ProgressView().padding(.leading, Space.xs) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .primaryActionStyle()
                .disabled(starting || !metrics.contains(metric))
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text(PartnerChallenge.title(metric: metric, window: window) + ". Everyone in the circle can join.")
            }
        }
        .navigationTitle("New Challenge")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        }
        .onAppear {
            if !metrics.contains(metric), let first = metrics.first { metric = first }
        }
        .macSheet(width: 480, height: 620)
    }

    private func note(for metric: PartnerChallenge.Metric) -> String {
        switch metric {
        case .workoutDays: return "Days with a George workout. Fair for everyone, whatever you train."
        case .minutes: return "Active minutes of your George workouts."
        case .sets: return "Done working sets of strength exercises."
        case .sessions: return "Finished George workouts."
        case .volume: return "Weight × reps – it favours bigger lifts and bodies. Only partners who share volume take part."
        case .teamGoal: return "Together, not against each other: everyone tries to hit their own weekly goal."
        }
    }

    private func start() {
        starting = true
        Task {
            let done = await partners.startChallenge(metric, window: window, startsTomorrow: startsTomorrow, in: circleID)
            starting = false
            if done {
                Haptics.success()
                toasts.show("Challenge started", symbol: "flag.checkered")
                dismiss()
            } else {
                Haptics.warning()
            }
        }
    }
}
