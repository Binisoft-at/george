import SwiftUI
import BinisoftKit
import SwiftData
import Charts
import GeorgeCore

struct ExerciseLibraryView: View {
    @Environment(ExerciseLibrary.self) private var library
    @Environment(Router.self) private var router
    @Query private var userExercises: [UserExercise]
    @State private var query = ""
    @State private var kind: WorkoutKind?
    @State private var muscle: String?
    @State private var favoritesOnly = false

    var body: some View {
        // Worked out once per update, not once per use (the search sorts the whole library).
        let favoriteKeys = self.favoriteKeys
        let results = self.results(favorites: favoriteKeys)
        NavList {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.xs) {
                        FilterChip(title: "All", isSelected: kind == nil && !favoritesOnly, symbol: "square.grid.2x2") {
                            kind = nil
                            favoritesOnly = false
                        }
                        FilterChip(title: "Favorites", isSelected: favoritesOnly, symbol: "star.fill", tint: .yellow) { favoritesOnly.toggle() }
                        ForEach(library.catalog.kinds) { k in
                            FilterChip(title: k.shortName, isSelected: kind == k, symbol: k.symbol, tint: k.color) { kind = kind == k ? nil : k }
                        }
                    }
                    .padding(.vertical, Space.xxs)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: Space.xxs, leading: 0, bottom: Space.xxs, trailing: 0))
            }
            Section("\(results.count) exercises") {
                ForEach(Array(results.prefix(500))) { exercise in
                    DetailLink(.exercise(exercise.id)) {
                        HStack(spacing: 12) {
                            ExerciseThumb(urls: library.imageURLs(for: exercise), symbol: exercise.displaySymbol, tint: exercise.kind.color, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(exercise.name).font(.body.weight(.medium)).lineLimit(1)
                                    if favoriteKeys.contains(exercise.id) {
                                        Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                                    }
                                }
                                Text([exercise.kind.shortName, exercise.primary.first?.capitalized, exercise.equipment?.capitalized].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption)
                                    .rowSecondaryStyle()
                                    .lineLimit(1)
                            }
                        }
                    }
                    .contextMenu { AddToMenu(exercise: exercise) }
                }
            }
        }
        .groupedList()
        .navigationTitle("Exercise Library")
        .searchable(text: $query, prompt: "Search by name, muscle, equipment")
        .toolbar {
            ToolbarItem(placement: .georgeTrailing) {
                Menu {
                    Button("Any Muscle") { muscle = nil }
                    ForEach(library.catalog.allMuscles, id: \.self) { m in
                        Button {
                            muscle = m
                        } label: {
                            Label(m.capitalized, systemImage: muscle == m ? "checkmark" : "figure.arms.open")
                        }
                    }
                } label: {
                    Image(systemName: muscle == nil ? "figure.arms.open" : "figure.arms.open.circle.fill")
                }
                .accessibilityLabel(muscle.map { "Muscle filter: \($0.capitalized)" } ?? "Filter by muscle")
                .help("Filter by muscle")
            }
        }
        .overlay {
            if !library.isLoaded {
                ProgressView("Loading library…")
            } else if results.isEmpty {
                emptyResults
            }
        }
    }

    private var favoriteKeys: Set<String> {
        Set(userExercises.filter(\.isFavorite).map(\.key))
    }

    /// Nothing matches: the system's search state for words alone, otherwise what to change (a
    /// filter, or a word and a filter). No George here – it's a search, not an empty start.
    @ViewBuilder
    private var emptyResults: some View {
        let filtered = kind != nil || muscle != nil || favoritesOnly
        if !filtered {
            ContentUnavailableView.search(text: query)
        } else if favoritesOnly && kind == nil && muscle == nil && query.isEmpty {
            MessageView(title: "No Favorites Yet", systemImage: "star",
                        message: "Star an exercise to find it here.")
        } else {
            let copy = BuddyCopy.emptyState(.noExercisesFound)
            MessageView(title: copy.title, systemImage: "line.3.horizontal.decrease.circle", message: copy.message)
        }
    }

    private func results(favorites: Set<String>) -> [LibraryExercise] {
        let all = library.search(query, kind: kind, muscle: muscle, equipment: nil, custom: userExercises)
        guard favoritesOnly else { return all }
        return all.filter { favorites.contains($0.id) }
    }
}

