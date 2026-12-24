# Hookups – score-app lane (fitness score in the app, Health, sisters, Thalia, Hera)

This lane does not touch the shared files. Below is every change they need, with the exact code and the
line it goes next to. Paths are relative to the repo root. Apply them in this order. Everything compiles
without them, except for runtime: **`FitnessScoreModel` and `SisterData` must be in the environment
before any of the new views shows** (step 1).

New in this lane (for orientation):

| File | What |
|---|---|
| `App/Sources/Services/SisterData.swift` | `SisterData` (contract): Nina, Hera, Thalia's Planbasis from the App Group, off the main thread; creates `<group>/George/` on the first read; Darwin + "became active" + new day. `SisterData(demo: true)` has made-up data with a Planbasis. |
| `App/Sources/Services/FitnessScoreModel.swift` | `FitnessScoreModel` (contract) + `FitnessScoreCache` (Application Support, excluded from backup) + Hera file (iOS) + George-only days for Thalia. `FitnessScoreModel.demo(...)`. |
| `App/Sources/Services/HealthKitManager+Fitness.swift` | `health.fitnessData()` → `FitnessScore.HealthData` (iOS; the Mac returns `.none`). |
| `App/Sources/Views/Stats/FitnessScoreCard.swift` | `FitnessScoreCard(onOpen:)`, `FitnessScoreCardPreview` (demo screen), `FitnessLook`, `FitnessSparkline`. |
| `App/Sources/Views/Stats/FitnessScoreDetail.swift` | `FitnessScoreDetailView`. |
| `App/Sources/Views/Stats/FitnessExplanationView.swift` | `FitnessExplanationView` ("How it's calculated"). |
| `App/Sources/Views/Stats/BodyInputsSheet.swift` | `BodyInputsSheet` (height, waist, body fat, sex). |
| `App/Sources/Views/Settings/FitnessScoreSettings.swift` | `FitnessScoreSettingsSection` (a `Section`). |
| Changed: `HealthKitManager.swift` (5 read types), `ThaliaExchange.swift` (effort, energy before, load, fitness days; `ThaliaSync.connect`), `Config/iOS/Info.plist` (Health usage text). |

---

## 1. `App/Sources/GeorgeApp.swift`

### 1a. State properties – after `@State private var thalia: ThaliaSync`

```swift
    /// What Nina, Hera and Thalia share on this device (App Group, read only; Hera's values are Health-derived).
    @State private var sisters: SisterData
    /// The fitness score: full (device-only) and George-only, the last 62 days.
    @State private var fitness: FitnessScoreModel
```

### 1b. `init()` – replace the line

```swift
        _muscles = State(initialValue: MuscleAnalytics(store: store, library: library, health: health))
```

with

```swift
        let muscles = MuscleAnalytics(store: store, library: library, health: health)
        _muscles = State(initialValue: muscles)
```

### 1c. `init()` – after `thalia.start()` (before the `AppLog.info("Launch …")` line)

```swift
        // Nina, Hera and Thalia's Planbasis (read only), and the fitness score. Demo: made-up data, nothing
        // read or written. The first read also creates <group>/George on iPhone, iPad and Mac.
        let isDemo = LaunchOptions.current.isDemo
        let sisters = SisterData(demo: isDemo)
        _sisters = State(initialValue: sisters)
        let fitness = FitnessScoreModel(store: store, health: health, sisters: sisters, demo: isDemo, mode: opened.mode)
        _fitness = State(initialValue: fitness)
        // Thalia's files: each workout's load (the muscle analytics' events) and the George-only score per day.
        thalia.connect(muscles: muscles, fitness: fitness)
        if !isDemo {
            sisters.startObserving()
            fitness.start()
        }
```

`ThaliaSync.connect` must come after `thalia.start()`, as above.

### 1d. The three environment chains

In **all three** chains (`WindowGroup` → `RootView()`, the Mac `Window("Workout")` → `LiveWindowRoot()`,
the Mac `Settings { … }`), add after `.environment(thalia)`:

```swift
                .environment(sisters)
                .environment(fitness)
```

(In the `Settings` scene the indentation is one level less: `            .environment(sisters)` /
`            .environment(fitness)`.)

### 1e. Go menu (optional, Mac/iPad keyboard) – in `GeorgeCommands`, after `goItem("Stretch & Yoga", "9", .routines)`

