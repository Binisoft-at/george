import SwiftUI
import GeorgeCore

// MARK: - Heart rate from the watch

/// The colours of a heart rate against its guide – George's one meaning per colour (`Tone`): below in
/// the info blue, inside in the good green, above in the caution amber. Words use the contrast-safe
/// text colours; fills the bright ones.
extension RangePosition {
    var textTint: Color {
        switch self {
        case .below: Tone.infoText
        case .within: Tone.goodText
        case .above: Tone.cautionText
        }
    }

    var fillTint: Color {
        switch self {
        case .below: Tone.below
        case .within: Tone.inTarget
        case .above: Tone.above
        }
    }
}

/// The top bar's heart rate beside the workout clock: "♥ 132 bpm", only while the watch records and
/// its readings keep coming. The number rolls as it changes; the heart beats once per reading.
struct TopBarHeartRate: View {
    let reading: LiveHeartRate

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Image(systemName: "heart.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.pink)
                .symbolEffect(.bounce, value: reading.receivedAt)
            Text("\(reading.whole)")
                .font(.metric(.title3))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text("bpm")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Ink.secondary)
        }
        .animation(.snappy, value: reading.whole)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LiveHeartRate.spoken(bpm: reading.whole, guide: nil, position: nil))
    }
}

/// A cardio phase's heart rate, big, against the phase's guide: the number in the guide's colour and
/// "In zone 140–155" beside it, on a soft capsule of the same colour. Without a guide the number
/// stands alone on a quiet capsule; while no reading comes (the watch off the wrist, out of range)
/// it shows "--" and the guide.
struct PhaseHeartRateCapsule: View {
    let reading: LiveHeartRate?
    let guide: IntensityRange?

    var body: some View {
        let position = reading?.position(in: guide)
        HStack(spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "heart.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.pink)
                    .symbolEffect(.bounce, value: reading?.receivedAt)
                Text(reading.map { "\($0.whole)" } ?? "--")
                    .font(.metric(.title))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(position?.textTint ?? Ink.primary)
                Text("bpm")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Ink.secondary)
            }
            if let guide {
                Rectangle()
                    .fill(.separator)
                    .frame(width: 1, height: 22)
                Text(LiveHeartRate.guideLine(guide, position: position))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(position?.textTint ?? Ink.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.xs)
        .background((position?.fillTint ?? .secondary).opacity(0.13), in: Capsule())
        .overlay { Capsule().strokeBorder((position?.fillTint ?? .secondary).opacity(0.22), lineWidth: 0.75) }
        .animation(.snappy, value: reading?.whole)
        .animation(.easeInOut(duration: 0.35), value: position)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LiveHeartRate.spoken(bpm: reading?.whole, guide: guide, position: position))
    }
}
