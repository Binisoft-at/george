import SwiftUI
import BinisoftKit
import GeorgeCore

/// Settings → Fitness Score: whether body measurements count, "Share with Hera" (iPhone, this device only),
/// the body values, and one plain sentence each on where the score goes. A `Section` for a Form or List.
struct FitnessScoreSettingsSection: View {
    @Environment(FitnessScoreModel.self) private var fitness
    @Environment(SisterData.self) private var sisters
    @State private var showsBody = false

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { fitness.includesBody }, set: { fitness.setIncludesBody($0) })) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Include body measurements")
                        Text("Waist, height, body fat and weight make up the Body part. Off: the score leaves them out.")
                            .font(.caption)
                            .foregroundStyle(Ink.secondary)
                    }
                } icon: {
                    Image(systemName: "figure.stand").foregroundStyle(Ink.secondary)
                }
            }
            Button {
                showsBody = true
            } label: {
                LabeledContent {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Ink.tertiary)
                } label: {
                    Label {
                        Text("Your Body")
                            .foregroundStyle(Ink.primary)
                    } icon: {
                        Image(systemName: "ruler").foregroundStyle(Ink.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showsBody) {
                BodyInputsSheet()
            }
            #if os(iOS)
            Toggle(isOn: Binding(get: { fitness.sharesWithHera }, set: { fitness.setSharesWithHera($0) })) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Share with Hera")
                        Text("Only on this device, only while Hera is set up here. Off removes what George gave Hera.")
                            .font(.caption)
                            .foregroundStyle(Ink.secondary)
                    }
                } icon: {
                    Image(systemName: "heart.circle").foregroundStyle(Ink.secondary)
                }
            }
            #endif
            // What George couldn't read from Nina, Hera or Thalia's Planbasis (English reasons).
            if !sisters.problems.isEmpty {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Label("Something from the other apps couldn't be read", systemImage: "exclamationmark.circle")
                        .foregroundStyle(Tone.cautionText)
                    ForEach(Array(sisters.problems.prefix(5).enumerated()), id: \.offset) { _, problem in
                        Text(problem)
                            .font(.caption)
                            .foregroundStyle(Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            NavigationLink {
                FitnessScoreDetailView()
            } label: {
                Label {
                    Text("Open Fitness Score")
                } icon: {
                    Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(Ink.secondary)
                }
            }
        } header: {
            Text("Fitness Score")
        } footer: {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Your score (with Apple Health, Hera and your body values) stays on this device, never in iCloud. George AI sees it only with \"Share Apple Health values\" on.")
                Text("Your shared score is George only – strength and consistency from your workouts. It goes to Thalia when \"Send to Thalia\" is on.")
                Text("Your body values sync with George's settings, but count only in your own score.")
            }
        }
    }
}