```swift
            goItem("Fitness Score", "0", .fitness)
```

Nothing else in `GeorgeApp` is needed: Health changes, workouts, settings, sister files, a new day and coming
back to the app all refresh the score by themselves (`FitnessScoreModel.start()`).

---

## 2. `App/Sources/Views/Root/RootView.swift` (Router)

### 2a. `enum SidebarItem` – after `case routines`

```swift
    /// The fitness score (Progress on iPhone/iPad; a dashboard on the Mac).
    case fitness
```

### 2b. `isDashboard` – replace

```swift
        case .today, .muscles, .stats, .energy, .streak: return true
```

with

```swift
        case .today, .muscles, .stats, .energy, .streak, .fitness: return true
```

### 2c. `show(_:)` (iOS branch) – replace

```swift
        case .stats, .streak, .muscles, .energy: select(.insights, path: [.screen(item)])
```

with

```swift
        case .stats, .streak, .muscles, .energy, .fitness: select(.insights, path: [.screen(item)])
```

### 2d. `ScreenView.body` – after

```swift
        case .energy:
            EnergyView()
```

add

```swift
        case .fitness:
            FitnessScoreDetailView()
```

### 2e. `enum DemoSheet` – after `case widgetGallery`

```swift
    /// `-DemoScreen fitness-explain` and `fitness-card`.
    case fitnessExplain
    case fitnessCard
```

and in its `id` switch, after `case .logActivity: return "log-activity"`:

```swift
        case .fitnessExplain: return "fitness-explain"
        case .fitnessCard: return "fitness-card"
```

### 2f. The demo sheet's content – in `.sheet(item: $router.demoSheet) { sheet in switch sheet {`, after the `.smartTrainer` case

```swift
                case .fitnessExplain:
                    NavigationStack { FitnessExplanationView() }
                case .fitnessCard:
                    FitnessScoreCardPreview()
```

### 2g. `applyLaunchOptions` – after the `case "streak":` / `show(.streak)` pair

```swift
        case "fitness":
            show(.fitness)
        case "fitness-explain":
            demoSheet = .fitnessExplain
        case "fitness-card":
            demoSheet = .fitnessCard
```

The demo data comes from `FitnessScoreModel` itself (`-Demo` makes it a demo model: 62 made-up days and the
demo Planbasis) – nothing to add to `DemoData.swift`. No iCloud, Health or network needed.

---

## 3. `App/Sources/Views/Root/SidebarView.swift` (Mac sidebar)

In `Section("Progress")`, after the Energy row:

```swift
                row(.fitness, title: "Fitness Score", symbol: "chart.line.uptrend.xyaxis", count: nil)
```

---

## 4. Today – `App/Sources/Views/Home/TodayView.swift`

`TodayView` already has `@Environment(Router.self) private var router`. Add the card in both layouts:

Wide (Mac/iPad), right column – after `TodayGlanceRow().reveal(1)`:

```swift
                            FitnessScoreCard(onOpen: { router.show(.fitness) }).reveal(2)
```

Narrow (iPhone) – after `TodayGlanceRow().reveal(2)`:

```swift
                        FitnessScoreCard(onOpen: { router.show(.fitness) }).reveal(3)
```

(`HomeCards.swift` and `TodayCards.swift` need nothing.)

### 4b. Progress tab (optional, recommended) – `App/Sources/Views/Stats/ProgressOverview.swift`

Add to `ProgressOverview`: `@Environment(Router.self) private var router`, and after
`EnergyGlanceCard().reveal(3)` inside the `LazyVGrid`:

```swift
                    FitnessScoreCard(onOpen: { router.show(.fitness) }).reveal(3)
```

---

## 5. Settings – `App/Sources/Views/Settings/SettingsView.swift`

### 5a. Environment – next to the other `@Environment` lines

```swift
    @Environment(FitnessScoreModel.self) private var fitness
```

### 5b. Index row – in the second `Section` (Workouts / Live Workout & Coach / Smart Trainer / Streak), after the Streak link

```swift
                NavigationLink { fitnessScorePage } label: {
                    SettingsIndexRow(title: "Fitness Score", symbol: "chart.line.uptrend.xyaxis",
                                     value: fitness.shownScore.map { "\($0)" } ?? "Not yet")
                }
```

