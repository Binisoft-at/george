import SwiftUI
import GeorgeCore

/// Shown after a workout ended: the time as the hero, kcal and heart rate, sets, records and the
/// streak, and whether Apple Health has it yet. Right after a Finish on the watch it is the watch's
/// own summary (`WatchConnector.localFinish`); the phone's replaces it once it comes – and with it,
/// the save confirmed, George and "Your workout is saved." join the DONE eyebrow.
struct FinishSummaryView: View {
    let summary: WatchFinishSummary
    let onDone: () -> Void
    @Environment(WatchConnector.self) private var connector
    @Environment(WorkoutManager.self) private var workout

    /// The phone's summary of the same workout once it's here (records and the streak are its to know).
    private var shown: WatchFinishSummary {
        guard let latest = connector.finishSummary, latest.sessionID == summary.sessionID else { return summary }
        return latest
    }

    var body: some View {
        let summary = shown
        // The phone has saved it: its summary is here (the watch's own only says the workout ended).
        let isSaved = connector.hasPhoneSummary(for: summary.sessionID)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        if isSaved {
                            WatchBuddy(height: 32)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text("DONE")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.brand)
                            if isSaved {
                                Text("Your workout is saved.")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    Text(summary.title)
                        .font(.headline)
                        .lineLimit(2)

                    Text(Format.clock(Int(summary.durationSeconds.rounded())))
                        .watchFont(.rest)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .accessibilityLabel(Text("Time \(Format.clock(Int(summary.durationSeconds.rounded())))"))

                    if let metrics = Self.metricsLine(summary) {
                        Text(metrics)
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    Label("\(summary.completedSets)/\(summary.totalSets) sets", systemImage: "checkmark.circle")
                        .font(.footnote)
                        .monospacedDigit()
                    // Only the phone's summary counts records: never one it hasn't confirmed.
                    if summary.records > 0 {
                        Label(summary.records == 1 ? "1 new record" : "\(summary.records) new records", systemImage: "trophy.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.record)
                    }
                    if let headline = summary.streakHeadline, !headline.isEmpty {
                        Label {
                            Text(headline)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "flame.fill").foregroundStyle(Color.flame)
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }

                    healthStatus
                    // Not in the demo, which has no phone link at all.
                    if !connector.hasPhoneSummary(for: summary.sessionID) && !connector.isReachable && !WatchDemoLaunch.isRunning {
                        Label("Syncs to your iPhone when it's back", systemImage: "iphone.slash")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button(action: onDone) {
                        Text("Done")
                    }
                    .buttonStyle(CapsuleButtonStyle(fill: .brand, foreground: .onBrand))
                    .handGestureShortcut(.primaryAction)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Summary")
            // Opaque: Home's Start and glow don't shine through the summary.
            .containerBackground(Color.black, for: .navigation)
        }
    }

    /// Apple Health's copy of the recording made here: nothing when none was made or saving failed.
    @ViewBuilder
    private var healthStatus: some View {
        switch workout.saveOutcome(for: summary.sessionID) {
        case .saving:
            Label("Saving to Apple Health…", systemImage: "heart.text.square")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .saved:
            Label {
                Text("Saved to Apple Health")
            } icon: {
                // Red is the heart; green stays the running work clock.
                Image(systemName: "heart.fill").foregroundStyle(.red)
            }
            .font(.footnote)
        case .notSaved, nil:
            EmptyView()
        }
    }

    /// "312 kcal · 128 avg bpm", without the parts the recording didn't have.
    private static func metricsLine(_ summary: WatchFinishSummary) -> String? {
        var parts: [String] = []
        if let kcal = summary.energyKcal, kcal > 0 { parts.append("\(Int(kcal.rounded())) kcal") }
        if let heartRate = summary.averageHeartRate, heartRate > 0 { parts.append("\(Int(heartRate.rounded())) avg bpm") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
