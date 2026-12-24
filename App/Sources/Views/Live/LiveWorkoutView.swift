import SwiftUI
import SwiftData
import BinisoftKit
import TipKit
import GeorgeCore

/// Full-screen "currently working out" mode. No big Done button: every set shows clearly whether it's
/// done, current or still open, and you tick whichever you did. Numbers are typed on a big keypad (tap)
/// or scrubbed (drag sideways). Momentum, the body figure and the set timer keep you moving.
struct LiveWorkoutView: View {
    @Environment(LiveWorkoutController.self) private var live
    @Environment(GeorgeStore.self) private var store
    @Environment(ToastCenter.self) private var toasts
    /// George AI (optional: live mode works the same without it).
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?
    /// "Ask George": the small sheet with a field and three quick questions.
    @State private var showAsk = false
    @AppStorage(Prefs.motivation) private var motivationRaw = MotivationStyle.full.rawValue
    @State private var showEditor = false
    @State private var showAdd = false
    @State private var confirmDiscard = false
    @State private var editingSet: SetEditRequest?
    @State private var valuePad: ValuePadRequest?
    @State private var tutorial: URL?
    #if os(iOS)
    /// Compact on an iPhone on its side: a cardio phase then fills the screen (`CardioLandscapeView`).
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    #endif
    @State private var dragOffset: CGFloat = 0
    /// The top bar's sides, measured: the glass circle on the left (its height is the ✦ ⋯ capsule's)
    /// and the buttons on the right – the title is centred on the screen between them.
    @State private var topBarLeading = CGSize(width: 64, height: 54)
    @State private var topBarTrailingWidth: CGFloat = 64
    @State private var dropRequest: DropWeightRequest?
    @State private var swapItem: URLItemID?
    @State private var showCoachSettings = false
    /// The bottom panel's height (notice and coach bar): toasts show above it.
    @State private var bottomHeight: CGFloat = 132
    /// The exercise strip steps aside while a page scrolls down (`pageScrolled`).
    @State private var stripHidden = false
    @State private var scrollTracker = ScrollTracker()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #else
    /// Mac: live mode is a window of its own (LiveWindow.swift).
    @Environment(\.dismissWindow) private var dismissWindow
    #endif
    @State private var showReorder = false
    @State private var history: ExerciseHistoryRequest?
    /// Live mode's tips take turns, one at a time (`EnvironmentValues.liveTips`).
    @State private var liveTips = LiveWorkoutView.makeLiveTips()

    private var motivation: MotivationStyle { MotivationStyle(rawValue: motivationRaw) ?? .full }

