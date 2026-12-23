import SwiftUI
import BinisoftKit
import GeorgeCore

/// One exercise in the document: thumbnail, name, prescription and set chips.
struct ItemRowView: View {
    let item: WorkoutItem
    let mode: EditorMode
    let isGrouped: Bool
    /// "A1", "A2" … for exercises in a superset/circuit.
    var groupLabel: String? = nil
    /// The block's (workout's) colour: thumbnail, group label and group bar. Done sets keep the accent.
    let tint: Color
    let previous: [WorkoutSet]?
    let onToggleSet: (UUID) -> Void
    let onEditSet: (UUID) -> Void
    let onAddSet: () -> Void
    let onOpen: () -> Void
    /// False for a finished workout until Edit: a tap on a set doesn't tick it and there's no "+".
    var checkable: Bool = true
    /// "Last" (live, plans) or "Previous" (a performed workout: the one before it).
    var previousLabel: String = "Last"
    /// False for a cardio phase: its sets are on the phase timeline above.
    var showsSets = true

    @Environment(GeorgeStore.self) private var store
    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onOpen) {
                HStack(alignment: .top, spacing: 12) {
                    ExerciseThumb(urls: library.imageURLs(for: item), symbol: (item.kind ?? .gym).symbol, tint: tint, size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            if let groupLabel {
                                // The block's colour, not the accent; the letters in the primary colour
                                // stay readable on light workout colours.
                                Text(groupLabel)
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .foregroundStyle(Ink.primary)
                                    .background(tint.opacity(0.22), in: Capsule())
                            }
                            Text(item.name)
                                .font(.headline)
                                .foregroundStyle(item.isComplete && mode.isSession ? Ink.secondary : Ink.primary)
                                .strikethrough(item.isComplete && mode.isSession, color: Ink.secondary)
                                .lineLimit(2)
                            if !item.links.isEmpty {
                                Image(systemName: "play.rectangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }
                        Text(item.prescription(unit: store.unit))
                            .font(.subheadline)
                            .foregroundStyle(Ink.secondary)
                            .lineLimit(2)
                        if let previousText {
                            Label(previousText, systemImage: "clock.arrow.circlepath")
                                .font(.caption)
                                .foregroundStyle(Ink.secondary)
                                .lineLimit(1)
                        }
                        if let notes = item.notes, !notes.isEmpty {
                            Text(notes)
                                .font(.caption)
                                .foregroundStyle(Ink.secondary)
                                .italic()
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showsSets {
                setChips
            }
        }
        .padding(.vertical, 4)
        .overlay(alignment: .leading) {
            if isGrouped {
                RoundedRectangle(cornerRadius: 2)
                    .fill(tint)
                    .frame(width: 3)
                    .padding(.vertical, 2)
                    .offset(x: -12)
            }
        }
    }

    private var setChips: some View {
        // Chips carry their own 44-pt hit areas (outside the capsule), so the flow keeps a small gap.
        FlowLayout(spacing: 2) {
            ForEach(item.sets) { set in
                SetChip(
                    index: item.displayIndex(of: set),
                    label: set.label(mode: item.mode, unit: store.unit, preferActual: mode.isSession),
                    isDone: set.isDone,
                    checkable: mode.isSession && checkable,
                    tint: .accentColor
                )
                .onTapGesture {
                    guard checkable else { return }
                    if mode.isSession { onToggleSet(set.id) } else { onEditSet(set.id) }
                }
                .onLongPressGesture(minimumDuration: 0.35) {
                    Haptics.tap()
                    onEditSet(set.id)
                }
                // VoiceOver has no long press: the set's editor as a named action (a template's
                // sets open it with a tap already).
                .accessibilityActions {
                    if mode.isSession {
                        Button("Edit Set") { onEditSet(set.id) }
                    }
                }
                .sensoryFeedback(.success, trigger: set.isDone) { _, new in new }
            }
            if checkable {
                Button(action: onAddSet) {
                    Image(systemName: "plus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Ink.secondary)
                        .frame(width: 34, height: 34)
                        .background(Color.secondary.opacity(0.1), in: Circle())
                        // A small circle, a full 44-pt target.
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add set")
            }
        }
    }

    private var previousText: String? {
        guard let previous, !previous.isEmpty else { return nil }
        let done = previous.filter(\.isDone)
        guard !done.isEmpty else { return nil }
        let labels = done.prefix(4).map { $0.label(mode: item.mode, unit: store.unit) }
        return previousLabel + ": " + labels.joined(separator: ", ") + (done.count > 4 ? "…" : "")
    }
}

struct SetChip: View {
    let index: String
    let label: String
    let isDone: Bool
    let checkable: Bool
    /// The done colour: the accent ("done" is the accent everywhere).
    var tint: Color = .accentColor
    @ScaledMetric(relativeTo: .caption2) private var badge: CGFloat = 20

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                // An open set's number stays neutral: the accent marks done, not "to do".
                Circle()
                    .fill(isDone ? tint : Color.primary.opacity(0.08))
                if isDone {
                    // On the accent its label colour (navy on the dark mode's peach), else white.
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(tint == Color.accentColor ? Tone.onAccent : Color.white)
                } else {
                    Text(index)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Ink.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(width: badge, height: badge)
            Text(label)
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(isDone ? Color.primary : Color.primary.opacity(0.85))
        }
        .padding(.leading, 6)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
        .background(
            Capsule().fill(isDone ? tint.opacity(0.18) : Color.secondary.opacity(0.08))
        )
        .overlay(
            Capsule().strokeBorder(isDone ? tint.opacity(0.5) : Color.clear, lineWidth: 1)
        )
        // The capsule stays compact; the hit area around it is a full 44 pt tall.
        .frame(minHeight: 44)
        .padding(.horizontal, 2)
        .contentShape(Rectangle())
        .animation(.snappy, value: isDone)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Set \(index), \(label)\(isDone ? ", done" : "")")
        .accessibilityAddTraits(checkable ? .isButton : [])
    }
}

/// Exercise image with an SF Symbol fallback. Library exercises have start/end frames.
struct ExerciseThumb: View {
    let urls: [URL]
    let symbol: String
    var tint: Color = .accentColor
    var size: CGFloat = 44

    @AppStorage(Prefs.showImages) private var showImages = true

    var body: some View {
        Group {
            if showImages, let url = urls.first {
                CachedImage(url: url, contentMode: .fill) { fallback }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }

    private var fallback: some View {
        ZStack {
            tint.opacity(0.14)
            Image(systemName: symbol)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(tint)
        }
    }
}

/// Plays through the start/end frames of a library exercise like a GIF.
struct ExerciseAnimation: View {
    let urls: [URL]
    let symbol: String
    var tint: Color = .accentColor
    /// `.fill` for a round avatar (cropped to its circle); `.fit` shows the whole picture.
    var contentMode: ContentMode = .fit
    /// The symbol when there's no picture: 56 pt on a card, smaller in an avatar.
    var symbolSize: CGFloat = 56
    /// Settings → Appearance → Show exercise images (off: the symbol only, no downloads).
    @AppStorage(Prefs.showImages) private var showImages = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if urls.isEmpty || !showImages {
            ZStack {
                tint.opacity(0.12)
                Image(systemName: symbol)
                    .font(.system(size: symbolSize, weight: .semibold))
                    .foregroundStyle(tint)
            }
        } else if urls.count == 1 || reduceMotion {
            // One picture, or Reduce Motion (the first picture only): nothing to flip, no timer that
            // redraws the card every second.
            ZStack {
                if let first = urls.first {
                    CachedImage(url: first, contentMode: contentMode) { Color.clear }
                }
            }
            .background(Color.white)
        } else {
            TimelineView(.periodic(from: .now, by: 1.1)) { context in
                let index = Int(context.date.timeIntervalSinceReferenceDate / 1.1) % urls.count
                ZStack {
                    ForEach(Array(urls.enumerated()), id: \.offset) { offset, url in
                        CachedImage(url: url, contentMode: contentMode) { Color.clear }
                            .opacity(offset == index ? 1 : 0)
                    }
                }
                .animation(.easeInOut(duration: 0.35), value: index)
            }
            .background(Color.white)
        }
    }
}
