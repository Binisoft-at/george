import SwiftUI
import BinisoftKit
import SwiftData
import GeorgeCore

/// Settings as an index: "Your Training" first, then one row per area with its state at a glance,
/// each opening a page with the sections that used to sit in one long form. The pages are parts of
/// this view, so Done, the tour and Import still close the Settings sheet (`dismiss`, `inMainWindow`).
struct SettingsView: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(HealthKitManager.self) private var health
    @Environment(PhoneWatchConnector.self) private var watch
    @Environment(ExerciseLibrary.self) private var library
    @Environment(Router.self) private var router
    @Environment(SyncMonitor.self) private var sync
    @Environment(ToastCenter.self) private var toasts
    @Environment(FitnessScoreModel.self) private var fitness
    @Environment(GeorgeAIModel.self) private var georgeAI: GeorgeAIModel?
    @Environment(PartnerStore.self) private var partners
    @Environment(\.dismiss) private var dismiss
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    #endif
    @AppStorage(Prefs.showImages) private var showImages = true
    @AppStorage(Prefs.healthAsked) private var healthAsked = false
    @AppStorage(Prefs.barKg) private var barKg = 20.0
    @AppStorage(Prefs.plateSet) private var plateSetRaw = PlateSet.standard.rawValue
    @AppStorage(Prefs.offerCoolDown) private var offerCoolDown = true
    @AppStorage(Prefs.countOtherSports) private var countOtherSports = true
    @AppStorage(Prefs.voiceCoach) private var voiceCoach = true
    @AppStorage(Prefs.trainingReminders) private var reminders = false
    @AppStorage(Appearance.storageKey) private var appearanceRaw = Appearance.system.rawValue
    @AppStorage(Prefs.buddyPresence) private var presence: BuddyPresence = .standard
    @Environment(LiveWorkoutController.self) private var live
    @State private var exportPayload: ExportPayload?
    @State private var hintsReset = false

    var body: some View {
        let settings = store.settings
        GroundedForm {
            Section {
                NavigationLink {
                    yourTrainingPage
                } label: {
                    HStack(spacing: Space.s) {
                        IconTile(symbol: "figure.strengthtraining.traditional", tint: Ink.secondary, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your Training")
                                .font(.headline)
                            Text(trainingSummary(settings))
                                .font(.subheadline)
                                .foregroundStyle(Ink.secondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, Space.xxs)
                }
            }

            Section {
                NavigationLink { PartnersView() } label: {
                    SettingsIndexRow(title: "Profile & Partners", symbol: "person.2.fill", value: partnersValue)
                }
            }

            Section {
                NavigationLink { trainingPage } label: {
                    SettingsIndexRow(title: "Workouts", symbol: "dumbbell")
                }
                NavigationLink { coachPage } label: {
                    SettingsIndexRow(title: "Live Workout & Coach", symbol: "waveform", value: voiceCoach ? "Voice on" : "Voice off")
                }
                NavigationLink { SmartTrainerView() } label: {
                    SettingsIndexRow(title: "Smart Trainer", symbol: "list.bullet.clipboard", value: settings.extras.smartTrainerEnabled ? "On" : "Off")
                }
                // Sparkles is George AI everywhere (Today's toolbar, live mode's ✦, Ask George).
                NavigationLink { GeorgeAISettingsView() } label: {
                    SettingsIndexRow(title: "George AI", symbol: "sparkles", value: georgeAIValue)
                }
                NavigationLink { streakPage } label: {
                    SettingsIndexRow(title: "Streak", symbol: "flame.fill", tint: Tone.flame, value: streakValue)
                }
                NavigationLink { fitnessScorePage } label: {
                    SettingsIndexRow(title: "Fitness Score", symbol: "gauge.with.dots.needle.67percent",
                                     value: fitness.shownScore.map { "\($0)" } ?? "Not yet")
                }
            }

            Section {
                NavigationLink { healthPage } label: {
                    SettingsIndexRow(title: "Apple Health", symbol: "heart.fill", tint: .pink, value: healthShortStatus)
                }
                #if os(iOS)
                NavigationLink { watchPage } label: {
                    SettingsIndexRow(title: "Apple Watch", symbol: "applewatch", value: watchShortStatus)
                }
                #endif
                NavigationLink { backupsPage } label: {
                    SettingsIndexRow(title: "iCloud & Backups", symbol: "icloud", value: syncShortStatus)
                }
            }

            Section {
                // George's presence is on this page too: his name in the title, so it's found from here.
                // The value stays the light/dark choice ("System · Compact" would truncate on an iPhone).
                NavigationLink { appearancePage } label: {
                    SettingsIndexRow(title: "Appearance & George", symbol: "circle.lefthalf.filled", value: (Appearance(rawValue: appearanceRaw) ?? .system).title)
                }
                NavigationLink { helpPage } label: {
                    SettingsIndexRow(title: "Help & Tour", symbol: "questionmark.circle")
                }
                NavigationLink { aboutPage } label: {
                    SettingsIndexRow(title: "About & Diagnostics", symbol: "info.circle", value: AppVersion.main.display)
                }
                // TestFlight builds (or once the button was switched on): notes for Claude, with screenshots.
                if TestingNotesStore.shared.offersNotes {
                    NavigationLink { TestingNotesView(showsButtonSwitch: true) } label: {
                        SettingsIndexRow(title: "Testing Notes", symbol: "ladybug", value: testingNotesValue)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        #endif
    }

    // MARK: Pages

    /// Units, the week, the weekly goal and the profile behind the muscle targets.
    private var yourTrainingPage: some View {
        let settings = store.settings
        return page("Your Training") {
            Section {
                Picker("Units", selection: Binding(get: { settings.unit }, set: { value in store.updateSettings { $0.unit = value } })) {
                    Text("Kilograms").tag(WeightUnit.kg)
                    Text("Pounds").tag(WeightUnit.lb)
                }
                Picker("Week starts on", selection: Binding(get: { settings.weekStartsOn }, set: { value in store.updateSettings { $0.weekStartsOn = value } })) {
                    Text("Monday").tag(2)
                    Text("Sunday").tag(1)
                    Text("Saturday").tag(7)
                }
                // The streak's goal – the same setting as under Streak.
                Stepper(
                    "Weekly goal: \(settings.weeklyGoal) day\(settings.weeklyGoal == 1 ? "" : "s")",
                    value: Binding(get: { settings.weeklyGoal }, set: { value in
                        let calendar = store.calendar
                        store.updateSettings { $0.setWeeklyGoal(value, calendar: calendar) }
                    }),
                    in: 1...7
                )
            } footer: {
                Text("The weekly goal is the number of workout days that keep your streak going – the days between are for recovery, which is part of training. Streak has the rest of its rules.")
            }

            ProfileSettingsSection()
        }
    }

    private var trainingPage: some View {
        let settings = store.settings
        return page("Workouts") {
            Section {
                Toggle("Start at last time's weights", isOn: Binding(get: { settings.prefillFromLastTime }, set: { value in store.updateSettings { $0.prefillFromLastTime = value } }))
                Toggle("Offer to update templates after edits", isOn: Binding(get: { settings.askToUpdateTemplate }, set: { value in store.updateSettings { $0.askToUpdateTemplate = value } }))
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Naming pattern", text: Binding(get: { settings.namingPattern }, set: { value in store.updateSettings { $0.namingPattern = value } }))
                        .font(.system(.body, design: .monospaced))
                    Text("Preview: \(SessionNamer(pattern: settings.namingPattern, calendar: store.calendar).title(templateName: "UPPER", date: Date(), indexInWeek: 2))")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                    Text("Tokens: {W} week · {N} # in week · {T} template · {D} day.month · {DATE} · {WD} weekday")
                        .font(.caption2)
                        .foregroundStyle(Ink.secondary)
                }
                Picker("Barbell", selection: $barKg) {
                    ForEach(barChoices(for: settings.unit), id: \.self) { kg in
                        Text(Format.weight(kg, unit: settings.unit)).tag(kg)
                    }
                }
                Picker("Plates", selection: $plateSetRaw) {
                    ForEach(PlateSet.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Toggle("Offer a cool-down after workouts", isOn: $offerCoolDown)
                Toggle("Count other sports in muscle recovery", isOn: $countOtherSports)
            } footer: {
                Text("Barbell and plates: for warm-up sets and “per side” plate maths. Other sports: tennis, runs and classes from Apple Health count toward muscle recovery and load.")
            }
        }
    }

    /// Between sets, questions, cardio and the voice coach.
    private var coachPage: some View {
        page("Live Workout & Coach") {
            CoachSettingsSection()
        }
    }

    private var streakPage: some View {
        page("Streak") {
            StreakSettingsSection()
        }
    }

    /// What the score is made of, Your Body, the sources (Nina, Hera, Thalia's Planbasis) and Share with Hera.
    private var fitnessScorePage: some View {
        page("Fitness Score") {
            FitnessScoreSettingsSection()
        }
    }

    /// "On", "Set up" (a key but no consent or model yet) or "Off".
    private var georgeAIValue: String? {
        georgeAI.map { $0.isReady ? "On" : ($0.service.hasKey ? "Set up" : "Off") }
    }

    /// The partner name, "Gym crew" (the one circle), "2 circles" or nothing.
    private var partnersValue: String? {
        switch partners.circles.count {
        case 0: return partners.displayName
        case 1: return partners.circles[0].name
        default: return "\(partners.circles.count) circles"
        }
    }

    private var healthPage: some View {
        let settings = store.settings
        return page("Apple Health") {
            Section {
                if health.isAvailable {
                    LabeledContent {
                        Text(healthStatus)
                            .foregroundStyle(health.isAuthorizedToShare ? Tone.goodText : Ink.secondary)
                    } label: {
                        Label("Apple Health", systemImage: "heart.text.square.fill")
                    }
                    Button {
                        Task {
                            await health.requestAuthorization()
                            healthAsked = true
                        }
                    } label: {
                        Text(healthAsked ? "Review Apple Health Access" : "Connect Apple Health")
                    }
                    Toggle("Save workouts to Apple Health", isOn: Binding(get: { settings.saveToHealth }, set: { value in store.updateSettings { $0.saveToHealth = value } }))
                    LabeledContent("Other workouts found", value: "\(health.externalWorkouts.count) in 6 months")
                } else {
                    Text("Apple Health isn't available on this device. Your George workouts sync to your iPhone, which saves them to Health. Workouts from Apple Health (tennis, runs, other apps) stay on iPhone and Watch, so the streak, load and freshness here leave them out and can be lower.")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
                bodyWeightRow(settings: settings)
                if let error = health.lastError {
                    Text(error).font(.caption).foregroundStyle(Tone.badText)
                }
            } footer: {
                Text("George writes the workout type, duration, calories and your effort rating. Apps like Fitness and Bevel read these; heart rate comes from the Apple Watch app. Calories are estimated with your body weight – Apple Health's latest value when there is one.")
            }
        }
    }

    #if os(iOS)
    private var watchPage: some View {
        page("Apple Watch") {
            Section {
                LabeledContent {
                    Text(watchStatus)
                        .multilineTextAlignment(.trailing)
                } label: {
                    Label("Apple Watch", systemImage: "applewatch")
                }
            } footer: {
                if watch.isPaired && !watch.isWatchAppInstalled {
                    Text("Install George on the watch: open the Watch app on this iPhone → My Watch → Available Apps → George → Install.")
                }
            }
        }
    }
    #endif

    /// Sync, Thalia, and everything that moves data in or out.
    private var backupsPage: some View {
        page("iCloud & Backups") {
            SyncStatusSection(
                monitor: sync,
                footer: "George has no servers or accounts. Your workouts sync through your own private iCloud between iPhone, iPad and Mac."
            ) {
                DataLocationView(sections: GeorgeDataFacts.sections, monitor: sync)
            }

            Section {
                Button {
                    #if os(macOS)
                    inMainWindow { router.showImport = true }
                    #else
                    // One sheet at a time: the import sheet opens once Settings is gone.
                    dismiss()
                    router.afterDismiss { router.showImport = true }
                    #endif
                } label: {
                    Label("Import Program from CSV", systemImage: "square.and.arrow.down")
                }
                Button {
                    // Fetched when asked (the log holds performed workouts only), not kept as a query
                    // that runs again on every set a running workout saves.
                    exportPayload = ExportPayload(text: store.exportLogCSV(sessions: store.fetchPerformedSessions()), name: "George workout log")
                } label: {
                    Label("Export Workout Log (CSV)", systemImage: "square.and.arrow.up")
                }
                // Export Full Backup…, Restore from Backup…, Last backup (BackupViews.swift).
                BackupSettingsRows()
                Menu {
                    ForEach(GeorgeStore.SampleProgram.allCases) { sample in
                        Button {
                            addSample(sample)
                        } label: {
                            Label {
                                Text(sample.title)
                                Text(sample.detail)
                            } icon: {
                                Image(systemName: sample.symbol)
                            }
                        }
                    }
                } label: {
                    Label("Add Sample Program", systemImage: "wand.and.stars")
                }
            } header: {
                Text("Import & Export")
            } footer: {
                // Where the data is now (Storage under About): iCloud only when this launch syncs.
                Text("A full backup holds everything and can be restored – George also saves one each week and before every import. The workout log is a readable list for Numbers or Excel – it can't be imported back. " + (sync.state.mode.isSynced ? "Your data lives in iCloud." : "Your data is on this device only – export a full backup to keep a copy."))
            }

            ThaliaSettingsSection()
        }
        // On the page that asks for it: a sheet from a screen under the pushed one may not show.
        .sheet(item: $exportPayload) { payload in
            ExportSheet(payload: payload)
        }
    }

    /// Light or dark, the exercise images, and how present George is (Full, Compact, Quiet).
    private var appearancePage: some View {
        page("Appearance & George") {
            Section {
                AppearancePicker()
                Toggle("Show exercise images", isOn: $showImages)
            }

            Section {
                Picker("Presence", selection: $presence) {
                    ForEach(BuddyPresence.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                // The watch and the widgets follow at once (Quiet hides George there too).
                .onChange(of: presence) { live.syncWatch() }
                Text(presence.detail)
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("George")
            } footer: {
                Text("Quiet hides George's figure and his lines and keeps the facts, like “\(BuddyCopy.workoutSaved)” \(BuddyCopy.presenceFooter)")
            }
        }
    }

    private var helpPage: some View {
        page("Help & Tour") {
            Section {
                Button("Hands-on Tour", systemImage: "graduationcap") { inMainWindow { router.startTour() } }
                Button("Welcome & Setup", systemImage: "hand.wave") {
                    #if os(iOS)
                    dismiss()
                    router.afterDismiss { router.showWelcome = true }
                    #else
                    inMainWindow { router.showWelcome = true }
                    #endif
                }
                Button(hintsReset ? "Hints Come Back at the Next Launch" : "Show Hints Again", systemImage: "lightbulb") {
                    BinisoftTips.requestReset()
                    hintsReset = true
                }
                .disabled(hintsReset)
            } footer: {
                Text("The tour runs on a practice copy, so nothing you do there touches your workouts. Welcome & Setup explains streaks, muscles and sync, and sets your weekly goal.")
            }
        }
    }

    private var aboutPage: some View {
        page("About & Diagnostics") {
            Section {
                AboutHeader()
                    .listRowBackground(Color.clear)
            }

            Section("About") {
                LabeledContent("Version", value: AppVersion.main.display)
                LabeledContent("Storage", value: sync.state.mode.title)
                LabeledContent("Exercise library", value: "\(library.catalog.exercises.count) exercises")
                ForEach(library.catalog.sources, id: \.id) { source in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(source.name).font(.subheadline)
                        if let license = source.license {
                            Text(license).font(.caption).foregroundStyle(Ink.secondary)
                        }
                    }
                }
            }

            Section {
                NavigationLink {
                    LogView(appName: AppInfo.name, mode: sync.state.mode)
                } label: {
                    Label("App Log", systemImage: "doc.text.magnifyingglass")
                }
            } header: {
                Text("Diagnostics")
            } footer: {
                Text("If something doesn't work: App Log → Copy log, and paste it into the chat.")
            }
        }
    }

    private func page<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        GroundedForm { content() }
            .formStyle(.grouped)
            .navigationTitle(title)
            .inlineTitle()
    }

    // MARK: Pieces

    /// "3 to send", or nothing.
    private var testingNotesValue: String? {
        let count = TestingNotesStore.shared.unsent.count
        return count == 0 ? nil : "\(count) to send"
    }

    /// "3 days a week · Kilograms · Build muscle" – the goal only once one is picked.
    private func trainingSummary(_ settings: SyncedSettings) -> String {
        var parts = ["\(settings.weeklyGoal) day\(settings.weeklyGoal == 1 ? "" : "s") a week", settings.unit == .kg ? "Kilograms" : "Pounds"]
        if let goal = TrainingGoal(rawValue: settings.goalRaw) { parts.append(goal.title) }
        return parts.joined(separator: " · ")
    }

    private var streakValue: String? {
        #if os(iOS)
        return reminders ? "Reminders on" : nil
        #else
        return nil
        #endif
    }

    private var healthShortStatus: String {
        guard health.isAvailable else { return "Via iPhone" }
        return health.isAuthorizedToShare ? "Connected" : "Not connected"
    }

    /// Where the data lives, short enough for the index row (the full mode is on the backups page).
    private var syncShortStatus: String {
        switch sync.state.mode {
        case .iCloud: return "iCloud"
        case .local: return "This device"
        case .memory: return "Not saved"
        case .demo: return "Demo data"
        }
    }

    private var watchShortStatus: String {
        #if os(iOS)
        if !watch.isPaired { return "Not paired" }
        if !watch.isWatchAppInstalled { return "Not installed" }
        return watch.isReachable ? "Connected" : "Installed"
        #else
        return ""
        #endif
    }

    /// "Connected" only when Health really allows George to save workouts.
    private var healthStatus: String {
        if health.isAuthorizedToShare { return "Connected" }
        return healthAsked ? "Not allowed – Health app → Sharing → Apps → George" : "Not connected"
    }

    /// One body-weight row: Apple Health's value when there is one, otherwise your own.
    @ViewBuilder
    private func bodyWeightRow(settings: SyncedSettings) -> some View {
        if let mass = health.latestBodyMassKg {
            LabeledContent("Body weight", value: "\(Format.weight(mass, unit: settings.unit)) · from Apple Health")
        } else {
            LabeledContent("Body weight") {
                HStack(spacing: 4) {
                    NumberField(
                        placeholder: settings.unit.rawValue,
                        value: Binding(
                            get: { (settings.unit.fromKilograms(settings.bodyMassKg) * 10).rounded() / 10 },
                            set: { value in
                                guard let value, value > 0 else { return }
                                let kg = min(250, max(30, settings.unit.toKilograms(value)))
                                store.updateSettings {
                                    $0.bodyMassKg = kg
                                    // The fitness score: a weight typed here is the person's own, not George's 75 kg default.
                                    $0.extras.bodyMassTyped = true
                                }
                            }
                        ),
                        width: 70
                    )
                    .multilineTextAlignment(.trailing)
                    Text(settings.unit.rawValue)
                        .foregroundStyle(Ink.secondary)
                }
            }
        }
    }

    private var watchStatus: String {
        #if os(iOS)
        if !watch.isPaired { return "No watch paired" }
        if !watch.isWatchAppInstalled { return "George not installed" }
        return watch.isReachable ? "Connected" : "Installed · not reachable now"
        #else
        return ""
        #endif
    }

    private func barChoices(for unit: WeightUnit) -> [Double] {
        var choices: [Double] = unit == .kg ? [20, 15, 10, 7.5] : [unit.toKilograms(45), unit.toKilograms(35), unit.toKilograms(25), unit.toKilograms(15)]
        if !choices.contains(where: { abs($0 - barKg) < 0.01 }) { choices.insert(barKg, at: 0) }
        return choices
    }

    private func addSample(_ sample: GeorgeStore.SampleProgram) {
        guard let program = store.loadSampleProgram(sample) else { return }
        toasts.show("Added \u{201C}\(program.name)\u{201D}", symbol: "wand.and.stars")
        #if os(iOS)
        dismiss()
        router.afterDismiss { router.show(.program(program.id)) }
        #else
        inMainWindow { router.show(.program(program.id)) }
        #endif
    }

    /// Mac: Settings is a window of its own. The tour, Welcome, Import and a new sample program show
    /// in the main window – so Settings closes and the main window comes forward first (it opens
    /// again if it was closed), instead of everything appearing behind Settings or nowhere.
    /// iPhone/iPad: runs right away (Settings is a sheet there; the action closes it where needed).
    private func inMainWindow(_ action: @escaping @MainActor () -> Void) {
        #if os(macOS)
        let mainIsOpen = router.mainWindowCount > 0
        dismissWindow()
        if !mainIsOpen { openWindow(id: "main") }
        router.afterDismiss {
            // Once Settings is gone: the main window may be behind the workout window.
            if mainIsOpen { MainWindowFront.bringForward() }
            action()
        }
        #else
        action()
        #endif
    }
}

/// A row of the Settings index: a 30-pt icon, the area and its state at a glance.
private struct SettingsIndexRow: View {
    let title: String
    let symbol: String
    var tint: Color = Ink.secondary
    var value: String? = nil

    var body: some View {
        HStack(spacing: Space.s) {
            IconTile(symbol: symbol, tint: tint, size: 30)
            Text(title)
                .layoutPriority(1)
            Spacer(minLength: Space.xs)
            if let value, !value.isEmpty {
                Text(value)
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(1)
            }
        }
    }
}

/// The head of Settings → About: George, his role and the family he belongs to. Decorative figure
/// (hidden from VoiceOver); in Quiet it goes and the words stay. At accessibility text sizes the
/// figure shrinks first (48 pt), so the words get the room.
private struct AboutHeader: View {
    @AppStorage(Prefs.buddyPresence) private var presence: BuddyPresence = .standard
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: Space.xs) {
            if presence.showsFigure {
                BuddyAvatar(height: typeSize.isAccessibilitySize ? 48 : 64)
            }
            VStack(spacing: 2) {
                Text(AppInfo.name)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Ink.primary)
                Text(BuddyCopy.role)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Ink.secondary)
                Text("Part of Unison by Binisoft.")
                    .font(.footnote)
                    .foregroundStyle(Ink.secondary)
                    .padding(.top, Space.xxs)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.xs)
    }
}

/// The plates at hand, for "per side" plate maths (Settings → Workouts).
enum PlateSet: String, CaseIterable, Identifiable {
    case standard, noSmall, pounds
    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "25 … 1.25 kg"
        case .noSmall: return "25 … 2.5 kg"
        case .pounds: return "45 … 2.5 lb"
        }
    }

    /// Plates per side in kilograms, heaviest first.
    var platesKg: [Double] {
        switch self {
        case .standard: return [25, 20, 15, 10, 5, 2.5, 1.25]
        case .noSmall: return [25, 20, 15, 10, 5, 2.5]
        case .pounds: return [45, 35, 25, 10, 5, 2.5].map { WeightUnit.lb.toKilograms($0) }
        }
    }

    static var current: PlateSet {
        PlateSet(rawValue: UserDefaults.standard.string(forKey: Prefs.plateSet) ?? "") ?? .standard
    }
}

/// Create or edit a program (folder).
struct ProgramEditorSheet: View {
    let program: Program?
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var subtitle = ""
    @State private var kind: WorkoutKind = .gym
    @State private var colorHex = "#0A84FF"
    @State private var symbol = "folder.fill"
    @State private var notes = ""
    /// On for your first own program only: a new program doesn't take over Today by itself.
    @State private var makeActive = false
    @State private var didLoad = false

    var body: some View {
        GroundedForm {
            Section {
                HStack(spacing: 14) {
                    IconTile(symbol: symbol, tint: Color(hex: colorHex), size: 56)
                    VStack {
                        TextField("Name (e.g. Elastic Bands – Tennis)", text: $name)
                            .font(.headline)
                        TextField("Description", text: $subtitle)
                            .font(.subheadline)
                    }
                }
                if program == nil {
                    Toggle("Make this my active program", isOn: $makeActive)
                }
            } footer: {
                if program == nil {
                    Text("Today's Up next and Plan Week follow the active program.")
                }
            }
            Section("Default type") {
                Picker("Type", selection: $kind) {
                    ForEach(WorkoutKind.presets) { Label($0.displayName, systemImage: $0.symbol).tag($0) }
                }
            }
            Section("Color") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                    ForEach(colorChoices, id: \.self) { hex in
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 32, height: 32)
                            .overlay { if hex == colorHex { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white) } }
                            .onTapGesture { colorHex = hex }
                            // A choice VoiceOver can find and name (a bare circle isn't an element).
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(colorNames[hex] ?? hex)
                            .accessibilityAddTraits(hex == colorHex ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .padding(.vertical, 4)
            }
            Section("Icon") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                    ForEach(programSymbols, id: \.self) { name in
                        Image(systemName: name)
                            .font(.title3)
                            .frame(width: 44, height: 44)
                            .foregroundStyle(name == symbol ? Color.white : Ink.primary)
                            .background(Circle().fill(name == symbol ? Color(hex: colorHex) : Ground.raised))
                            .onTapGesture { symbol = name }
                            .accessibilityAddTraits(name == symbol ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .padding(.vertical, 4)
            }
            Section("Notes") {
                TextField("Goals, schedule, equipment…", text: $notes, axis: .vertical)
                    .lineLimit(2...6)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(program == nil ? "New Program" : "Edit Program")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(program == nil ? "Create" : "Save") { save() }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            if !didLoad {
                didLoad = true
                // Your first own program becomes active; the "Stretch & Yoga" routines folder doesn't count.
                makeActive = !store.fetchPrograms(includeArchived: false).contains { !store.isRoutineProgram($0) }
            }
            guard let program else { return }
            name = program.name
            subtitle = program.subtitle
            kind = program.kind
            colorHex = program.colorHex
            symbol = program.symbol
            notes = program.notes
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let program {
            program.name = trimmed
            program.subtitle = subtitle
            program.kind = kind
            program.colorHex = colorHex
            program.symbol = symbol
            program.notes = notes
            program.touch()
            store.save()
        } else {
            let created = store.createProgram(name: trimmed, kind: kind, colorHex: colorHex, symbol: symbol, activate: makeActive)
            created.subtitle = subtitle
            created.notes = notes
            store.save()
            router.show(.program(created.id))
        }
        dismiss()
    }
}

/// George's "Where your data lives" page: the standard Binisoft facts plus Apple Health, the Watch,
/// partners, George AI and the files for Thalia and Hera.
enum GeorgeDataFacts {
    static var sections: [DataSection] {
        var sections = DataSection.standard(appName: AppInfo.name, dataNoun: AppInfo.dataNoun)
        sections.insert(DataSection("Apple Health, Watch, partners and AI", [
            DataFact("heart.fill", "Apple Health", "Workouts, heart rate, HRV, sleep, cardio fitness, body measurements, age, sex and measured calories are read from Apple Health and stay on this device. George never puts them in iCloud, in partner circles or in the notes for Thalia. George AI gets them only while Settings → George AI → Share Apple Health values is on. Finished workouts go into Health, where Fitness and Bevel can see them."),
            DataFact("applewatch", "Apple Watch", "The Watch gets the running workout straight from your iPhone and records heart rate into Health."),
            DataFact("person.2.fill", "Training partners", "In a circle, the George details you share go to its members through iCloud sharing – everything is on until you switch it off in Settings → Profile & Partners. Apple Health values never go there."),
            DataFact("sparkles", "George AI", "Off until you add your own Anthropic key and agree. A question goes from this device straight to Anthropic, together with the workouts it needs. Nina, Thalia and Apple Health values go only with their switches on in Settings → George AI. Chats stay on this device; What George remembers syncs through your iCloud."),
            DataFact("arrow.left.arrow.right", "Thalia and Hera", "If you use Thalia, George leaves a small note in the shared folder on this device for each finished workout (when, which template, its name, your rating, hard sets and volume) and your daily George-only fitness score (strength and consistency). Nothing from Apple Health is in it. Settings → iCloud & Backups → Thalia turns it off. If Hera is set up on this iPhone, George also leaves it your full fitness score there, which includes values from Apple Health; Settings → Fitness Score → Share with Hera turns that off."),
            DataFact("photo", "Exercise pictures", "The exercise library is built into the app. Its pictures load from the open-source library online and are cached; tutorial links open YouTube or the site you added."),
        ]), at: 1)
        // The standard "Export" line promises a CSV of everything; George's CSV is a readable log.
        return sections.map { (section: DataSection) -> DataSection in
            guard section.facts.contains(where: { $0.title == "Export" }) else { return section }
            return DataSection(section.title, section.facts.map { (fact: DataFact) -> DataFact in
                guard fact.title == "Export" else { return fact }
                return DataFact("square.and.arrow.up", "Export", "Settings → iCloud & Backups → Export Workout Log saves your workout log as a CSV to read in Numbers or Excel. It can't be imported back – your workouts are kept on your devices and in iCloud. Export Full Backup saves everything in one file you can restore; George also keeps its last 8 backups on this device (weekly and before every import), outside iCloud.")
            })
        }
    }
}
