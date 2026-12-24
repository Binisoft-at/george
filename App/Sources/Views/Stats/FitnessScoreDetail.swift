import SwiftUI
import Charts
import BinisoftKit
import GeorgeCore

/// The fitness score in full: today's score and band, the trend of the last 62 days, the five parts with
/// their points and how much data they rest on, what would make it fuller, Thalia's Planbasis, where the
/// values come from (Apple Health, Hera, Nina, your own body values), the shared George-only score and
/// "How it's calculated".
struct FitnessScoreDetailView: View {
    @Environment(FitnessScoreModel.self) private var fitness
    @Environment(SisterData.self) private var sisters
    @State private var showsBody = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                FitnessHeroCard().reveal(0)
                if fitness.shownScore != nil {
                    FitnessTrendCard().reveal(1)
                    FitnessPartsCard().reveal(2)
                }
                FitnessHintsCard().reveal(3)
                FitnessPlanBasisCard().reveal(3)
                FitnessSourcesCard(showsBody: $showsBody).reveal(3)
                FitnessSharedScoreCard().reveal(3)
                NavigationLink {
                    FitnessExplanationView()
                } label: {
                    HStack(spacing: Space.s) {
                        IconTile(symbol: "function", tint: Tone.accent, size: 32)
                        Text("How it's calculated")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Ink.primary)
                        Spacer(minLength: Space.xs)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Ink.tertiary)
                            .accessibilityHidden(true)
                    }
                    .padding(Space.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .surface(Radius.card)
                    .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                }
                .buttonStyle(.pressable)
                Text(FitnessScore.disclaimer)
                    .font(.footnote)
                    .foregroundStyle(Ink.secondary)
                    .padding(.horizontal, Space.xxs)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal)
            .padding(.top, Space.xxs)
            .padding(.bottom, Space.xl)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Ground.page.ignoresSafeArea())
        .navigationTitle("Fitness Score")
        .refreshable { await fitness.refresh() }
        .sheet(isPresented: $showsBody) {
            BodyInputsSheet()
        }
    }
}

// MARK: - Cards

/// A detail card: an eyebrow and title, then the content, on a plain surface.
struct FitnessCard<Content: View>: View {
    let title: String
    var eyebrow: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            CardHeader(title: title, eyebrow: eyebrow)
            content
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Radius.card)
    }
}

/// Today's score, its band, the change since the start and this week, and how much of the score has data.
private struct FitnessHeroCard: View {
    @Environment(FitnessScoreModel.self) private var fitness

    var body: some View {
        if let score = fitness.shownScore, let result = fitness.full {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(alignment: .firstTextBaseline) {
                    StatFigure(caption: "Today", value: "\(score)", unit: "of 100",
                               delta: FitnessLook.sinceStart(fitness.changeSinceStart), size: .hero)
                    Spacer(minLength: Space.xs)
                    // The same chip as on the Today card.
                    if let band = fitness.band {
                        Chip(text: band.title, systemImage: "circle.fill", tint: FitnessLook.tint(band))
                    }
                }
                Text(FitnessLook.weekLine(fitness))
                    .font(.coach)
                    .foregroundStyle(Ink.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(coverageLine(result))
                    .font(.footnote)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(Radius.card)
        } else {
            BuddyEmptyState(
                title: fitness.isComputing && fitness.lastComputed == nil ? "Working it out…" : "Your score is on its way",
                message: "George needs a few workouts – or values from Apple Health – before your fitness score shows. Everything you add makes it fuller.",
                systemImage: FitnessLook.scoreSymbol
            )
            .padding(Space.l)
            .frame(maxWidth: .infinity)
            .surface(Radius.card)
        }
    }

    private func coverageLine(_ result: FitnessScore.Result) -> String {
        var line = "Based on data for \(result.coveragePercent) % of the score."
        if let baseline = fitness.baseline, !baseline.isSettled {
            line += " Your start settles after four weeks."
        }
        return line
    }
}

/// The shown score over the last 62 days, with the start as a dashed line.
private struct FitnessTrendCard: View {
    @Environment(FitnessScoreModel.self) private var fitness