struct ExerciseDetailView: View {
    let exerciseID: String
    @Environment(ExerciseLibrary.self) private var library
    @Environment(GeorgeStore.self) private var store
    @Environment(\.modelContext) private var modelContext
    @Query private var userExercises: [UserExercise]
    @State private var newLink = ""
    @State private var playing: URL?
    /// This exercise's sessions, from the shared history index (refreshed when the history changes).
    @State private var history: [ExercisePoint] = []
    /// Sessions that ran it as cardio phases: shown as the cardio part's summary, not as sets.
    @State private var phaseHistory: [PhaseHistoryPoint] = []
    /// The history is still being read off the main thread (at launch).
    @State private var isLoadingHistory = false
    @ScaledMetric(relativeTo: .caption) private var stepBadge: CGFloat = 22
    /// George AI (optional): "Ask George for a Tutorial" opens a tutorial chat about this exercise.
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?
    @State private var showsCoach = false

    var body: some View {
        if let exercise = resolved {
            content(exercise)
        } else {
            MessageView(title: "Exercise not found", systemImage: "questionmark.circle")
        }
    }

    /// Two devices' copies (before they're merged): the one with notes or links, then the newest.
    private var userEntry: UserExercise? { UserExercise.preferred(userExercises, key: exerciseID) }

    private var resolved: LibraryExercise? {
        if let found = library.exercise(id: exerciseID) { return found }
        return userEntry?.asLibraryExercise
    }

