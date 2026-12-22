import SwiftUI
import BinisoftKit
import GeorgeCore

/// Whether the editor shows a reusable template or a concrete session (with checkable sets).
enum EditorMode: Equatable {
    case template
    case session(isLive: Bool)

    var isSession: Bool {
        if case .session = self { return true }
        return false
    }
}

/// The blocks/exercises part of a workout as List sections. Used inside a List.
struct WorkoutEditorSections: View {
    @Binding var content: WorkoutContent
    let mode: EditorMode
    let defaultKind: WorkoutKind
    var onToggleSet: ((UUID) -> Void)? = nil
    /// Off for a finished workout until Edit is tapped: no ticks by tap, no swipe actions, no "+",
    /// so scrolling through history can't change it.
    var isEditing: Bool = true

    @Bindable var state: EditorState
    /// A performed workout compares with the one before it ("Previous:"), never with itself or a
    /// later one. Nil for the live workout and plans: the latest before now ("Last:").
    var previousBefore: Date? = nil
    var excludingSessionID: UUID? = nil
    /// The workout's own colour (identity: group labels, grouped rows, thumbnails); nil: its kind's.
    /// Never the accent – that stays the action and "done".
    var tint: Color? = nil

    @Environment(GeorgeStore.self) private var store
    @Environment(ToastCenter.self) private var toasts
    /// Supersets and circuits as a board of rounds (true) or as rows per exercise.
    @AppStorage("editor.groupsByRound") private var groupsByRound = true
    @AppStorage(CollapsedOutline.key) private var collapsedRaw = ""

    private var blockTint: Color { tint ?? defaultKind.color }

