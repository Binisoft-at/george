import SwiftUI
import BinisoftKit
import GeorgeCore

/// Energy and recovery at a glance: two tiles side by side, stacked at the largest text sizes. Energy
/// opens today's check-in in a sheet, Recovery the muscles. Before the first workout there is nothing
/// to glance at – one line says so.
struct TodayGlanceRow: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(HealthKitManager.self) private var health
    @Environment(MuscleAnalytics.self) private var muscles
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(Prefs.energyCheckIn) private var energyCheckIn = true
    @State private var showEnergy = false

    var body: some View {
        // Saved changes move the revision (a check-in, a finished workout).
        let _ = store.revision
        if store.gettingStarted().hasPerformed {
            // Side by side; stacked at accessibility sizes, where the words would shrink away.
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
                : AnyLayout(HStackLayout(alignment: .top, spacing: Space.s))
            layout {
                if energyCheckIn { energyTile }
                recoveryTile
            }
            .sheet(isPresented: $showEnergy) {
                EnergyCheckInSheet()
            }
        } else {
            Label("Energy and recovery show up here after your first workout.", systemImage: "sparkles")
                .font(.footnote)
                .foregroundStyle(Ink.secondary)
                .padding(.horizontal, Space.xxs)
        }
    }

    // MARK: Tiles

    private var energyTile: some View {
        let level = store.energyTodayLevel()
        return Button {
            showEnergy = true
        } label: {
            GlanceTile(title: "Energy", value: level.map { EnergyEntry.label(for: $0) } ?? "Check in",
                       symbol: level.map { EnergyEntry.symbol(for: $0) } ?? "bolt.heart",
                       meta: energyMeta(checkedIn: level != nil), chevron: true)
                .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        }
        .buttonStyle(.pressable)
        .accessibilityHint("Opens today's energy check-in")
    }

    /// Apple Health's recovery signal when there is one ("HRV 21 % below usual"), else what to do.
    private func energyMeta(checkedIn: Bool) -> String {
        if CoachPrefs.healthSignals, let readiness = health.readiness, let line = Self.signalLine(readiness) { return line }
        return checkedIn ? "Checked in today" : "How's your energy?"
    }

    /// One line from the body's signals: the HRV against the usual, else last night's sleep.
    private static func signalLine(_ readiness: BodyReadiness) -> String? {
        if let change = readiness.hrvChange {
            let percent = Int((abs(change) * 100).rounded())
            return percent < 5 ? "HRV as usual" : "HRV \(percent) % \(change < 0 ? "below" : "above") usual"
        }
        if let hours = readiness.sleepHours {
            return "\(Format.number((hours * 10).rounded() / 10)) h sleep"
        }
        return nil
    }

    private var recoveryTile: some View {
        // Nil until the history is read and the muscle engine is built (off the main thread).
        let glance = store.recoveryGlance(muscles: muscles)
        return Button {
            router.show(.muscles)
        } label: {
            GlanceTile(title: "Recovery", value: glance?.value ?? "3 recovering", symbol: "figure.strengthtraining.traditional",
                       meta: glance?.meta ?? "ready by Thu", chevron: true)
                .redacted(reason: glance == nil ? .placeholder : [])
                .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        }
        .buttonStyle(.pressable)
        .disabled(glance == nil)
        .accessibilityHint("Shows your muscles")
    }
}

/// Today's energy check-in in a sheet: the levels, Apple Health's signals, and the insights.
private struct EnergyCheckInSheet: View {
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    EnergyTodayCard(compact: false)
                    Button {
                        dismiss()
                        router.afterDismiss { router.show(.energy) }
                    } label: {
                        Label("Energy Insights", systemImage: "chart.line.uptrend.xyaxis")
                    }
                    .buttonStyle(.georgeSecondary(.rounded))
                }
                .padding(Space.l)
            }
            .navigationTitle("Energy")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .macSheet(width: 480, height: 420)
    }
}
