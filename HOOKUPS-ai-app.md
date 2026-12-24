# Hookups for the ai-app lane (George AI in the app)

Everything below goes into files this lane must not edit. The lane's own code is complete without
it, but nothing reaches the screen until these lines are in. All snippets are Swift 5 mode, iOS and
macOS only (nothing in `App/Sources` runs on the watch).

The lane depends on the score-app lane's `SisterData` and `FitnessScoreModel` (App/Sources/Services).
They are not on this branch; `GeorgeAIModel` is coded against the shared contract signatures.

## What the lane added

New files:

- `App/Sources/AI/GeorgeAIModel.swift` – the model (one `AIService`, switches, chats, streaming,
  routes, demo, `CoachDemoTransport`, `CoachAnalyticsCache`).
- `App/Sources/AI/GeorgeToolbox.swift` – answers every GeorgeAI tool; the brief (`brief(for:…)`).
- `App/Sources/AI/CoachChatFiles.swift` – chats as device-only files (Application Support/George/Chats,
  excluded from backup, file protection on iOS).
- `App/Sources/AI/CoachApply.swift` – Add on a card (import, tutorial, memory, coach rules), one Undo each.
- `App/Sources/AI/CoachChatView.swift` – the chat, `CoachChatSheet`, `CoachChatPresenter`, chats list.
- `App/Sources/AI/CoachCards.swift` – `CoachProposalCard`, `CoachReviewCard`, `CoachReviewContent`.
- `App/Sources/AI/CoachEntryPoints.swift` – `CoachTodayCard`, `CoachToolbarButton`.
- `App/Sources/AI/LiveCoachAI.swift` – live coaching (route `.live`, 12 s, ≤ 6 automatic cues).
- `App/Sources/Views/Live/LiveAskViews.swift` – `LiveAskSheet`, `LiveCoachLineCard`.
- `App/Sources/Views/Settings/GeorgeAISettingsView.swift` – Settings → George AI (+ `GeorgeAISettingsSheet`).

Edited (owned by this lane): `Services/LiveWorkoutController.swift` (the `aiCoach` hook),
`Views/Live/LiveWorkoutView.swift` (Ask George button, menu item, sheet, `ask` demo request,
tutorial entries, saved tutorial in the how-to), `Views/Live/LiveNoticeSlot.swift` (`.coach` notice),
`Views/Live/FinishViews.swift` (`GeorgeReviewCard`), `Views/Live/FinishCelebrationView.swift` (the
card in `resultCards`), `Views/Library/ExerciseLibraryView.swift` ("Your Tutorial" section),
`Views/Create/CreateSheet.swift` ("Build with George").

Every view finds the model with `@Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?`,
so a missing `.environment(georgeAI)` hides the AI parts instead of crashing.

## 1. App/Sources/GeorgeApp.swift

State, next to the other `@State` lines (anchor: `@State private var router: Router`):

```swift
    @State private var georgeAI: GeorgeAIModel
```

In `init()`, after the score lane has made `fitness: FitnessScoreModel` and `sisters: SisterData`
(HOOKUPS-score-app.md 1c; anchor: right after its `if !isDemo { sisters.startObserving(); fitness.start() }`):

```swift
        // George AI: the coach chat, live coaching and reviews (iPhone, iPad, Mac – never the watch).
        let georgeAI = GeorgeAIModel(store: store, library: library, health: health, scores: fitness, sisters: sisters,
                                     demo: LaunchOptions.current.isDemo)
        // Live mode tells the coach about each ticked set – also when the tick comes from the watch.
        georgeAI.live.attach(to: live)
        _georgeAI = State(initialValue: georgeAI)
```

Environment – add one line to each of the three chains, right after `.environment(router)`:

1. `WindowGroup(id: "main") { RootView() … }`
2. macOS `Window("Workout", id: LiveWindow.id) { LiveWindowRoot() … }`
3. macOS `Settings { NavigationStack { SettingsView() } … }`

```swift
                .environment(georgeAI)
```

