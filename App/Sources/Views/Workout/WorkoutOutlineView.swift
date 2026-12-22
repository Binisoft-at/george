import SwiftUI
import GeorgeCore

// A long or structured workout at a glance (owner correction 2): the outline card lists its parts and
// sections (`WorkoutContent.outline()`), a tap jumps there; each section starts with a row that folds
// it away. What is folded is remembered on this device.

/// The outline card: one row per part or section – "CONDITIONING · circuit 3 × 4 rounds · ~12 min".
struct WorkoutOutlineView: View {
    let rows: [OutlineRow]
    let content: WorkoutContent
    let collapsed: Set<String>
    let onSelect: (OutlineRow) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Outline", systemImage: "list.bullet.indent")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Ink.secondary)
                .padding(.bottom, 4)
            ForEach(rows) { row in
                Button {
                    onSelect(row)
                } label: {
                    HStack(spacing: 10) {
                        // Decoration, not an action: no accent.
                        Image(systemName: OutlineSymbol.symbol(for: row, in: content))
                            .font(.subheadline)
                            .foregroundStyle(Ink.secondary)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.title)
                                .font(.subheadline.weight(.bold))
                                .lineLimit(1)
                            Text(row.detail)
                                .font(.caption)
                                .foregroundStyle(Ink.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 4)
                        if collapsed.contains(row.id) {
                            Image(systemName: "eye.slash")
                                .font(.caption)
                                .foregroundStyle(Ink.tertiary)
                                .accessibilityLabel("Folded")
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Ink.tertiary)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(row.title), \(row.detail)")
                .accessibilityHint("Shows this part of the workout")
            }
        }
        .padding(.vertical, 4)
    }
}

/// The first row of a section in an outlined workout: its title and numbers, and a chevron that folds
/// the section away (the outline card above still lists it).
struct OutlineSectionRow: View {
    let row: OutlineRow
    let content: WorkoutContent
    let isCollapsed: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 10) {
                Image(systemName: OutlineSymbol.symbol(for: row, in: content))
                    .foregroundStyle(Ink.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.title)
                        .font(.subheadline.weight(.heavy))
                        .tracking(0.5)
                    Text(row.detail)
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Ink.secondary)
                    .rotationEffect(.degrees(isCollapsed ? -90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(row.title), \(row.detail)")
        .accessibilityValue(isCollapsed ? "Folded" : "Open")
        .accessibilityHint(isCollapsed ? "Shows the exercises" : "Folds the exercises away")
    }
}

/// The symbol of an outline row: cardio phases, a circuit, or the part.
enum OutlineSymbol {
    static func symbol(for row: OutlineRow, in content: WorkoutContent) -> String {
        let blocks = row.blockIndices.filter { content.blocks.indices.contains($0) }.map { content.blocks[$0] }
        if blocks.contains(where: \.isPhaseBlock) { return "waveform.path.ecg" }
        if row.roundCount != nil, let style = blocks.first?.style { return style.symbol }
        switch row.part {
        case .cardio: return "heart.fill"
        case .strength: return "dumbbell.fill"
        case nil: return "rectangle.stack"
        }
    }
}

/// The outline rows folded away on this device, by row id (the id of a row's first block, unique
/// across workouts). A plain list in one `AppStorage` string; the oldest go once it grows long.
enum CollapsedOutline {
    static let key = "editor.collapsedOutline"
    private static let limit = 300

    static func ids(_ raw: String) -> Set<String> {
        Set(raw.split(separator: ",").map(String.init))
    }

    static func toggling(_ id: String, in raw: String) -> String {
        var list = raw.split(separator: ",").map(String.init)
        if let index = list.firstIndex(of: id) {
            list.remove(at: index)
        } else {
            list.append(id)
        }
        return list.suffix(limit).joined(separator: ",")
    }
}
