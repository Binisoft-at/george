import SwiftUI
import BinisoftKit
import GeorgeCore

#if os(iOS)
/// A cardio phase with the iPhone on its side (on the bike's or the treadmill's stand): the whole
/// screen for the heart rate and the phase's time left, each as big as half the screen allows. The
/// heart rate takes its zone's colour against the phase's guide; the phase done so far is a thin
/// line along the top edge. Start, Pause or Resume and Skip sit small in the corner; everything else
/// (the phases, the coach bar, the menu) is back in portrait.
struct CardioLandscapeView: View {
    @Environment(LiveWorkoutController.self) private var live

    var body: some View {
        TimelineView(live.tickSchedule) { context in
            let reading = live.liveHeartRate(at: context.date)
            let guide = live.showsHRGuides ? live.currentItem?.phase?.heartRate : nil
            let position = reading?.position(in: guide)
            let total = Double(max(1, live.timedTarget ?? 1))
            let left = live.phaseRemaining(at: context.date)
            HStack(spacing: Space.l) {
                figure(reading.map { "\($0.whole)" } ?? "--",
                       caption: live.watchIsRecording ? "bpm" : "bpm · needs Apple Watch",
                       symbol: "heart.fill", symbolTint: .pink,
                       tint: position?.textTint ?? Ink.primary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(LiveHeartRate.spoken(bpm: reading?.whole, guide: guide, position: position))
                figure(Format.clock(LiveSeconds.left(left ?? total)),
                       caption: timeCaption(left: left, total: total),
                       symbol: nil, symbolTint: .clear,
                       tint: live.isPaused ? Ink.secondary : Tone.work)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Format.clock(LiveSeconds.left(left ?? total))) left")
            }
            .padding(.horizontal, Space.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                // The phase done so far, along the top edge – no room taken from the numbers.
                GeometryReader { proxy in
                    let done = left.map { 1 - min(1, $0 / total) } ?? 0
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Ink.primary.opacity(0.08))
                        Rectangle()
                            .fill(position?.fillTint ?? Tone.work)
                            .frame(width: proxy.size.width * done)
                    }
                }
                .frame(height: 4)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            }
            .overlay(alignment: .bottomTrailing) {
                controls(isRunning: left != nil)
                    .padding(Space.m)
            }
        }
        .background(Ground.page.ignoresSafeArea())
    }

    /// One of the two numbers, as big as its half of the screen allows, with a short caption.
    private func figure(_ value: String, caption: String, symbol: String?, symbolTint: Color, tint: Color) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(symbolTint)
                }
                Text(value)
                    .font(.system(size: 200, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.2)
            }
            Text(caption)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Ink.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }

    /// "left · Warm-up · 1:12 done", "paused", or "ready" before the phase starts.
    private func timeCaption(left: Double?, total: Double) -> String {
        let name = live.currentItem?.name ?? "Cardio"
        guard let left else { return "ready · \(name)" }
        if live.isPaused { return "paused · \(name)" }
        return "left · \(name) · \(Format.clock(LiveSeconds.gone(max(0, total - left)))) done"
    }

    /// Start before the phase runs; Pause or Resume and Skip while it does.
    @ViewBuilder
    private func controls(isRunning: Bool) -> some View {
        HStack(spacing: Space.s) {
            if isRunning {
                Button {
                    live.togglePause()
                } label: {
                    Label(live.isPaused ? "Resume" : "Pause", systemImage: live.isPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(.georgeIcon(size: 52))
                Button {
                    live.skipPhase()
                } label: {
                    Label("Skip Phase", systemImage: "forward.end.fill")
                }
                .buttonStyle(.georgeIcon(size: 52))
                .accessibilityHint("Saves the time it ran and starts the next phase")
            } else {
                Button {
                    live.primaryAction()
                } label: {
                    Label("Start", systemImage: "play.fill")
                        .font(.headline)
                        .padding(.horizontal, Space.m)
                }
                .primaryActionStyle()
            }
        }
    }
}
#endif