    var body: some View {
        // A long or structured workout gets an outline card and sections that fold away
        // (owner correction 2); anything else looks exactly as before.
        let outline = content.outline()
        let showsOutline = content.wantsOutline && outline.count > 1
        let collapsed = showsOutline ? CollapsedOutline.ids(collapsedRaw) : []
        if showsOutline {
            Section {
                WorkoutOutlineView(rows: outline, content: content, collapsed: collapsed) { row in
                    show(row, collapsed: collapsed)
                }
            }
        }
        ForEach(Array(content.blocks.enumerated()), id: \.element.id) { index, block in
            let row = outline.first { $0.blockIndices.contains(index) }
            let isFirstOfRow = row?.blockIndices.first == index
            let isFolded = row.map { collapsed.contains($0.id) } ?? false
            if !isFolded || isFirstOfRow {
                Section {
                    if showsOutline, isFirstOfRow, let row {
                        OutlineSectionRow(row: row, content: content, isCollapsed: isFolded) {
                            withAnimation(.snappy) { collapsedRaw = CollapsedOutline.toggling(row.id, in: collapsedRaw) }
                        }
                        .id(Self.anchor(row))
                        .contextMenu { sectionMenu(block.section) }
                    }
                    if !isFolded {
                        blockRows(block, index: index, row: row, isFirstOfRow: isFirstOfRow)
                    }
                } header: {
                    if !showsOutline {
                        sectionHeader(for: index)
                    }
                }
            }
        }

        // A finished workout before Edit: no "+" here either (a logged run doesn't ask for exercises).
        if content.isEmpty && isEditing {
            Section {
                VStack(spacing: 12) {
                    Image(systemName: "list.bullet.rectangle.portrait")
                        .font(.system(size: 36))
                        .foregroundStyle(Ink.secondary)
                        .accessibilityHidden(true)
                    Text("No exercises yet")
                        .font(.headline)
                    Text("Pick from 1,000+ gym, band, stretching and yoga exercises — or type your own.")
                        .font(.subheadline)
                        .foregroundStyle(Ink.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        state.insertAfterItemID = nil
                        state.swapItemID = nil
                        state.showPicker = true
                    } label: {
                        Label("Add Exercises", systemImage: "plus")
                    }
                    // Content, not floating chrome: no glass, and the page's Start bar stays its one accent fill.
                    .buttonStyle(.georgeSecondary(.rounded, prominent: true))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
        }

        Section {
            if isEditing {
                Button {
                    state.insertAfterItemID = nil
                    state.swapItemID = nil
                    state.showPicker = true
                } label: {
                    Label("Add Exercises", systemImage: "plus.circle.fill")
                        .font(.body.weight(.semibold))
                }
                Button {
                    state.newSectionName = ""
                    state.renamingSection = RenameRequest(old: nil)
                } label: {
                    Label("Add Section", systemImage: "text.badge.plus")
                }
            }
        } footer: {
            if !content.isEmpty {
                Text(content.summary(unit: store.unit))
            }
        }
    }

    // MARK: Pieces

    /// A block's rows: the cardio phases' timeline (once, before the first block of a run of phases),
    /// a superset/circuit's header and its round board (or its exercises one by one), else the
    /// exercises.
    @ViewBuilder
    private func blockRows(_ block: WorkoutBlock, index: Int, row: OutlineRow?, isFirstOfRow: Bool) -> some View {
        if block.isPhaseBlock, isFirstOfRow, let row {
            PhaseTimelineView(
                entries: content.phaseTimeline(blockIndices: row.blockIndices), content: content, mode: mode, checkable: isEditing,
                onToggleSet: toggle, onOpenItem: { state.editingItemID = $0 }
            )
        }
        let board = block.isPhaseBlock ? nil : block.roundBoard()
        if block.items.count > 1 || block.style.isGrouped {
            BlockHeaderRow(block: block, letter: groupLetter(for: block.id), tint: blockTint, isEditing: isEditing,
                           slots: slotChoices(for: block), onSlot: { setSlot($0, of: block.id) },
                           byRound: board == nil ? nil : $groupsByRound) { updated in
                content.updateBlock(id: block.id) { $0 = updated }
            } onUngroup: {
                content.ungroup(blockID: block.id)
            } onMatch: {
                withAnimation(.snappy) { content.matchSetCounts(blockID: block.id) }
                Haptics.success()
            }
            // A group reads as one: a breath of the workout's colour behind its rows, never the accent.
            .listRowBackground(Ground.card.overlay(blockTint.opacity(0.06)))
        }
        if let board, groupsByRound {
            RoundBoardView(
                block: block, board: board, letter: groupLetter(for: block.id), mode: mode, checkable: isEditing,
                onToggleSet: toggle,
                onEditSet: { setID, itemID in state.editingSet = SetEditRequest(setID: setID, itemID: itemID) },
                onOpenItem: { state.editingItemID = $0 },
                tint: blockTint
            ) { item in
                itemMenu(item, in: block)
            }
            .listRowBackground(Ground.card.overlay(blockTint.opacity(0.06)))
        } else {
            ForEach(block.items) { item in
                itemRow(item, in: block)
                    .listRowBackground(Ground.card.overlay(blockTint.opacity(block.items.count > 1 ? 0.06 : 0)))
            }
            .onMove { source, destination in
                content.moveItems(inBlock: block.id, fromOffsets: source, toOffset: destination)
            }
        }
    }

    private func toggle(_ setID: UUID) {
        if let onToggleSet { onToggleSet(setID) } else { content.toggleSet(id: setID) }
    }

    /// The scroll target of an outline row (its first row in the list).
    static func anchor(_ row: OutlineRow) -> String { "outline-" + row.id }

    /// Outline card → that section: unfolded, then scrolled to.
    private func show(_ row: OutlineRow, collapsed: Set<String>) {
        if collapsed.contains(row.id) {
            withAnimation(.snappy) { collapsedRaw = CollapsedOutline.toggling(row.id, in: collapsedRaw) }
        }
        state.scrollTarget = Self.anchor(row)
    }

    @ViewBuilder
    private func sectionHeader(for index: Int) -> some View {
        let blocks = content.blocks
        let current: String? = blocks.indices.contains(index) ? blocks[index].section : nil
        let previous: String? = index > 0 && blocks.indices.contains(index - 1) ? blocks[index - 1].section : nil
        if let section = current, !section.isEmpty, section != previous {
            Text(section)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Ink.primary)
                .contextMenu { sectionMenu(section) }
        }
    }

    @ViewBuilder
    private func sectionMenu(_ section: String?) -> some View {
        if let section, !section.isEmpty {
            Button {
                state.newSectionName = section
                state.renamingSection = RenameRequest(old: section)
            } label: {
                Label("Rename Section", systemImage: "pencil")
            }
            Button {
                content.renameSection(from: section, to: nil)
            } label: {
                Label("Remove Section Title", systemImage: "text.badge.minus")
            }
        }
    }

    // MARK: Parts and roles

    /// The (part, role) groups a block can move to: those the plan version being edited supplies
    /// (anything else would land in the base and change other weeks), else every one. A block the
    /// version shows from the base can't move here at all: taking it out of its slot would change
    /// every week that runs the base.
    private func slotChoices(for block: WorkoutBlock) -> [BlockSlot] {
        guard let owned = state.planVersion?.slots else {
            return WorkoutPart.allCases.flatMap { part in BlockRole.allCases.map { BlockSlot(part: part, role: $0) } }
        }
        // In a plan with parts a block without one counts as strength (as in `slotsOwned`).
        let usesParts = owned.contains { $0.part != nil }
        let current = BlockSlot(part: block.part ?? (usesParts ? .strength : nil), role: block.role ?? .main)
        return owned.contains(current) ? owned : []
    }

    private func setSlot(_ slot: BlockSlot, of blockID: UUID) {
        content.updateBlock(id: blockID) { block in
            block.part = slot.part
            block.role = slot.role == .main ? nil : slot.role
        }
    }

    private func groupLetter(for blockID: UUID) -> String {
        let grouped = content.blocks.filter { $0.items.count > 1 || $0.style.isGrouped }
        let index = grouped.firstIndex { $0.id == blockID } ?? 0
        return String(Character(UnicodeScalar(65 + (index % 26)) ?? "A"))
    }

    @ViewBuilder
    private func itemRow(_ item: WorkoutItem, in block: WorkoutBlock) -> some View {
        ItemRowView(
            item: item,
            mode: mode,
            isGrouped: block.items.count > 1,
            groupLabel: block.items.count > 1 ? groupLetter(for: block.id) + String((block.items.firstIndex { $0.id == item.id } ?? 0) + 1) : nil,
            tint: blockTint,
            previous: previousSets(for: item),
            onToggleSet: { setID in
                if let onToggleSet { onToggleSet(setID) } else { content.toggleSet(id: setID) }
            },
            onEditSet: { setID in state.editingSet = SetEditRequest(setID: setID, itemID: item.id) },
            onAddSet: { content.addSet(to: item.id) },
            onOpen: { state.editingItemID = item.id },
            checkable: isEditing,
            previousLabel: excludingSessionID == nil ? "Last" : "Previous",
            // Phases show on the timeline above, not as chips.
            showsSets: !block.isPhaseBlock
        )
        .swipeActions(edge: .trailing) {
            if isEditing {
                Button(role: .destructive) {
                    remove(item)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                Button {
                    state.swapItemID = item.id
                    state.showPicker = true
                } label: {
                    Label("Swap", systemImage: "arrow.triangle.swap")
                }
                .tint(.indigo)
            }
        }
        .swipeActions(edge: .leading) {
            if isEditing {
                Button {
                    content.addSet(to: item.id)
                } label: {
                    Label("Set", systemImage: "plus")
                }
                .tint(.gray)
                if mode.isSession {
                    // Done is the accent everywhere (green is a running clock).
                    Button {
                        content.setAllSets(of: item.id, done: !item.isComplete)
                    } label: {
                        Label(item.isComplete ? "Undo" : "All Done", systemImage: "checkmark.circle")
                    }
                    // The system draws a swipe action's label white: the light mode's action orange in
                    // both modes keeps it readable (white on the dark mode's peach would not be).
                    .tint(Tone.swipeAction)
                }
            }
        }
        .contextMenu {
            itemMenu(item, in: block)
        }
    }

    /// Removes an exercise with all its sets; the toast's Undo puts the workout back as it was.
    private func remove(_ item: WorkoutItem) {
        let before = content
        content.removeItem(id: item.id)
        toasts.show("Removed \u{201C}\(item.name)\u{201D}", symbol: "trash.fill") { content = before }
    }

    @ViewBuilder
    private func itemMenu(_ item: WorkoutItem, in block: WorkoutBlock) -> some View {
        Button { state.editingItemID = item.id } label: { Label("Edit…", systemImage: "pencil") }
        Button {
            state.swapItemID = item.id
            state.showPicker = true
        } label: { Label("Swap Exercise…", systemImage: "arrow.triangle.swap") }
        Button { content.addSet(to: item.id) } label: { Label("Add Set", systemImage: "plus") }
        Button { content.duplicateItem(id: item.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
        Button {
            state.insertAfterItemID = item.id
            state.showPicker = true
        } label: { Label("Insert Exercise After…", systemImage: "text.insert") }
        Divider()
        if content.blocks.last?.id != block.id {
            Button { content.groupWithNext(itemID: item.id) } label: { Label("Superset with Next", systemImage: "link") }
        }
        if block.items.count > 1 {
            Button { content.detach(itemID: item.id) } label: { Label("Remove from Group", systemImage: "link.badge.plus") }
        }
        let slots = slotChoices(for: block)
        if !(block.items.count > 1 || block.style.isGrouped), !slots.isEmpty {
            SlotMenu(current: block.slot, hasParts: content.hasParts, choices: slots) { setSlot($0, of: block.id) }
        }
        Button { content.moveItem(id: item.id, by: -1) } label: { Label("Move Up", systemImage: "arrow.up") }
        Button { content.moveItem(id: item.id, by: 1) } label: { Label("Move Down", systemImage: "arrow.down") }
        Button {
            state.newSectionName = block.section ?? ""
            state.renamingSection = RenameRequest(old: block.section)
        } label: { Label("Rename Section…", systemImage: "textformat") }
        Divider()
        Button {
            state.tutorial = item.links.first.flatMap(URL.init(string:)) ?? TutorialLinks.youtubeSearch(for: item.name, kind: item.kind ?? defaultKind)
        } label: { Label("Watch Tutorial", systemImage: "play.rectangle") }
        Divider()
        Button(role: .destructive) { remove(item) } label: { Label("Delete", systemImage: "trash") }
    }

    private func previousSets(for item: WorkoutItem) -> [WorkoutSet]? {
        guard mode.isSession, store.settings.prefillFromLastTime, item.isExerciseItem else { return nil }
        return PreviousPerformanceCache.shared.sets(for: item.exerciseKey, store: store,
                                                    before: previousBefore, excluding: excludingSessionID)
    }
}

struct ItemID: Identifiable { let id: UUID }
struct URLItem: Identifiable {
    var id: String { url.absoluteString }
    let url: URL
}

/// "Last time" per exercise from one index of the performed history: built again only when the
/// history really changed (`SessionHistory.version` – not with template edits, plans or a running
/// workout's sets; iCloud imports too, see `CloudImportRefresher`), newest session first per
/// exercise, so a row's lookup doesn't rescan or re-sort the history. What a session contributes is
/// GeorgeCore's one rule for prefill and the progression chip (`PreviousPerformance.entries`):
/// exercises only, nothing from a deload or test week.
@MainActor
final class PreviousPerformanceCache {
    static let shared = PreviousPerformanceCache()

    private struct Entry {
        let date: Date
        let sessionID: UUID
        let performance: PreviousPerformance.Entry
    }

    private var index: [String: [Entry]] = [:]
    /// The best weight per exercise and rep count, from every performed week (test weeks too).
    private var records = RepRecordIndex()
    private var loadedRevision = -1
    private var loadedStore: ObjectIdentifier?

    /// The sets of the latest performed session before `date` (default: now) that did this exercise.
    /// The running workout is never in the history, so it needs no exclusion; pass `excluding` when
    /// editing a performed session so it doesn't find itself.
    func sets(for key: String, store: GeorgeStore, before date: Date? = nil, excluding sessionID: UUID? = nil) -> [WorkoutSet]? {
        entry(for: key, store: store, before: date, excluding: sessionID)?.sets
    }

    /// "Last time" with its week and whether its part was adapted (`ProgressionContext.make`).
    func entry(for key: String, store: GeorgeStore, before date: Date? = nil, excluding sessionID: UUID? = nil) -> PreviousPerformance.Entry? {
        refresh(store)
        let limit = date ?? Date()
        return index[key]?.first { $0.date < limit && $0.sessionID != sessionID }?.performance
    }

    /// The exercise's sets per performed session, newest first (normal weeks only, like "last time"):
    /// the Smart Trainer's history.
    func history(for key: String, store: GeorgeStore, limit: Int = 8) -> [[WorkoutSet]] {
        refresh(store)
        return (index[key] ?? []).prefix(limit).map(\.performance.sets)
    }

    /// The heaviest weight this exercise was done with for at least `reps` reps, before the
    /// running workout ("Best for 8 reps: 82.5 kg").
    func best(for key: String, reps: Int, store: GeorgeStore) -> RepRecord? {
        refresh(store)
        return records.best(for: key, reps: reps)
    }

    private func refresh(_ store: GeorgeStore) {
        let id = ObjectIdentifier(store)
        let version = SessionHistory.shared.version(store)
        guard loadedRevision != version || loadedStore != id else { return }
        var built: [String: [Entry]] = [:]
        let history = SessionHistory.shared.records(store)
        var bests = RepRecordIndex()
        for record in history { bests.add(record.content, date: record.date) }
        records = bests
        // Oldest first from the shared history – walk it backwards so each list is newest first.
        for record in history.reversed() {
            for performance in PreviousPerformance.entries(in: record.content) {
                built[performance.exerciseKey, default: []].append(Entry(date: record.date, sessionID: record.id, performance: performance))
            }
        }
        index = built
        loadedRevision = version
        loadedStore = id
    }
}

/// What the progression chips of one live workout need from its plan: the template's content and its
/// program's plan, read once per workout (a plan template is large, and the chips redraw with every
/// set).
@MainActor
final class LivePlanFacts {
    static let shared = LivePlanFacts()

    private var sessionID: UUID?
    private var template: WorkoutContent?
    private var plan: ProgramPlan?

    /// Plan mode for `item` (`ProgressionContext.make`); nil for a workout not made from a plan.
    func context(for item: WorkoutItem, last: PreviousPerformance.Entry?, live: LiveWorkoutController, store: GeorgeStore) -> ProgressionContext? {
        guard live.content.origin != nil, let session = live.session else { return nil }
        if sessionID != session.id {
            let source = store.template(id: session.templateID)
            template = source.map(\.content)
            plan = source.flatMap { store.programPlan(for: $0) }
            sessionID = session.id
        }
        return ProgressionContext.make(session: live.content, item: item, template: template, plan: plan, last: last)
    }
}

/// Header row of a superset / circuit block.
struct BlockHeaderRow: View {
    let block: WorkoutBlock
    let letter: String
    /// The workout's colour for the group's symbol (identity, not an action).
    var tint: Color = .secondary
    /// Off for a finished workout until Edit: the menu and Match sets wait; the layout can still change.
    var isEditing = true
    /// The (part, role) groups the block can move to.
    var slots: [BlockSlot] = []
    var onSlot: ((BlockSlot) -> Void)? = nil
    /// By round (the board) or by exercise; nil when the block has no board.
    var byRound: Binding<Bool>? = nil
    let onChange: (WorkoutBlock) -> Void
    let onUngroup: () -> Void
    var onMatch: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: 8) {
                Image(systemName: block.style.symbol)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text("\(block.style.displayName) \(letter)")
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
                Spacer()
                if let byRound {
                    Picker("Show", selection: byRound) {
                        Image(systemName: "square.grid.3x3").accessibilityLabel("By round").tag(true)
                        Image(systemName: "list.bullet").accessibilityLabel("By exercise").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .help(byRound.wrappedValue ? "By round" : "By exercise")
                }
                optionsMenu
            }
            // On a line of its own: the header row has no room for a full-size button next to the picker.
            if block.setCountsDiffer, let onMatch {
                Button {
                    onMatch()
                } label: {
                    Label("Match sets", systemImage: "equal.square")
                }
                .buttonStyle(.georgeSecondary(prominent: true))
                .accessibilityHint("Gives every exercise in this group \(block.maxSetCount) working sets")
                .disabled(!isEditing)
            }
        }
    }

    private var optionsMenu: some View {
        Menu {
            Picker("Style", selection: Binding(get: { block.style }, set: { var b = block; b.style = $0; onChange(b) })) {
                ForEach(BlockStyle.allCases.filter { $0 != .single }) { style in
                    Label(style.displayName, systemImage: style.symbol).tag(style)
                }
            }
            Menu("Rounds") {
                ForEach(1...10, id: \.self) { rounds in
                    Button("\(rounds) rounds") { applyRounds(rounds) }
                }
            }
            Menu("Rest After Round") {
                ForEach([0, 15, 30, 45, 60, 75, 90, 120, 150, 180], id: \.self) { seconds in
                    Button(seconds == 0 ? "No rest" : Format.shortDuration(seconds)) {
                        var b = block
                        b.restAfterRoundSeconds = seconds
                        onChange(b)
                    }
                }
            }
            // Nothing follows the last round: its rest (or recovery) is left out.
            Toggle("Recovery Between Rounds", isOn: Binding(get: { block.roundRest == .betweenRounds }, set: { isOn in
                var b = block
                b.roundRest = isOn ? .betweenRounds : nil
                onChange(b)
            }))
            if let onSlot, !slots.isEmpty {
                SlotMenu(current: block.slot, hasParts: block.part != nil, choices: slots, onSelect: onSlot)
            }
            Divider()
            Button("Ungroup", systemImage: "link.badge.plus", action: onUngroup)
        } label: {
            Image(systemName: "ellipsis.circle")
                .foregroundStyle(Ink.secondary)
                // A small symbol, a full 44-pt target.
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(!isEditing)
        .accessibilityLabel("\(block.style.displayName) options")
    }

    /// Rounds count working sets: warm-ups, drop sets and a swapped exercise's replacement don't add one.
    private var detail: String {
        if block.setCountsDiffer {
            return block.laneRoundCounts.map { String($0) }.joined(separator: " · ") + " sets"
        }
        var parts = ["\(block.roundCount) rounds"]
        if let rest = block.restAfterRoundSeconds, rest > 0 { parts.append("rest \(Format.shortDuration(rest))") }
        return parts.joined(separator: " · ")
    }

    /// Every exercise gets `rounds` working sets (warm-ups and drop sets stay; sets already done are
    /// never removed).
    private func applyRounds(_ rounds: Int) {
        var b = block
        b.matchRounds(to: rounds)
        b.rounds = rounds
        onChange(b)
    }
}

/// "Part": which part of the workout (strength or cardio) and which role in it (warm-up, main, cool-
/// down) a block has – what counting and plan versions go by, never its name.
struct SlotMenu: View {
    let current: BlockSlot
    /// The workout has parts already (else the current block reads as no part yet).
    let hasParts: Bool
    let choices: [BlockSlot]
    let onSelect: (BlockSlot) -> Void

    var body: some View {
        Menu {
            ForEach(choices, id: \.self) { slot in
                if hasParts && slot == normalized {
                    Button(Self.title(slot), systemImage: "checkmark") { onSelect(slot) }
                } else {
                    Button(Self.title(slot)) { onSelect(slot) }
                }
            }
        } label: {
            Label(hasParts ? "Part: \(Self.title(normalized))" : "Part", systemImage: "square.split.2x1")
        }
    }

    /// A block without a part in a workout with parts counts as strength.
    private var normalized: BlockSlot { BlockSlot(part: current.part ?? .strength, role: current.role) }

    /// "Strength", "Strength · Warm-up", "Cardio · Cool-down".
    static func title(_ slot: BlockSlot) -> String {
        let part = slot.part?.displayName ?? "Strength"
        return slot.role == .main ? part : "\(part) · \(slot.role.displayName)"
    }
}

struct RenameRequest: Identifiable {
    let id = UUID()
    var old: String?
}

struct SetEditRequest: Identifiable {
    var id: UUID { setID }
    var setID: UUID
    var itemID: UUID
}

/// Presentation state for the workout editor (lives on the List so sheets work for offscreen rows).
@MainActor
@Observable
final class EditorState {
    var editingItemID: UUID?
    var showPicker = false
    var swapItemID: UUID?
    var insertAfterItemID: UUID?
    var renamingSection: RenameRequest?
    var newSectionName = ""
    var editingSet: SetEditRequest?
    var tutorial: URL?
    /// Set by the template page while it edits one version of a plan template.
    var planVersion: PlanVersionEditing?
    /// The outline card's jump: the row id to scroll to (`WorkoutEditorSheets` scrolls and clears it).
    var scrollTarget: String?
}

/// What the template page tells the editor about the plan version it edits (`VersionKey`): the slots
/// that version supplies – the block menu offers only these – and "Apply to all weeks" for an
/// exercise (`WorkoutContent.applyingToAllVersions`, stored on the template, then shown again in the
/// version being edited). The template page sets it, e.g.:
///
///     editor.planVersion = PlanVersionEditing(slots: template.content.slotsOwned(by: version)) { old, new, fields in
///         template.content = template.content.applyingToAllVersions(from: old, to: new, fields: fields)
///         content = template.content.editingCopy(for: version)
///     }
struct PlanVersionEditing {
    /// `WorkoutContent.slotsOwned(by:)`; nil: every slot (the base version).
    var slots: [BlockSlot]?
    var applyToAllVersions: (_ old: WorkoutItem, _ new: WorkoutItem, _ fields: ItemFields) -> Void
}

/// Attaches the editor's sheets/alerts. Apply to the List containing `WorkoutEditorSections`.
struct WorkoutEditorSheets: ViewModifier {
    @Binding var content: WorkoutContent
    let mode: EditorMode
    let defaultKind: WorkoutKind
    @Bindable var state: EditorState
    /// The live tick, so Done in the set and exercise editors counts like a tick in live mode.
    var onToggleSet: ((UUID) -> Void)? = nil

    func body(content view: Content) -> some View {
        ScrollViewReader { proxy in
            sheets(view)
                .onChange(of: state.scrollTarget) { _, target in
                    guard let target else { return }
                    withAnimation(.snappy) { proxy.scrollTo(target, anchor: .top) }
                    state.scrollTarget = nil
                }
        }
    }

    private func sheets(_ view: Content) -> some View {
        view
            .sheet(isPresented: $state.showPicker) {
                ExercisePickerSheet(defaultKind: defaultKind, singleSelection: state.swapItemID != nil) { items, asGroup in
                    if let swapID = state.swapItemID, let replacement = items.first, mode.isSession,
                       content.item(id: swapID)?.sets.contains(where: \.isDone) == true {
                        // Mid-workout: the sets already done stay with the old exercise.
                        content.swapRemaining(itemID: swapID, with: replacement)
                    } else if let swapID = state.swapItemID, let replacement = items.first {
                        content.replaceExercise(
                            itemID: swapID, exerciseID: replacement.exerciseID, name: replacement.name,
                            kind: replacement.kind, mode: replacement.mode, muscles: replacement.muscles,
                            equipment: replacement.equipment, imageURL: replacement.imageURL
                        )
                    } else if let afterID = state.insertAfterItemID {
                        content.insert(items: items, afterItem: afterID)
                    } else {
                        content.append(items: items, asGroup: asGroup)
                    }
                    state.swapItemID = nil
                    state.insertAfterItemID = nil
                }
            }
            .sheet(item: Binding(get: { state.editingItemID.map { ItemID(id: $0) } }, set: { state.editingItemID = $0?.id })) { wrapper in
                NavigationStack {
                    ItemEditorSheet(content: $content, itemID: wrapper.id, mode: mode, onToggleDone: onToggleSet,
                                    workoutKind: defaultKind, planVersion: state.planVersion)
                }
            }
            .sheet(item: $state.editingSet) { request in
                NavigationStack {
                    SetEditorSheet(content: $content, itemID: request.itemID, setID: request.setID, mode: mode, onToggleDone: onToggleSet,
                                   workoutKind: defaultKind)
                }
                .presentationDetents([.medium, .large])
            }
            .sheet(item: Binding(get: { state.tutorial.map { URLItem(url: $0) } }, set: { state.tutorial = $0?.url })) { item in
                LinkPlayerView(url: item.url)
            }
            .alert(
                state.renamingSection?.old == nil ? "New Section" : "Rename Section",
                isPresented: Binding(get: { state.renamingSection != nil }, set: { if !$0 { state.renamingSection = nil } })
            ) {
                TextField("e.g. WARM-UP, MAIN, FINISHER", text: $state.newSectionName)
                    .capitalizeCharacters()
                Button("Save") {
                    if let request = state.renamingSection {
                        if let old = request.old {
                            content.renameSection(from: old, to: state.newSectionName)
                        } else if !state.newSectionName.isEmpty {
                            // New section: exercises added next go into it, in the part of the block before.
                            content.blocks.append(WorkoutBlock(section: state.newSectionName, style: .single, items: [],
                                                               part: content.blocks.last?.part))
                            state.showPicker = true
                        }
                    }
                    state.renamingSection = nil
                }
                Button("Cancel", role: .cancel) { state.renamingSection = nil }
            }
            .onChange(of: state.showPicker) { _, isShowing in
                // Drop an empty placeholder section if nothing was added.
                if !isShowing { content.blocks.removeAll { $0.items.isEmpty } }
            }
    }
}

extension View {
    func workoutEditorSheets(content: Binding<WorkoutContent>, mode: EditorMode, defaultKind: WorkoutKind, state: EditorState,
                             onToggleSet: ((UUID) -> Void)? = nil) -> some View {
        modifier(WorkoutEditorSheets(content: content, mode: mode, defaultKind: defaultKind, state: state, onToggleSet: onToggleSet))
    }
}
