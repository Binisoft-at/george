import SwiftUI
import BinisoftKit
import GeorgeCore

/// A card George proposes in the chat: a workout or program, a tutorial, a memory note, coach
/// rules or a set change. Nothing happens until Add; every Add has one Undo (the toast's).
struct CoachProposalCard: View {
    let proposal: GeorgeAI.Proposal
    var unit: WeightUnit = .kg
    var isReadOnly = false
    let add: () -> Void
    let edit: () -> Void
    let discard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .top, spacing: Space.s) {
                IconTile(symbol: symbol, tint: Tone.accent, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow(text: eyebrow)
                    Text(proposal.title)
                        .font(.cardTitle)
                        .foregroundStyle(Ink.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            // A workout's chips say what its summary would (the title is right above). A program keeps its
            // line: it is the one place that names the program Add updates.
            if !proposal.summary.isEmpty && !summaryIsInChips {
                Text(proposal.summary)
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            details
            ForEach(proposal.warnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Tone.cautionText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Radius.tile, padding: Space.m)
        .accessibilityElement(children: .contain)
    }

    // MARK: What's in it

    @ViewBuilder
    private var details: some View {
        switch proposal.payload {
        case .workout(let card):
            FlowLayout(spacing: Space.xs) {
                Chip(text: card.exerciseCount == 1 ? "1 exercise" : "\(card.exerciseCount) exercises", systemImage: "list.bullet")
                if let minutes = card.minutes { Chip(text: "\(minutes) min", systemImage: "clock") }
                if let days = card.scheduleText { Chip(text: days, systemImage: "calendar") }
                Chip(text: saveAsText(card), systemImage: card.saveAs == .todayOnly ? "calendar" : "folder")
            }
        case .program(let card):
            FlowLayout(spacing: Space.xs) {
                Chip(text: card.workoutCount == 1 ? "1 workout" : "\(card.workoutCount) workouts", systemImage: "list.bullet")
                if let weeks = card.weeks { Chip(text: weeks == 1 ? "1 week" : "\(weeks) weeks", systemImage: "calendar") }
                if card.replacesProgramKey != nil { Chip(text: "Updates a program", systemImage: "arrow.triangle.2.circlepath") }
            }
        case .tutorial(let tutorial):
            CoachTutorialDetails(tutorial: tutorial)
        case .memoryNote(let note):
            VStack(alignment: .leading, spacing: Space.xxs) {
                Label(note.note, systemImage: note.category.symbol)
                    .font(.body)
                    .foregroundStyle(Ink.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let expires = note.expiresAt {
                    Text("Until \(expires.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
            }
        case .coachRules(let card):
            Chip(text: card.ruleCount == 1 ? "1 exercise" : "\(card.ruleCount) exercises", systemImage: "sparkles")
        case .setChange(let change):
            Chip(text: change.chipText(unit: unit), systemImage: "arrow.up.right")
        }
    }

    // MARK: Buttons

    @ViewBuilder
    private var actions: some View {
        switch proposal.state {
        case .pending:
            if isReadOnly {
                Text("Waiting – continue in a new chat to add it.")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            } else if case .setChange = proposal.payload {
                Button("Discard", role: .destructive, action: discard)
                    .buttonStyle(.georgeSecondary)
            } else {
                // One row of capsules; where they don't fit, Add takes the full width with the other two
                // side by side below it (all three full width at the largest text sizes).
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.xs) {
                        addButton(.capsule)
                        editButton(.capsule)
                        discardButton(.capsule)
                    }
                    VStack(spacing: Space.xs) {
                        addButton(.rounded)
                        HStack(spacing: Space.xs) {
                            editButton(.rounded)
                            discardButton(.rounded)
                        }
                    }
                    VStack(spacing: Space.xs) {
                        addButton(.rounded)
                        editButton(.rounded)
                        discardButton(.rounded)
                    }
                }
            }
        case .added:
            Label("Added", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Tone.goodText)
        case .discarded:
            Label("Discarded", systemImage: "xmark.circle")
                .font(.subheadline)
                .foregroundStyle(Ink.secondary)
        case .undone:
            Label("Undone", systemImage: "arrow.uturn.backward.circle")
                .font(.subheadline)
                .foregroundStyle(Ink.secondary)
        }
    }

    private func addButton(_ shape: SecondaryButtonStyle.Shape) -> some View {
        Button(action: add) {
            Label(addTitle, systemImage: addSymbol)
        }
        .buttonStyle(.georgeSecondary(shape, prominent: true))
    }

    /// "Edit" on the card; VoiceOver and the pointer's help say where it goes.
    @ViewBuilder
    private func editButton(_ shape: SecondaryButtonStyle.Shape) -> some View {
        if canEdit {
            Button(action: edit) {
                Label("Edit", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.georgeSecondary(shape))
            .accessibilityLabel("Edit in Preview")
            .help("Edit in Preview")
        }
    }

    private func discardButton(_ shape: SecondaryButtonStyle.Shape) -> some View {
        Button("Discard", action: discard)
            .buttonStyle(.georgeSecondary(shape))
    }

    private var canEdit: Bool {
        switch proposal.payload {
        case .workout(let card): return card.saveAs != .todayOnly
        case .program: return true
        default: return false
        }
    }

    private var addTitle: String {
        switch proposal.payload {
        case .workout(let card):
            switch card.saveAs {
            case .todayOnly: return "Start Today"
            case .replaceTemplate: return "Replace"
            case .newTemplate: return "Add"
            }
        case .program: return "Add Program"
        case .tutorial: return "Save Tutorial"
        case .memoryNote: return "Remember"
        case .coachRules: return "Add Rules"
        case .setChange: return "Apply"
        }
    }

    private var addSymbol: String {
        switch proposal.payload {
        case .workout(let card): return card.saveAs == .todayOnly ? "play.fill" : "plus"
        case .tutorial: return "book.closed"
        case .memoryNote: return "brain.head.profile"
        default: return "plus"
        }
    }

    /// A new or today-only workout: its chips carry the exercises, the time, the weekdays and where it
    /// goes. A replacing one keeps its line, the one place that names the workout it replaces.
    private var summaryIsInChips: Bool {
        if case .workout(let card) = proposal.payload { return card.saveAs != .replaceTemplate }
        return false
    }

    private func saveAsText(_ card: GeorgeAI.WorkoutCard) -> String {
        switch card.saveAs {
        case .todayOnly: return "Today only"
        case .replaceTemplate: return "Replaces a workout"
        // The program's name in quotes, as Import writes it: Into “George AI” is a folder, not the AI.
        case .newTemplate: return "Into “\(card.program.isEmpty ? GeorgeAI.defaultProgramName : card.program)”"
        }
    }

    private var eyebrow: String {
        switch proposal.payload {
        case .workout: return "Workout"
        case .program: return "Program"
        case .tutorial: return "Tutorial"
        case .memoryNote: return "Remember"
        case .coachRules: return "Smart Trainer"
        case .setChange: return "Set change"
        }
    }

    private var symbol: String {
        switch proposal.payload {
        case .workout: return "dumbbell"
        case .program: return "calendar.badge.plus"
        case .tutorial: return "book.closed"
        case .memoryNote: return "brain.head.profile"
        case .coachRules: return "list.bullet.clipboard"
        case .setChange: return "slider.horizontal.3"
        }
    }
}

/// A tutorial's parts, in the order they help at the rack.
private struct CoachTutorialDetails: View {
    let tutorial: GeorgeAI.Tutorial

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            part("Set up", tutorial.setup)
            part("Steps", tutorial.steps, numbered: true)
            part("Cues", tutorial.cues)
            part("Common mistakes", tutorial.mistakes)
            if let breathing = tutorial.breathing {
                part("Breathing", [breathing])
            }
            part("Easier", tutorial.regressions)
            part("Harder", tutorial.progressions)
            part("Safety", tutorial.safety)
            if let url = tutorial.videoSearchURL() {
                Link(destination: url) {
                    Label("Find a Video", systemImage: "play.rectangle")
                        .font(.subheadline.weight(.medium))
                }
            }
        }
    }

    @ViewBuilder
    private func part(_ title: String, _ lines: [String], numbered: Bool = false) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Eyebrow(text: title)
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Text(numbered ? "\(index + 1)" : "•")
                            .font(.footnote.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(Ink.secondary)
                            .frame(minWidth: 14, alignment: .leading)
                        Text(line)
                            .font(.subheadline)
                            .foregroundStyle(Ink.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

// MARK: - Review

/// George's review in the chat (`publish_review`).
struct CoachReviewCard: View {
    let review: GeorgeAI.Review

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Eyebrow(text: "George's review", symbol: "sparkles", tint: Tone.accent)
            CoachReviewContent(review: review)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Radius.tile, padding: Space.m)
    }
}

/// A review's parts: the headline, wins, watch-outs and next time (also the finish screen's card).
struct CoachReviewContent: View {
    let review: GeorgeAI.Review

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(review.headline)
                .font(.cardTitle)
                .foregroundStyle(Ink.primary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            section("Wins", review.wins, symbol: "checkmark.circle.fill", tint: Tone.goodText)
            section("Watch out", review.watchOuts, symbol: "exclamationmark.circle", tint: Tone.cautionText)
            section("Next time", review.nextTime.map { "\($0.exercise): \($0.change)" }, symbol: "arrow.up.right.circle",
                    tint: Tone.infoText)
            if let note = review.recoveryNote, !note.isEmpty {
                row(note, symbol: "bed.double", tint: Ink.secondary, ink: Ink.secondary)
                    .accessibilityElement(children: .combine)
            }
        }
    }

    /// The symbols' column: one width for every row (the bed is wider than the circles), so all the
    /// texts start at the same edge.
    @ScaledMetric(relativeTo: .footnote) private var symbolWidth: CGFloat = 20

    @ViewBuilder
    private func section(_ title: String, _ lines: [String], symbol: String, tint: Color) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Eyebrow(text: title, tint: tint)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    row(line, symbol: symbol, tint: tint, ink: Ink.primary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// One line of the review: its symbol in the shared column, the text to the card's edge.
    private func row(_ text: String, symbol: String, tint: Color, ink: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Image(systemName: symbol)
                .font(.footnote)
                .foregroundStyle(tint)
                .frame(width: symbolWidth)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
