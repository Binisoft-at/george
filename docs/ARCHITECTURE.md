# George – architecture

George follows the [Binisoft handbook](https://github.com/Binisoft-at/binisoft-handbook) (private;
version in [`.binisoft-handbook`](../.binisoft-handbook)). `Vendor/BinisoftKit`, `scripts/ci` and the four
handbook workflows are synced from it – change them there, never here.

## Targets

| Target | What |
|---|---|
| `George` (iOS/iPadOS) | Tab bar (Today · History · Programs · Progress · Search, sidebar on iPad with Settings at its foot), now-playing bar for the running workout. Embeds the watch app. |
| `GeorgeMac` | Same sources: sidebar → list → detail like Notes (dashboards like Today, Muscles and Stats use the full width), live mode in a window of its own, menu commands and shortcuts. |
| `GeorgeWatch` | Gets the running workout from the iPhone (WatchConnectivity), records it with HealthKit, shows sets and rest, logs reps/weight and steers the plan through `WatchCommandEnvelope`s (time + workout id; stale ones are dropped). No store of its own. Home leads with the next-workout card (Start, Double Tap) and a cancellable 3-2-1 countdown sheet. A recording the phone started shows "Starting workout from iPhone…" for `WorkoutManager.orphanGrace` (30 s) before the "Recording on watch" row with End recording takes its place. Finish shows the watch's own summary (`WatchConnector.localFinish`) until the phone's arrives, with the Apple Health status from `WorkoutManager.lastSave`. Live is a pager Controls | Workout (Metrics ⇅ Exercises) | Now Playing with a floating `LiveActionBar` (the one primary). The metrics page is a fixed glance laid out from the screen's top (`LiveClock.band`, ignoring the top safe area, which watchOS can leave at the hidden bar's height): heart rate beside the clock, then the set, rest, hold or cardio phase, fitted with `ViewThatFits`; +15 s, Skip phase, the workout time and kcal are on the controls page. Durations and loading are `EdgeStripe` / `CountdownStripe` (Watch/Sources/Components.swift): a thin stroke along the display's rounded edge (`ScreenEdge`, from the top centre, clockwise) – no rings or spinners on the watch. |
| `GeorgeWidgets` (iOS extension) | Home and Lock Screen widgets reading `Shared/WidgetBridge.swift`'s JSON in the App Group – Up Next, This Week (keeps the kind `Streak`) and the configurable Workout (one template with its own Start) – the Live Activity / Dynamic Island with its small card on Apple Watch and CarPlay (`Shared/WorkoutActivity.swift`; after Finish a "Workout saved" card for 15 minutes), and three controls (`StartWorkoutControl`, `NextSetControl`, `SkipRestControl` in `Widgets/Sources/WorkoutControls.swift`; every kind in `WidgetKinds`). The views live in `Shared/WidgetViews` (the app's widget gallery draws them too); buttons run the intents of `Shared/WorkoutIntents.swift` in the app (`LiveActivityIntent`s; the Start intents use `supportedModes` `.foreground(.immediate)`). Links GeorgeCore (`AppLink`, `LiveGlance`, `WidgetRelevanceRule`) and holds `WidgetPalette`. App side: `LiveActivityBridge`, `App/Sources/Intents` (App Intents, App Shortcuts, Spotlight, the Siri card – see "Widgets, Siri and Spotlight"). |
| `GeorgeWatchWidgets` (watchOS extension) | The complication (rest countdown or next workout), the This Week complication (kind `GeorgeWeek`) and the watch's control `WatchStartControl` (kind `ComplicationBridge.controlKind`, WatchWidgets/Sources/GeorgeWatchControls.swift; labelled "Workout" while one runs, else the next workout's name, else "George"; reloaded from `ComplicationBridge.write`), whose button runs `OpenNextWorkoutIntent`, which asks the app for Home's start countdown through `WatchLaunchRequest`; data from `Watch/Sources/ComplicationBridge.swift`, Smart Stack rank by the time of day (GeorgeCore `WidgetRelevanceRule`). |
| `Packages/GeorgeCore` | All logic without Apple UI frameworks: workout model and editing, CSV import/export, naming, streaks, stats, muscle analytics, body map, the tour catalog, the Binisoft exchange for Thalia and Hera; since 2.0 the fitness score (`FitnessScore`), the sister-app formats and readers (Hera, Nina, Thalia's Planbasis), George AI's prompt, tools and proposals (`GeorgeAI`) and the partner records (`Partner*`). Tested on Linux in CI. |

## Data

- SwiftData models in `App/Sources/Model`. `Persistence.open()` (BinisoftKit `ModelStore`):
  `.private(iCloud.at.binisoft.george)` with `groupContainer: .none`; Apple Health numbers
  (`HealthMetrics`) in a device-only store; local-only fallback; `-Demo` in-memory sample data.
  For a workout continued after "stopped early", `HealthMetrics` holds the whole workout's numbers
  (`MeasuredNumbers.combined`); the first part's stay in this device's preferences for three days
  after Finish (`LiveResume.keepEarlierPart`) for the watch's late numbers (docs/HEALTH.md). A row
  last updated before the workout's end holds one part's numbers only and is shown as none
  (`GeorgeStore.measuredNumbers(for:)`, `measuredEnergy(for:)`; `MeasuredNumbers.keptNumbersCover`).
- `GeorgeStore` is the one place that changes data (naming, ordering, denormalised fields, save,
  delete with Undo toasts). The window's undo manager is attached to the context (⌘Z, shake). An
  undo or redo of the context (Edit menu, ⌘Z, shake) is saved through the store right after it
  (`NSUndoManagerDidUndoChange` / `DidRedoChange`), so the change counters and the caches keyed on them
  follow it at once.
- The workout itself (`WorkoutContent`: blocks, exercises, sets) is a Codable value from GeorgeCore,
  stored as `contentData` on templates and sessions.
- CloudKit can't keep records unique, so two devices may each create settings, an exercise's notes, a
  break week or the "Stretch & Yoga" folder before they sync. `GeorgeStore.resolveDuplicates()`
  (`GeorgeStore+Merge.swift`, rules in GeorgeCore `DuplicateMerge`) merges them at launch and after
  every iCloud import, the same way on every device. Settings changes go through
  `GeorgeStore.updateSettings` so the latest choice is known. A routine both devices edited in their
  "Stretch & Yoga" folders stays twice, the other copy as "Morning Flow (2)" (`DuplicateMerge.outcome`).
- Records sharing an id (a backup restored on two devices before they synced, or on one behind
  iCloud): their copies often match in every value, so no rule lets two devices agree which one to
  delete. Only the holder of a lease in the synced settings (`SettingsExtras.idMergeLease`, an install
  id, never a device name) merges them, an hour after its claim and once an iCloud import came in
  after it (`DuplicateMerge.leaseStep`; a lease unused for 7 days is free again; it is written
  without stamping the settings as changed, renewed at most once a day). The copy changed last
  stays; a program copy's templates and workouts move to the copy that stays before the other goes.
  Copies changed within the last hour and a workout running anywhere wait, and of a workout a
  performed copy stays before a planned one. Two performed copies both stay (the other gets an id of
  its own) only when they are two workouts – done at other times for another length; an edit on one
  device (a weight fixed, the date moved) leaves the copy changed last (`DuplicateMerge.sessionFates`). Exercise notes and break weeks restored twice (copies made at
  the same moment, `DuplicateMerge.keepIsDecided`) and "Stretch & Yoga" copies sharing an id wait for
  the lease holder too: with the oldest copy kept, each device would keep its own and delete the other.
- Failed saves go to the App Log and show once as a toast; `SyncHealthBanner` (Today on iPhone/iPad,
  the Mac sidebar footer) says when nothing is saved or iCloud doesn't sync.
- `contentData` is never emptied or stripped (GeorgeCore `StoredContent`): the model setters keep data
  this build can't read or that a newer George wrote (`WorkoutContent.currentVersion`, bump it with
  every new content field), and NaN/infinity never turn a workout into empty data. Such a workout
  shows read-only ("Can't read this workout" / "Update George on this device to edit") and doesn't start.