(The score lane adds `.environment(sisters)` / `.environment(fitness)` there too; order doesn't matter.)

## 2. App/Sources/Views/Root/RootView.swift

### The chat sheet (iPhone, iPad and Mac)

Anchor: the root's `.sheet(isPresented: $router.showImport) { NavigationStack { ImportView() } }`
(around line 1069). Add right before it:

```swift
            // George AI's chat (Create → Build with George, Today, the coach card, demo screens).
            .modifier(CoachChatPresenter())
```

`CoachChatPresenter` also opens the demo screens `coach`, `coach-empty` and `ai-settings` by itself,
so `applyLaunchOptions` needs no case for them.

### Mac sidebar item "Coach"

`enum SidebarItem` – add after `case today`:

```swift
    case coach
```

`isDashboard` – add `.coach` to the list (`case .today, .coach, .muscles, .stats, .energy, .streak: return true`).

`func show(_ item: SidebarItem)`, iOS branch (anchor `case .today: select(.today)`):

```swift
        case .coach: select(.today)   // iPhone/iPad open the coach as a sheet (GeorgeAIModel.present)
```

`struct ScreenView` (anchor `case .today:\n            TodayView()`):

```swift
        case .coach:
            CoachChatView(route: .chat, inSheet: false)
```

No other switch needs it (`emptyMessage` has a `default:`; the compiler names any it misses).

### Demo screens in `Router.applyLaunchOptions`

Anchor `case "live-drop", "live-swap":` – becomes:

```swift
        case "live-drop", "live-swap", "live-ask", "live-ask-sheet":
            if let template = store.suggestedTemplate(in: store.activeProgram) {
                live.start(template: template)
                let screen = launch.screen ?? ""
                let requests = ["live-drop": "drop", "live-ask": "ask", "live-ask-sheet": "ask-sheet"]
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_400_000_000)
                    live.demoSheetRequest = requests[screen] ?? "swap"
                }
            }
```

(`ask`: George's demo answer line above the coach bar; `ask-sheet`: the Ask George sheet.)

Anchor `case "finish":` – becomes `case "finish", "finish-review":` (the body stays; the finish
screen's `GeorgeReviewCard` writes the demo review by itself on `finish-review`).

### Optional: ⌘J on the Mac

In the app's `Commands` (where "Create…" lives), a menu item:

```swift
            Button("Ask George…") { router.show(.coach) }
                .keyboardShortcut("j", modifiers: .command)
```

## 3. App/Sources/Views/Root/SidebarView.swift

Anchor: the first `Section { row(.today, title: "Today", symbol: "sun.max.fill", count: nil) }` – add
a second row in it:

```swift
                row(.coach, title: "Coach", symbol: "sparkles", count: nil)
```

## 4. App/Sources/Views/Settings/SettingsView.swift

A property next to the other `@Environment` lines:

```swift
    @Environment(GeorgeAIModel.self) private var georgeAI: GeorgeAIModel?
```

Anchor: the Section with `NavigationLink { SmartTrainerView() } label: { SettingsIndexRow(title: "Smart Trainer", …) }`.
Add right after that NavigationLink:

```swift
                NavigationLink { GeorgeAISettingsView() } label: {
                    SettingsIndexRow(title: "George AI", symbol: "bubble.left.and.text.bubble.right",
                                     value: georgeAI.map { $0.isReady ? "On" : ($0.service.hasKey ? "Set up" : "Off") })
                }
```

## 5. App/Sources/Views/Home/TodayView.swift (and TodayCards.swift)

Toolbar (iOS block, anchor `ToolbarItem(placement: .georgeTrailing) { Button { router.showCreate = true } …`),
add before it:

```swift
            ToolbarItem(placement: .georgeTrailing) {
                CoachToolbarButton()
            }
```

Card: in both layouts, after `WeekAgendaCard` (wide: after `WeekAgendaCard(expanded: true).reveal(1)`,
narrow: after `WeekAgendaCard().reveal(1)`):

```swift
                            CoachTodayCard().reveal(2)
```

`CoachTodayCard` hides itself without the model. If Today feels full, keep only the toolbar button.

What's new (`WhatsNewCard` in TodayCards.swift), if the integration lane lists 2.0 news there:

> **Ask George.** Chat with George about your training on your own Anthropic key – it builds
> workouts you add with one tap, reviews your workouts and answers during a workout. Settings → George AI.

## 6. Tour (Views/Onboarding/TourView.swift, GeorgeCore `GeorgeTour`)

No tour step. The hands-on tour edits a practice workout and checks each step offline; George AI
needs a key, the consent and the network, so a step there couldn't be done or checked. "What's new"
above covers existing users. (If the integration lane still wants one, it would be an
informational step with `since: 3`, `version = 3`, and no goal – the tour engine has no such step type today.)

## 7. Services/DemoData.swift

Nothing needed: `GeorgeAIModel(…, demo: true)` brings its own demo chat (GeorgeCore `demoChat`, the
workout card set back to waiting), demo answers and the demo review, never touches the network
(`CoachDemoTransport` throws `.offline`), uses its own UserDefaults suite and keychain-free identifiers,
and saves no chat files.

## 8. Config/ci.env – screenshots

Add to `SCREENSHOT_SCREENS`:

```
coach coach-empty ai-settings live-ask live-ask-sheet finish-review
```

- `coach` – the demo chat: a question, George's answer, the workout card with Add / Edit in Preview /
  Discard, and the review card.
- `coach-empty` – a new chat: George's hello and the four starter questions.
- `ai-settings` – Settings → George AI (demo: no key yet, so the key step shows first).
- `live-ask` – live mode with George's answer line above the coach bar (the demo answer).
- `live-ask-sheet` – live mode with the Ask George sheet up.
- `finish-review` – the finish screen with George's review card filled in.

## 9. PrivacyInfo.xcprivacy

No change needed:

- No tracking, no tracking domains.
- Nothing is collected by Binisoft. What is sent to Anthropic goes on the person's own key, only after
  the consent on that device – the same as Nina's Ask Nina (Nina's manifest lists no collected types
  either).
- The new device switches use UserDefaults (reason `CA92.1` is already declared).
- Chat files are read with `.fileSizeKey` only (no file-timestamp or disk-space APIs).

Already in place, no change: `BinisoftSharedKeychainGroup` in both Info.plists, `keychain-access-groups`
in both entitlements, `com.apple.security.network.client` on the Mac.

## 10. README.md

One line under the features list:

> **George AI** – chat with George about your training on your own Anthropic key: build workouts,
> reviews after a workout, tutorials, and one-line answers during a workout (docs/AI.md).

## 11. docs/AI.md (draft, plain words for the owner)

```markdown
# George AI – the coach chat

George AI lets you talk to George about your training. It runs on your own Anthropic API key: you pay
Anthropic directly for what you use, Binisoft never sees your key or your chats.

## Where it is

- **iPhone and iPad:** Today → the sparkles button at the top, or the "Ask George" card.
  Create (+) → **Build with George** opens the workout builder.
- **Mac:** the sidebar's **Coach** (⌘J), and Create → Build with George.
- **During a workout:** the sparkles button next to ⋯ (or ⋯ → Ask George…).
- **After a workout:** the finish screen's **George's review** card.
- **Exercises:** long-press the exercise picture in a workout, or open the exercise in the library →
  **Ask George for a Tutorial**.

Nothing of George AI runs on the Apple Watch.

## Setting it up

1. Open https://console.anthropic.com → API Keys → Create Key. Copy it.
2. In George: Settings → **George AI** → paste the key. The same key works in all Binisoft apps.
3. Turn on **Send data to Anthropic**. George shows exactly what is sent before you agree.
4. Choose a model from the list (George never picks one by itself).

## What George can do

- **Answer questions** about your workouts, progress, records and plan ("Why is my bench stuck?").
- **Build workouts and programs.** George shows a card; nothing changes until you tap **Add**.
  New workouts go into the program **George AI**. **Edit in Preview** opens the normal import
  preview so you can choose where it goes and see every change. Every Add can be undone from the
  message at the bottom.
- **Review a workout.** On the finish screen: wins, things to watch and what to change next time.
  Settings → George AI → **Review each workout** makes George write it by itself.
- **Tutorials.** Setup, steps, cues and common mistakes. **Save Tutorial** keeps it with the exercise
  (Exercise Library → Your Tutorial, and in the workout's how-to).
- **Remember things** you tell it ("my left knee doesn't like deep lunges") – it asks first.
  Settings → George AI → **What George remembers** lists them; swipe to delete.
- **Smart Trainer rules.** George can write coach rules; Add puts them into the Smart Trainer.

## During a workout

Tap the sparkles button and pick **Go heavier?**, **Swap this exercise**, **How long should I rest?**
or type a question. George answers in one line above the coach bar (and says it out loud when the
voice coach is on). If George suggests different weights or reps, a button shows the change – one tap
applies it, and it can be undone. If there's no answer within 12 seconds, nothing shows and the
workout goes on as usual.

**Automatic cues** (Settings → George AI → Live coaching) are all off at first. Turn on the ones
you want: after an exercise's last set, when a set is off the plan, or when your heart rate comes down
slowly (needs **Share Apple Health values**). At most 6 per workout.

## What is sent – and what isn't

Sent, only after you agreed on this device: your question, your workouts and plan in George, your
records, the reply language and what George remembers.

Only with their switch on (each switch is for this device only):

- **Share Apple Health values** (off at first): heart rate, energy burned, sleep and recovery.
- **Share Nina data:** your recent calories and protein from Nina.
- **Share Thalia goals and Planbasis:** your Thalia goals linked to George, and Thalia's Planbasis
  once Thalia shares it ("Thalia doesn't share your Planbasis yet" until then).

Never sent: photos, your partners' data, your Anthropic key to anyone but Anthropic. Under
Anthropic's terms, what is sent through the API isn't used to train its models.

## Your chats

Chats are kept on this device only – not in iCloud and not in device backups. Settings → George AI
→ Chats shows how many there are, and **Delete All Chats** removes them. A chat from an older
George opens read-only; **Continue in a New Chat** carries on from it.

## When something goes wrong

| What you see | What to do |
| --- | --- |
| "Add your Anthropic API key" | Settings → George AI → paste the key |
| The key was rejected / no credit | Check the key or add credit in the Claude Console |
| George stopped early | Tap **Continue** |
| The chat is full | Start a new chat (⋯ → New Chat) |
```
