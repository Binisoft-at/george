import SwiftUI
import Charts
import BinisoftKit
import GeorgeCore

// The fitness score on Today and Progress: the score, its band, the change since you started, one line on
// why it moved, a small trend – or, before there is a score, what it needs. Opens the detail.

/// Shared looks of the fitness score screens.
enum FitnessLook {
    /// The fitness score's own symbol (the Mac sidebar, Settings and the tour use the same).
    static let scoreSymbol = "gauge.with.dots.needle.67percent"

    /// The band's text colour: never a "bad" colour – a score that is getting started is just that.
    static func tint(_ band: FitnessScore.Band?) -> Color {
        switch band {
        case .excellent?, .strong?: return Tone.goodText
        case .solid?: return Tone.infoText
        case .building?: return Tone.calmText
        case .gettingStarted?, nil: return Ink.secondary
        }
    }

    static func symbol(_ part: FitnessScore.Part) -> String {
        switch part {
        case .cardio: return "figure.run"
        case .strength: return "dumbbell.fill"
        case .consistency: return "calendar"
        case .body: return "figure.stand"
        case .recovery: return "bed.double.fill"
        }
    }

    /// "Good data" / "Some data" / "Little data" / "No data yet".
    static func confidence(_ value: Double) -> String {
        switch value {
        case 0.75...: return "Good data"
        case 0.4..<0.75: return "Some data"
        case let v where v > 0: return "Little data"
        default: return "No data yet"
        }
    }

    /// Noon of "2026-12-24" in the current calendar (the chart's x value).
    static func date(_ day: String, calendar: Calendar = .current) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// "+8 since you started" with its symbol and colour; nil without a start.
    static func sinceStart(_ change: Int?) -> GlanceDelta? {
        guard let change else { return nil }
        if change == 0 { return ("Same as when you started", "equal", Ink.secondary) }
        return ("\(change > 0 ? "+" : "−")\(abs(change)) since you started",
                change > 0 ? "arrow.up.right" : "arrow.down.right",
                change > 0 ? Tone.goodText : Ink.secondary)
    }

    /// One plain line on this week: the parts behind a move, else that it held.
    @MainActor
    static func weekLine(_ model: FitnessScoreModel) -> String {
        if let why = model.whyLine { return "This week: \(why)." }
        if let change = model.today?.weekChange, abs(change) >= 0.5 {
            return change > 0 ? "A little up this week." : "A little down this week – that's normal."
        }
        if model.today?.isUpdatedWithNewData == true { return "Updated with new data – your trend starts again from here." }
        return "Steady this week."
    }
}

/// The card. Without `onOpen` it opens the detail itself (a navigation link); with it, the host decides
/// (Router on the Mac).
struct FitnessScoreCard: View {
    var onOpen: (() -> Void)? = nil
    @Environment(FitnessScoreModel.self) private var fitness

    var body: some View {
        if let onOpen {
            Button(action: onOpen) { content }
                .buttonStyle(.pressable)
        } else {
            NavigationLink {
                FitnessScoreDetailView()
            } label: {
                content
            }
            .buttonStyle(.pressable)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            CardHeader(title: "Fitness Score", chevron: true) {
                if let band = fitness.band {
                    Chip(text: band.title, systemImage: "circle.fill", tint: FitnessLook.tint(band))
                }
            }
            if let score = fitness.shownScore {
                HStack(alignment: .bottom, spacing: Space.m) {
                    StatFigure(caption: "Today", value: "\(score)", unit: "of 100",
                               delta: FitnessLook.sinceStart(fitness.changeSinceStart), size: .hero)
                    Spacer(minLength: Space.xs)
                    FitnessSparkline(days: Array(fitness.history.suffix(28)))
                        .frame(width: 110, height: 44)
                        .accessibilityHidden(true)
                }
                Text(FitnessLook.weekLine(fitness))
                    .font(.meta)
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(alignment: .top, spacing: Space.s) {
                    IconTile(symbol: FitnessLook.scoreSymbol, tint: Tone.accent, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fitness.isComputing && fitness.lastComputed == nil ? "Working it out…" : "Your score is on its way")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Ink.primary)
                        Text("A few workouts with George – or Apple Health values – and your fitness score appears here.")
                            .font(.meta)
                            .foregroundStyle(Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Radius.card)
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens your fitness score")
    }
}

/// The last weeks of the shown score as a small line.
struct FitnessSparkline: View {
    let days: [FitnessScore.ShownDay]

    var body: some View {
        let points = FitnessChartPoint.points(days)
        let low = (points.map(\.value).min() ?? 0) - 3
        let high = (points.map(\.value).max() ?? 100) + 3
        Chart(points) { point in
            LineMark(x: .value("Day", point.date), y: .value("Score", point.value))
                .interpolationMethod(.monotone)
                .foregroundStyle(Tone.accent)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: max(0, low)...min(100, max(high, low + 6)))
    }
}

/// One day of a score chart.
struct FitnessChartPoint: Identifiable {
    let date: Date
    let value: Double
    var id: Date { date }

    /// The days with a shown score, oldest first.
    static func points(_ days: [FitnessScore.ShownDay]) -> [FitnessChartPoint] {
        days.compactMap { day in
            guard let shown = day.shown, let date = FitnessLook.date(day.day) else { return nil }
            return FitnessChartPoint(date: date, value: shown)
        }
    }
}

/// `-DemoScreen fitness-card`: the card alone on the page, as Today shows it.
struct FitnessScoreCardPreview: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.m) {
                    FitnessScoreCard()
                }
                .padding(.horizontal)
                .padding(.top, Space.s)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Ground.page.ignoresSafeArea())
            .navigationTitle("Today")
        }
    }
}
