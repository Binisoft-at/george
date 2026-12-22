import SwiftUI
import BinisoftKit
import SwiftData
import GeorgeCore

/// Set on the tour's practice page: Start there is only recorded, it never starts a real workout.
@MainActor
@Observable
final class PracticeSession {
    var startTapped = false
}

/// Everything the practice page runs on: its own in-memory store (sample program, never synced),
/// its own router and muscle analytics. The real live workout, Health and Watch stay untouched.
@MainActor
private final class PracticeEnvironment {
    let container: ModelContainer
    let store: GeorgeStore
    let router = Router()
    let muscles: MuscleAnalytics
    let session = PracticeSession()
    let toasts = ToastCenter()
    let templateID: UUID?

    init(library: ExerciseLibrary) {
        container = Persistence.practiceStore()
        store = GeorgeStore(container: container)
        muscles = MuscleAnalytics(store: store, library: library)
        templateID = store.activeProgram?.orderedTemplates.first?.id
    }
}

/// The hands-on tour: the real template screen on a practice copy, with the coach card on top.
/// Each step watches the page and ticks itself off once you've done what it describes.
struct TourView: View {
    let request: TourRequest
    let onFinish: () -> Void

    @Environment(ExerciseLibrary.self) private var library
    @State private var practice: PracticeEnvironment?

    var body: some View {
        Group {
            if let practice {
                PracticePage(steps: request.steps, startAt: request.startAt, templateID: practice.templateID, onFinish: onFinish)
                    .environment(practice.store)
                    .environment(practice.router)
                    .environment(practice.muscles)
                    .environment(practice.session)
                    .environment(practice.toasts)
                    .modelContainer(practice.container)
                    .toasts(practice.toasts, bottomPadding: 90)
            } else {
                ProgressView()
            }
        }
        .onAppear {
            guard practice == nil else { return }
            practice = PracticeEnvironment(library: library)
            AppLog.info("Tour started (\(request.steps.count) steps)", category: "tour")
        }
    }
}

private struct PracticePage: View {
    let steps: [TourStep<GeorgeTourSnapshot>]
    let startAt: String?
    let templateID: UUID?
    let onFinish: () -> Void

    @Environment(GeorgeStore.self) private var store
    @Environment(PracticeSession.self) private var session
    @Query private var templates: [WorkoutTemplate]

    var body: some View {
        NavigationStack {
            Group {
                if let templateID {
                    // Inside the stack, so the coach sits below the navigation bar and the toolbar stays reachable.
                    TemplateDetailView(templateID: templateID)
                } else {
                    MessageView(title: "Practice page unavailable", systemImage: "graduationcap",
                                message: "The practice program couldn't be loaded.")
                }
            }
            .modifier(GeorgeTourCoach(steps: steps, snapshot: snapshot, startAt: startAt, onClose: onFinish))
        }
    }

    private var snapshot: GeorgeTourSnapshot {
        let template = templates.first { $0.id == templateID }
        return GeorgeTourSnapshot(content: template?.content ?? WorkoutContent(), unit: store.unit, startTapped: session.startTapped)
    }
}

// MARK: - Coach card

/// BinisoftKit's `tourCoach`, hosted here so the card follows George's colours: the accent only on the
/// one prominent primary (with its `onAccent` label – navy on the dark mode's peach), everything else
/// quiet. Same steps, same ticking off and the same auto-advance as the kit's.
private struct GeorgeTourCoach: ViewModifier {
    let steps: [TourStep<GeorgeTourSnapshot>]
    let snapshot: GeorgeTourSnapshot
    let startAt: String?
    let onClose: () -> Void

    @State private var progress: TourProgress<GeorgeTourSnapshot>?
    @State private var latest: GeorgeTourSnapshot?

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if let progress, let step = progress.step {
                    GeorgeTourCoachCard(
                        symbol: step.symbol,
                        title: step.title,
                        instructions: step.instructions,
                        index: progress.index,
                        count: progress.steps.count,
                        isMet: progress.isMet,
                        primaryTitle: progress.primaryTitle,
                        primaryIsProminent: progress.primaryIsProminent,
                        onBack: progress.isFirst ? nil : { goBack() },
                        onNext: { advance() },
                        onClose: onClose
                    )
                }
            }
            .onAppear {
                if progress == nil {
                    progress = TourProgress(steps: steps, start: snapshot, startAt: startAt)
                }
                latest = snapshot
            }
            .onChange(of: snapshot) { _, newValue in
                observe(newValue)
            }
    }

    private func observe(_ newValue: GeorgeTourSnapshot) {
        latest = newValue
        guard var current = progress else { return }
        let ticked = current.observe(newValue)
        guard ticked else { return }
        withAnimation(.snappy) { progress = current }
        let index = current.index
        // Give the "Nice, that's it!" a moment, then move on by itself.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            if progress?.index == index, progress?.isMet == true { advance() }
        }
    }

    private func advance() {
        guard var current = progress else { return }
        if current.next(at: latest ?? snapshot) {
            withAnimation(.snappy) { progress = current }
        } else {
            onClose()
        }
    }

    private func goBack() {
        guard var current = progress else { return }
        current.back(at: latest ?? snapshot)
        withAnimation(.snappy) { progress = current }
    }
}

/// The floating card that explains the current step (BinisoftKit's `TourCoachCard` in George's
/// colours): the step symbol, fold and close in the secondary ink, Back as glass like Skip.
private struct GeorgeTourCoachCard: View {
    let symbol: String
    let title: String
    let instructions: String
    let index: Int
    let count: Int
    let isMet: Bool
    let primaryTitle: String
    let primaryIsProminent: Bool
    let onBack: (() -> Void)?
    let onNext: () -> Void
    let onClose: () -> Void

    @State private var isFolded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: isMet ? "checkmark.circle.fill" : symbol)
                    .font(.title2)
                    // The success token, like every other tick-off confirmation (the system green
                    // is under 3 : 1 on the light glass).
                    .foregroundStyle(isMet ? Tone.goodText : Ink.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(isMet ? "Nice, that's it!" : title)
                        .font(.headline)
                    Text("Step \(index + 1) of \(count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button {
                    withAnimation(.snappy) { isFolded.toggle() }
                } label: {
                    Image(systemName: isFolded ? "chevron.down" : "chevron.up")
                        .foregroundStyle(Ink.secondary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isFolded ? "Show Instructions" : "Hide Instructions")
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .foregroundStyle(Ink.secondary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Close Tour")
            }
            if !isFolded {
                Text(instructions)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
                HStack(spacing: 12) {
                    ProgressView(value: Double(index + 1), total: Double(max(count, 1)))
                    if let onBack {
                        Button("Back", action: onBack)
                            .buttonStyle(.glass)
                    }
                    if primaryIsProminent {
                        Button(action: onNext) {
                            // White on the light orange, navy on the dark mode's peach.
                            Text(primaryTitle).frame(minWidth: 64).onAccentLabel()
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Brand.accent)
                    } else {
                        // Skipping is fine, but doing the step is the main path.
                        Button(action: onNext) {
                            Text(primaryTitle).frame(minWidth: 52)
                        }
                        .buttonStyle(.glass)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .floatingGlass(cornerRadius: 22)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .sensoryFeedback(.success, trigger: isMet) { _, new in new }
        .animation(.snappy, value: index)
    }
}