### 5c. The page – next to `private var streakPage`

```swift
    private var fitnessScorePage: some View {
        page("Fitness Score") {
            FitnessScoreSettingsSection()
        }
    }
```

`FitnessScoreSettingsSection` reads both `FitnessScoreModel` and `SisterData` from the environment (it lists what
George couldn't read from Nina, Hera or the Planbasis) – both are in all three chains after step 1d, the Mac
`Settings` scene included.

### 5d. Typed body weight counts as typed – `bodyWeightRow(settings:)`, the `NumberField`'s setter

Replace

```swift
                                store.updateSettings { $0.bodyMassKg = kg }
```

with

```swift
                                store.updateSettings {
                                    $0.bodyMassKg = kg
                                    // The fitness score: a weight typed here is the person's own, not George's 75 kg default.
                                    $0.extras.bodyMassTyped = true
                                }
```

(`SettingsExtras.bodyMassTyped`, GeorgeCore FitnessScore+Settings.swift. Without it the score still treats any
weight other than exactly 75 kg as typed – `BodyMass.fromSettings` – so this only fixes someone who really
weighs 75 kg.)

---

## 6. `Config/ci.env`

Append to `SCREENSHOT_SCREENS`: ` fitness fitness-explain fitness-card`
Append to `MAC_SCREENS` (optional): ` fitness`

---

## 7. Tour – `Packages/GeorgeCore/Sources/GeorgeCore/GeorgeTour.swift`

Bump `public static let version = 2` to `3` (or the next number, if another lane bumps it too – one bump for the
release), and add this step after the `"match"` step (before `"start"`):

```swift
            TourStep(
                id: "fitness", since: 3, symbol: "chart.line.uptrend.xyaxis", title: "Your fitness score",
                body: "New in George 2.0: Today shows your fitness score – cardio, strength, consistency, body and recovery in one number out of 100. Tap it to see what it's made of and how it's calculated. Tap Next when you're ready.",
                macBody: "New in George 2.0: Today shows your fitness score – cardio, strength, consistency, body and recovery in one number out of 100. Click it to see what it's made of. Click Next when you're ready.",
                goal: .none
            ),
```

(`TourGoal.none` is BinisoftKit's manual step. Tried here: `catalog.problems()` stays empty. Update the one
test that lists the steps, `Packages/GeorgeCore/Tests/GeorgeCoreTests/GeorgeCoreTests.swift`,
`testTourV2CatalogAndMatchStep`:

```swift
        XCTAssertEqual(GeorgeTour.catalog.steps(newerThan: 1).map(\.id), ["whats-new", "match", "fitness", "finish"])
        XCTAssertEqual(GeorgeTour.catalog.steps(newerThan: 2).map(\.id), ["whats-new", "fitness", "finish"])
```
)

---

## 8. PrivacyInfo (`App/Resources/PrivacyInfo.xcprivacy`)

- No new collected data types: the score and every Health value stay on the device; nothing goes to Binisoft.
- **Add the File timestamp category** (reason `C617.1`, files in the app container and the App Group): the
  sister readers (`NinaNutrition.read`, `HeraScoresReader`, used by `SisterData`) call
  `FileManager.attributesOfItem(atPath:)` for a file's size, which Apple counts as a file timestamp API.

```xml
		<dict>
			<key>NSPrivacyAccessedAPIType</key>
			<string>NSPrivacyAccessedAPICategoryFileTimestamp</string>
			<key>NSPrivacyAccessedAPITypeReasons</key>
			<array>
				<string>C617.1</string>
			</array>
		</dict>
```

(in `NSPrivacyAccessedAPITypes`, next to the UserDefaults entry). The watch's PrivacyInfo needs nothing.

---

## 9. Info.plist (done in this lane)

`Config/iOS/Info.plist` → `NSHealthShareUsageDescription` now names sleep, body measurements and cardio fitness
and the fitness score. New read types (HealthKitManager): VO₂ max, height, waist circumference, body fat
percentage, biological sex. People who already allowed Health see the access sheet again for the new types
only after tapping "Connect / Review Apple Health Access" (Fitness Score → Sources, or Settings → Apple Health).

---

## 10. Decisions to know

- **Effort to Thalia only when really rated** (`ThaliaExport.reportedEffort`): a workout stores 0 when it wasn't
  rated, but "Log Activity" saves the kind's default effort when the slider wasn't touched. A logged activity has
  no template and no sets, so a stored effort equal to `WorkoutKind.defaultEffort` is sent as 0 ("not rated").
  The finish sheet's value counts as rated (it is shown and saved with Finish). Known gap: starting the next
  workout straight from a running one (`LiveWorkoutController.finishCurrentAndStart`) stores the default unasked;
  that can't be told apart without a model change, so it is passed on. Watch "Save without rating" stores 0.
  `energyBefore` goes only as 1–5 (0 = not asked, −1 = skipped → 0).
- **Load to Thalia**: `ThaliaWorkoutLoad.byWorkout` with the same effort (`SessionHistory.effort(of:)`) and
  contributions (`MuscleAnalytics.contributions(for:)`) as the muscle engine; George's own records of the
  62-day window only, no Health workouts.
- **Fitness to Thalia**: George-only days only (`Result.mayLeaveDevice`), frozen per past day in the device file
  (`FitnessScoreCache.exchange`); today is fresh. All behind "Send to Thalia".
- **Hera file** (`<group>/George/hera/fitness.json`): iPhone/iPad only, only while `<group>/Hera` exists, only
  from a stored (iCloud or local) store – never demo, previews or in-memory. File protection "until first
  unlock", excluded from backup, Darwin `at.binisoft.george.hera.changed` after a write or removal.
  "Share with Hera" (device-only `UserDefaults` key `fitness.shareWithHera`, default on) off removes it.
- **Device file** `Application Support/FitnessScore/fitness-score.json` (Mac: under the bundle id folder),
  excluded from backup: the 62 days of both variants, both baselines, the delivered Thalia days.
- **Plan adherence** in the score: from the Planbasis (`PlanFit`) when it has targets George can count, else the
  weekly goal from George's own streak weeks (excused weeks are breaks).
- **Not done**: the heart-rate medication flag (cardio part) is never set – no reliable Health API for it here.
- **George AI**: `fitness.aiSummary(includeHealth:)` – `true` only behind the device-only "Share Apple Health
  values" switch (full score), else the George-only score. `sisters.heraAISummary()` is Health-derived: same
  switch. `sisters.planBasisAISummary()` / `ninaAISummary(days:)` are the owner's own entries, but each still
  goes to the AI only behind its own switch in Settings → George AI ("Thalia" for the Planbasis – Thalia's
  order says so –, "Nina" for the meals).

---

## 11. Docs draft (for README → "Fitness Score" and docs/THALIA.md / docs/HERA)

**Your fitness score**

George now gives you one number out of 100 for how fit you are. You find it on Today and under Progress →
Fitness Score (on the Mac in the sidebar).

It has five parts: cardio, strength, consistency, body and recovery. How much each part counts depends on
your goal in Settings → Your Training. Tap the score to see each part, what would make it fuller, and "How
it's calculated" with the sources.

- **Apple Health makes it fuller.** Cardio fitness from your Apple Watch, resting heart rate, heart rate
  variability, sleep, height, waist and body fat. Tap "Connect Apple Health" on the score page to allow the
  new values. They are used on your iPhone and never saved to iCloud.
- **Your body values.** No Apple Watch or scale? Type height, waist and body fat under Fitness Score → Your
  Body, and pick your sex for the tables (or leave "Not set"). They count only in your own score.
- **Thalia's Planbasis.** When Thalia shares your Planbasis on this device, George counts your workouts
  against its training goals ("3 sessions a week, at least 30 min"). Until then the page says "Thalia doesn't
  share your Planbasis yet."
- **Hera.** With Hera on your iPhone, its recovery and sleep scores count in Recovery, and George gives Hera
  your score. Turn this off in Settings → Fitness Score → Share with Hera.
- **What leaves your iPhone.** Only your *shared score*: strength and consistency from your George workouts,
  no Health values. It goes to Thalia when "Send to Thalia" is on.

The score is for training and motivation, not a medical assessment.

---

## 12. Screens to look at after CI

`fitness` (detail with chart, parts, hints, Planbasis, sources, shared score), `fitness-explain`,
`fitness-card`, and `today` (the new card). Dark mode and large text too.
