import SwiftUI
import BinisoftKit
import GeorgeCore

/// "Ask George" in live mode: a field and three quick questions about the set that's due. The answer
/// comes back as one line above the coach bar (`LiveCoachLineCard`), spoken when the voice coach is
/// on. Nothing shows when George doesn't answer within 12 seconds.
struct LiveAskSheet: View {
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?
    @Environment(LiveWorkoutController.self) private var live
    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    if let ai, !ai.isReady {
                        AISetupView(service: ai.service, appName: GeorgeAI.appName, sent: GeorgeAI.sent, notSent: GeorgeAI.notSent)
                    } else if let ai {
                        content(ai)
                    } else {
                        Text("George AI isn't available right now.")
                            .foregroundStyle(Ink.secondary)
                    }
                }
                .padding(Space.m)
            }
            .navigationTitle("Ask George")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .macSheet(width: 440, height: 400)
    }

    @ViewBuilder
    private func content(_ ai: GeorgeAIModel) -> some View {
        if let about = aboutLine {
            Eyebrow(text: about, symbol: "figure.strengthtraining.traditional")
        }
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(LiveCoachAI.quickQuestions, id: \.self) { quick in
                Button {
                    ask(quick, ai: ai)
                } label: {
                    HStack {
                        Text(quick)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Ink.primary)
                        Spacer(minLength: Space.xs)
                        Image(systemName: "arrow.up.circle")
                            .foregroundStyle(Tone.accent)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: 44)
                    .background(Ground.card, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(ai.live.isAsking)
            }
        }
        HStack(spacing: Space.xs) {
            TextField("Or ask in your own words", text: $question)
                .textFieldStyle(.plain)
                .focused($fieldFocused)
                .submitLabel(.send)
                .onSubmit { ask(question, ai: ai) }
                .padding(.horizontal, Space.s)
                .frame(minHeight: 44)
                .background(Ground.card, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
            Button {
                ask(question, ai: ai)
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title)
                    .foregroundStyle(canSend(ai) ? Tone.accent : Ink.tertiary)
            }
            .buttonStyle(.plain)
            .disabled(!canSend(ai))
            .accessibilityLabel("Send")
        }
        Text(ai.live.isAsking ? "George is answering…" : "George answers in one line above the coach bar.")
            .font(.footnote)
            .foregroundStyle(Ink.secondary)
    }

    /// "Bench Press · set 2 of 3": what the question is about.
    private var aboutLine: String? {
        guard let item = live.currentItem else { return nil }
        guard let set = live.currentSet, let index = item.sets.firstIndex(where: { $0.id == set.id }) else { return item.displayName }
        return "\(item.displayName) · set \(index + 1) of \(item.sets.count)"
    }

    private func canSend(_ ai: GeorgeAIModel) -> Bool {
        !ai.live.isAsking && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func ask(_ text: String, ai: GeorgeAIModel) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !ai.live.isAsking else { return }
        ai.live.ask(words)
        Haptics.tap()
        dismiss()
    }
}

/// George AI's one line above the coach bar: an answer or a cue, and a set change as a one-tap chip.
struct LiveCoachLineCard: View {
    let line: LiveCoachAI.Line
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?
    @Environment(GeorgeStore.self) private var store
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Tone.accent)
                    .accessibilityHidden(true)
                Text(line.text)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Ink.primary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    ai?.live.hide()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Ink.secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hide")
            }
            if let proposal = line.change, case .setChange(let change) = proposal.payload {
                HStack(spacing: Space.xs) {
                    Button {
                        apply()
                    } label: {
                        Label(change.chipText(unit: store.unit), systemImage: "checkmark")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.georgeSecondary(.capsule, prominent: true))
                    Button("Not Now") { ai?.live.discardChange() }
                        .buttonStyle(.georgeSecondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .floatingGlass(cornerRadius: 22)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("George: \(line.text)")
    }

    private func apply() {
        guard let ai, let undo = ai.live.applyChange() else { return }
        toasts.show("Sets changed", symbol: "slider.horizontal.3", undo: undo)
    }
}
