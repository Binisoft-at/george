import SwiftUI
import BinisoftKit
import GeorgeCore

/// Between the two parts of a workout: the strength part is done (or skipped) and the cardio waits
/// – it never starts by itself. "Strength done · 20 sets · 68 min. Next: Cardio C · 4 × 4 · 38 min",
/// with Start cardio, Skip cardio and Finish workout.
struct PartTransitionCard: View {
    let transition: LiveWorkoutController.PartTransition
    let onFinish: () -> Void
    @Environment(LiveWorkoutController.self) private var live

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: transition.doneSets > 0 ? "checkmark.seal.fill" : "forward.circle.fill")
                .font(.system(size: 52))
                .foregroundStyle(transition.doneSets > 0 ? Color.green : Color.secondary)
                .accessibilityHidden(true)
            VStack(spacing: 4) {
                Text(transition.doneSets > 0 ? "Strength done" : "Strength skipped")
                    .font(.title.weight(.bold))
                Text(strengthLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            VStack(spacing: 2) {
                Text("NEXT")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(Color.accentColor)
                Text(transition.title)
                    .font(.title3.weight(.bold))
                if !transition.detail.isEmpty {
                    Text(transition.detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            VStack(spacing: 10) {
                Button {
                    live.startCardio()
                } label: {
                    Label("Start Cardio", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.glassProminent)
                Button {
                    live.skipOpenSets(of: .cardio)
                } label: {
                    Label("Skip Cardio", systemImage: "forward.end")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glass)
                Button(action: onFinish) {
                    Label("Finish Workout", systemImage: "flag.checkered")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glass)
                .tint(.green)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .card(padding: 0, cornerRadius: 24)
    }

    /// "20 sets · 68 min" (the time so far).
    private var strengthLine: String {
        var parts: [String] = []
        if transition.doneSets > 0 { parts.append("\(transition.doneSets) set\(transition.doneSets == 1 ? "" : "s")") }
        parts.append(Format.minutes(live.elapsed()))
        return parts.joined(separator: " · ")
    }
}