    var body: some View {
        let points = FitnessChartPoint.points(fitness.history)
        let baseline = fitness.baseline
        // The rounded start, as the caption says it: the dashed line sits on the 70 gridline, not
        // a hair above it.
        let start = baseline.map { Double($0.rounded) }
        let values = points.map(\.value) + (start.map { [$0] } ?? [])
        let low = max(0, ((values.min() ?? 0) - 5).rounded(.down))
        let high = min(100, max(low + 10, ((values.max() ?? 100) + 5).rounded(.up)))
        FitnessCard(title: "Last 62 days", eyebrow: "Trend") {
            Chart {
                ForEach(points) { point in
                    LineMark(x: .value("Day", point.date, unit: .day), y: .value("Score", point.value))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Tone.accent)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
                if let start {
                    RuleMark(y: .value("Start", start))
                        .foregroundStyle(Ink.tertiary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .chartYScale(domain: low...high)
            .frame(height: 180)
            .accessibilityLabel("Fitness score trend")
            .accessibilityValue(trendSummary(points, baseline: baseline))
            if let baseline {
                Text("Dashed line: your start – \(startWords(baseline)) (\(baseline.rounded)).")
                    .font(.footnote)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// What the start is: the mean of the first 28 days with a score (`FitnessScore.Baseline`), so not the
    /// line's first point.
    private func startWords(_ baseline: FitnessScore.Baseline) -> String {
        baseline.isSettled ? "the average of your first four weeks" : "the average of your days so far"
    }

    private func trendSummary(_ points: [FitnessChartPoint], baseline: FitnessScore.Baseline?) -> String {
        guard let first = points.first, let last = points.last else { return "No days yet" }
        let line = "From \(Int(first.value.rounded())) to \(Int(last.value.rounded()))"
        guard let baseline else { return line }
        return line + ". Your start, \(startWords(baseline)): \(baseline.rounded)"
    }
}

/// The five parts: points as a bar, how much data, the share of the score.
private struct FitnessPartsCard: View {
    @Environment(FitnessScoreModel.self) private var fitness

    var body: some View {
        if let result = fitness.full {
            let shown = FitnessScore.parts(.full, includesBody: fitness.includesBody)
            FitnessCard(title: "The five parts", eyebrow: "What it's made of") {
                VStack(alignment: .leading, spacing: Space.m) {
                    ForEach(result.parts.filter { shown.contains($0.part) }) { part in
                        FitnessPartRow(part: part)
                    }
                }
            }
        }
    }
}

struct FitnessPartRow: View {
    let part: FitnessScore.PartResult

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Space.xs) {
                Label(part.part.title, systemImage: FitnessLook.symbol(part.part))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Ink.primary)
                Spacer(minLength: Space.xs)
                Text(part.rounded.map(String.init) ?? "–")
                    .font(.metric(.headline))
                    .monospacedDigit()
                    .foregroundStyle(part.hasData ? Ink.primary : Ink.tertiary)
            }
            FitnessBar(value: part.hasData ? (part.points ?? 0) / 100 : 0)
            Text(detail)
                .font(.caption)
                .foregroundStyle(Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(part.part.title)
        .accessibilityValue(part.rounded.map { "\($0) points, \(detail)" } ?? detail)
    }

    private var detail: String {
        var pieces = [FitnessLook.confidence(part.confidence), "weighs \(Int((part.weight * 100).rounded())) %"]
        // "VO₂ max, resting heart rate": one line of prose, so only its first title is capitalised.
        let used = part.components.map(\.measure)
        if !used.isEmpty { pieces.append(FitnessScore.Measure.sentenceList(used)) }
        return pieces.joined(separator: " · ")
    }
}

/// A calm horizontal bar, 0…1.
struct FitnessBar: View {
    let value: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Ground.raised)
                Capsule()
                    .fill(Tone.accent.gradient)
                    .frame(width: max(value > 0 ? 6 : 0, proxy.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// What would make the score fuller or better (at most three).
private struct FitnessHintsCard: View {
    @Environment(FitnessScoreModel.self) private var fitness

    var body: some View {
        let hints = Array((fitness.full?.hints ?? []).prefix(3))
        if !hints.isEmpty {
            FitnessCard(title: "What would help", eyebrow: "Hints") {
                VStack(alignment: .leading, spacing: Space.s) {
                    ForEach(hints) { hint in
                        Label {
                            Text(hint.text)
                                .font(.subheadline)
                                .foregroundStyle(Ink.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: FitnessLook.symbol(hint.part))
                                .foregroundStyle(Tone.accent)
                        }
                    }
                }
            }
        }
    }
}

/// Thalia's Planbasis: its training targets, this week against them and where they come from – or that
/// Thalia doesn't share one (yet).
private struct FitnessPlanBasisCard: View {
    @Environment(FitnessScoreModel.self) private var fitness
    @Environment(SisterData.self) private var sisters

    var body: some View {
        FitnessCard(title: "Your Planbasis", eyebrow: "From Thalia") {
            switch sisters.planBasis.state {
            case .notShared:
                Text(ThaliaPlanBasisRead.notSharedLine)
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
                Text("Once Thalia shares it on this device, George counts your workouts against its training goals.")
                    .font(.footnote)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .unreadable:
                Text("George couldn't read Thalia's Planbasis.")
                    .font(.subheadline)
                    .foregroundStyle(Ink.primary)
                if let problem = sisters.planBasis.problems.first {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .shared:
                shared
            }
        }
    }

    /// The score's targets once it computed with the Planbasis; until then Thalia's file read directly.
    private var targets: PlanBasisTargets.Weekly? {
        fitness.planTargets ?? sisters.planTargets()
    }

    @ViewBuilder
    private var shared: some View {
        if let targets, targets.hasTargets {
            VStack(alignment: .leading, spacing: Space.xs) {
                Label(targets.line, systemImage: "target")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Ink.primary)
                if let week = fitness.planWeek {
                    HStack(spacing: Space.xs) {
                        Image(systemName: week.isMet ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(week.isMet ? Tone.goodText : Ink.secondary)
                            .accessibilityHidden(true)
                        Text("This week: \(week.line)")
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(Ink.primary)
                    }
                }
                if let share = fitness.planAdherence {
                    Text("Last four weeks: \(Int((share * 100).rounded())) % of weeks done as planned.")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(Ink.secondary)
                }
                Text(targets.sourceLine)
                    .font(.footnote)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(targets?.sourceLine ?? "Thalia's Planbasis has nothing about training yet.")
                .font(.subheadline)
                .foregroundStyle(Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Where the values come from: Apple Health (with the access row), your own body values, Hera and Nina.
private struct FitnessSourcesCard: View {
    @Binding var showsBody: Bool
    @Environment(FitnessScoreModel.self) private var fitness
    @Environment(SisterData.self) private var sisters
    @Environment(GeorgeStore.self) private var store

    var body: some View {
        FitnessCard(title: "Where the values come from", eyebrow: "Sources") {
            VStack(alignment: .leading, spacing: Space.m) {
                healthRow
                Divider()
                bodyRow
                Divider()
                sisterRow(symbol: "heart.circle", text: heraLine)
                sisterRow(symbol: "fork.knife",
                          text: sisters.hasNina
                            ? "Nina's meals don't change the score. George AI can use them when you ask."
                            : "Nina's meals never change the score.")
            }
        }
    }

    @ViewBuilder
    private var healthRow: some View {
        if fitness.healthIsAvailable {
            VStack(alignment: .leading, spacing: Space.xs) {
                Label("Apple Health", systemImage: "heart.text.square")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Ink.primary)
                Text("Cardio fitness, resting heart rate, HRV, sleep and body values make the score fuller. They are used on this device and never saved to iCloud.")
                    .font(.footnote)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await fitness.requestHealthAccess() }
                } label: {
                    // Asked before 2.0: the score's new types (cardio fitness, body values) still need a yes.
                    Text(fitness.hasAskedHealth && !fitness.healthNeedsAsking ? "Review Apple Health Access" : "Connect Apple Health")
                }
                .buttonStyle(.georgeSecondary(prominent: !fitness.hasAskedHealth || fitness.healthNeedsAsking))
            }
        } else {
            VStack(alignment: .leading, spacing: Space.xs) {
                Label("Apple Health", systemImage: "heart.text.square")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Ink.primary)
                Text("Apple Health isn't on this device. Here the score uses your George workouts and the body values you type.")
                    .font(.footnote)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var bodyRow: some View {
        Button {
            showsBody = true
        } label: {
            HStack(spacing: Space.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Your Body", systemImage: "ruler")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Ink.primary)
                    Text(bodySummary)
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Space.xs)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Ink.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Height, waist, body fat and sex for the score")
    }

    /// "Height 178 cm · Waist – · Body fat – · Sex not set"
    private var bodySummary: String {
        let extras = store.settings.extras
        var parts = FitnessScore.BodyField.allCases.map { field -> String in
            let value = extras.typedBody(field).map { "\(Format.number($0.value)) \(field.unit)" } ?? "–"
            return "\(field.title) \(value)"
        }
        parts.append(extras.fitnessSex.map { "Sex: \(FitnessSexChoice($0).title.lowercased())" } ?? "Sex not set")
        return parts.joined(separator: " · ")
    }

    /// Hera lives on the iPhone: on the Mac its scores never reach this score.
    private var heraLine: String {
        if sisters.hasHera {
            return "Hera's recovery and sleep scores count in Recovery – on this device only."
        }
        #if os(macOS)
        return "Hera runs on your iPhone: its recovery and sleep scores count in the score George shows there."
        #else
        return "With Hera on this iPhone, its recovery and sleep scores count in Recovery too."
        #endif
    }

    private func sisterRow(symbol: String, text: String) -> some View {
        Label {
            Text(text)
                .font(.footnote)
                .foregroundStyle(Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(Ink.secondary)
        }
    }
}

/// The George-only score: the one that may leave this device.
private struct FitnessSharedScoreCard: View {
    @Environment(FitnessScoreModel.self) private var fitness

    var body: some View {
        FitnessCard(title: "Your shared score", eyebrow: "George only") {
            HStack(alignment: .firstTextBaseline) {
                Text(fitness.georgeOnlyScore.map(String.init) ?? "–")
                    .font(.metric(.title2))
                    .monospacedDigit()
                    .foregroundStyle(Ink.primary)
                Text("of 100")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Ink.secondary)
            }
            Text("Strength and consistency from your George workouts only – no Apple Health, Hera or body values. This is the score Thalia and partners can see, when you share it.")
                .font(.footnote)
                .foregroundStyle(Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