- Content format (`WorkoutContent.currentVersion`, 3 since v8): a save writes the lowest format that
  holds the workout (`requiredVersion`) – 2 without any format-3 field, 3 with one (block `part`,
  `role`, `roundRest`; item `phase`; set `targetRIR`, `rir`, `outcome`, `load`, `cardio`; content
  `plan`, `origin`). Content a newer George wrote keeps its number. So a plain workout stays format 2
  and fully usable on v7. Format-3 fields enter a workout only through v8 features (plans, parts,
  phases, Start options) or content that is format 3 already – never through general mechanics like
  finishing a timed set, the band chip or the effort prompt. A new content field: bump
  `currentVersion`, add the field to `requiredVersion`, and keep the guard tests (`V8CoreTests`: plain
  content writes 2 with the same keys) green.
- Multi-week plans: the program's calendar, special weeks, intensity guide and workout keys are
  `Program.planData` (GeorgeCore `ProgramPlan` JSON, read through `Program.plan`; a plan a newer
  George wrote is never overwritten) – the only synced field v8 added. A template's week versions
  and alternatives live in its content (`plan`); sessions never carry them. A session is made by
  resolving its template for a week (`GeorgeStore+Weeks.swift`: `stageChoice`, `resolvedContent`)
  and keeps where it came from in `origin` (planned prescription, the choice made); a workout
  without a plan or parts, in a program without one, is copied as before (`sessionCopy`). A
  program plan with only the import's keys (`program_key`, the `workout_key` map;
  `ProgramPlan.shapesSessions` false) counts as no plan, so its workouts stay format 2. Backups
  carry the plan bytes as stored (`BackupArchive.Program.plan`).
- Planned (Soll), chosen and done: `origin.planned` is the calendar week's prescription. While a
  session is still planned it follows its template: a re-import refreshes an untouched planned
  session and Start options re-resolve it for another week or alternative (`refreshPlannedContent`,
  `reresolve`, GeorgeCore `PlanResolution.refreshed`), both rebuilding `origin` from the template's
  current data (the first planned day kept). From Start on, the session and its `origin` are frozen:
  later template edits and imports never touch it, so its history shows what was planned when it ran.
- Hand edits of a planned plan session (`WorkoutContent.recordingHandEdit`): any edit of what it
  prescribes – exercises, sets, targets, loads, notes; ticks and logged numbers aside – sets
  `origin.userEdited`, so it is no longer refreshable: a re-import or another week leaves it alone
  unless "Replace your changes?" is confirmed, and loads typed into it survive. `editedParts` holds
  only the parts whose structure changed (`prescriptionSignature`: exercises, sets, targets – not
  loads or notes); only those read as "edited by hand" and adapted (`SessionOrigin.changedByHand`,
  `adaptation(of:)`), so typing a load keeps the plan's progression suggestions. A hand edit never
  changes `origin.planned`.
- `WorkoutSession.volumeKg` (a stored list number): total volume, warm-ups included, when v7 wrote
  it; working volume (warm-ups left out) when v8 wrote it. Old sessions aren't rewritten, so nothing
  compares or charts the stored number any more – Stats and Energy read `workingVolumeKg` from the
  content in the history index.
- Backups (`GeorgeStore+Backup.swift`, format in GeorgeCore `BackupArchive`): Settings → iCloud &
  Backups → Export Full Backup… / Restore from Backup…; automatic ones weekly and before every import
  or restore in Documents/Backups (last 8, visible in Files). A restore merges by id: missing records
  come back, changes made since stay unless asked for, records added since are never touched. Plain
  files – no CloudKit schema change. Records restored before iCloud has brought them would show twice
  until the merge above, so Restore asks first ("Restore Anyway" / Cancel, GeorgeCore `RestoreCaution`) while this device's
  first iCloud import is pending, its last import (`Prefs.lastCloudImport`, kept on the device) is
  over an hour old, or sync has an error or an account that can't sync.
- Change counters (what views and caches refresh on): `GeorgeStore.revision` moves when a save or
  an iCloud import changed any data, `historyRevision` only when performed workouts changed (finished,
  logged, edited, deleted, synced), `liveRevision` when a workout running on another device moved on.
  Saves classify what they change (`ModelContext.willSave`, autosaves included); nothing changed means
  nothing moves, and `save(bumping: false)` (live sets, Finish's waits) keeps it for the next bump.
  After an import `CloudImportRefresher` compares a cheap fingerprint (GeorgeCore `SyncFingerprint`):
  a set ticked on the iPhone doesn't make an idle Mac rebuild its history or Today. The history index
  (`SessionHistory`, GeorgeCore `HistoryIndex`) decodes only workouts that are new or changed since
  it last looked (the first build decodes on all cores – off the main thread when the launch task
  prewarms it, `SessionHistory.prewarm`; Stats and exercise history show "Loading history…", Energy,
  Today's Recovery tile and the hero's coach line and readiness wait until it is in (`MuscleAnalytics.historyIsReady`),
  and week lines and unit counts read only the workouts they need meanwhile; other callers still get
  it synchronously); the muscle engine and "last time" rebuild only
  when its records really changed. Cards (Today's hero and Recovery tile, Progress's Muscles card,
  the Muscular Load card) take the engine from `MuscleAnalytics.engineIfReady()`: the records,
  efforts and each exercise's muscles are read on the main actor, the engine is built off it (one
  build per key) and kept only if its key still holds; until then the card shows the engine before
  or a placeholder. Detail screens still use `engine`. Lists of numbers fetch without the content
  (`sessionScalars`) and by date (`fetchSessions(datedFrom:)`) instead of the whole log. No screen
  keeps an unfiltered query of every workout: the History list and Search query all but workouts in
  progress, without their content (`GeorgeStore.listDescriptor`; those in progress come from
  `store.activeSessions` per revision), a template's history queries its own performed workouts, and
  the CSV log export fetches when asked – a running workout's sets don't fetch them again.