    /// The tutorial kept for this exercise (George AI's, saved with Add), and "Ask George for a Tutorial".
    @ViewBuilder
    private func tutorialSection(_ exercise: LibraryExercise) -> some View {
        let saved = userEntry?.instructions.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !saved.isEmpty || ai != nil {
            Section {
                if !saved.isEmpty {
                    Text(saved)
                        .font(.callout)
                        .foregroundStyle(Ink.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                if let ai {
                    Button {
                        ai.askTutorial(name: exercise.name, exerciseID: exercise.id)
                        showsCoach = true
                    } label: {
                        Label(saved.isEmpty ? "Ask George for a Tutorial" : "Ask George for a New Tutorial", systemImage: "sparkles")
                    }
                }
                if !saved.isEmpty, let entry = userEntry {
                    Button("Remove Tutorial", role: .destructive) {
                        entry.instructions = ""
                        entry.updatedAt = Date()
                        store.save()
                    }
                }
            } header: {
                Text("Your Tutorial")
            } footer: {
                if saved.isEmpty {
                    Text("George writes the setup, steps, cues and usual mistakes. It's kept here once you add it.")
                }
            }
        }
    }

    /// Creates the personal record for a library exercise on first edit.
    private func ensureUserEntry(for exercise: LibraryExercise) -> UserExercise {
        if let userEntry { return userEntry }
        let entry = UserExercise(key: exercise.id, name: exercise.name, kind: exercise.kind, isCustom: false)
        modelContext.insert(entry)
        return entry
    }

    @ViewBuilder
    private func content(_ exercise: LibraryExercise) -> some View {
        GroundedList {
            // With history, "am I getting stronger?" comes first.
            if history.isEmpty {
                animationSection(exercise)
                headerSection(exercise)
            } else {
                headerSection(exercise)
                progressSection(exercise)
                animationSection(exercise)
            }
            if isLoadingHistory {
                Section {
                    Label {
                        Text("Loading history…").foregroundStyle(Ink.secondary)
                    } icon: {
                        ProgressView()
                    }
                }
            }
            if !phaseHistory.isEmpty {
                cardioSection
            }

            if !exercise.steps.isEmpty {
                Section("How To") {
                    ForEach(Array(exercise.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 10) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold))
                                .frame(width: stepBadge, height: stepBadge)
                                .background(Circle().fill(exercise.kind.color.opacity(0.2)))
                            Text(step).font(.callout)
                        }
                    }
                    if let caution = exercise.caution {
                        Label(caution, systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .foregroundStyle(Tone.cautionText)
                    }
                }
            }
            tutorialSection(exercise)
            Section {
                // Checked how-to pages with photos or video (Yoga Journal, ACE, NHS …).
                ForEach(exercise.references, id: \.url) { reference in
                    Button {
                        playing = URL(string: reference.url)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("How-to with photos · \(reference.site)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Ink.primary)
                                Text(reference.title)
                                    .font(.caption)
                                    .foregroundStyle(Ink.secondary)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right.square")
                                .foregroundStyle(Ink.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    playing = TutorialLinks.youtubeSearch(for: exercise.name, kind: exercise.kind)
                } label: {
                    Label("Find a Tutorial on YouTube", systemImage: "play.rectangle.fill")
                }
                ForEach(userEntry?.links ?? [], id: \.self) { link in
                    Button {
                        playing = URL(string: link)
                    } label: {
                        HStack {
                            if let url = URL(string: link), let thumb = TutorialLinks.youtubeThumbnail(for: url) {
                                AsyncImage(url: thumb) { $0.resizable().scaledToFill() } placeholder: { Ground.raised }
                                    .frame(width: 80, height: 45)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            Text(link).font(.caption).lineLimit(2).foregroundStyle(Ink.primary)
                            Spacer()
                            Image(systemName: "play.circle.fill").font(.title2)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { offsets in
                    let entry = ensureUserEntry(for: exercise)
                    var links = entry.links
                    links.remove(atOffsets: offsets)
                    entry.links = links
                    store.save()
                }
                HStack {
                    TextField("Add your tutorial link", text: $newLink)
                        .urlKeyboard()
                    Button("Add") {
                        let trimmed = newLink.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard trimmed.lowercased().hasPrefix("http") else { return }
                        let entry = ensureUserEntry(for: exercise)
                        entry.links = entry.links + [trimmed]
                        store.save()
                        newLink = ""
                    }
                    .disabled(!newLink.lowercased().hasPrefix("http"))
                }
            } header: {
                Text("Tutorials")
            } footer: {
                Text("Links saved here are used whenever this exercise appears in a workout.")
            }

            Section("Your Notes") {
                TextField("Setup, cues, band color…", text: Binding(
                    get: { userEntry?.notes ?? "" },
                    set: { value in
                        let entry = ensureUserEntry(for: exercise)
                        entry.notes = value
                        entry.updatedAt = Date()
                    }
                ), axis: .vertical)
                .lineLimit(2...8)
            }
        }
        .groupedList()
        .navigationTitle(exercise.name)
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .georgeTrailing) {
                AddToMenu(exercise: exercise)
            }
            ToolbarItem(placement: .georgeTrailing) {
                Button {
                    let entry = ensureUserEntry(for: exercise)
                    entry.isFavorite.toggle()
                    entry.updatedAt = Date()
                    store.save()
                } label: {
                    Image(systemName: userEntry?.isFavorite == true ? "star.fill" : "star")
                }
                .tint(.yellow)
                .accessibilityLabel(userEntry?.isFavorite == true ? "Remove from favorites" : "Add to favorites")
                .help(userEntry?.isFavorite == true ? "Remove from favorites" : "Add to favorites")
            }
        }
        .sheet(item: Binding(get: { playing.map { URLItem(url: $0) } }, set: { playing = $0?.url })) { item in
            LinkPlayerView(url: item.url)
        }
        .sheet(isPresented: $showsCoach) {
            CoachChatSheet(route: .tutorial)
        }
        // Saves what was edited here; moves the revision only when something changed (also an edit
        // autosaved meanwhile) – just leaving the page doesn't make the app recompute.
        .onDisappear { store.save() }
        .task(id: "\(exercise.id)#\(store.historyRevision)") {
            if !SessionHistory.shared.isReady(store) {
                // At launch the history is still read off the main thread: wait for it instead of a hang.
                isLoadingHistory = true
                await SessionHistory.shared.prewarm(store).value
                isLoadingHistory = false
            }
            let records = SessionHistory.shared.records(store)
            history = StatsEngine.history(of: exercise.id, in: records)
            phaseHistory = StatsEngine.phaseHistory(of: exercise.id, in: records)
        }
    }

    /// The cardio parts it ran in, newest first: what was planned and how long was done.
    private var cardioSection: some View {
        Section {
            ForEach(Array(phaseHistory.reversed().prefix(8))) { point in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(point.date.formatted(date: .abbreviated, time: .omitted))
                        Spacer(minLength: 12)
                        Text("done \(Format.clock(point.doneSeconds))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Ink.secondary)
                    }
                    Text(point.summary)
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                        .lineLimit(2)
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Cardio")
        } footer: {
            Text("Cardio phases have no sets or records – each row is the cardio part as planned.")
        }
    }

    private func animationSection(_ exercise: LibraryExercise) -> some View {
        Section {
            ExerciseAnimation(urls: library.imageURLs(for: exercise), symbol: exercise.displaySymbol, tint: exercise.kind.color)
                .frame(height: history.isEmpty ? 240 : 180)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }
    }

    private func headerSection(_ exercise: LibraryExercise) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(exercise.name).font(.title2.weight(.bold))
                if !exercise.aliases.isEmpty {
                    Text(exercise.aliases.joined(separator: " · ")).font(.subheadline).foregroundStyle(Ink.secondary)
                }
                FlowLayout(spacing: 6) {
                    KindBadge(kind: exercise.kind, compact: true)
                    // Primary muscles stand out in the primary colour: the accent stays for actions.
                    ForEach(exercise.primary, id: \.self) { Chip(text: $0.capitalized, systemImage: "target", tint: Tone.selected) }
                    ForEach(exercise.secondary, id: \.self) { Chip(text: $0.capitalized, tint: Ink.secondary) }
                    if let equipment = exercise.equipment { Chip(text: equipment.capitalized, systemImage: "wrench.and.screwdriver", tint: Ink.secondary) }
                    if let level = exercise.level { Chip(text: level.capitalized, systemImage: "chart.bar", tint: Ink.secondary) }
                    ForEach(exercise.tags, id: \.self) { Chip(text: "#" + $0, tint: Ink.secondary) }
                }
            }
            .padding(.vertical, Space.xxs)
        }
    }

    private func progressSection(_ exercise: LibraryExercise) -> some View {
        Section {
            ExerciseProgressChart(points: history, mode: exercise.mode, unit: store.unit)
                .padding(.vertical, Space.xs)
            ForEach(Array(history.reversed().prefix(8))) { point in
                ExerciseSessionRow(point: point, mode: exercise.mode, unit: store.unit)
            }
        } header: {
            Text("Progress")
        }
    }
}

/// An exercise's history as a chart: e1RM (default), top set or volume for lifts with weight, total
/// reps for sessions without weight, reps per band (a line each) for band exercises, the longest hold
/// for timed moves. Records are marked in gold (a diamond on a band's line).
struct ExerciseProgressChart: View {
    let points: [ExercisePoint]
    let mode: ExerciseMode
    let unit: WeightUnit
    var chartHeight: CGFloat = 190
    @State private var metric: ProgressMetric?
    @State private var selection: Date?

    var body: some View {
        let available = ExerciseProgress.metrics(for: points, mode: mode)
        let current = metric.flatMap { available.contains($0) ? $0 : nil } ?? available.first
        VStack(alignment: .leading, spacing: 10) {
            if available.count > 1 {
                Picker("Measure", selection: Binding(get: { current ?? .oneRepMax }, set: { metric = $0 })) {
                    ForEach(available) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if let current {
                let samples = ExerciseProgress.samples(points, metric: current)
                summary(samples, metric: current)
                chart(samples, metric: current)
                    .frame(height: chartHeight)
                Text(current.explanation)
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            } else {
                Text("Nothing to chart yet – log reps, weight or time.")
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
            }
        }
    }

    private func summary(_ samples: [ProgressSample], metric: ProgressMetric) -> some View {
        let records = samples.filter(\.isRecord).count
        // Bands: the strongest comparable session, never the most reps on a lighter band.
        let best = ExerciseProgress.best(of: samples, metric: metric)
        return HStack(alignment: .firstTextBaseline, spacing: 16) {
            if let last = samples.last {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Latest").font(.caption).foregroundStyle(Ink.secondary)
                    Text(text(last, metric: metric)).font(.headline).monospacedDigit()
                }
            }
            if let best, samples.count > 1 {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Best").font(.caption).foregroundStyle(Ink.secondary)
                    Text(text(best, metric: metric)).font(.headline).monospacedDigit()
                }
            }
            Spacer(minLength: 0)
            if records > 0 {
                Label {
                    Text("\(records) \(records == 1 ? "record" : "records")").foregroundStyle(Ink.secondary)
                } icon: {
                    Image(systemName: "trophy.fill").foregroundStyle(Tone.record)
                }
                .font(.caption.weight(.semibold))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func chart(_ samples: [ProgressSample], metric: ProgressMetric) -> some View {
        let selected = selection.flatMap { date in
            samples.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
        return Chart {
            ForEach(samples) { sample in
                if metric == .band {
                    // One line per band: reps on a heavier band start lower.
                    let band = sample.series ?? ""
                    LineMark(x: .value("Date", sample.date), y: .value(metric.title, sample.value), series: .value("Band", band))
                        .foregroundStyle(by: .value("Band", band))
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Date", sample.date), y: .value(metric.title, sample.value))
                        .foregroundStyle(by: .value("Band", band))
                        .symbol(sample.isRecord ? BasicChartSymbolShape.diamond : .circle)
                        .symbolSize(sample.isRecord ? 90 : 28)
                        .accessibilityLabel(sample.date.formatted(date: .abbreviated, time: .omitted))
                        .accessibilityValue(text(sample, metric: metric) + (sample.isRecord ? ", record" : ""))
                } else {
                    LineMark(x: .value("Date", sample.date), y: .value(metric.title, plotted(sample.value, metric: metric)))
                        .foregroundStyle(Tone.accent)
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Date", sample.date), y: .value(metric.title, plotted(sample.value, metric: metric)))
                        .foregroundStyle(sample.isRecord ? Tone.record : Tone.accent)
                        .symbol(sample.isRecord ? BasicChartSymbolShape.diamond : .circle)
                        .symbolSize(sample.isRecord ? 90 : 28)
                        .accessibilityLabel(sample.date.formatted(date: .abbreviated, time: .omitted))
                        .accessibilityValue(text(sample, metric: metric) + (sample.isRecord ? ", record" : ""))
                }
            }
            if let selected {
                RuleMark(x: .value("Selected", selected.date))
                    .foregroundStyle(Color.secondary.opacity(0.35))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(selected.date.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits)))
                                .font(.caption2)
                                .foregroundStyle(Ink.secondary)
                            Text(text(selected, metric: metric) + (selected.isRecord ? " · record" : ""))
                                .font(.caption.weight(.semibold))
                        }
                        .padding(Space.xs)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxisLabel { Text(axisLabel(metric)) }
        .chartXSelection(value: $selection)
    }

    private func plotted(_ value: Double, metric: ProgressMetric) -> Double {
        switch metric {
        case .oneRepMax, .topSet, .volume: return unit.fromKilograms(value)
        case .reps, .seconds, .band: return value
        }
    }

    private func axisLabel(_ metric: ProgressMetric) -> String {
        switch metric {
        case .oneRepMax, .topSet, .volume: return unit.rawValue
        case .reps, .band: return "reps"
        case .seconds: return "seconds"
        }
    }

    /// "96 kg", "80 kg × 3", "4.2k kg", "45 reps", "24 reps · Heavy band", "1:30".
    private func text(_ sample: ProgressSample, metric: ProgressMetric) -> String {
        switch metric {
        case .oneRepMax: return Format.estimate(sample.value, unit: unit)
        case .topSet: return Format.weight(sample.value, unit: unit) + (sample.reps.map { " × \($0)" } ?? "")
        case .volume: return Format.volume(sample.value, unit: unit)
        case .reps: return "\(Int(sample.value)) reps"
        case .seconds: return Format.clock(Int(sample.value))
        case .band: return "\(Int(sample.value)) reps" + (sample.series.map { " · \($0)" } ?? "")
        }
    }
}

/// One past session of an exercise: date and its sets.
struct ExerciseSessionRow: View {
    let point: ExercisePoint
    let mode: ExerciseMode
    let unit: WeightUnit

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(point.date.formatted(date: .abbreviated, time: .omitted))
            Spacer(minLength: 12)
            Text(point.sets.map { $0.label(mode: mode, unit: unit) }.joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(Ink.secondary)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }
}

/// "Last time" in depth, as a medium sheet: the progress chart and the last 4 sessions of one
/// exercise. The running workout isn't part of the history, so it shows what came before.
struct ExerciseHistorySheet: View {
    let exerciseKey: String
    let name: String
    @Environment(GeorgeStore.self) private var store
    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var history: [ExercisePoint]?

    var body: some View {
        NavigationStack {
            GroundedList {
                if let history {
                    if history.isEmpty {
                        Text("No earlier sessions of this exercise yet.")
                            .foregroundStyle(Ink.secondary)
                    } else {
                        let exerciseMode = mode(of: history)
                        Section {
                            ExerciseProgressChart(points: history, mode: exerciseMode, unit: store.unit, chartHeight: 160)
                                .padding(.vertical, Space.xxs)
                        }
                        Section("Last sessions") {
                            ForEach(Array(history.reversed().prefix(4))) { point in
                                ExerciseSessionRow(point: point, mode: exerciseMode, unit: store.unit)
                            }
                        }
                    }
                }
            }
            .groupedList()
            .navigationTitle(name)
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .overlay {
                if history == nil { ProgressView("Loading history…") }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .macSheet(width: 520, height: 600)
        .task(id: "\(exerciseKey)#\(store.historyRevision)") {
            // At launch the history is still read off the main thread: wait for it instead of a hang.
            if !SessionHistory.shared.isReady(store) { await SessionHistory.shared.prewarm(store).value }
            history = StatsEngine.history(of: exerciseKey, in: SessionHistory.shared.records(store))
        }
    }

    private func mode(of points: [ExercisePoint]) -> ExerciseMode {
        if let exercise = library.exercise(id: exerciseKey) { return exercise.mode }
        let timed = points.contains { ($0.bestSeconds ?? 0) > 0 } && !points.contains { ($0.bestReps ?? 0) > 0 }
        return timed ? .time : .reps
    }
}