    /// How a set works, Start, Swap, then Lower the weight – in that order. Without the Start button
    /// its tip never shows, so it isn't in the queue to hold the others back.
    private static func makeLiveTips() -> TipGroup {
        if CoachPrefs.startButton {
            return TipGroup(.ordered) {
                GeorgeTips.LiveSetTip()
                GeorgeTips.CoachStartTip()
                GeorgeTips.SwapTip()
                GeorgeTips.LowerWeightTip()
            }
        }
        return TipGroup(.ordered) {
            GeorgeTips.LiveSetTip()
            GeorgeTips.SwapTip()
            GeorgeTips.LowerWeightTip()
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            background
            if let session = live.session {
                VStack(spacing: 0) {
                    topBar(session)
                    pager
                    bottomPanel
                }
            } else {
                MessageView(title: "No workout running", systemImage: "figure.walk")
            }
            #if os(iOS)
            // A cardio phase with the iPhone on its side: only the heart rate and the time left.
            if verticalSizeClass == .compact, live.session != nil, live.currentItem?.phase != nil {
                CardioLandscapeView()
                    .transition(.opacity)
            }
            #endif
        }
        .offset(y: max(0, dragOffset))
        .environment(\.liveActions, LiveActions(
            editValue: { setID, itemID, field in valuePad = ValuePadRequest(setID: setID, itemID: itemID, field: field) },
            editSet: { setID, itemID in editingSet = SetEditRequest(setID: setID, itemID: itemID) },
            tutorial: { tutorial = $0 },
            dropWeight: { setID, itemID in dropRequest = DropWeightRequest(setID: setID, itemID: itemID) },
            swap: { itemID in swapItem = URLItemID(id: itemID) },
            history: { key, name in history = ExerciseHistoryRequest(exerciseKey: key, name: name) }
        ))
        .environment(\.liveTips, liveTips)
        // Requests from outside (menu bar Finish/Discard, "Finish It First", the empty workout's Add).
        .onChange(of: live.requestAddExercise) { _, requested in
            if requested { consumeRequests() }
        }
        .onChange(of: live.finishRequest) { _, requested in
            if requested { consumeRequests() }
        }
        .onChange(of: live.discardRequest) { _, requested in
            if requested { consumeRequests() }
        }
        .task {
            // Opened by such a request: the flag was set in the same tick as live mode itself, so the
            // changes above never fire. Wait until the cover (or the Mac's workout window) is up, then
            // open it.
            guard live.finishRequest || live.discardRequest || live.requestAddExercise else { return }
            try? await Task.sleep(nanoseconds: 450_000_000)
            consumeRequests()
        }
        // Delete Set / Remove Exercise with Undo, visible above the coach bar and its notice.
        .toasts(toasts, bottomPadding: bottomHeight + 8)
        // The screen stays on only while live mode is on screen in the foreground.
        .onChange(of: scenePhase, initial: true) { _, phase in live.scenePhaseChanged(phase) }
        .sheet(isPresented: $showCoachSettings) {
            CoachSettingsSheet()
        }
        .sheet(isPresented: $showReorder) {
            ReorderBlocksSheet(content: Binding(get: { live.content }, set: { live.replaceContent($0) }))
        }
        .sheet(item: $history) { request in
            ExerciseHistorySheet(exerciseKey: request.exerciseKey, name: request.name)
                .presentationDetents([.medium, .large])
        }
        .onChange(of: live.demoSheetRequest) { _, request in
            guard let request, let item = live.currentItem, let set = live.currentSet else { return }
            live.demoSheetRequest = nil
            if request == "drop" { dropRequest = DropWeightRequest(setID: set.id, itemID: item.id) }
            if request == "swap" { swapItem = URLItemID(id: item.id) }
            // `live-ask`: George's answer line above the coach bar (the demo answer, no network);
            // `live-ask-sheet`: the Ask George sheet itself.
            if request == "ask" { ai?.live.ask(LiveCoachAI.quickQuestions[0]) }
            if request == "ask-sheet" { showAsk = true }
        }
        .sheet(isPresented: $showAsk) {
            LiveAskSheet()
                .presentationDetents([.height(380), .large])
                .presentationBackground(Ground.page)
        }
        .sheet(item: $dropRequest) { request in
            DropWeightSheet(request: request)
                .presentationDetents([.height(560), .large])
                // Opaque: the page's tiles and the coach bar don't show through behind the choices.
                .presentationBackground(Ground.page)
        }
        .sheet(item: $swapItem) { wrapper in
            LiveSwapSheet(itemID: wrapper.id)
                .presentationDetents([.medium, .large])
                // Opaque: the page's tiles and the coach bar don't show through.
                .presentationBackground(Ground.page)
        }
        // Pace & Controls: a sheet on iPhone/iPad, a column next to live mode on the Mac.
        .modifier(LivePanelPresentation(onFinish: {
            live.showPanel = false
            Task { @MainActor in
                // The panel's sheet goes first: one sheet at a time.
                try? await Task.sleep(nanoseconds: 450_000_000)
                live.showFinishSheet = true
            }
        }))
        #if os(macOS)
        // iPhone and iPad: the cover around live mode opens it (`LiveCoverRoot`).
        .sheet(isPresented: Binding(get: { live.showFinishSheet }, set: { live.showFinishSheet = $0 })) {
            FinishWorkoutSheet()
        }
        #endif
        .sheet(isPresented: $showEditor) {
            LiveEditSheet()
        }
        .sheet(isPresented: $showAdd) {
            ExercisePickerSheet(defaultKind: live.session?.kind ?? .gym) { items, asGroup in
                live.edit { content in
                    if let focused = live.focusedItemID, !asGroup {
                        content.insert(items: items, afterItem: focused)
                    } else {
                        content.append(items: items, asGroup: asGroup)
                    }
                }
                if let first = items.first { live.view(itemID: first.id) }
            }
        }
        .sheet(item: $valuePad) { request in
            ValuePadSheet(request: request)
                .presentationDetents([.height(560), .large])
        }
        .sheet(item: $editingSet) { request in
            NavigationStack {
                SetEditorSheet(
                    content: Binding(get: { live.content }, set: { live.replaceContent($0) }),
                    itemID: request.itemID, setID: request.setID, mode: .session(isLive: true),
                    // Done goes through the live tick (time, rest, pace, undo, records).
                    onToggleDone: { (setID: UUID) in live.toggleSet(setID) },
                    workoutKind: live.session?.kind
                )
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: Binding(get: { tutorial.map { URLItem(url: $0) } }, set: { tutorial = $0?.url })) { item in
            LinkPlayerView(url: item.url)
        }
        .confirmationDialog(
            live.discardKeepsSavedPart ? "Discard what you did since continuing?" : "Discard this workout?",
            isPresented: $confirmDiscard, titleVisibility: .visible
        ) {
            Button("Discard Workout", role: .destructive) {
                // Only a workout this Start made is deleted – with Undo.
                if let undo = live.discard() {
                    toasts.show("Workout discarded", symbol: "trash.fill", undo: undo)
                }
            }
        } message: {
            Text(live.discardKeepsSavedPart ? "The earlier sets stay saved." : "Nothing is saved and it won't count toward your streak.")
        }
        .onAppear {
            if !LaunchOptions.current.isDemo { live.requestNotificationPermission() }
            // George AI hears about the sets from here on (iPhone, iPad, the Mac's workout window).
            ai?.live.attach(to: live)
        }
        #if os(macOS)
        // The workout ended (finished, discarded, ended elsewhere): its sheets close first, so the
        // window can close after them (a window with a sheet on it can't close).
        .onChange(of: live.isActive) { _, active in
            if !active { closePresentations() }
        }
        #endif
        .background {
            // Keyboard: ←/→ look at the previous/next exercise, ⌥←/⌥→ move the plan's thread.
            Group {
                Button("") { move(by: -1) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("") { move(by: 1) }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("") { live.moveThread(by: -1) }.keyboardShortcut(.leftArrow, modifiers: .option)
                Button("") { live.moveThread(by: 1) }.keyboardShortcut(.rightArrow, modifiers: .option)
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    #if os(macOS)
    private func closePresentations() {
        live.showFinishSheet = false
        showEditor = false
        showAdd = false
        confirmDiscard = false
        editingSet = nil
        valuePad = nil
        tutorial = nil
        dropRequest = nil
        swapItem = nil
        showCoachSettings = false
        showReorder = false
        history = nil
        showAsk = false
        live.showPanel = false
    }
    #endif

    /// Opens what was asked for from outside live mode and clears the request, so the next one
    /// (another Finish… from the menu bar) works again.
    private func consumeRequests() {
        if live.finishRequest {
            live.finishRequest = false
            live.showFinishSheet = true
        } else if live.discardRequest {
            live.discardRequest = false
            confirmDiscard = true
        } else if live.requestAddExercise {
            live.requestAddExercise = false
            showAdd = true
        }
    }

    /// The workout's own colour carries over from Today's hero: its light from the top, the brand
    /// accent below it, a breath of violet at the trailing edge.
    private var background: some View {
        LiveBackdrop(tint: live.session.map { Color(hex: $0.displayColorHex) } ?? .accentColor)
    }

    // MARK: Top bar

    private func topBar(_ session: WorkoutSession) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                hideButton
                    .onGeometryChange(for: CGSize.self) { proxy in
                        CGSize(width: proxy.size.width.rounded(), height: proxy.size.height.rounded())
                    } action: { topBarLeading = $0 }

                // The title and clock centred on the screen when they fit: as much room before them
                // as the buttons on the right take beyond the one on the left. Short of room, the plan
                // week goes first (1.6 dropped it too, never the centring); then a longer title takes
                // all the room between the buttons, a little off centre, before it gets smaller.
                ViewThatFits(in: .horizontal) {
                    centredTitle(session, showsOrigin: true)
                    centredTitle(session, showsOrigin: false)
                    topBarTitle(session, showsOrigin: true)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                #if os(iOS)
                // Pull the title down to minimise (a full-screen cover; on the Mac a drag here moved
                // the content inside the window). Opened with a zoom, the system's own swipe down
                // zooms it back into where it came from instead.
                .gesture(
                    DragGesture()
                        .onChanged { dragOffset = $0.translation.height }
                        .onEnded { value in
                            if value.translation.height > 120 { live.isPresented = false }
                            withAnimation(.snappy) { dragOffset = 0 }
                        },
                    isEnabled: live.zoomSource == nil
                )
                #endif

                trailingButtons
                    .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded() } action: { topBarTrailingWidth = $0 }
            }
            .padding(.horizontal)
            if !live.content.isEmpty {
                MomentumHeader(motivation: motivation)
                    .padding(.horizontal)
            }
            #if os(iOS)
            // iPad: the plan column on the left lists the exercises already – not a second time here.
            // Full width: its chips start at the page margin and scroll out to the screen's edge.
            if sizeClass != .regular && !stripHidden {
                ExerciseStrip()
                    .transition(reduceMotion ? AnyTransition.opacity : .move(edge: .top).combined(with: .opacity))
            }
            #endif
        }
        .padding(.top, 6)
    }

    /// The title and clock centred on the screen: padding on the narrower side as wide as the
    /// difference between the two sides. (Padding, not a clear shape beside it: a shape takes all
    /// the height it's offered and pushed the page down.)
    private func centredTitle(_ session: WorkoutSession, showsOrigin: Bool) -> some View {
        topBarTitle(session, showsOrigin: showsOrigin)
            .padding(.leading, max(0, topBarTrailingWidth - topBarLeading.width))
            .padding(.trailing, max(0, topBarLeading.width - topBarTrailingWidth))
    }

    /// The workout's name over its clock.
    private func topBarTitle(_ session: WorkoutSession, showsOrigin: Bool) -> some View {
        VStack(spacing: 1) {
            Text(session.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Ink.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
            // The plan week this workout runs ("Week 9 of 12 · Adjusted") when it fits beside
            // the clock.
            if showsOrigin {
                ViewThatFits(in: .horizontal) {
                    clockRow(origin: live.originLine)
                    clockRow(origin: nil)
                }
            } else {
                clockRow(origin: nil)
            }
        }
    }

    /// The workout clock (it counts by itself, stopped while paused), the plan week, and the watch's
    /// heart rate unless the page shows it big.
    private func clockRow(origin: String?) -> some View {
        let start = live.clockStart()
        let hidesHeartRate = pageRunsPhase
        return HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(timerInterval: start...start.addingTimeInterval(2 * 24 * 3600),
                 pauseTime: live.isPaused ? start.addingTimeInterval(live.elapsed()) : nil,
                 countsDown: false, showsHours: true)
                .font(.system(.headline, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(live.isPaused ? Ink.secondary : Ink.primary)
                .fixedSize()
            if let origin {
                Text(origin)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            if !hidesHeartRate && live.watchIsRecording {
                // Only the reading redraws with the clock (it goes when the watch stops sending).
                TimelineView(live.tickSchedule) { context in
                    let reading = live.liveHeartRate(at: context.date)
                    ZStack {
                        if let reading {
                            TopBarHeartRate(reading: reading)
                                .transition(.scale(scale: 0.85).combined(with: .opacity))
                        }
                    }
                    .animation(.snappy, value: reading == nil)
                }
                .fixedSize()
            }
        }
    }

    /// Minimise live mode (iPhone/iPad) or close its window (Mac) – the workout keeps running; the
    /// bar at the bottom brings it back.
    private var hideButton: some View {
        Button {
            #if os(macOS)
            dismissWindow(id: LiveWindow.id)
            #else
            live.isPresented = false
            #endif
        } label: {
            Image(systemName: hideSymbol)
                .font(.headline)
                .frame(width: 40, height: 40)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        #if os(iOS)
        .keyboardShortcut(.escape, modifiers: [])
        .accessibilityLabel("Minimise")
        #else
        .accessibilityLabel("Hide live mode")
        .help("Hide live mode – the workout keeps running")
        #endif
    }

    private var hideSymbol: String {
        #if os(macOS)
        return "arrow.down.right.and.arrow.up.left"
        #else
        return "chevron.down"
        #endif
    }

    /// ⋯ alone is the glass circle it always was. With George AI set up, ✦ and ⋯ share one glass
    /// capsule, like Today's ✦ and + in the toolbar: two circles took the title's room and pushed it
    /// off centre.
    @ViewBuilder
    private var trailingButtons: some View {
        if ai?.live.isAvailable == true {
            HStack(spacing: 0) {
                askButton
                Menu {
                    menuItems
                } label: {
                    capsuleIcon("ellipsis")
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .help("Workout options")
            }
            .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            menu
        }
    }

    /// An icon in the ✦ ⋯ capsule: as tall as the glass circle on the left.
    private func capsuleIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.headline)
            .foregroundStyle(.primary)
            .frame(width: 44, height: max(40, topBarLeading.height))
            .contentShape(Rectangle())
    }

    private var menu: some View {
        Menu {
            menuItems
        } label: {
            Image(systemName: "ellipsis")
                .font(.headline)
                .frame(width: 40, height: 40)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .help("Workout options")
    }

    /// The workout's options. Add Exercise is the first item (and the empty workout's button).
    @ViewBuilder
    private var menuItems: some View {
        Button { showAdd = true } label: { Label("Add Exercise", systemImage: "plus") }
        Button { showEditor = true } label: { Label("Edit Workout", systemImage: "list.bullet.rectangle") }
        Button { showReorder = true } label: { Label("Reorder Exercises", systemImage: "arrow.up.arrow.down") }
        if let item = live.currentItem, canAddWarmups(item) {
            Button { live.addWarmups(to: item.id) } label: { Label("Add Warm-up Sets", systemImage: "thermometer.medium") }
        }
        Menu {
            ForEach([30, 60, 90, 120, 180], id: \.self) { seconds in
                Button(Format.shortDuration(seconds)) { live.startRest(seconds) }
            }
        } label: {
            Label("Start Rest Timer", systemImage: "timer")
        }
        Picker(selection: Binding(get: { live.intensity }, set: { live.setIntensity($0) })) {
            ForEach(CoachIntensity.allCases) { Text($0.title).tag($0) }
        } label: {
            Label("Today's Energy", systemImage: "gauge.with.dots.needle.33percent")
        }
        Button { live.togglePause() } label: {
            Label(live.isPaused ? "Resume" : "Pause", systemImage: live.isPaused ? "play" : "pause")
        }
        Button { live.toggleVoiceMute() } label: {
            Label(live.isVoiceMuted ? "Unmute Voice" : "Mute Voice", systemImage: live.isVoiceMuted ? "speaker.wave.2" : "speaker.slash")
        }
        Button { live.showPanel = true } label: { Label("Pace & Controls", systemImage: "rectangle.expand.vertical") }
        if ai != nil {
            Button { showAsk = true } label: { Label("Ask George…", systemImage: "sparkles") }
        }
        Button { showCoachSettings = true } label: { Label("Coach Settings…", systemImage: "slider.horizontal.3") }
        Divider()
        Button { live.showFinishSheet = true } label: { Label("Finish Workout…", systemImage: "flag.checkered") }
        Button(role: .destructive) { confirmDiscard = true } label: { Label("Discard…", systemImage: "trash") }
    }

    /// George AI is set up: one tap to ask about the set that's due (the capsule's first half).
    private var askButton: some View {
        Button {
            showAsk = true
        } label: {
            capsuleIcon(ai?.live.isAsking == true ? "ellipsis.bubble" : "sparkles")
                .symbolEffect(.pulse, isActive: ai?.live.isAsking == true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ask George")
        .help("Ask George")
    }

    // MARK: Pager – one page per exercise, supersets as one page, a run of cardio phases as one page

    @ViewBuilder
    private var pager: some View {
        let blocks = live.content.blocks
        if blocks.isEmpty {
            EmptyLiveWorkout(onAdd: { showAdd = true })
        } else {
            pages(blocks)
        }
    }

    /// One page of the pager: a live segment, named by its first block.
    private struct Page: Identifiable {
        let id: UUID
        let segment: LiveSegment
    }

    private var livePages: [Page] {
        let blocks = live.content.blocks
        return live.content.liveSegments().compactMap { segment in
            guard let first = segment.blockIndices.first, blocks.indices.contains(first) else { return nil }
            return Page(id: blocks[first].id, segment: segment)
        }
    }

    @ViewBuilder
    private func pages(_ blocks: [WorkoutBlock]) -> some View {
        #if os(iOS)
        if sizeClass == .regular {
            // iPad: the whole plan on the left, the exercise on the right – not a stretched phone.
            splitPager(blocks)
        } else {
            let focusedID = focusedPage?.id
            TabView(selection: pageSelection) {
                ForEach(livePages) { page in
                    ScrollViewReader { proxy in
                        ScrollView {
                            LiveSegmentPage(segment: page.segment, letter: groupLetter(for:), onFinish: { live.showFinishSheet = true })
                                .padding(.horizontal)
                                // At rest the page starts below the 40-pt top fade (exercise and superset
                                // cards add 10 pt of their own, a cardio run's eyebrow doesn't); at its end
                                // it clears the bottom one.
                                .padding(.top, page.segment.isPhases ? 40 : 32)
                                .padding(.bottom, 40)
                        }
                        .scrollIndicators(.hidden)
                        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y + $0.contentInsets.top }) { old, new in
                            if page.id == focusedID { pageScrolled(from: old, to: new) }
                        }
                        // Only the user's own drag or fling moves the strip – not the layout settling.
                        .onScrollPhaseChange { _, phase in
                            if page.id == focusedID {
                                scrollTracker.userScrolling = phase == .tracking || phase == .interacting || phase == .decelerating
                            }
                        }
                        // Text scrolled under the exercise strip or down to the coach bar fades out at both
                        // edges instead of being cut in half.
                        .mask {
                            VStack(spacing: 0) {
                                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                                    .frame(height: 40)
                                Color.black
                                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                    .frame(height: 36)
                            }
                        }
                        .onAppear {
                            scrollToCurrent(in: page.segment, proxy: proxy, animated: false)
                            // A page made in the same tick as the question after an exercise never sees it change.
                            if live.effortRequest != nil { rescrollOnceSettled(page, proxy: proxy) }
                        }
                        .onChange(of: live.currentSet?.id) { _, _ in scrollToCurrent(in: page.segment, proxy: proxy, animated: true) }
                        // A notice that grows the bottom panel after the scroll (feedback, check-in) would
                        // cover the due set: scroll again, on the shown page and never during the user's drag.
                        .onChange(of: bottomHeight) { old, new in
                            if new > old, page.id == focusedPage?.id, !scrollTracker.userScrolling {
                                scrollToCurrent(in: page.segment, proxy: proxy, animated: true)
                            }
                        }
                        // The question after an exercise arrives in the same tick as the page switch: scroll
                        // again once the pager and the panel have settled, so the next set's tiles clear the card.
                        .onChange(of: live.effortRequest?.id) { _, new in
                            guard new != nil else { return }
                            rescrollOnceSettled(page, proxy: proxy)
                        }
                    }
                    .tag(Optional(page.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.snappy, value: live.focusedItemID)
            // Another page starts at its top: the strip is back.
            .onChange(of: focusedID) { _, _ in
                scrollTracker.turn = 0
                scrollTracker.goingUp = false
                scrollTracker.userScrolling = false
                setStrip(hidden: false)
            }
        }
        #else
        splitPager(blocks)
        #endif
    }

    /// Mac and iPad: the plan as a list grouped like the workout's outline (parts, sections, rounds),
    /// what's due marked, the selected page next to it.
    private func splitPager(_ blocks: [WorkoutBlock]) -> some View {
        HStack(spacing: 0) {
            List(selection: Binding(get: { live.focusedItem?.id }, set: { if let id = $0 { live.view(itemID: id) } })) {
                if live.content.wantsOutline {
                    ForEach(live.content.outline()) { row in
                        Section {
                            ForEach(row.blockIndices.filter { blocks.indices.contains($0) }.flatMap { blocks[$0].items }) { item in
                                sidebarRow(item)
                            }
                        } header: {
                            sidebarHeader(row)
                        }
                    }
                } else {
                    ForEach(live.content.allItems) { item in
                        sidebarRow(item)
                    }
                }
            }
            .frame(width: 250)
            ScrollViewReader { proxy in
                ScrollView {
                    if let page = focusedPage {
                        LiveSegmentPage(segment: page.segment, letter: groupLetter(for:), onFinish: { live.showFinishSheet = true })
                            .padding()
                            .frame(maxWidth: 640)
                            .frame(maxWidth: .infinity)
                            .onAppear { scrollToCurrent(in: page.segment, proxy: proxy, animated: false) }
                            .onChange(of: live.currentSet?.id) { _, _ in scrollToCurrent(in: page.segment, proxy: proxy, animated: true) }
                    }
                }
            }
        }
    }

    private func sidebarRow(_ item: WorkoutItem) -> some View {
        let isNow = item.id == live.currentItem?.id
        return HStack {
            // Done is the accent; the due exercise a quiet filled dot, not the Start button's play glyph.
            Image(systemName: item.isComplete ? "checkmark.circle.fill" : (isNow ? "smallcircle.filled.circle" : "circle"))
                .foregroundStyle(item.isComplete ? Color.accentColor : (isNow ? Color.primary : Color.secondary))
            Text(item.displayName).lineLimit(1)
            Spacer()
            // A selectable list: the system's label colours, so a selected row's highlight keeps them readable.
            Text("\(item.completedSets)/\(item.sets.count)").foregroundStyle(.secondary).monospacedDigit()
        }
        .tag(item.id)
        .accessibilityLabel("\(item.displayName), \(item.completedSets) of \(item.sets.count)\(isNow ? ", due now" : "")")
    }

    /// "STRENGTH" with its detail; a superset, circuit or interval says the round that's on.
    private func sidebarHeader(_ row: OutlineRow) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(row.title)
            Text(roundLine(row) ?? row.detail)
                .font(.caption2)
                .textCase(nil)
                .monospacedDigit()
        }
    }

    /// "Round 2 of 4 · circuit 3 × 4 rounds · ~10 min" while a set of the row is due.
    private func roundLine(_ row: OutlineRow) -> String? {
        guard row.roundCount != nil, let ref = live.currentRef, row.blockIndices.contains(ref.blockIndex),
              let position = live.content.roundPosition(of: ref),
              let rounds = CoachScript.roundText(position.round, of: position.count) else { return nil }
        return "\(rounds) · \(row.detail)"
    }

    /// The page in view runs the cardio phase that's on: it shows the heart rate big against the
    /// phase's guide, so the top bar doesn't repeat it.
    private var pageRunsPhase: Bool {
        guard let page = focusedPage, page.segment.isPhases, let current = live.currentSet?.id else { return false }
        return live.content.phaseSteps(of: page.segment).contains { $0.setID == current }
    }

    /// The page in view shows the current set's own countdown – a run of cardio phases, or a hold's
    /// dial – so the coach bar says only what comes next and the time is on screen once. A rest
    /// stays in the bar (with −15 s / +15 s).
    private var pageShowsCountdown: Bool {
        guard live.phase != .resting, let page = focusedPage, let current = live.currentSet?.id else { return false }
        if page.segment.isPhases { return pageRunsPhase }
        guard live.currentItem?.mode == .time else { return false }
        return page.segment.blockIndices.contains { index in
            live.content.blocks.indices.contains(index)
                && live.content.blocks[index].items.contains { $0.sets.contains { $0.id == current } }
        }
    }

    /// The exercise strip steps aside while a page scrolls down and comes back on the way up: hidden
    /// past 60 pt going down, back within 16 pt of the top or after 12 pt up – so a little jitter
    /// doesn't flicker it.
    private func pageScrolled(from old: CGFloat, to new: CGFloat) {
        let tracker = scrollTracker
        // The strip's own change, or a jump to the set that's due, moves the page: not a scroll.
        guard Date() >= tracker.quietUntil else {
            tracker.turn = new
            return
        }
        if new < 16 {
            tracker.turn = new
            tracker.goingUp = false
            setStrip(hidden: false)
            return
        }
        // The page settling by itself (the picture shrinking, rows changing height) isn't a scroll.
        guard tracker.userScrolling else {
            tracker.turn = new
            return
        }
        let goingUp = new < old
        if goingUp != tracker.goingUp {
            tracker.goingUp = goingUp
            tracker.turn = old
        }
        if goingUp {
            if tracker.turn - new > 12 { setStrip(hidden: false) }
        } else if new > 60, new - tracker.turn > 4 {
            setStrip(hidden: true)
        }
    }

    private func setStrip(hidden: Bool) {
        guard stripHidden != hidden else { return }
        scrollTracker.quietUntil = Date().addingTimeInterval(0.4)
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy) { stripHidden = hidden }
    }

    /// The page of the exercise being looked at (the first page when there's none).
    private var focusedPage: Page? {
        let pages = livePages
        guard let id = live.focusedItem?.id, let loc = live.content.locate(itemID: id) else { return pages.first }
        return pages.first { $0.segment.blockIndices.contains(loc.block) } ?? pages.first
    }

    /// The pager shows pages; focusing a page focuses its first open exercise (or phase).
    private var pageSelection: Binding<UUID?> {
        Binding(
            get: { focusedPage?.id },
            set: { id in
                guard let id, id != focusedPage?.id, let page = livePages.first(where: { $0.id == id }) else { return }
                let items = page.segment.blockIndices.filter { live.content.blocks.indices.contains($0) }.flatMap { live.content.blocks[$0].items }
                let target = items.first { !$0.isComplete } ?? items.first
                // Swiping only looks – the plan decides what's due. A swipe ticks here alone, so a
                // jump made in code (the due set moving on) stays silent.
                Haptics.selection()
                if let target { live.view(itemID: target.id) }
            }
        )
    }

    private func groupLetter(for blockID: UUID) -> String {
        LiveLines.groupLetter(blockID: blockID, in: live.content)
    }

    /// Scrolls the page to its due set again once the pager and the bottom panel have settled (the
    /// question card grows the panel and shortens the pager) – if it is still the shown page then and
    /// the user isn't dragging. Which page is shown is checked when it fires, not when it's asked for:
    /// after an exercise's last set the focus moves on in the same tick.
    private func rescrollOnceSettled(_ page: Page, proxy: ScrollViewProxy) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            guard page.id == focusedPage?.id, !scrollTracker.userScrolling else { return }
            scrollToCurrent(in: page.segment, proxy: proxy, animated: true)
        }
    }

    /// Keeps the set that's due in view (its numbers and the tick start below the top of the page). A
    /// page of cardio phases keeps its countdown on top.
    private func scrollToCurrent(in segment: LiveSegment, proxy: ScrollViewProxy, animated: Bool) {
        guard case .block(let index) = segment, live.content.blocks.indices.contains(index) else { return }
        let block = live.content.blocks[index]
        guard let set = live.currentSet, block.items.contains(where: { $0.sets.contains { $0.id == set.id } }) else { return }
        let grouped = block.style.isGrouped && block.items.count > 1
        let item = block.items.first { $0.sets.contains { $0.id == set.id } }
        // Nothing done on this exercise yet: as much of the page above the set as fits – its name and
        // the offers – not scrolled past the name to the set.
        let fresh = !grouped && item?.completedSets == 0 && item?.id == block.items.first?.id
        // Before the first working set the Smart Trainer's card leads, the set right under it.
        let advice: String? = item
            .flatMap { $0.isExerciseItem && SmartTrainerRules.shared.showsCard(for: $0, live: live, store: store) ? "advice-\($0.id)" : nil }
        // The jump isn't a scroll of the user's: the exercise strip stays.
        scrollTracker.quietUntil = Date().addingTimeInterval(animated ? 1 : 0.6)
        // After the layout settles (the picture shrinks after the first set, rows change height).
        DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.35 : 0.1)) {
            if grouped {
                if animated { withAnimation(.snappy) { proxy.scrollTo("now-\(block.id)", anchor: .center) } }
                else { proxy.scrollTo("now-\(block.id)", anchor: .center) }
            } else if fresh {
                // The set low on the page, just clear of the pager's bottom fade: the page shows from its
                // top when the set fits below it (the scroll stops there), else the whole set – its tiles
                // too – with as much above it as fits.
                let low = UnitPoint(x: 0.5, y: 0.9)
                if animated { withAnimation(.snappy) { proxy.scrollTo(set.id, anchor: low) } }
                else { proxy.scrollTo(set.id, anchor: low) }
            } else if let advice {
                if animated { withAnimation(.snappy) { proxy.scrollTo(advice, anchor: .top) } }
                else { proxy.scrollTo(advice, anchor: .top) }
            } else {
                if animated { withAnimation(.snappy) { proxy.scrollTo(set.id, anchor: .center) } }
                else { proxy.scrollTo(set.id, anchor: .center) }
            }
        }
    }

    /// Weighted rep exercises from 40 kg up get an "Add warm-up sets" offer (once, before the first set).
    private func canAddWarmups(_ item: WorkoutItem) -> Bool {
        item.mode == .reps && item.completedSets == 0 && !item.sets.contains { $0.kind == .warmup }
            && (item.sets.compactMap(\.effectiveWeight).max() ?? 0) >= 40
    }

    // MARK: Bottom

    /// One notice (or the Undo) above the coach bar – nothing floats over the page any more.
    private var bottomPanel: some View {
        GlassEffectContainer(spacing: 12) {
            VStack(spacing: 10) {
                LiveNoticeSlot(motivation: motivation)
                CoachBar(onExpand: { live.showPanel = true }, onFinish: { live.showFinishSheet = true }, showsClock: !pageShowsCountdown)
                    .transition(.opacity)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .animation(.snappy, value: live.restEndsAt)
        .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { bottomHeight = $0 }
    }

    /// Where a page's scrolling last turned. A reference kept out of the view's state: scrolling
    /// redraws nothing until the strip itself changes.
    private final class ScrollTracker {
        var turn: CGFloat = 0
        var goingUp = false
        /// Offsets until then come from the strip's own change or a jump to the due set.
        var quietUntil = Date.distantPast
        /// The user's finger (or its fling) moves the page in view.
        var userScrolling = false
    }

    private func move(by offset: Int) {
        let pages = livePages
        let blocks = live.content.blocks
        guard let current = focusedPage, let index = pages.firstIndex(where: { $0.id == current.id }) else { return }
        let target = pages[max(0, min(pages.count - 1, index + offset))]
        let items = target.segment.blockIndices.filter { blocks.indices.contains($0) }.flatMap { blocks[$0].items }
        guard let item = items.first(where: { !$0.isComplete }) ?? items.first else { return }
        withAnimation(.snappy) { live.view(itemID: item.id) }
        Haptics.selection()
    }
}

// MARK: - Actions handed down to rows

/// What rows can ask the live view to show (keypad, set editor, tutorial).
struct LiveActions {
    var editValue: (UUID, UUID, SetField) -> Void = { _, _, _ in }
    var editSet: (UUID, UUID) -> Void = { _, _ in }
    var tutorial: (URL) -> Void = { _ in }
    /// "Can't finish": lower the weight mid-set (set id, item id).
    var dropWeight: (UUID, UUID) -> Void = { _, _ in }
    /// "Not available": swap the exercise (item id).
    var swap: (UUID) -> Void = { _ in }
    /// History of an exercise (key, name) – the "Last:" line.
    var history: (String, String) -> Void = { _, _ in }
}

struct ExerciseHistoryRequest: Identifiable {
    var id: String { exerciseKey }
    let exerciseKey: String
    let name: String
}

private struct LiveActionsKey: EnvironmentKey {
    static let defaultValue = LiveActions()
}

private struct LiveTipsKey: EnvironmentKey {
    static let defaultValue: TipGroup? = nil
}

extension EnvironmentValues {
    /// Live mode's tips (`LiveWorkoutView`): each place shows its own only while it is the current
    /// one (`currentTip as? …`), so two never show at once.
    var liveTips: TipGroup? {
        get { self[LiveTipsKey.self] }
        set { self[LiveTipsKey.self] = newValue }
    }
}

extension EnvironmentValues {
    var liveActions: LiveActions {
        get { self[LiveActionsKey.self] }
        set { self[LiveActionsKey.self] = newValue }
    }
}

// MARK: - Pages

/// One page of the pager: a single exercise, or a superset/circuit shown side by side.
struct BlockPage: View {
    let block: WorkoutBlock
    let letter: String

    var body: some View {
        if block.style.isGrouped && block.items.count > 1 {
            SupersetCard(block: block, letter: letter)
        } else {
            VStack(spacing: 24) {
                ForEach(block.items) { item in
                    LiveExerciseCard(item: item)
                }
            }
        }
    }
}

/// One exercise: picture, name, what to try today, and its sets.
struct LiveExerciseCard: View {
    let item: WorkoutItem

    @Environment(LiveWorkoutController.self) private var live
    @Environment(ExerciseLibrary.self) private var library
    @Environment(GeorgeStore.self) private var store
    @Environment(\.liveActions) private var actions
    @Environment(\.liveTips) private var tips

    /// The exercise that's due: its card plays the movement and carries the tips.
    private var isDue: Bool { live.currentItem?.id == item.id }

    /// The user's own notes and links for this exercise ("Seat 4, red band"), from one index for all
    /// cards (kept per revision) – no query per card that refetches on every tick. Two devices' copies
    /// (before they're merged): the one with notes or links, then the newest. A name-only item also
    /// finds the notes saved under the exercise its name matched before v8 (`previousMatch`).
    private var userEntry: UserExercise? {
        if let id = item.exerciseID { return store.userExercise(forKey: id) }
        if let match = library.exercise(for: item), let entry = store.userExercise(forKey: match.id) { return entry }
        return library.catalog.previousMatch(for: item).flatMap { store.userExercise(forKey: $0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            let pictures = library.imageURLs(for: item)
            // The movement plays before the first set of the exercise that's due; elsewhere (and once
            // it is known) its first picture stands still – no timer redrawing every page.
            let plays = item.completedSets == 0 && isDue
            // The section first ("STRENGTH · WARM-UP"), then the exercise in it.
            if let section = sectionTitle {
                Text(section)
                    .font(.caption.weight(.heavy))
                    .tracking(1)
                    .foregroundStyle(Ink.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                // The picture as the exercise's avatar beside its name, as a contact's beside theirs:
                // one row, so the sets come up sooner. A tap or a long press shows the movement big,
                // the how-to steps and the tutorial.
                HStack(alignment: .center, spacing: 12) {
                    ExerciseAvatar(item: item, exercise: library.exercise(for: item),
                                   pictures: plays ? pictures : Array(pictures.prefix(1)), allPictures: pictures,
                                   userLinks: userEntry?.links ?? [])
                    VStack(alignment: .leading, spacing: 2) {
                        // The due set's eyebrow and the coach bar already say "now": the chip only
                        // marks done, skipped or later exercises.
                        if live.planPosition(of: item) != .now {
                            PlanPositionChip(position: live.planPosition(of: item))
                                .padding(.bottom, 2)
                        }
                        Text(item.name)
                            .font(.title2.weight(.bold))
                            .lineLimit(3)
                            .minimumScaleFactor(0.75)
                        Text(item.prescription(unit: live.unit))
                            .font(.subheadline)
                            .foregroundStyle(Ink.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !item.isComplete {
                        Button {
                            actions.swap(item.id)
                        } label: {
                            Label("Swap", systemImage: "arrow.triangle.swap")
                        }
                        .buttonStyle(.georgeIcon)
                        .accessibilityHint("Pick another exercise for the same muscles")
                        .popoverTip(isDue ? (tips?.currentTip as? GeorgeTips.SwapTip) : nil)
                    }
                }
                if let notes = item.notes, !notes.isEmpty {
                    Text(notes)
                        .font(.callout)
                        .italic()
                        .foregroundStyle(Ink.secondary)
                }
                if let setup = userEntry?.notes, !setup.isEmpty, setup != item.notes {
                    Label(setup, systemImage: "wrench.adjustable")
                        .font(.callout)
                        .foregroundStyle(Ink.secondary)
                        .accessibilityLabel("Your setup: \(setup)")
                }
            }

            if let exercise = library.exercise(for: item), exercise.needsGuidance {
                HowToCard(exercise: exercise, item: item, userLinks: userEntry?.links ?? [])
            }

            StationChips(item: item)

            VStack(alignment: .leading, spacing: 0) {
                // The advice and the tip bring their own 14-pt gap only when shown; an empty slot would
                // double the gap above the sets.
                if item.isExerciseItem {
                    ExerciseAdvice(item: item)
                        .id("advice-\(item.id)")
                }

                if isDue, let tip = tips?.currentTip as? GeorgeTips.LiveSetTip {
                    TipView(tip)
                        .padding(.bottom, 14)
                }

                VStack(spacing: 8) {
                    ForEach(item.sets) { set in
                        LiveSetRow(item: item, set: set, previous: previous(for: set), best: best(for: set), isCurrent: set.id == live.currentSet?.id)
                            .id(set.id)
                    }
                    Button {
                        live.edit { $0.addSet(to: item.id) }
                    } label: {
                        Label("Add Set", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.georgeSecondary(.rounded))
                }
            }

        }
        .padding(.top, 10)
    }

    private func previous(for set: WorkoutSet) -> WorkoutSet? {
        guard item.isExerciseItem else { return nil }
        return LastTime.matching(set, in: item, previous: PreviousPerformanceCache.shared.sets(for: item.exerciseKey, store: store))
    }

    /// The heaviest weight done before for the reps this set asks for – working sets still to do,
    /// weighted exercises done for reps (not a band).
    private func best(for set: WorkoutSet) -> RepRecord? {
        guard item.isExerciseItem, item.mode == .reps, !set.isDone, set.kind != .warmup,
              !item.usesBand(workoutKind: live.session?.kind), let reps = set.targetRepsValue else { return nil }
        return PreviousPerformanceCache.shared.best(for: item.exerciseKey, reps: reps, store: store)
    }

    /// "CONDITIONING", "STRENGTH · WARM-UP": where the exercise sits in a long workout.
    private var sectionTitle: String? {
        guard let block = live.content.locate(itemID: item.id).map({ live.content.blocks[$0.block] }) else { return nil }
        let section = block.section?.trimmingCharacters(in: .whitespaces)
        if let section, !section.isEmpty { return section.uppercased() }
        guard live.content.hasParts, let part = block.part else { return nil }
        let role = block.role ?? .main
        return (role == .main ? part.displayName : "\(part.displayName) · \(role.displayName)").uppercased()
    }
}

/// The exercise's picture as a round avatar beside its name. A tap opens the how-to (the movement
/// big, its steps, the tutorial); a long press shows the movement big with the tutorial, the checked
/// photo pages and the how-to in a menu. A double tap still acts on the exercise that's due only.
struct ExerciseAvatar: View {
    let item: WorkoutItem
    let exercise: LibraryExercise?
    /// What the avatar flips through: every picture while the exercise is due and not started, else the first.
    let pictures: [URL]
    /// Every picture, for the big views.
    let allPictures: [URL]
    /// The user's own video links for this exercise (Exercise Library).
    var userLinks: [String] = []
    @Environment(LiveWorkoutController.self) private var live
    @Environment(\.liveActions) private var actions
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?
    @State private var showsHowTo = false
    /// "Ask George for a Tutorial": a tutorial chat about this exercise.
    @State private var showsCoach = false

    static let size: CGFloat = 64

    /// The exercise's own link, else the one saved in the library, else a video search.
    private var tutorialURL: URL? {
        if let link = item.links.first ?? userLinks.first, let url = URL(string: link) { return url }
        return TutorialLinks.youtubeSearch(for: item.name, kind: item.kind ?? live.session?.kind)
    }

    private var hasOwnLink: Bool { (item.links.first ?? userLinks.first) != nil }

    private var symbol: String { exercise?.displaySymbol ?? (item.kind ?? .gym).symbol }

    var body: some View {
        ExerciseAnimation(urls: pictures, symbol: symbol, tint: .accentColor, contentMode: .fill, symbolSize: 26)
            .frame(width: Self.size, height: Self.size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Ink.primary.opacity(0.08), lineWidth: 1))
            .contentShape(Circle())
            .onTapGesture(count: 2) {
                // Only the exercise that's due is ticked by a double tap; elsewhere it brings you there.
                if live.planPosition(of: item) == .now {
                    live.primaryAction()
                } else {
                    live.returnToCurrent()
                }
            }
            .onTapGesture {
                showsHowTo = true
            }
            .contextMenu {
                menu
            } preview: {
                ExerciseAnimation(urls: allPictures, symbol: symbol, tint: .accentColor)
                    .frame(width: 320, height: 240)
            }
            .accessibilityElement()
            .accessibilityLabel("How to do \(item.name)")
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Shows the movement, its steps and a tutorial")
            .accessibilityAction {
                showsHowTo = true
            }
            .accessibilityActions {
                if let url = tutorialURL {
                    Button(hasOwnLink ? "Watch Tutorial" : "Find Tutorial") { actions.tutorial(url) }
                }
            }
            .sheet(isPresented: $showsHowTo) {
                ExerciseHowToSheet(item: item, exercise: exercise, pictures: allPictures, symbol: symbol,
                                   tutorialURL: tutorialURL, hasOwnLink: hasOwnLink)
            }
            .sheet(isPresented: $showsCoach) {
                CoachChatSheet(route: .tutorial)
            }
    }

    @ViewBuilder
    private var menu: some View {
        Button {
            showsHowTo = true
        } label: {
            Label("How to", systemImage: "list.number")
        }
        if let url = tutorialURL {
            Button {
                actions.tutorial(url)
            } label: {
                Label(hasOwnLink ? "Watch Tutorial" : "Find Tutorial", systemImage: "play.rectangle")
            }
        }
        ForEach(exercise?.references ?? [], id: \.url) { reference in
            Button {
                if let url = URL(string: reference.url) { actions.tutorial(url) }
            } label: {
                Label("Photos · \(reference.site)", systemImage: "photo.on.rectangle.angled")
            }
        }
        if let ai {
            Button {
                ai.askTutorial(name: item.name, exerciseID: item.exerciseID ?? exercise?.id)
                showsCoach = true
            } label: {
                Label("Ask George for a Tutorial", systemImage: "sparkles")
            }
        }
    }
}

/// The movement big, its steps, the safety line and the tutorial: what used to sit in buttons under
/// the sets, behind the exercise's avatar. Links play in here (a sheet can't open the live view's).
struct ExerciseHowToSheet: View {
    let item: WorkoutItem
    let exercise: LibraryExercise?
    let pictures: [URL]
    let symbol: String
    let tutorialURL: URL?
    let hasOwnLink: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?
    @Environment(GeorgeStore.self) private var store
    @State private var playing: URL?
    @State private var showsCoach = false

    /// The tutorial kept for the exercise (George AI's, Exercise Library → Your Tutorial): under the
    /// item's library id, the matched library exercise's id, else the name key – the keys Add saves under.
    private var savedTutorial: String {
        let keys = [item.exerciseID, exercise?.id, item.exerciseKey].compactMap { $0 }.filter { !$0.isEmpty }
        for key in keys {
            let text = store.userExercise(forKey: key)?.instructions.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !text.isEmpty { return text }
        }
        return ""
    }

    var body: some View {
        let steps = exercise?.steps ?? []
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    ExerciseAnimation(urls: pictures, symbol: symbol, tint: .accentColor)
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
                        .frame(maxWidth: .infinity)
                    if !steps.isEmpty {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text("\(index + 1)")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(Ink.secondary)
                                        .frame(minWidth: 18)
                                    Text(step)
                                        .font(.callout)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    if let caution = exercise?.caution {
                        Label(caution, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(Tone.cautionText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    let saved = savedTutorial
                    if !saved.isEmpty {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Eyebrow(text: "Your tutorial")
                            Text(saved)
                                .font(.callout)
                                .foregroundStyle(Ink.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    VStack(spacing: 8) {
                        if let tutorialURL {
                            Button {
                                playing = tutorialURL
                            } label: {
                                // A quiet play icon: in George red means destructive (and heart), not video.
                                Label {
                                    Text(hasOwnLink ? "Watch Tutorial" : "Find Tutorial")
                                } icon: {
                                    Image(systemName: "play.rectangle.fill")
                                        .foregroundStyle(Ink.secondary)
                                }
                            }
                            .buttonStyle(.georgeSecondary(.rounded))
                        }
                        ForEach(exercise?.references ?? [], id: \.url) { reference in
                            Button {
                                playing = URL(string: reference.url)
                            } label: {
                                Label("Photos · \(reference.site)", systemImage: "photo.on.rectangle.angled")
                            }
                            .buttonStyle(.georgeSecondary(.rounded))
                        }
                        if let ai {
                            Button {
                                ai.askTutorial(name: item.name, exerciseID: item.exerciseID ?? exercise?.id)
                                showsCoach = true
                            } label: {
                                Label("Ask George for a Tutorial", systemImage: "sparkles")
                            }
                            .buttonStyle(.georgeSecondary(.rounded))
                        }
                    }
                }
                .padding()
            }
            .navigationTitle(item.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(item: Binding(get: { playing.map { URLItem(url: $0) } }, set: { playing = $0?.url })) { item in
            LinkPlayerView(url: item.url)
        }
        .sheet(isPresented: $showsCoach) {
            CoachChatSheet(route: .tutorial)
        }
    }
}

/// "Try 62.5 kg × 8 – last time 3 reps were left." Shown before the first set of an exercise. A
/// session from a plan follows the plan's rule (`ProgressionContext`: nothing in a deload or test
/// week, the next step only at the top of the plan's rep range); a band exercise steps up to the next
/// band on the named scale and never shows kilograms.
struct ProgressionChip: View {
    let item: WorkoutItem
    @Environment(LiveWorkoutController.self) private var live
    @Environment(GeorgeStore.self) private var store
    @Environment(MuscleAnalytics.self) private var analytics
    /// This week's muscular load for the exercise's muscles (the advice holds back when it's high).
    @State private var loadStatus: LoadStatus?

    var body: some View {
        // The stack is there even with no chip, so the load is read once per exercise, not on every redraw.
        VStack(spacing: 0) {
            chip
        }
        .task(id: item.id) { loadStatus = analytics.highestLoadStatus(for: item) }
    }

    @ViewBuilder
    private var chip: some View {
        if item.completedSets == 0, let suggestion = shownSuggestion {
            Button {
                apply(suggestion)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: symbol(for: suggestion.kind))
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(for: suggestion))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Ink.primary)
                        Text(suggestion.reason + " · tap to use")
                            .font(.caption)
                            .foregroundStyle(Ink.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.bottom, 14)
        }
    }

    /// The advice worth a tap – none while the open sets already hold it (the last-time prefill): the
    /// tiles, "Last" and the trophy line say it already, and a tap would change nothing. The load comes
    /// with the body's task: a load far above usual still turns "match last time" into "a step lighter".
    private var shownSuggestion: ProgressionSuggestion? {
        guard let advice = suggestion(loadStatus: loadStatus), !isApplied(advice) else { return nil }
        return advice
    }

    /// The open working sets already look as advised.
    private func isApplied(_ suggestion: ProgressionSuggestion) -> Bool {
        let open = item.sets.filter { !$0.isDone && $0.kind != .warmup }
        guard !open.isEmpty else { return true }
        return open.allSatisfy { set in
            let weightMatches: Bool = suggestion.weightKg.map { kg in set.effectiveWeight.map { abs($0 - kg) < 0.01 } ?? false } ?? true
            let repsMatch: Bool = suggestion.reps.map { set.effectiveReps == $0 } ?? true
            let bandMatches: Bool = suggestion.band.map { set.effectiveLoad == $0 } ?? true
            return weightMatches && repsMatch && bandMatches
        }
    }

    private func suggestion(loadStatus: LoadStatus?) -> ProgressionSuggestion? {
        let last = PreviousPerformanceCache.shared.entry(for: item.exerciseKey, store: store)
        let plan = item.sets.first { !$0.isDone && $0.kind != .warmup }
        let context = LivePlanFacts.shared.context(for: item, last: last, live: live, store: store)
        let usesBand = item.usesBand(workoutKind: live.session?.kind)
        // Bands have no kilograms: last time counts by its reps (and its band) only, so the advice
        // is about reps – never "Go up" to a weight – until the next band is due.
        let lastSets = usesBand ? last?.sets.map { set -> WorkoutSet in
            var byReps = set
            byReps.weight = nil
            byReps.targetWeight = nil
            return byReps
        } : last?.sets
        guard let suggestion = ProgressionAdvisor.suggest(
            lastSets: lastSets, mode: item.mode, plan: plan, incrementKg: live.unit.toKilograms(live.unit.increment),
            intensity: live.intensity, loadStatus: loadStatus, context: context
        ) else { return nil }
        guard usesBand else { return suggestion }
        return ProgressionAdvisor.nextBand(after: suggestion, lastSets: lastSets ?? [], plan: plan, repRange: context?.repRange)
            ?? suggestion
    }


    private func title(for suggestion: ProgressionSuggestion) -> String {
        if let band = suggestion.band {
            return "Next band: " + (BandLevel.parse(band)?.label ?? band) + (suggestion.reps.map { " × \($0)" } ?? "")
        }
        // Reps first, like every other line: "8 × 60 kg" ("8 reps" or "60 kg" alone).
        var parts: [String] = []
        if let reps = suggestion.reps { parts.append(suggestion.weightKg == nil ? "\(reps) reps" : "\(reps)") }
        if let weight = suggestion.weightKg { parts.append(Format.weight(weight, unit: live.unit)) }
        let target = parts.joined(separator: " × ")
        switch suggestion.kind {
        case .addWeight: return "Go up: \(target)"
        case .addReps: return "One more rep: \(target)"
        case .keep: return "Match last time: \(target)"
        case .lighten: return "A step lighter: \(target)"
        }
    }

    private func symbol(for kind: ProgressionSuggestion.Kind) -> String {
        switch kind {
        case .addWeight: return "arrow.up.circle.fill"
        case .addReps: return "plus.circle.fill"
        case .keep: return "equal.circle.fill"
        case .lighten: return "arrow.down.circle.fill"
        }
    }

    private func apply(_ suggestion: ProgressionSuggestion) {
        live.edit { content in
            for set in item.sets where !set.isDone && set.kind != .warmup {
                content.updateSet(id: set.id) { s in
                    if let weight = suggestion.weightKg { s.setValue(.weight, weight, inSession: true) }
                    if let reps = suggestion.reps { s.setValue(.reps, Double(reps), inSession: true) }
                }
                if let band = suggestion.band { content.setLoad(band, setID: set.id) }
            }
        }
        Haptics.success()
    }
}

// MARK: - Sets

/// One set with a clear state: done (filled), current (highlighted, big editable numbers) or open.
struct LiveSetRow: View {
    let item: WorkoutItem
    let set: WorkoutSet
    let previous: WorkoutSet?
    /// The best weight done before for this set's reps.
    var best: RepRecord? = nil
    let isCurrent: Bool

    @Environment(LiveWorkoutController.self) private var live
    @Environment(\.liveActions) private var actions
    @AppStorage(Prefs.motivation) private var motivationRaw = MotivationStyle.full.rawValue
    /// Mac: the keypad, as a popover on the set's numbers.
    @State private var pad: ValuePadRequest?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SetStateBadge(index: item.displayIndex(of: set), isDone: set.isDone, isCurrent: isCurrent)
                VStack(alignment: .leading, spacing: 2) {
                    if isDue {
                        // The due set's numbers are the tiles below – said once, not here too. During the
                        // rest it is what's up next, as the coach bar says, not "now".
                        let eyebrow = LiveLines.nowEyebrow(item: item, set: set)
                        Text(live.phase == .resting ? eyebrow.replacingOccurrences(of: "NOW", with: GlanceCopy.upNext) : eyebrow)
                            .font(.caption2.weight(.heavy))
                            .tracking(1)
                            .foregroundStyle(live.phase == .resting ? Ink.secondary : Ink.primary)
                        dueMeta
                    } else {
                        Text(set.label(mode: item.mode, unit: live.unit))
                            .font(set.isDone ? .subheadline.weight(.semibold) : .body.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(set.isDone ? Ink.primary : Ink.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if let closed = closedText {
                            // Skipped or stopped (a part finished early, a phase): closed, not done.
                            Text(closed)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(set.outcome == .stopped ? Tone.cautionText : Ink.secondary)
                        }
                        // The best for the reps stays on every set still to do.
                        if let bestLine {
                            bestLabel(bestLine)
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { openPad() }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { openPad() }
                .modifier(ValuePadPopover(request: $pad))
                Spacer(minLength: 4)
                CheckButton(isDone: set.isDone, isCurrent: isCurrent, burst: (MotivationStyle(rawValue: motivationRaw) ?? .full) == .full,
                            label: "\(item.displayName), set \(item.displayIndex(of: set)) of \(item.sets.count), \(set.label(mode: item.mode, unit: live.unit))",
                            isSkipped: closedText != nil, isWaiting: isDue && live.primaryIsStart) {
                    live.toggleSet(set.id)
                }
            }
            if isDue {
                if item.mode == .time {
                    TimedSetDial(item: item, set: set)
                }
                // While a hold runs its dial is the hero: the target tile steps back until it ends.
                if !(item.mode == .time && live.phase == .working && live.timedSetEndsAt != nil) {
                    ValueTiles(item: item, set: set)
                }
                if let plates = plateText {
                    // Amber when the plates at hand can't make up the weight ("≈ 60 kg").
                    Label("Plates: \(plates)", systemImage: "scalemass")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(platesExact ? Ink.secondary : Tone.cautionText)
                        .accessibilityLabel("Plates: \(plates)")
                }
                // While the set is being done (or always, without the Start button). A band exercise
                // goes to a lighter band (in `ValueTiles`), never to fewer kilograms.
                if !item.usesBand(workoutKind: live.session?.kind), (set.effectiveWeight ?? 0) > 0,
                   live.phase == .working || !CoachPrefs.startButton {
                    CantFinishButton(title: "Can't finish? Lower the weight") {
                        actions.dropWeight(set.id, item.id)
                    }
                }
            }
        }
        // A done set is one 44-pt line; the others keep room around their numbers.
        .padding(.horizontal, 12)
        .padding(.vertical, set.isDone ? 0 : 12)
        .frame(minHeight: set.isDone ? 44 : nil)
        .background {
            // The set that's due is lifted off the page: the card colour, a quiet outline and a soft
            // shadow (the accent stays the Start button's); done sets keep a light accent wash, open ones
            // stay quiet.
            RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                .fill(isCurrent && !set.isDone ? AnyShapeStyle(Ground.card) : AnyShapeStyle(rowFill))
                .shadow(color: isCurrent && !set.isDone ? Color.black.opacity(0.12) : .clear, radius: 14, x: 0, y: 6)
        }
        .overlay(
            RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                .strokeBorder(isCurrent && !set.isDone ? Color.primary.opacity(0.25) : Color.clear, lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .contextMenu {
            Button { actions.editSet(set.id, item.id) } label: { Label("Edit Set…", systemImage: "slider.horizontal.3") }
            if !set.isClosed && !isCurrent {
                Button { live.makeCurrent(setID: set.id) } label: { Label("Do This Set Now", systemImage: "play.circle") }
            }
            if !item.isComplete {
                Button { actions.swap(item.id) } label: { Label("Swap Exercise…", systemImage: "arrow.triangle.swap") }
            }
        }
        .animation(.snappy, value: set.isDone)
        .animation(.snappy, value: isCurrent)
    }

    private var isDue: Bool { isCurrent && !set.isDone }

    /// "Best for 8 reps: 60 kg" (with "× 10" when it was done for more reps).
    private var bestLine: String? {
        guard let best, !set.isClosed, let reps = set.targetRepsValue else { return nil }
        return best.label(forReps: reps, unit: live.unit)
    }

    private func bestLabel(_ text: String) -> some View {
        Label(text, systemImage: "trophy")
            .font(.caption)
            .foregroundStyle(Ink.secondary)
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    /// The due set's one meta line: last time (tap for the history) and the best for its reps – side
    /// by side when they fit, else one under the other.
    @ViewBuilder
    private var dueMeta: some View {
        let last = previous.map { $0.label(mode: item.mode, unit: live.unit) }
        if last != nil || bestLine != nil {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { dueMetaParts(last: last) }
                VStack(alignment: .leading, spacing: 2) { dueMetaParts(last: last) }
            }
        }
    }

    @ViewBuilder
    private func dueMetaParts(last: String?) -> some View {
        if let last {
            Button {
                actions.history(item.exerciseKey, item.name)
            } label: {
                Label("Last \(last)", systemImage: "chart.line.uptrend.xyaxis")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows this exercise's history")
        }
        if let bestLine {
            bestLabel(bestLine)
        }
    }

    /// "Skipped", "Stopped 2:10" for a set closed without being done.
    private var closedText: String? {
        guard !set.isDone else { return nil }
        switch set.outcome {
        case .skipped?: return "Skipped"
        case .stopped?: return "Stopped \(Format.clock(set.seconds ?? 0))"
        case nil: return nil
        }
    }

    private var rowFill: Color {
        if set.isDone { return Color.accentColor.opacity(0.08) }
        if isCurrent { return Color.accentColor.opacity(0.16) }
        return Color.secondary.opacity(0.06)
    }

    /// "20 + 15 per side" for barbell lifts.
    private var plateText: String? {
        guard item.mode == .reps, let weight = set.effectiveWeight, weight > CoachPrefs.barKg,
              (item.equipment ?? "").lowercased().contains("barbell") || item.name.lowercased().contains("barbell") else { return nil }
        return PlateMath.text(totalKg: weight, barKg: CoachPrefs.barKg, plates: PlateSet.current.platesKg, unit: live.unit)
    }

    /// Whether the plates at hand make up the set's weight (false: the text ends in "≈ …").
    private var platesExact: Bool {
        guard let weight = set.effectiveWeight else { return true }
        return PlateMath.load(totalKg: weight, barKg: CoachPrefs.barKg, plates: PlateSet.current.platesKg)?.isExact ?? true
    }

    private var primaryField: SetField {
        switch item.mode {
        case .reps: return .reps
        case .time: return .seconds
        case .distance: return .meters
        }
    }

    private func openPad() {
        #if os(macOS)
        pad = ValuePadRequest(setID: set.id, itemID: item.id, field: primaryField)
        #else
        actions.editValue(set.id, item.id, primaryField)
        #endif
    }
}

/// Number circle: ringed when current, the accent number on a card disc when done (readable on the
/// done row's tint), plain when open. The row's tick on the right is its one "done" mark, so the
/// number stays – no second checkmark.
struct SetStateBadge: View {
    let index: String
    let isDone: Bool
    let isCurrent: Bool

    var body: some View {
        ZStack {
            // Done is the accent number on a card disc; the due set is the inverted disc, like the
            // strip's due chip.
            Circle()
                .fill(isDone ? Ground.card : (isCurrent ? Tone.selected : Color.secondary.opacity(0.12)))
            Text(index)
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(isDone ? Color.accentColor : (isCurrent ? Tone.selectedLabel : Ink.secondary))
        }
        .frame(width: 34, height: 34)
        .accessibilityHidden(true)
    }
}

/// The big tick. Bursts when a set is done (full motivation).
struct CheckButton: View {
    let isDone: Bool
    let isCurrent: Bool
    let burst: Bool
    /// "Bench Press, set 2 of 4, 8 × 60 kg" for VoiceOver.
    var label: String = ""
    /// Closed without being done (skipped or stopped): a tap still logs it as done.
    var isSkipped = false
    /// The due set waits for Start: its tick stays quiet so the coach bar's Start is the one accent.
    var isWaiting = false
    let action: () -> Void

    @State private var burstTrigger = 0
    @ScaledMetric(relativeTo: .title) private var currentSize: CGFloat = 44
    @ScaledMetric(relativeTo: .title) private var openSize: CGFloat = 34
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            if !isDone { burstTrigger += 1 }
            action()
        } label: {
            Group {
                if isDone {
                    // The accent's label colour on the accent disc: white in light mode, navy on the
                    // dark mode's peach.
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Tone.onAccent, Color.accentColor)
                } else {
                    Image(systemName: isSkipped ? "forward.circle" : "circle")
                        .foregroundStyle(isCurrent ? (isWaiting ? Color.primary.opacity(0.35) : Color.accentColor) : Color.secondary.opacity(0.5))
                }
            }
                .font(.system(size: isCurrent ? currentSize : openSize))
                .contentTransition(.symbolEffect(.replace))
                .frame(minWidth: isDone ? 44 : 52, minHeight: isDone ? 44 : 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay {
            if burst && !reduceMotion {
                BurstView(trigger: burstTrigger)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(label.isEmpty ? "Set" : label)
        .accessibilityValue(isDone ? "Done" : (isSkipped ? "Skipped" : (isCurrent ? "Due now" : "Open")))
        .accessibilityHint(isDone ? "Double-tap to mark not done" : "Double-tap to mark done")
    }
}

/// Reps and weight (or time / distance) of the current set as big tiles: tap for the keypad,
/// drag sideways to step the number. A band exercise shows its band instead of a weight (− and +
/// step along the named scale), and "Can't finish?" offers the next lighter band.
struct ValueTiles: View {
    let item: WorkoutItem
    let set: WorkoutSet
    @Environment(LiveWorkoutController.self) private var live
    @Environment(GeorgeStore.self) private var store
    @Environment(\.liveActions) private var actions
    /// Mac: the keypad, as a popover on the tile that was clicked.
    @State private var pad: ValuePadRequest?

    private var usesBand: Bool { item.usesBand(workoutKind: live.session?.kind) }
    private var band: BandLevel? { BandLevel.parse(set.effectiveLoad) }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                ForEach(fields, id: \.self) { field in
                    ValueTile(
                        text: text(for: field),
                        caption: caption(for: field),
                        accessibilityName: accessibilityName(for: field),
                        canStep: field != .weight || !usesBand || band?.scale == .named,
                        marks: marks(for: field),
                        onTap: { openPad(field) },
                        onStep: { steps in step(field, by: steps) }
                    )
                    .modifier(ValuePadPopover(request: padBinding(for: field)))
                }
            }
            // While the set is being done (or always, without the Start button).
            if usesBand, let lighter = band?.lighter, live.phase == .working || !CoachPrefs.startButton {
                CantFinishButton(title: "Can't finish? Lighter band: \(lighter.label)", showsTip: false) {
                    useBand(lighter.text)
                    Haptics.tap()
                }
                .accessibilityHint("This set and the open sets after it use the \(lighter.text.lowercased())")
            }
        }
    }

    /// Last time's value and the best weight for the reps, written as the tile writes its number:
    /// stepping onto one of them clicks harder (`ValueTile`). None for a band or a cardio phase.
    private func marks(for field: SetField) -> [String] {
        guard item.isExerciseItem, !(field == .weight && usesBand) else { return [] }
        var values: [Double] = []
        if let last = LastTime.matching(set, in: item, previous: PreviousPerformanceCache.shared.sets(for: item.exerciseKey, store: store)),
           let value = last.value(field, inSession: true) {
            values.append(value)
        }
        if field == .weight, item.mode == .reps, set.kind != .warmup, let reps = set.targetRepsValue,
           let best = PreviousPerformanceCache.shared.best(for: item.exerciseKey, reps: reps, store: store) {
            values.append(best.weightKg)
        }
        return values.map { field == .weight ? Format.number(live.unit.fromKilograms($0)) : Format.number($0) }
    }

    /// The band for this set and the open sets after it (the band really used: `setLoad`).
    private func useBand(_ text: String?) {
        let from = item.sets.firstIndex { $0.id == set.id } ?? 0
        live.edit { content in
            for later in item.sets[from...] where !later.isClosed {
                content.setLoad(text, setID: later.id)
            }
        }
    }

    private func openPad(_ field: SetField) {
        #if os(macOS)
        pad = ValuePadRequest(setID: set.id, itemID: item.id, field: field)
        #else
        actions.editValue(set.id, item.id, field)
        #endif
    }

    /// The popover stays on the tile it was opened from (the pad switches fields inside).
    private func padBinding(for field: SetField) -> Binding<ValuePadRequest?> {
        Binding(
            get: { pad?.field == field ? pad : nil },
            set: { newValue in
                if newValue != nil || pad?.field == field { pad = newValue }
            }
        )
    }

    /// A band exercise's `.weight` tile is its band.
    private var fields: [SetField] {
        switch item.mode {
        case .reps: return [.reps, .weight]
        case .time:
            // A stretch or yoga hold without weight: just the time (no empty "– kg" tile).
            let calm = (item.kind ?? live.session?.kind)?.isFlow == true
            if usesBand { return [.seconds, .weight] }
            return calm && (set.effectiveWeight ?? 0) == 0 ? [.seconds] : [.seconds, .weight]
        case .distance: return [.meters, .seconds]
        }
    }

    private func text(for field: SetField) -> String {
        if field == .weight && usesBand { return band?.label ?? set.effectiveLoad ?? "–" }
        if field == .weight && isBodyWeight { return "BW" }
        guard let value = set.value(field, inSession: true) else { return "–" }
        return field == .weight ? Format.number(live.unit.fromKilograms(value)) : Format.number(value)
    }

    /// A body-weight exercise without added weight: its weight is the body ("BW"), not a gap; + adds
    /// weight on top.
    private var isBodyWeight: Bool {
        guard (set.value(.weight, inSession: true) ?? 0) == 0 else { return false }
        let equipment = (item.equipment ?? "").lowercased()
        return equipment == "body only" || equipment.contains("bodyweight") || equipment.contains("body weight")
            || live.session?.kind == .bodyweight
    }

    private func caption(for field: SetField) -> String {
        switch field {
        case .reps: return "reps"
        case .weight: return usesBand ? "band" : (isBodyWeight ? "body weight" : live.unit.rawValue)
        case .seconds: return "sec"
        case .meters: return "m"
        case .rpe: return "RPE"
        }
    }

    private func accessibilityName(for field: SetField) -> String {
        switch field {
        case .reps: return "Reps"
        case .weight: return usesBand ? "Band" : (isBodyWeight ? "Added weight" : "Weight in \(live.unit == .kg ? "kilograms" : "pounds")")
        case .seconds: return "Seconds"
        case .meters: return "Meters"
        case .rpe: return "RPE"
        }
    }

    private func step(_ field: SetField, by steps: Int) {
        if field == .weight && usesBand {
            // Along the named scale only: colours and own bands have no order.
            if let next = steps > 0 ? band?.heavier : band?.lighter { useBand(next.text) }
            return
        }
        let size: Double
        switch field {
        case .weight: size = live.unit.toKilograms(live.unit.increment)
        case .seconds: size = 5
        case .meters: size = 50
        default: size = 1
        }
        // Computed from the stored set, so quick taps add up instead of overwriting each other.
        live.updateSet(set.id) { stored in
            let current = stored.value(field, inSession: true) ?? 0
            stored.setValue(field, max(0, current + Double(steps) * size), inSession: true)
        }
    }
}

/// "Can't finish? …" under the due set: a quiet bar with the caution colour on its icon only – help
/// on offer, not a warning. It carries the "lower the weight" tip when that one's turn has come.
struct CantFinishButton: View {
    let title: String
    var showsTip = true
    let action: () -> Void
    @Environment(\.liveTips) private var tips

    var body: some View {
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(Tone.cautionText)
            }
            .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.georgeSecondary(.rounded))
        .popoverTip(showsTip ? (tips?.currentTip as? GeorgeTips.LowerWeightTip) : nil)
    }
}

/// One number of the current set: − and + step it (sweaty hands, no drag that fights the page
/// swipe), a tap on the number opens the keypad.
struct ValueTile: View {
    let text: String
    let caption: String
    var accessibilityName: String = ""
    /// False: no − and + (a colour band has no next or previous one); a tap still opens the keypad.
    var canStep = true
    /// Values worth feeling (last time's, the best for the reps), written like `text`.
    var marks: [String] = []
    let onTap: () -> Void
    let onStep: (Int) -> Void
    /// The set's numbers are the biggest on the page: read from the bench.
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 44
    /// One more per − or + tap: each step clicks, a step onto a mark knocks.
    @State private var stepTick = 0

    var body: some View {
        // Read here, where `text` is already the stepped value.
        let feels = Haptics.enabled
        let onMark = marks.contains(text)
        HStack(spacing: 0) {
            if canStep { stepButton(-1, symbol: "minus") }
            Button(action: onTap) {
                VStack(spacing: 0) {
                    Text(text)
                        .font(.system(size: numberSize, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 68)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if canStep { stepButton(1, symbol: "plus") }
        }
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityName.isEmpty ? caption : accessibilityName)
        .accessibilityValue(text)
        .accessibilityHint(canStep ? "Swipe up or down to change, double-tap to type" : "Double-tap to change")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTap() }
        .accessibilityAdjustableAction { direction in
            guard canStep else { return }
            switch direction {
            case .increment: onStep(1)
            case .decrement: onStep(-1)
            @unknown default: break
            }
        }
        .sensoryFeedback(.selection, trigger: stepTick) { _, _ in feels && !onMark }
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.9), trigger: stepTick) { _, _ in feels && onMark }
    }

    private func stepButton(_ steps: Int, symbol: String) -> some View {
        Button {
            onStep(steps)
            stepTick += 1
        } label: {
            Image(systemName: symbol)
                .font(.headline.weight(.bold))
                .frame(width: 48, height: 68)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The steppers are quiet: the accent is the Start/Done button's.
        .foregroundStyle(Ink.primary)
        .buttonRepeatBehavior(.enabled)
    }
}

// MARK: - Supersets

/// A superset/circuit as one board: exercises side by side, one row per round. With three or more
/// exercises on a narrow screen the round that is due lists them one under the other.
struct SupersetCard: View {
    let block: WorkoutBlock
    let letter: String

    /// The rounds done before the due one, folded into one line until tapped.
    @State private var showsDoneRounds = false
    /// The rounds after the next one, folded into "+2 more rounds" until tapped.
    @State private var showsLaterRounds = false
    @Environment(LiveWorkoutController.self) private var live
    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.liveActions) private var actions
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    /// Three or more exercises on a narrow screen: the round that is due is stacked.
    private var stacksCurrentRound: Bool {
        #if os(iOS)
        return block.items.count >= 3 && sizeClass == .compact
        #else
        return false
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            matchSetsButton
            HStack(alignment: .top, spacing: 10) {
                ForEach(Array(block.items.enumerated()), id: \.element.id) { index, item in
                    VStack(spacing: 6) {
                        ExerciseThumb(urls: library.imageURLs(for: item), symbol: (item.kind ?? .gym).symbol, tint: .accentColor, size: 56)
                            .contextMenu {
                                if !item.isComplete {
                                    Button { actions.swap(item.id) } label: { Label("Swap Exercise…", systemImage: "arrow.triangle.swap") }
                                }
                            }
                        GroupLetterCapsule(text: "\(letter)\(index + 1)")
                        Text(item.name)
                            .font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            roundsBoard
            HStack {
                ForEach(block.items) { item in
                    Button {
                        live.edit { $0.addSet(to: item.id) }
                    } label: {
                        Label("Set", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.georgeSecondary(.rounded))
                }
            }
        }
        .padding(.top, 10)
    }

    /// The rounds. With a set of this block due: the rounds done fold into one line, the due round
    /// shows in full (arrows in the order they're done, NOW on the due cell, its numbers under it),
    /// the next one in its quiet open cells (not dimmed: its targets and best stay readable) and the
    /// rest fold into "+2 more rounds" – the due round is on screen without scrolling. Otherwise
    /// every round shows.
    @ViewBuilder
    private var roundsBoard: some View {
        let rows = rounds
        if let due = rows.firstIndex(where: isDueRound) {
            let doneBefore = rows.indices.filter { $0 < due && isClosed(rows[$0]) }
            let openBefore = rows.indices.filter { $0 < due && !isClosed(rows[$0]) }
            if !doneBefore.isEmpty {
                doneSummary(doneBefore.map { rows[$0] })
                if showsDoneRounds {
                    ForEach(doneBefore, id: \.self) { index in
                        roundView(rows[index], isDue: false)
                    }
                }
            }
            ForEach(openBefore, id: \.self) { index in
                roundView(rows[index], isDue: false)
            }
            roundView(rows[due], isDue: true)
            if rows.indices.contains(due + 1) {
                roundView(rows[due + 1], isDue: false)
            }
            let later = Array(rows.indices.filter { $0 > due + 1 })
            if !later.isEmpty {
                if showsLaterRounds {
                    ForEach(later, id: \.self) { index in
                        roundView(rows[index], isDue: false)
                    }
                } else {
                    Button {
                        withAnimation(.snappy) { showsLaterRounds = true }
                    } label: {
                        Label("+\(later.count) more \(later.count == 1 ? "round" : "rounds")", systemImage: "chevron.down")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Ink.secondary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        } else {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, slots in
                roundView(slots, isDue: false)
            }
        }
    }

    private func roundView(_ slots: [WorkoutContent.RoundSlot], isDue: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // Warm-ups come first as a lead-in (round -1), then the rounds.
            Text(roundTitle(slots))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Ink.secondary)
            if isDue && stacksCurrentRound {
                VStack(spacing: 6) {
                    ForEach(Array(block.items.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 8) {
                            Text("\(letter)\(index + 1)")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(Color.accentColor)
                                .frame(minWidth: 24, alignment: .leading)
                            Text(item.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            cells(of: item, in: slots)
                                .frame(maxWidth: 170)
                        }
                    }
                }
            } else {
                HStack(spacing: isDue ? 4 : 10) {
                    ForEach(Array(block.items.enumerated()), id: \.element.id) { index, item in
                        // The due round reads in the order it's done: A1 → A2.
                        if isDue && index > 0 {
                            Image(systemName: "arrow.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Ink.secondary)
                                .accessibilityHidden(true)
                        }
                        cells(of: item, in: slots)
                    }
                }
            }
            // What's due is edited right under its round, not at the bottom of the board.
            if isDue, let current = currentItemInBlock, let set = live.currentSet {
                nowTiles(current, set)
            }
        }
    }

    /// "Rounds 1–2 · A1 15 × 16 kg · A2 20": the rounds done, with the last one's numbers. A tap
    /// unfolds them.
    private func doneSummary(_ rows: [[WorkoutContent.RoundSlot]]) -> some View {
        Button {
            withAnimation(.snappy) { showsDoneRounds.toggle() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.accentColor)
                Text(summaryText(rows))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Image(systemName: showsDoneRounds ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Ink.secondary)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(showsDoneRounds ? "Folds the rounds done" : "Shows the rounds done")
    }

    private func summaryText(_ rows: [[WorkoutContent.RoundSlot]]) -> String {
        let numbers = rows.compactMap { $0.first?.round }.filter { $0 >= 0 }.map { $0 + 1 }
        let hasWarmup = rows.contains { $0.first?.round ?? 0 < 0 }
        var title: String
        if let low = numbers.min(), let high = numbers.max() {
            title = low == high ? "Round \(low)" : "Rounds \(low)–\(high)"
            if hasWarmup { title = "Warm-up, " + title.lowercased() }
        } else {
            title = "Warm-up"
        }
        let last = (rows.last ?? []).filter { $0.follower == 0 && block.items.indices.contains($0.itemIndex) }.compactMap { slot -> String? in
            let item = block.items[slot.itemIndex]
            guard item.sets.indices.contains(slot.setIndex) else { return nil }
            let label = item.sets[slot.setIndex].label(mode: item.mode, unit: live.unit)
            return "\(letter)\(slot.itemIndex + 1) \(label)"
        }
        return ([title] + last).joined(separator: " · ")
    }

    private func isDueRound(_ slots: [WorkoutContent.RoundSlot]) -> Bool {
        guard let current = live.currentSet?.id else { return false }
        return slots.contains { slot in
            block.items.indices.contains(slot.itemIndex) && block.items[slot.itemIndex].sets.indices.contains(slot.setIndex)
                && block.items[slot.itemIndex].sets[slot.setIndex].id == current
        }
    }

    /// Every set of the round is done, skipped or stopped.
    private func isClosed(_ slots: [WorkoutContent.RoundSlot]) -> Bool {
        slots.allSatisfy { slot in
            block.items.indices.contains(slot.itemIndex) && block.items[slot.itemIndex].sets.indices.contains(slot.setIndex)
                && block.items[slot.itemIndex].sets[slot.setIndex].isClosed
        }
    }

    /// A round's sets of one exercise (a set and its drop sets), or a dash when it has none.
    @ViewBuilder
    private func cells(of item: WorkoutItem, in slots: [WorkoutContent.RoundSlot]) -> some View {
        let found = slots.filter { block.items.indices.contains($0.itemIndex) && block.items[$0.itemIndex].id == item.id }
        if found.isEmpty {
            Text("—")
                .frame(maxWidth: .infinity, minHeight: 56)
                .foregroundStyle(Ink.tertiary)
                .background(Color.secondary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else {
            VStack(spacing: 4) {
                ForEach(found.filter { item.sets.indices.contains($0.setIndex) }, id: \.setIndex) { slot in
                    let set = item.sets[slot.setIndex]
                    SupersetCell(item: item, set: set, isCurrent: set.id == live.currentSet?.id)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: block.style.symbol)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 0) {
                if let section = block.section?.trimmingCharacters(in: .whitespaces), !section.isEmpty {
                    Text(section.uppercased())
                        .font(.caption.weight(.heavy))
                        .tracking(1)
                        .foregroundStyle(Ink.secondary)
                }
                Text("\(block.style.displayName) \(letter)")
                    .font(.title2.weight(.bold))
                Text(roundText)
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
            }
            Spacer()
        }
    }

    /// The exercises have different set counts: one tap evens them out (a full-width bar under the
    /// header, quieter than the coach bar's primary).
    @ViewBuilder
    private var matchSetsButton: some View {
        if block.setCountsDiffer {
            Button {
                withAnimation(.snappy) { live.edit { $0.matchSetCounts(blockID: block.id) } }
                Haptics.success()
            } label: {
                Label("Match sets", systemImage: "equal.square")
            }
            .buttonStyle(.georgeSecondary(.rounded, prominent: true))
        }
    }

    /// Rounds count working sets only: warm-ups are a lead-in, a drop set stays in its round, and an
    /// exercise swapped mid-workout continues the rounds of the one it replaced.
    private var roundText: String {
        let total = block.maxSetCount
        if block.setCountsDiffer {
            return block.laneRoundCounts.map { String($0) }.joined(separator: " · ") + " sets – tap Match sets to even them out"
        }
        guard let round = block.firstOpenRound else { return "All \(total) rounds done" }
        if round == 0 && block.hasOpenWarmup { return "Warm-up, then \(total) rounds" }
        return "Round \(min(round + 1, max(total, 1))) of \(total)"
    }

    private func roundTitle(_ slots: [WorkoutContent.RoundSlot]) -> String {
        guard let round = slots.first?.round else { return "" }
        return round < 0 ? "Warm-up" : "Round \(round + 1)"
    }

    private var currentItemInBlock: WorkoutItem? {
        guard let current = live.currentItem, block.items.contains(where: { $0.id == current.id }) else { return nil }
        return current
    }

    /// Rounds as the plan runs them (drop sets with their set, a swapped exercise continuing its round).
    private var rounds: [[WorkoutContent.RoundSlot]] {
        guard let index = live.content.blocks.firstIndex(where: { $0.id == block.id }) else { return [] }
        return live.content.roundGrid(ofBlock: index)
    }

    private func nowTiles(_ current: WorkoutItem, _ set: WorkoutSet) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let index = block.items.firstIndex(where: { $0.id == current.id }) {
                    GroupLetterCapsule(text: "\(letter)\(index + 1)")
                }
                Text(current.name)
                    .font(.headline)
                    .lineLimit(2)
            }
            if let notes = current.notes, !notes.isEmpty {
                Text(notes)
                    .font(.caption)
                    .italic()
                    .foregroundStyle(Ink.secondary)
            }
            // A timed exercise of the round runs on its dial; the band in use can change here too.
            if current.mode == .time {
                TimedSetDial(item: current, set: set)
            }
            StationChips(item: current, offersWarmups: false)
            ValueTiles(item: current, set: set)
            // A band exercise goes to a lighter band (in `ValueTiles`), never to fewer kilograms.
            if !current.usesBand(workoutKind: live.session?.kind), (set.effectiveWeight ?? 0) > 0,
               live.phase == .working || !CoachPrefs.startButton {
                CantFinishButton(title: "Can't finish? Lower the weight") {
                    actions.dropWeight(set.id, current.id)
                }
            }
        }
        .padding(.top, 4)
        .id("now-\(block.id)")
    }
}

struct SupersetCell: View {
    let item: WorkoutItem
    let set: WorkoutSet
    let isCurrent: Bool
    @Environment(LiveWorkoutController.self) private var live
    @Environment(GeorgeStore.self) private var store
    @Environment(\.liveActions) private var actions
    /// Mac: the keypad, as a popover on the cell.
    @State private var pad: ValuePadRequest?

    private func openPad() {
        let field: SetField = item.mode == .reps ? .reps : (item.mode == .time ? .seconds : .meters)
        #if os(macOS)
        pad = ValuePadRequest(setID: set.id, itemID: item.id, field: field)
        #else
        actions.editValue(set.id, item.id, field)
        #endif
    }

    /// The best weight for the set's reps on an open working set – the same rule as
    /// `LiveExerciseCard.best(for:)` and `LiveSetRow.bestLine`, so sets in supersets and circuits show
    /// it too. Long: "Best for 8 reps: 60 kg". Short, for a narrow cell: "Best 60 kg" (the set label
    /// above has the reps), so the weight is never the part that's cut off.
    private var bestText: (long: String, short: String)? {
        guard item.isExerciseItem, item.mode == .reps, !set.isClosed, set.kind != .warmup,
              !item.usesBand(workoutKind: live.session?.kind), let reps = set.targetRepsValue,
              let best = PreviousPerformanceCache.shared.best(for: item.exerciseKey, reps: reps, store: store) else { return nil }
        let weight = Format.weight(best.weightKg, unit: live.unit)
        let short = best.reps > reps ? "Best \(weight) × \(best.reps)" : "Best \(weight)"
        return (long: best.label(forReps: reps, unit: live.unit), short: short)
    }

    private func bestLabel(_ text: String) -> some View {
        Label(text, systemImage: "trophy")
            .font(.caption2)
            .foregroundStyle(Ink.secondary)
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    var body: some View {
        let best = bestText
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                if isCurrent && !set.isDone {
                    // During the rest it's what's up next, as on a straight set's card and the coach bar.
                    Text(live.phase == .resting ? GlanceCopy.upNext : "NOW")
                        .font(.caption2.weight(.heavy))
                        .tracking(1)
                        .foregroundStyle(live.phase == .resting ? Ink.secondary : Ink.primary)
                }
                Text(set.label(mode: item.mode, unit: live.unit))
                    .font(.subheadline.weight(isCurrent ? .bold : .medium))
                    .monospacedDigit()
                    // One line when the best line sits under it, so the cell keeps its 56-pt height.
                    .lineLimit(best == nil ? 2 : 1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(set.isDone || isCurrent ? Ink.primary : Ink.secondary)
                if let best {
                    // The full line where it fits; two or three exercises side by side get the short one.
                    ViewThatFits(in: .horizontal) {
                        bestLabel(best.long)
                        bestLabel(best.short)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { openPad() }
            .modifier(ValuePadPopover(request: $pad))
            Button {
                live.toggleSet(set.id)
            } label: {
                Image(systemName: set.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title)
                    // Muted while the coach bar's Start is the one accent, like a straight set's tick.
                    .foregroundStyle(set.isDone ? Color.accentColor
                                     : (isCurrent ? (live.primaryIsStart ? Color.primary.opacity(0.35) : Color.accentColor) : Color.secondary.opacity(0.5)))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.name), \(set.kind == .drop ? "drop set" : "set \(item.displayIndex(of: set))"), \(set.label(mode: item.mode, unit: live.unit))")
            .accessibilityValue(set.isDone ? "Done" : (isCurrent ? "Due now" : "Open"))
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 56)
        // The due cell is the card colour with a quiet outline, like a straight set's: the accent is
        // Start's and the done ticks'.
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(set.isDone ? Color.accentColor.opacity(0.1) : (isCurrent ? Ground.card : Color.secondary.opacity(0.06)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isCurrent && !set.isDone ? Color.primary.opacity(0.25) : Color.clear, lineWidth: 1.5)
        )
        .onLongPressGesture(minimumDuration: 0.35) {
            actions.editSet(set.id, item.id)
        }
        .animation(.snappy, value: set.isDone)
    }
}

// MARK: - Strip, rest, timer

/// Every exercise as a chip with its progress – tap to look. The exercise that's due carries an
/// inverted number (the accent stays the coach bar's Start and the done ticks), the one you're
/// looking at a highlight and an outline.
struct ExerciseStrip: View {
    @Environment(LiveWorkoutController.self) private var live

    var body: some View {
        let items = live.content.allItems
        let focused = live.focusedItem?.id
        let due = live.currentItem?.id
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        let isFocused = item.id == focused
                        let isDue = item.id == due
                        Button {
                            withAnimation(.snappy) { live.view(itemID: item.id) }
                            Haptics.selection()
                        } label: {
                            HStack(spacing: 6) {
                                ZStack {
                                    Circle().fill(item.isComplete ? Color.accentColor : (isDue ? Tone.selected : Color.secondary.opacity(0.18)))
                                    if item.isComplete {
                                        Image(systemName: "checkmark").font(.caption2.weight(.heavy)).foregroundStyle(Tone.onAccent)
                                    } else {
                                        Text("\(index + 1)").font(.caption2.weight(.bold)).foregroundStyle(isDue ? Tone.selectedLabel : Ink.secondary)
                                    }
                                }
                                .frame(width: 22, height: 22)
                                // A cardio phase by its phase ("Hard"), not the machine every phase shares.
                                Text(item.displayName)
                                    .font(.caption.weight(isFocused || isDue ? .semibold : .regular))
                                    .lineLimit(1)
                                Text("\(item.completedSets)/\(item.sets.count)")
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(Ink.secondary)
                            }
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            // Chips keep their whole name up to 280 pt; the width doesn't change with focus,
                            // so scrolling to the focused chip never aims at a moving layout.
                            .frame(maxWidth: 280)
                            .background(Capsule().fill(isFocused ? Color.primary.opacity(0.1) : Color.secondary.opacity(0.08)))
                            // One outline: the chip being looked at.
                            .overlay(Capsule().strokeBorder(isFocused ? Color.primary.opacity(0.3) : Color.clear, lineWidth: 1))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(item.displayName), \(item.completedSets) of \(item.sets.count) sets\(isDue ? ", due now" : "")\(item.isComplete ? ", done" : "")")
                        .id(item.id)
                    }
                }
                .padding(.vertical, 2)
            }
            // The strip runs to the screen's edges; its first and last chips line up with the page margin.
            .contentMargins(.horizontal, 16, for: .scrollContent)
            // Shown again (or for the first time): the exercise on the page is in view.
            // One runloop later, once the chips are laid out.
            .onAppear {
                if let focused { DispatchQueue.main.async { proxy.scrollTo(focused, anchor: .center) } }
            }
            .onChange(of: focused) { _, id in
                guard let id else { return }
                DispatchQueue.main.async { withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) } }
            }
        }
    }
}

/// Stretches, yoga and mobility: how to get into the position, visible right away (not folded
/// away), with a checked how-to page with photos or video and a video search.
struct HowToCard: View {
    let exercise: LibraryExercise
    let item: WorkoutItem
    /// The user's own video links for this exercise (Exercise Library).
    var userLinks: [String] = []
    @Environment(\.liveActions) private var actions
    @Environment(LiveWorkoutController.self) private var live
    @AppStorage("live.howToCollapsed") private var collapsed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.snappy) { collapsed.toggle() }
            } label: {
                HStack {
                    Label("How to", systemImage: "figure.mind.and.body")
                        .font(.subheadline.weight(.bold))
                    Spacer()
                    Image(systemName: collapsed ? "chevron.down" : "chevron.up")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Ink.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(collapsed ? "Shows the steps" : "Hides the steps")
            if !collapsed {
                ForEach(Array(exercise.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(index + 1)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Ink.secondary)
                            .frame(minWidth: 18)
                        Text(step)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let caution = exercise.caution {
                    Label(caution, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(Tone.cautionText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(exercise.references, id: \.url) { reference in
                            Button {
                                if let url = URL(string: reference.url) { actions.tutorial(url) }
                            } label: {
                                Label("Photos · \(reference.site)", systemImage: "photo.on.rectangle.angled")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.georgeSecondary(.rounded))
                        }
                        Button {
                            let own = (item.links.first ?? userLinks.first).flatMap(URL.init(string:))
                            if let link = own ?? TutorialLinks.youtubeSearch(for: exercise.name, kind: exercise.kind) {
                                actions.tutorial(link)
                            }
                        } label: {
                            Label {
                                Text("Video")
                            } icon: {
                                Image(systemName: "play.rectangle.fill")
                                    .foregroundStyle(Ink.secondary)
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.georgeSecondary(.rounded))
                    }
                }
                // Edge to edge inside the card and clipped at its edges: a cut-off button says more follow.
                .contentMargins(.horizontal, 12, for: .scrollContent)
                .padding(.horizontal, -12)
            }
        }
        .padding(12)
        .background(Ground.card, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// Small helpers at the station: warm-up sets before heavy lifts, the band in use (for this set and
/// the open sets after it).
struct StationChips: View {
    let item: WorkoutItem
    /// False in a superset/circuit: warm-up sets belong before it, not between its rounds.
    var offersWarmups = true
    @Environment(LiveWorkoutController.self) private var live

    var body: some View {
        let warmups = canAddWarmups
        let band = isBand
        if warmups || band {
            HStack(spacing: 8) {
                if warmups {
                    Button {
                        live.addWarmups(to: item.id)
                    } label: {
                        // Not the flame: that's the streak's and the momentum's.
                        Label("Add warm-up sets", systemImage: "thermometer.medium")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.georgeSecondary(.rounded))
                    .accessibilityHint("Empty bar, then 50, 70 and 85 percent of your top weight")
                }
                if band {
                    Menu {
                        Section("Level") {
                            ForEach(BandLevel.named, id: \.label) { level in
                                Button(level.text) { setBand(level.text) }
                            }
                        }
                        Section("Colour") {
                            ForEach(BandLevel.colours, id: \.label) { level in
                                Button(level.text) { setBand(level.text) }
                            }
                        }
                        Button("No band") { setBand(nil) }
                    } label: {
                        // Drawn like `.georgeSecondary(.rounded)` – a menu's label doesn't take every
                        // button style.
                        let corners = RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
                        Label("Band: \(currentBand.map { BandLevel.parse($0)?.label ?? $0 } ?? "choose")", systemImage: "circle.dashed")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Ink.primary)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(corners.fill(Ground.raised))
                            .overlay(corners.strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
                            .contentShape(corners)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .accessibilityHint("Changes the band for this set and the open sets after it")
                }
            }
        }
    }

    private var canAddWarmups: Bool {
        offersWarmups && item.mode == .reps && item.completedSets == 0 && !item.sets.contains { $0.kind == .warmup }
            && (item.sets.compactMap(\.effectiveWeight).max() ?? 0) >= 40
    }

    private var isBand: Bool {
        item.usesBand(workoutKind: live.session?.kind)
    }

    /// The band of the set that is due (else the first open one, else the last).
    private var currentBand: String? {
        let due = item.sets.first { $0.id == live.currentSet?.id }
        return (due ?? item.sets.first { !$0.isClosed } ?? item.sets.last)?.effectiveLoad
    }

    /// The band really used (`setLoad`) for the set that is due and the open sets after it – or every
    /// open set when this exercise isn't due.
    private func setBand(_ band: String?) {
        let dueID = live.currentSet?.id
        let from = item.sets.firstIndex { $0.id == dueID } ?? 0
        live.edit { content in
            for set in item.sets[from...] where !set.isClosed {
                content.setLoad(band, setID: set.id)
            }
        }
        Haptics.tap()
    }
}

/// "Bench Press · set 2 of 4 done · Undo" for a few seconds after each tick.
struct UndoTickPill: View {
    let tick: LiveWorkoutController.UndoableTick
    @Environment(LiveWorkoutController.self) private var live

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(tick.text)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            LiveUndoButton(text: tick.text) { live.undoLastTick() }
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .glassEffect(.regular, in: Capsule())
        .accessibilityElement(children: .contain)
    }
}

/// Once, in the first live workout: the voice coach speaks out loud – keep it, headphones only, or off.
struct VoiceIntroBanner: View {
    @AppStorage(Prefs.voiceBannerSeen) private var seen = false
    @AppStorage(Prefs.voiceCoach) private var voiceOn = true
    @AppStorage(Prefs.voiceRoute) private var route = VoiceRoute.everywhere.rawValue

    var body: some View {
        if !seen && voiceOn && !LaunchOptions.current.isDemo {
            VStack(alignment: .leading, spacing: 8) {
                Label("The voice coach speaks out loud – also on the phone's speaker.", systemImage: "speaker.wave.2.fill")
                    .font(.subheadline.weight(.medium))
                // The coach bar keeps the one accent fill: the choice that keeps things as they are
                // is the accent label. Capsules, so "Headphones only" fits beside the others.
                HStack(spacing: 8) {
                    Button("Keep") { seen = true }
                        .buttonStyle(.georgeSecondary(prominent: true))
                    Button("Headphones only") {
                        route = VoiceRoute.headphones.rawValue
                        seen = true
                    }
                    .buttonStyle(.georgeSecondary)
                    Button("Off") {
                        voiceOn = false
                        seen = true
                    }
                    .buttonStyle(.georgeSecondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

/// Full editor over the running workout.
struct LiveEditSheet: View {
    @Environment(LiveWorkoutController.self) private var live
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var editor = EditorState()
    @State private var showReorder = false

    var body: some View {
        let binding = Binding(get: { live.content }, set: { live.replaceContent($0) })
        NavigationStack {
            GroundedList {
                WorkoutEditorSections(
                    content: binding,
                    mode: .session(isLive: true),
                    defaultKind: live.session?.kind ?? .gym,
                    onToggleSet: { (setID: UUID) in live.toggleSet(setID) },
                    state: editor,
                    // The workout's own colour, as on its page (never the accent).
                    tint: live.session.map { Color(hex: $0.displayColorHex) }
                )
            }
            .groupedList()
            .workoutEditorSheets(content: binding, mode: .session(isLive: true), defaultKind: live.session?.kind ?? .gym, state: editor,
                                 onToggleSet: { (setID: UUID) in live.toggleSet(setID) })
            .toasts(toasts, bottomPadding: 24)
            .navigationTitle("Edit Workout")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { showReorder = true } label: { Label("Reorder", systemImage: "arrow.up.arrow.down") }
                }
            }
            .sheet(isPresented: $showReorder) {
                ReorderBlocksSheet(content: binding)
            }
        }
        // An exercise's page would open in the main window behind live mode (unseen): not offered here.
        .environment(\.opensExerciseDetails, false)
        .macSheet(width: 600, height: 700)
    }
}

/// Identifiable wrapper for a sheet keyed by an exercise id.
struct URLItemID: Identifiable {
    let id: UUID
}

/// An empty workout (started without a template, a tennis match, a run): add exercises, take a
/// ready-made routine's moves, or just let the clock run and finish.
struct EmptyLiveWorkout: View {
    let onAdd: () -> Void
    @Environment(LiveWorkoutController.self) private var live
    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("What are you doing today?")
                    .font(.title2.weight(.bold))
                // Adding exercises is the bottom bar's Add Exercise – one way, not a card that repeats it.
                Menu {
                    ForEach(RoutineLibrary.all) { routine in
                        Button {
                            let moves = routine.content(using: library.catalog)
                            live.edit { $0.append(items: moves.allItems, asGroup: false) }
                        } label: {
                            Label(routine.name, systemImage: routine.symbol)
                        }
                    }
                } label: {
                    row("figure.yoga", "Use a stretch or yoga routine", "Its moves come into this workout")
                }
                .buttonStyle(.plain)
                // The row's own chevron is the one indicator (the Mac would add its pop-up arrow).
                .menuIndicator(.hidden)
                // A note, not another card: there's nothing to tap – the clock runs already.
                Label("Just tracking the time? Tennis, a run, a class: the clock runs – tap Finish when you're done.", systemImage: "stopwatch")
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
            }
            .padding()
        }
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Ink.secondary)
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Ink.primary)
                Text(detail).font(.subheadline).foregroundStyle(Ink.secondary)
            }
            Spacer(minLength: 0)
            // The row is a menu: it opens a choice of routines.
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Ink.secondary)
                .accessibilityHidden(true)
        }
        .padding(14)
        .background(Ground.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}
