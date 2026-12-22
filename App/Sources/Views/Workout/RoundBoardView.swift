import SwiftUI
import BinisoftKit
import GeorgeCore

/// A superset or circuit as a board (owner correction 2): one row per round, one column per exercise,
/// a compact cell per set – the order it is done in, at a glance. A cell ticks the set in a workout
/// (or opens it in a template), a long press edits it; an exercise's name opens the exercise.
struct RoundBoardView<ItemMenu: View>: View {
    let block: WorkoutBlock
    let board: RoundBoard
    let letter: String
    let mode: EditorMode
    /// False for a finished workout until Edit: chips don't tick.
    let checkable: Bool
    let onToggleSet: (UUID) -> Void
    let onEditSet: (_ setID: UUID, _ itemID: UUID) -> Void
    let onOpenItem: (UUID) -> Void
    /// The block's (workout's) colour for the exercise labels; done sets keep the accent.
    var tint: Color = .secondary
    @ViewBuilder let itemMenu: (WorkoutItem) -> ItemMenu

    @Environment(GeorgeStore.self) private var store

    var body: some View {
        // Cells carry their own 44-pt hit areas (padding outside the cell), so rows need no spacing.
        Grid(alignment: .topLeading, horizontalSpacing: 6, verticalSpacing: 0) {
            GridRow {
                Color.clear.frame(width: 1, height: 1)
                ForEach(Array(block.items.enumerated()), id: \.element.id) { index, item in
                    header(item, index: index)
                }
            }
            ForEach(board.rows) { row in
                GridRow {
                    Text(row.round < 0 ? "W" : "\(row.round + 1)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Ink.secondary)
                        .frame(minWidth: 18, minHeight: 44)
                        .accessibilityLabel(row.title)
                    ForEach(Array(block.items.enumerated()), id: \.element.id) { index, item in
                        cell(item, index: index, setIndices: row.cells.indices.contains(index) ? row.cells[index] : [], round: row)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func header(_ item: WorkoutItem, index: Int) -> some View {
        Button {
            onOpenItem(item.id)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                // The block's colour, not the accent (that stays the action and "done").
                Text("\(letter)\(index + 1)")
                    .font(.caption2.weight(.heavy))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .foregroundStyle(Ink.primary)
                    .background(tint.opacity(0.22), in: Capsule())
                Text(item.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(item.isComplete && mode.isSession ? Ink.secondary : Ink.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            // A short name still gets a 44-pt target.
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
            .padding(.bottom, Space.xxs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { itemMenu(item) }
        .accessibilityHint("Opens the exercise")
    }

    @ViewBuilder
    private func cell(_ item: WorkoutItem, index: Int, setIndices: [Int], round: RoundBoard.Row) -> some View {
        if setIndices.isEmpty {
            Text("—")
                .font(.caption)
                .foregroundStyle(Ink.tertiary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityLabel("\(item.name), nothing in \(round.title.lowercased())")
        } else {
            VStack(spacing: 0) {
                ForEach(setIndices.filter { item.sets.indices.contains($0) }, id: \.self) { setIndex in
                    setCell(item, set: item.sets[setIndex], label: "\(letter)\(index + 1)", round: round)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// One set of the board: a compact cell (the set, a check once done) with a 44-pt hit area.
    private func setCell(_ item: WorkoutItem, set: WorkoutSet, label: String, round: RoundBoard.Row) -> some View {
        let text = set.label(mode: item.mode, unit: store.unit, preferActual: mode.isSession)
        let isDone = set.isDone && mode.isSession
        return HStack(spacing: 4) {
            if isDone {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(Color.accentColor)
            } else if set.kind.badge != nil {
                Text(item.displayIndex(of: set))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Ink.secondary)
            }
            Text(text)
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isDone ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08))
        )
        // The cell stays compact; the hit area around it is a full 44 pt tall.
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture {
            guard checkable else { return }
            if mode.isSession { onToggleSet(set.id) } else { onEditSet(set.id, item.id) }
        }
        .onLongPressGesture(minimumDuration: 0.35) {
            guard checkable else { return }
            Haptics.tap()
            onEditSet(set.id, item.id)
        }
        .sensoryFeedback(.success, trigger: set.isDone) { _, new in new }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(item.name), \(round.title), \(text)\(isDone ? ", done" : "")")
        .accessibilityAddTraits(checkable ? .isButton : [])
        .accessibilityAction {
            guard checkable else { return }
            if mode.isSession { onToggleSet(set.id) } else { onEditSet(set.id, item.id) }
        }
    }
}