- What views ask for on every redraw is kept until its inputs change (`GeorgeStore+Caches.swift`):
  the calendar (per week start and time zone), the profile, the training days and the streak (per
  `revision`, settings and Apple Health workouts; a streak stays for the day until a workout dated later
  that day counts – GeorgeCore `StreakEngine.evaluatesAlike`), today's workouts (per `historyRevision`
  and day), the planned sessions (`plannedSessionsCached()`, per `revision` and day, each row still
  planned – Today's hero, This Week, the week strip, Start buttons and the watch snapshot; importing and the
  reminders' planner fetch for themselves; debug builds log each fetch) and the suggested template
  (per `revision` and day). Muscular load is kept per muscle, days
  and day while the engine stays the same (`MuscleAnalytics.loadSummary`); Today's hero keeps its
  readiness numbers per suggestion, revision, engine and quarter hour.
- Editing a finished workout or a template writes typed numbers once typing pauses (0.5 s), saved
  without a bump; the bump comes once when editing ends (leaving the screen or the app, Done, Start,
  Plan, Log, Share). A tick is written at once (the status follows it). The exercise picker searches
  after a short pause (0.12 s) and reads its "Recently Used" once; the History list filters 0.15 s
  after typing and decodes a row's exercises only when its preview opens.
- CloudKit schema: [`cloudkit/schema.ckdb`](../cloudkit/schema.ckdb).
- Thalia exchange ([THALIA.md](THALIA.md)): `ThaliaSync` (App/Sources/Services/ThaliaExchange.swift)
  rebuilds the last 62 days of finished workouts from the synced store and writes changed day files
  into `<App Group>/George/exchange/` (format and writer in GeorgeCore `ExchangeFormat.swift` /
  `ThaliaExport.swift`). Not on the Watch, not for `-Demo` or in-memory stores. Since 2.0 the files
  also carry each workout's minutes, effort, energy and load for Hera and the shared fitness score per
  day.
- 2.0 has **no SwiftData model change**. Its synced settings (typed body values, George AI's settings
  and memory, the partner profile and sharing choices) are keys in `SettingsExtras` (the JSON field
  `SyncedSettings.extrasData`). The partner circles are CloudKit records of their own, outside SwiftData
  (see "Partners" below); their record types are in `cloudkit/schema.ckdb`.

## Mixed versions (v7 and v8 devices)

Devices sync the same store, so a v7 device (George 1.2) can meet v8 data:

- Format-3 templates and workouts are read-only there ("Update George on this device to edit"), a
  live Start is refused, and an ordinary save never overwrites them (`StoredContent`).
- Planning and logging still work on v7 (Plan Week, Up Next "Plan", the create sheet, "plan on
  date" in rows, Log Past Workout, "plan for" on templates): v7 reads leniently, drops every format-3
  field (`plan`, `part`, `role`, `phase`, `roundRest`, RIR, set outcomes, actual loads, cardio extras,
  `origin`), and writes a plain format-2 workout of the base blocks. v8 writes explicit zero
  rests on cardio phases, so such a copy runs the base prescription back to back on v7 (one Start tap
  per phase) and counts as one workout of its kind.
- v7 ignores `Program.planData`: a v7 backup has no plan, and a v7 import with "Replace templates", a
  v7 duplicate and a v7 restore drop v8 data; a v7 "Save as template" from a format-3 workout stores
  nothing. A v7 device that renames or archives a program should leave `CD_planData` as it is (the
  CloudKit mirror exports changed keys only) – check it on two devices before a release.
- v7's Thalia writer still writes one `workout.done` per performed workout (THALIA.md).

So: update George on every device before importing a v2 plan – the import preview, CSV_FORMAT.md,
the AI prompt and the release notes say so too.

## Live ownership (which device runs a workout)

- One device runs a workout in progress at a time. `WorkoutSession.liveDeviceID` holds
  "<install id>|<kind>" – an id each install makes once and keeps in UserDefaults (`ThisDevice`,
  `Prefs.installID`; on iPhone and iPad also in the Keychain for this device only, so a new device
  restored from a backup makes its own and a reinstall keeps it) plus iPhone, iPad or Mac, never the device's name – and `liveClaimedAt` when it
  claimed the workout. Start and Continue Here claim it and save at once (`LiveWorkoutController.claim`);
  the device also keeps its own claim time (`Prefs.liveClaimedAt`).
- The device that ran it before sees the newer claim with the next iCloud import (`syncedStatusChanged`)
  or at the latest before its next save, tick, pause or Finish (`confirmOwnership`), and lets go
  without touching the synced session: live mode closes, the watch gets no workout (and drops its
  recording – the device that finishes saves the workout to Apple Health; for a Mac, which has no
  Apple Health, the watch keeps recording until the workout ends there: `WatchOnlyLink`, HEALTH.md), the Live Activity and rest
  alert end, its resume state is cleared, and a toast says "Continued on your Mac". A relaunch doesn't
  take it back. A claim older than the device's own is answered with its claim again, so both
  devices end up agreeing (rules and tests: GeorgeCore `LiveOwnership`).
- No claim (older builds don't write the fields): the old rule – the workout this device started
  (`Prefs.liveSessionID`). Safety net either way: every save of the running workout first merges a copy
  someone else wrote since (`WorkoutContent.writtenElsewhere` / `mergedLive` – done on either side stays
  done, the later tick's numbers win, sets and exercises only one side has are kept).
- Screens name the owner's kind ("Running on your Mac", "On your iPad"). Watch starts go through
  the same start check as every Start button, so they never start a second workout next to one
  running elsewhere. The two fields are in `cloudkit/schema.ckdb` (deploy to Production before release).
- Delete follows one rule on every path – the Mac's Delete key, swipe, the context menu, bulk Delete
  and the workout page's ⋯ Delete (GeorgeCore `SessionDelete`): the workout running here is discarded
  in live mode; one running on another device asks first ("Running on your iPhone" – "It stops there
  too.", Delete / Cancel) and is then deleted with the usual Undo toast, and that device drops its live
  mode once it syncs. Bulk Delete asks once and says so when a selected workout runs elsewhere.

## Coach, energy, profile

Live mode, the voice coach, energy check-ins and the training profile are described in
[COACH.md](COACH.md). Logic (pace, progression, effort prompts, energy cycles, Health readiness,
profile targets, set editing) is in GeorgeCore and tested; the app holds only views and HealthKit.

On iPhone and iPad, live mode is one `fullScreenCover` (`LiveCoverRoot`, open while
`live.isPresented || live.summary != nil`) that crossfades into `FinishCelebrationView` once the
workout ends; the finish sheet (`live.showFinishSheet`) opens over it at `.medium`. The Mac keeps
live mode's own window and shows the celebration as a sheet. Notices go one at a time through
`LiveNoticeSlot`. GeorgeCore `LiveGlance` and `GlanceCopy` give the coach bar, the watch, the Live
Activity, the complications and Siri the same words.

## Fitness score (2.0)

[FITNESS_SCORE.md](FITNESS_SCORE.md) has the owner's view; the formula is GeorgeCore `FitnessScore`
("gfs-1": parts, tables, weights, coverage, smoothing, baseline, hints, the explanation text).

- **Two variants, kept apart in types.** `.full` uses George, Apple Health and Hera's scores and never
  leaves the device. `.georgeOnly` uses George's own records only (strength from George's sets against a
  body weight typed in George, consistency from George's sessions) and is the only score that may go to
  the exchange, iCloud or partners (`Result.mayLeaveDevice`).
- **`FitnessScoreModel`** (App/Sources/Services/FitnessScoreModel.swift) works out both variants for the
  last 62 days off the main thread and refreshes by itself (debounced 2 s) on store revisions, Apple
  Health changes, settings, the sister files (`SisterData.revision`), a new day and coming back to the
  app. Demo, previews and in-memory stores write nothing.
- **Inputs**: `HealthKitManager.fitnessData()` (HealthKitManager+Fitness.swift: VO₂ max, height, waist,
  body fat, body mass with their dates over 730 days, biological sex, the birth year, the daily signals,
  sleep spans and other apps' workouts; read live, in memory; the Mac returns `.none`), George's
  history, the settings (`SettingsExtras`: `fitnessSex`, typed body values, `fitnessIncludesBody`,
  `bodyMassTyped`), Hera's scores and Thalia's Planbasis (`PlanFit`).
- **Device file** `Application Support/FitnessScore/fitness-score.json` (Mac: under the bundle id
  folder), excluded from backup (`FitnessScoreCache`): both variants' 62 days, both baselines and the
  shared days already delivered to Thalia (frozen once written).
- **Hera file** (iPhone/iPad only): `<App Group>/George/hera/fitness.json` (format
  `HeraFitnessFormat.swift`, copied unchanged into Hera) – the full score, its parts, coverage, band,
  baseline and the last 62 days. Written only while `<App Group>/Hera/` exists, only from a stored
  (iCloud or local) store, and only with "Share with Hera" on (device-only UserDefaults
  `fitness.shareWithHera`, default on); off removes it. File protection until first unlock, the file and
  its folder excluded from backup, Darwin `at.binisoft.george.hera.changed` after a write or removal.
- **Exchange**: `exchangeDays` gives `ThaliaSync` the shared score's days (`fitness_score`,
  `fitness_strength`, `fitness_consistency`); the full score never goes there.
- **AI**: `aiSummary(includeHealth:)` – the full score only behind "Share Apple Health values", else
  the shared score.
- **Views**: `FitnessScoreCard` (Today, Progress), `FitnessScoreDetailView` (`SidebarItem.fitness`),
  `FitnessExplanationView` ("How it's calculated", from `FitnessScore.explanation`), `BodyInputsSheet`,
  `FitnessScoreSettingsSection` (Settings → Fitness Score).

## Sister apps: Nina, Hera and Thalia's Planbasis (2.0)

`SisterData` (App/Sources/Services/SisterData.swift) reads what the sister apps share on this device
from the App Group, off the main thread, and keeps it in memory only:

| File | From | Used for |
|---|---|---|
| `<App Group>/Nina/exchange/days/*.json` | Nina (no change in Nina): `kcal`, `protein_g`, `carbs_g`, `fat_g`, `water_ml`, `body_weight_kg`, the `habit.done` checks (`NinaNutrition`, through `ExchangeFormat`) | George AI, behind "Share Nina data". Never the score. |
| `<App Group>/Hera/sisters/scores.json` | Hera (`HeraScoresFormat.swift`, copied unchanged from George into Hera): six day scores, mood, sleep minutes, HRV, resting heart rate, day type and target load range, 14 days | The full score's recovery part; George AI behind "Share Apple Health values". Health-derived (`HeraScoresSummary.isHealthDerived`). Day type and load range go to George AI (`HeraScoresSummary.aiSummary`, same switch); the score doesn't use them. |
| `<App Group>/Thalia/exchange/planbasis.json` | Thalia (its own chat ships the writer) | `PlanBasisTargets` → `PlanFit` → the score's "plan done"; George AI behind "Share Thalia goals and Planbasis" ([THALIA.md](THALIA.md)) |

- The first real read creates `<App Group>/George/` (iPhone, iPad and Mac), so Hera sees that George is
  set up (Hera writes its file only while a reader's folder exists).
- Reads again on the Darwin notifications `at.binisoft.exchange.changed` and
  `at.binisoft.hera.sisters.changed`, on becoming active and on a new day. Files over 256 KB are refused
  unread; problems go to `SisterData.problems` (Settings → Fitness Score shows up to five).
- `SisterData(demo: true)` has made-up data with a Planbasis. Nothing is read or written in the demo.
- PrivacyInfo: the readers call `FileManager.attributesOfItem` for a file's size, a file-timestamp API
  (reason `C617.1`).

## George AI (2.0)

[AI.md](AI.md) has the owner's view. Built on the kit's BinisoftAI (`Vendor/BinisoftKit/.../AI`:
`AIService`, `AIConversation`, the key in the shared keychain group – Info.plist
`BinisoftSharedKeychainGroup` –, the consent, the model list from Anthropic, streaming, tools).

- **GeorgeCore `GeorgeAI`**: the byte-stable English system prompt (persona from `BuddyCopy`; "answer in
  the language of the latest message"), the fixed `Tool` list (read tools `get_workouts`,
  `get_exercise_stats`, `get_training_summary`, `get_fitness_score`, `get_recovery`, `get_nutrition`,
  `get_goals`, `search_exercises`, `get_memory`; proposals `propose_workout`, `propose_program_csv`,
  `propose_tutorial`, `propose_memory_note`, `propose_coach_rules`, `propose_set_change`,
  `publish_review`), their schemas and checks, the routes with their effort and limits (chat, builder,
  weekly review, post-workout review, tutorial, live), the brief, the transcript, the consent lists
  (`sent`, `notSent`, `consentVersion`) and the demo chat. No model names: the person picks one from the
  API's list.
- **App** (App/Sources/AI): `GeorgeAIModel` (one `AIService`, the switches, chats, streaming, routes,
  demo), `GeorgeToolbox` (answers every tool; Health values only wrapped as Health-derived and only
  with the Health switch, Nina and Thalia only with theirs), `CoachApply` (Add on a card: workouts and
  programs through `ImportPlanner` → `store.applyImport` into the program "George AI" with an automatic
  backup first, tutorials into `UserExercise.instructions`, memory notes and coach rules into the synced
  settings; one Undo each), `CoachChatView` / `CoachCards` / `CoachEntryPoints`, `LiveCoachAI` (the
  `.live` route: one conversation per workout, 12 s deadline, at most 6 automatic cues, never retried),
  `CoachChatFiles`, Settings → George AI (`GeorgeAISettingsView`).
- **Device-only**: chats, one JSON file per chat in `Application Support/George/Chats` (excluded from
  backup, file protection on iOS; a chat keeps the prompt fingerprint, so an update opens older chats
  read-only); the switches "Share Apple Health values", "Share Nina data", "Share Thalia goals and
  Planbasis" (all off at first) and "Show token use" (UserDefaults).
- **Synced** (`SettingsExtras+AI`): reply language, live cue triggers (all off at first), "Review each
  workout" (off at first), "What George remembers" (at most 40 notes of 200 characters).
- **Live**: `LiveWorkoutController` tells `georgeAI.live` about each ticked set (also ticks from the
  watch); the answer shows in `LiveNoticeSlot` (`.coach`) and is spoken by the voice coach; a set change
  is a one-tap chip with Undo. Nothing is in `Watch/Sources`.
- Every view reads the model as `@Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?`, so a
  missing environment hides the AI parts instead of crashing.

## Partners (2.0)

[PARTNERS.md](PARTNERS.md) has the owner's view. Circles follow the handbook's sharing pattern
(CONVENTIONS §6): `CKSyncEngine` on George's own container next to SwiftData, one zone per circle, a
zone-wide `CKShare`.

- **Records** (GeorgeCore `PartnerRecords`): zone `circle-<UUID>` in the maker's private database;
  record types `GCircle`, `GMember`, `GDay`, `GSession`, `GChallenge`, `GEntry`, `GCheer`, `GWorkout`,
  each `payload` (ENCRYPTED BYTES, a JSON payload), `modifiedAt` and `schemaVersion`, plus
  `cloudkit.share`. Each member writes only their own records; who wrote what is checked when reading
  (`PartnerRecords+Authorship`, `PartnerCircleContent.assemble`). Last writer wins by `modifiedAt`.
  Records are kept 12 weeks (`PartnerRetention`).
- **`PartnerSync`** (an actor): two `CKSyncEngine`s – the private database for the circles this user
  made (fetches scoped to their circle zones, so SwiftData's `com.apple.coredata.cloudkit.zone` is never
  read), the shared database for the circles they joined. Engine states and every circle's records stay
  on the device (`Application Support/George/Partners/partners.json`, excluded from backup). Made only
  when the store syncs through iCloud.
- **`PartnerStore`** turns George's own workouts into day and workout records (`PartnerSummary`), filtered
  by the sharing choices (`PartnerSharing`, all on by default, synced in `SettingsExtras+Profile`); the
  fitness score only from `FitnessScoreModel`'s shared score, only when `mayLeaveDevice`. Nothing from
  Apple Health, Hera or Nina. It publishes after store revisions, iCloud imports, the foreground and a new
  day, and posts the circle's news as local notifications (`PartnerNotifications`, category
  `george.partner`, texts in `PartnerCopy`). Mutes, the last standings and notices already shown stay on
  the device.
- **Invitations**: `InviteSheet` (a one-time share URL per person – `CKShare.oneTimeURL(for:)`, falling
  back to the share's URL – with ShareLink and a Core Image QR code). Accepted shares arrive through the
  app delegates in `PartnerShareInbox.swift`: `GeorgeAppDelegate` returns a scene configuration with
  `GeorgeSceneDelegate` (iPhone/iPad), `GeorgeMacAppDelegate` (Mac, which keeps the kit's
  `MainWindowGuard` inside). Info.plists: `CKSharingSupported`.
- **Names**: `PartnerNames` (1–30 characters, hidden characters removed, a small list of insults in
  English and German). Cheers are presets (`PartnerCheer`, three a day to one person); challenges in
  `PartnerChallenge`.
- **Reports** (App Review 1.2): `ReportSheet` opens a mail with the circle and the name;
  `PartnerStore.supportAddress` is nil for now (owner question in PARTNERS.md).
- Demo: `PartnerStore(demo: true)` – a made-up circle of three, nothing synced.

## Testing notes (2.0)

TestFlight testers' notes with screenshots, collected on the device and sent by hand or, with Send to
Claude, into the private test-notes repository all Binisoft apps share, with a comment on George's
inbox pull request the chat watches ([TESTING_NOTES.md](TESTING_NOTES.md)).
GeorgeCore: `TestingNote`, `TestingNotesFile`, `TestingButtonRule`, `TestingButtonSpot`,
`TestingNotesExport`, `ZipWriter` (from Nina), `TestingInbox`. App: `TestingInboxSender` (token in the
Keychain item the Binisoft apps share),
`TestingNotesStore` (device-only, `Application Support/TestingNotes`, out of the backup; no SwiftData,
no CloudKit), `TestingOverlay` (iPhone/iPad: a window above the app's own per window scene, attached by
`GeorgeSceneDelegate`; only the button takes touches, the status bar and rotation follow the app's
window), `TestingNotesView`/`TestingNoteSheet`, the Mac's Testing Notes window and Help menu items.

## Where 2.0's data lives

| | What | Where |
|---|---|---|
| **Device-only** | Apple Health values; Hera's scores, Nina's days, the Planbasis as read | Memory only |
| | The full fitness score (62 days, baselines, delivered days) | `Application Support/FitnessScore`, not in backups |
| | George's file for Hera | `<App Group>/George/hera/fitness.json`, iPhone/iPad, not in backups |
| | George AI chats | `Application Support/George/Chats`, not in backups |
| | George AI's sharing switches, "Show token use", "Share with Hera" | UserDefaults |
| | Partner sync cache, mutes, standings, notices shown | `Application Support/George/Partners`, not in backups; UserDefaults |
| | Testing notes and their screenshots (TestFlight) | `Application Support/TestingNotes`, not in backups |
| | Send to Claude: the test-notes repository and GitHub token | The Keychain item all Binisoft apps share (`at.binisoft.test-notes`, synchronizable) |
| **Synced** (the person's own iCloud, George's private database) | Typed body values and sex, "Include body measurements"; George AI's reply language, cues, review switch and memory notes; the partner profile and sharing choices | `SettingsExtras` in `SyncedSettings.extrasData` |
| | Saved tutorials; coach rules from George AI | `UserExercise.instructions`; the Smart Trainer's settings |
| | The Anthropic key | iCloud Keychain, shared keychain group of the Binisoft apps |
| **Shared** | Each workout's minutes, effort, energy and load; the shared score per day | `<App Group>/George/exchange/` → Thalia and Hera on the same device |
| | What partners see (George's own records, by the sharing choices) | CloudKit zone `circle-<UUID>`, shared with the circle's members |
| | A question to George AI and what it needs | Anthropic, only with the person's own key, consent on this device and a chosen model |

## Navigation

`Router` (App/Sources/Views/Root/RootView.swift) drives both layouts: `sidebar`/`detail` on the Mac,
`tab` + one `[Route]` path per tab on iPhone/iPad. Screens open things with `router.open(...)` /
`router.show(...)` so the same code works on both.

On the Mac, `SplitRootView` is one `NavigationSplitView` for every sidebar item, so switching never
builds the sidebar anew (counts, scroll position and width stay). macOS always shows a three-column
split view's middle column, so it has two columns: the sidebar and `MacMainColumn`, which lays out a
list, a draggable edge (GeorgeCore `ResizableColumn`, width kept per window) and the list's selection
with `detailPath` on top (Back) – or a dashboard at full width with what's opened from it on
`detailPath`. Live mode is a `Window` of its own (`LiveWindow.swift`): the main window opens it and
brings it forward (`LiveWindowPresenter`), `isPresented` there means "the workout window is in
front", and closing it only hides live mode – the bar at the bottom of the main window or ⌘↩ bring it
back. The keypad is a popover on the clicked value and Pace & Controls an inspector column. File,
Go and Help menu items and Settings' Tour/Welcome/Import bring the main window forward
(`MainWindowFront`) or open it again when it was closed.

On iPad at regular width, History, Programs and the program tabs are a list + detail split
(`SplitTabStack`, ListDetailSplit.swift): the list column keeps the tab's path (lists opened from
Programs stack there), rows select like on the Mac (`NavList`/`DetailLink`), and the chosen item sits
in the detail column (`splitDetail`, with what's opened from it on `splitPaths`). An empty detail
column only when there is nothing to show: Programs opens on the suggested template, History on the
latest workout (`splitPreselected`). When the window gets narrow, `setSplit` folds what was picked
back into the tab's path (GeorgeCore `ListDetailPath`, tested); the preselection stays behind.
Today (two columns from 840 pt) and Muscles (map left, muscles right from 760 pt) read their width
with `onGeometryChange` and use it on the Mac and iPad.

Today is the hero (the next workout with Start and an "Other workout" menu, the coach's line), This
Week (`WeekAgendaCard`), the Energy / Recovery glance row (`TodayGlanceRow`), Recent, and the
first-run checklist (`GetStartedChecklist`) until it's done. 2.0 adds the Fitness Score card
(`FitnessScoreCard`), George AI's card and toolbar button (`CoachTodayCard`, `CoachToolbarButton`) and,
in a circle, the partner card (`PartnerTodayCard`). Progress is `ProgressOverview`: cards that push
Muscles, Stats, Streak, Energy and, since 2.0, the Fitness Score. The Mac sidebar adds George AI (its
chat), Fitness Score and Partners (`SidebarItem.coach`, `.fitness`, `.partners`, all dashboards). List rows share `RowLayout.swift` (`RowIcon`,
`RowLines`, `RowFormat`). A template's and a workout's page open with `DetailHero`; the template's
name, focus, kind, program, priority, colour, days and tags are edited in `TemplateDetailsSheet`
(from the hero's title or ⋯ → Edit Details; `WeekdayPicker` lives there too).

Settings (a sheet on iPhone/iPad, its own window on the Mac) opens from the gear on every tab root
(`SettingsToolbarItem`) and from the foot of the iPad sidebar (`SettingsSidebarFooter`). It is an
index – Your Training first, then Profile & Partners (2.0), Workouts, Live Workout & Coach,
Smart Trainer, George AI (2.0), Streak, Fitness Score (2.0), Apple Health, Apple Watch, iCloud & Backups,
Appearance, Help & Tour, About & Diagnostics – each row with its state at a glance and a page of the
existing sections behind it.

## Design language

One system for every screen, in `App/Sources/Views/Components/DesignSystem.swift` and
`Components.swift` (colours with a meaning in `Tone.swift`; the watch's in
`Watch/Sources/Components.swift`). Since 1.6 it follows the Unison Buddy design system
(docs/PLAN-1.6.md): one action orange for actions, the handbook's navy for dark mode, Liquid Glass only
for floating controls and navigation, content on plain cards, and George the buddy as a small,
decorative companion.

**Glance rules** – every screen answers one question in about a second and offers one obvious next step:

1. **One hero fact**: the largest text of the screen (a name ≥ 28 pt, a number ≥ 34 pt on the phone;
   28 / 40 pt on the watch).
2. **At most one accent fill per state** – the primary (BinisoftKit `primaryActionStyle()`); none on a
   rest day or a done day. Every other button is `.georgeSecondary` or `.georgeIcon`; no glass on content.
3. **Title, meta, one line**: a card shows a title, one meta line and one optional line. "Why" is a
   single coach sentence (`Font.coach`), never a card of its own.
4. **Progressive disclosure**: everything else is at most two taps away (a sheet, a pushed screen, ⋯).
5. **One meaning per colour** (`Tone`): accent (the action orange, #AE4018 light / #FFB38C dark) =
   action and done, its label `Tone.onAccent` (white light, navy dark – `onAccentLabel()`); the
   workout's colour = identity; teal `rest` = rest on every device; green `work` = a running set clock
   (rings and clocks only); amber (`Tone.warning`, words `Tone.cautionText`), then red = late – never
   orange, which is the action; flame = streak; gold = records; red = destructive. George's body orange
   (#D85D30) is character only, never text or a button. Never colour alone – a symbol or a word says
   the same.
6. **One continuous object**: Today's hero zooms into live mode, live mode crossfades into the
   celebration in the same cover, one haptic per event.

- **Tokens**: `Space` (4-point grid) and `Radius` (small and tile 16, card and hero 24 – the
  handbook's two surfaces, always continuous corners). Card padding `Space.l`, compact cards `Space.m`, rows `Space.s`; Today's blocks
  `Space.l` apart, `Space.section` between the groups of other screens.
- **Grounds** (1.6, the handbook's tokens): light mode on warm paper (`Ground.page` #F8F7F4,
  `Ground.card` #FFFFFF, `Ground.raised` #EFEEE9), dark mode on navy (`Ground.page` #111727,
  `Ground.card` #1B2438, `Ground.raised` #25314A); text in `Ink` (#17213B / #F5F7FC, secondary
  #526078 / #B8C2D6). The 1.4 warm-brown dark mode is gone. Backdrops are plain grounds
  (`BrandBackdrop`, `LiveBackdrop`): gradients belong to George's illustrations only. Lists and forms
  get them through `GroundedList` / `GroundedForm` (selection lists: `GroundedRows` +
  `.groundedListBackground()`); a row's own `.listRowBackground` still wins. The Mac keeps the system
  look.
- **Surfaces**: `.surface(radius)` is the content card – the card ground plus a soft
  lift in light mode and a hairline in dark mode. `.heroSurface(tint:symbol:)` is the one hero of a
  screen (Today's hero, the active program, the streak): since 1.6.1 a plain card like the others,
  no colour wash or watermark – the handbook keeps gradients to George's illustrations. A workout's
  kind colour shows only in its small symbol (e.g. in front of `DetailHero`'s eyebrow).
- **Type roles** (`Font`):

  | Role | Font | For |
  |---|---|---|
  | `glanceNumber` | large title, rounded bold | the one number of a glance |
  | `heroTitle` | title, bold | the one name of a screen |
  | `tileValue` | title 2, rounded bold (`Font.metric`) | a tile's value |
  | `cardTitle` | headline | a card's title |
  | `meta` | subheadline, secondary | the facts line ("6 exercises · ~55 min") |
  | `fact` | footnote, medium | one supporting line |
  | `coach` | subheadline, secondary, 2 lines | the coach's sentence |
  | `Eyebrow` | caption, bold, uppercase, tracking 0.7 | the small line above a title |

  Numbers are SF Rounded, bold and tabular (`Font.metric`, `Metric`); `Font.display` (bold, expanded)
  only for big moments like the welcome pages; `SectionHeader` opens a section.
- **Components**:
  - `.georgeSecondary` – every button that isn't the primary: a capsule (`.georgeSecondary`) or a
    full-width bar (`.georgeSecondary(.rounded)`), the label in the primary colour on the raised
    ground with a hairline, 44 pt high; `prominent: true` puts an accent label on a light accent tint.
  - `.georgeIcon` / `.georgeIcon(size:)` – a symbol on a raised circle (⋯, close, ±15 s), 44 pt.
  - `CardHeader(title:eyebrow:chevron:trailing:)` – a card's title row, a tertiary chevron when it opens something.
  - `FilterChip(title:isSelected:…)` – an on/off filter: selected inverted (`Tone.selected` /
    `Tone.selectedLabel`), a 44-pt hit area. Read-only tags stay `Chip`.
  - `GlanceTile` – symbol and label, the value (`Font.tileValue`), one meta line (Progress adds the
    change), an optional chevron; at least 88 pt on `.surface(Radius.tile)`.
  - `StatFigure(caption:value:unit:delta:size:)` – eyebrow, the numeral (`.hero` / `.card` / `.tile`;
    34 pt and up set tighter), the unit on its baseline, an optional change; one VoiceOver element.
  - `CheckGlyph(done:size:)` – a done set's check, drawn on (SF Symbols draw).
  - `.rolls(value)` – a count that rolls to its new value.
  - `DayCell` / `WeekStrip` – the week as seven cells: weekday letter, date (today inverted) and a
    mark (done: a flame disc with a check; planned: a ring in the workout's colour with its initial;
    scheduled: the initial; missed: a dashed ring with a caution dot; rest: a bed), a small battery on
    a low-energy day. Plain models (`DayCell.Model`) the screen maps from GeorgeCore's week; the
    selection capsule slides from day to day with one selection haptic.
  - `IconTile` / `KindIcon` – a symbol on a soft squircle in its tint (filled for the leading
    action); `KindIcon` in the kind's colour.
  - George, your gym buddy (`Buddy.swift`, docs/PLAN-1.6.md §3): `BuddyAvatar` (the `GeorgeBuddy`
    tile, 24–120 pt, decorative and hidden from VoiceOver, never mirrored, recoloured or looped; it
    shrinks at accessibility text sizes), `BuddyCard` (one or two sentences, at most one primary and
    one secondary action), `BuddyEmptyState` (wrapped by `ListEmptyState` for the empty lists) and
    `completionFeedback(trigger:)` (one lift of at most 0.9 s after a confirmed save; none with Reduce
    Motion). His words are GeorgeCore's `BuddyCopy`. **Presence** (Settings → Appearance & George,
    `BuddyPresence`): Full, Compact (the default) or Quiet – Quiet removes the figure and George's
    lines everywhere (the watch and the widgets too, through `WatchSnapshot.buddyQuiet`) and keeps
    the plain facts. Never on the live set entry, the rest timer, the keyboard, the watch live pages,
    the Live Activity or the complications.
  - Watch: `Color.brand` (the one primary, the dark action peach with a navy `Color.onBrand` label),
    `Color.rest` (teal), `Color.work` (green), `Color.attention` (amber, late), `WatchBuddy`, and
    `WatchType` through `.watchFont(.hero / .metric / .heartHero / .rest)` – 28 / 20 / 44 / 40 pt,
    following Dynamic Type and the screen (0.92× on the smallest watches, 1.12× on the largest),
    rounded with tabular digits.
- **Motion grammar**: springs only, no endless decorative loops; clocks run on `Text(timerInterval:)`.

  | Moment | Motion | Reduce Motion |
  |---|---|---|
  | A screen's cards enter | `.reveal(order)` once, staggered (at most 3 steps) | fade |
  | A press | `.pressable` and the button family give way | opacity only |
  | A count changes | `.rolls` (digits roll) | the value just changes |
  | A set is ticked | `CheckGlyph` draws on | the check appears |
  | Start from Today | the hero zooms into live mode | crossfade |
  | Finish | live mode crossfades into the celebration (same cover), which keeps its own staged reveal | crossfade |
  | Another day picked | the week strip's capsule slides (`.snappy`) | instant |

  Haptics: one per event – the iPhone and watch map is in [COACH.md](COACH.md).
- **Inclusive by default**: Dynamic Type everywhere (Today's glance tiles stack at accessibility
  sizes), targets of at least 44 pt, decorative icons hidden from VoiceOver, status never by colour alone.

## Help

- **Welcome & setup** (`WelcomeView`): first launch – five pages: welcome, plan & train, adapt,
  streak & muscles (small demos to try), then weekly goal, units, Apple Health and how to start. Ends by
  offering the tour. Settings → Help & Tour shows it again.
- **Hands-on tour** (`TourView`, BinisoftKit tour engine, steps in `GeorgeCore/GeorgeTour.swift`):
  the real template screen on a practice copy; each step ticks itself off. New steps with
  `since: version + 1` become "What's new" after an update.
- TipKit hints (`GeorgeTips`), App Log with "Copy log" (Settings → About & Diagnostics).

## Launch arguments (CI screenshots, support)

`-Demo` (sample data in memory, nothing syncs, no hints, no automatic welcome), `-DemoScreen <name>`
(`today`, `workouts` (History), `plans` (Programs), `progress`, `templates`, `template`, `session`,
`routines`, `live`, `live-mid` (a few sets ticked), `live-working` (a weighted set in progress),
`live-rest` (a rest running), `live-complete` (every set ticked), `live-paused`, `live-superset`,
`live-panel`, `live-feedback`, `live-looking`, `live-offplan`, `live-drop`, `live-swap`, `live-empty`,
`live-flow`, `live-cardio`, `live-smart`, `smart-trainer`, `finish`, `share-card`, `share`, `voice`,
`muscles`, `energy`, `stats`, `streak`, `library`, `plan-week`, `log-activity`, `create`, `settings`,
`welcome`, `widgets` (the widget gallery: every widget size and Live Activity state, iPhone/iPad);
2.0: `fitness`, `fitness-explain`, `fitness-card`, `coach` (the demo chat with its cards), `coach-empty`,
`ai-settings`, `live-ask` (George's answer line in live mode), `live-ask-sheet`, `finish-review`,
`partners`, `circle`, `invite`, `profile`),
`-Tour`, `-TourStep <id>`, `-ResetTour`. Demo
launches also get sample energy check-ins and Health signals.
Screens for `[screenshots]` runs are listed in [`Config/ci.env`](../Config/ci.env).

## Widgets, Siri and Spotlight

- **Snapshot**: `WidgetBridge.write` (App/Sources/Intents/GeorgeIntents.swift) runs on every
  `syncWatch()` and writes `WidgetSnapshot` to the App Group only when its content changed, then
  reloads the timelines (the Start control only when its words change). The store's part
  (`StoreParts`: next workout, done today, week marks and totals, coming days) is cached on the store's
  revisions and the day; while a workout runs the writer reads nothing from the store. The Workout
  widget's templates (at most 30, in Siri's order) are rebuilt only when a template is added,
  renamed, edited, deleted or used. Demo runs write nothing.
- **Widgets**: Up Next (`NextWorkout`: small, medium, Lock Screen rectangular and inline), This Week
  (`Streak`: small, medium, large, Lock Screen circular, rectangular and inline) and Workout
  (`Workout`: small with Start, Lock Screen circular and rectangular opening the template; configured
  with `SelectWorkoutIntent` over the snapshot's templates; a deleted template asks to choose another).
  Up Next shows the running workout, today's done one (George's tile, the check where he'd be
  recoloured), a rest day (`WidgetSnapshot.restDay` from `WatchSnapshot.restDay`: the reason and
  what's next, George or the moon, no Start – the goal is met, a break week or nothing scheduled
  today, as Today's hero says it) or the next workout with Start. Quiet (`buddyQuiet`) leaves George
  out. Timelines add entries where the Smart Stack rank changes and at midnight. Start buttons run
  `StartNextWorkoutIntent` or the hidden `StartTemplateByIDIntent`, which bring George forward.
- **Gallery**: `WidgetGalleryView`, opened only by the demo screen `widgets`, draws every widget size
  and Live Activity state from the shared views with sample data
  (`WidgetSnapshot.sample`, `WorkoutActivityAttributes.ContentState.working` …), fitted to the screen;
  CI shoots it in light and dark. Xcode previews cover every family and Live Activity state too.
- **Siri and Shortcuts** (`GeorgeShortcuts`, ten App Shortcuts – Apple's limit): Start Workout, Start
  a Template, Next Set, Add Rest, Skip Rest, Pause, Resume, Workout Status, Log Set and Finish
  Workout. Workout Status answers in the background with the coach's words (GeorgeCore
  `WorkoutStatusLine`) and a card (`LiveStatusSnippetIntent`, App/Sources/Intents/WorkoutStatusSnippet.swift):
  the glance of the running workout with Next Set, +15 s and Skip, or the next workout with Start. Log
  Set logs the due set with the reps and weight said; Finish Workout opens the Finish sheet. Live
  intents run in the app through `WorkoutIntentRelay`.
- **Watch intents** (Watch/Sources/WatchIntents.swift, in the watch app as the Action button requires):
  `StartGeorgeWorkoutIntent` (first press: starts the HealthKit recording, then asks the phone for the
  workout), `WatchPrimaryActionIntent` (Next Set), `GeorgePauseIntent` / `GeorgeResumeIntent`, and
  `OpenNextWorkoutIntent` for the watch's control, which only opens Home's start countdown.
  `StartGeorgeWorkoutIntent` starts a `WatchWorkoutEntity`. Its default, "Next workout", is resolved
  when the intent runs: the workout on Home's card, or else the first template.
  `GeorgeWatchShortcuts` gives Siri on the watch "Start a workout in George" and "Next set in
  George". If the phone never answers a start, or it is cancelled, the watch throws its recording away
  (`StartRequest.recordsHere` → `WorkoutManager.discardUnmatchedRecording`).
- **Spotlight**: `TemplateEntity` is an `IndexedEntity` (name; "Gym · 6 exercises · ~55 min";
  exercises, program and kind as keywords). When the templates change, the writer replaces them in the
  index `George.templates`; a result opens the template through `OpenTemplateIntent`. Shortcuts' template
  search covers every template outside archived programs, ignoring case and accents.

## Links into the app

Widgets, the Live Activity, notifications and the watch open George with an `AppLink`
(GeorgeCore, scheme `binisoft-george`, registered in the iOS and watchOS Info.plist), handled in
`RootPresentation.onOpenURL` after the CSV branch:

| Link | Opens |
|---|---|
| `binisoft-george://today` | Today |
| `binisoft-george://live` | The running workout; Today when none runs |
| `binisoft-george://live/finish` | The running workout's finish; Today when none runs |
| `binisoft-george://streak` | Progress → Streak |
| `binisoft-george://template/<uuid>` | That template; Today when it's gone |

A link never starts a workout. Tapping the Live Activity where it has no link of its own
(`NSUserActivityTypeLiveActivity`) and tapping a rest-over or next-phase notification
(`NotificationDelegate.onOpenLive`) bring the running workout forward. App Intents that show a screen
reach the app's router through `Router.current`. On the watch, `HomeView.onOpenURL` handles them:
`live` and `live/finish` open the running workout when there is one; the others show Home unless a
workout runs.

## Deliberate differences from the handbook

- **Deletes are undone through the undo manager**, not soft delete with "Recently Deleted" – George's
  models have no `deletedAt` yet. (Handbook proposal: an undo-manager based delete helper in the kit.)
- **Create sheet**: George's own `WorkoutCreateSheet` – four groups (Start now, Plan, Log, Build) at
  half height, with multi-step flows (start, plan, log past, new template) – instead of the kit's flat
  `CreateSheet`.
- **Welcome pages** in addition to the kit tour, because streaks, muscles and sync can't be practised
  on one page.
- **Core tests use XCTest** (written before the handbook); new tests may use Swift Testing.
