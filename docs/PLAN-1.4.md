# George 1.4 – plan

A short plan, as the Binisoft handbook asks for. What changes, where the logic lives and how it is checked.

## 1. Thalia 1.12

- The exchange format file is copied over verbatim from Thalia (`ExchangeFormat.swift`). George's four additions live in `ExchangeFormat+George.swift`.
- George writes training and cardio minutes per day as value facts `training_min` and `cardio_min`. A day's minutes are the active time (`WorkoutSession.durationSeconds`, pauses excluded), rounded per workout and then summed.
- Free workouts by kind: refs `frei-<kind>`, with `frei` for "other".
- No CloudKit schema change. Nothing is written on the watch, nothing comes from demo or in-memory stores, nothing from Apple Health.
- Tests: ThaliaMinutesTests and the existing Thalia tests. Docs: docs/THALIA.md.

## 2. Last time's weights and the best for the reps

- `WorkoutContent.applyPrevious` takes last time's weights. In deload and test weeks the plan's weights are kept.
- `RepRecordIndex` (GeorgeCore) holds the heaviest weight per exercise for each rep count.
- Live set rows and the keypad show "Best for 8 reps: 82.5 kg".
- Tests: RepRecordsTests and the prefill tests.

## 3. Warm dark mode

- Dark grounds are espresso browns: `Ground.page`, `Ground.card` and `Ground.raised`. `GroundedList` and `GroundedForm` put every list on them.
- Amber and ember glows replace violet. The finish screen gets dusk colours, the share picture gets an Ember style, and body figures are solid.
- One accent colour stays reserved for primary actions. Liquid Glass is used only for floating controls.
- Checked in the CI screenshots (light and dark) against the ones from before.

## 4. Smart Trainer

- GeorgeCore:
  - `CoachRules` / `CoachRulesCSV` (George coach CSV v1);
  - `SmartTrainer.recommend`, `WorkoutItem.applySmart`, `SmartTrainerBrief.compose`;
  - settings in `SettingsExtras` (`smartTrainer.enabled`, `smartTrainer.rules`, `smartTrainer.importedAt`): JSON in the existing settings record, so no CloudKit schema change.
- App:
  - Settings → Smart Trainer: the switch, the brief for the AI, the coach CSV import and the rules;
  - `SmartTrainerCard` in live mode, in place of the progression chip while the switch is on.
- The AI's instructions ship with the app (docs/SMART_TRAINER_PROMPT.md).
- Tests: SmartTrainerTests (parse and write, matching, every progression model, stall, volume, the day, intensifier guards, applying, the brief, settings).
- Docs: docs/SMART_TRAINER.md.

## 5. Watch: heart rate on every live page (1.4.1)

- The owner's ask: heart rate and the rest visible on the watch during workouts, cardio above all,
  and no ring filling the screen.
- GeorgeCore: `WatchPhase.heartRate` (the phase's guide, optional, so older phones and watches still
  read each other), `IntensityRange.position(of:)` (below, inside, above), `WatchPhase.detailWithoutHeartRate`
  and `WatchDemo` (made-up running workouts for the watch's demo screens).
- Phone: `LiveWorkoutController.phaseHeartRate(setID:)` fills the guide while *Show heart-rate guides* is on.
- Watch: clock, heart rate and kcal on top of every live page; rest, hold and phase rings shrink to
  58 pt beside their lines; cardio phases show the heart rate big, green inside the guide, cyan
  below, orange above. The watch only shows; it writes nothing.
- Tests: WatchHeartRateTests, WatchDemoTests. Screens: the manual *Watch screens* workflow
  (`.github/workflows/watch-screens.yml`) shoots `live-cardio`, `live-rest`, `live-hold`, `live-set`
  and `live-launch` from `WatchDemo`. A Debug build's first render of the live pages takes longer
  than the CI screenshot step waits, so the CI watch shot stays the home screen.

## 6. iPhone: the watch's heart rate in live mode, and a calmer set list (1.4.2)

- The owner's ask: the heart rate on the iPhone's live screen too while the watch records, and a
  pass over the screens so nothing feels crowded.
- GeorgeCore: `LiveHeartRate` (the watch's latest reading and when it came; gone after 20 s without
  a new one, so a watch taken off never leaves an old number), the shared wording ("In zone
  140–155", VoiceOver) for watch and phone, and `LiveCardioDemo` (a neutral interval workout for
  the `live-cardio` screenshot).
- Phone: the top bar shows ♥ and bpm beside the clock; a page of cardio phases shows the heart rate
  big on a capsule coloured against the phase's guide (George's status colours: blue below, green
  inside, orange above) and the top bar doesn't repeat it. Pace & Controls adds the watch's kcal.
- Calmer live sets: "Last" only on the set that's due (the best for the reps stays on every set
  still to do); a done set's number keeps its place and the tick on the right is its one check;
  body-weight exercises show "BW" instead of an empty "–"; Tutorial and How to are two equal
  buttons with the steps full width under them. The last square corners became continuous.
- Tests: LiveHeartRateTests. Screens: `live-cardio` joins the CI screenshots.

## 7. Watch: the iPhone's Live Activity opens George (1.4.3)

- The owner's report: a workout started on the iPhone showed only a card on the watch (the kind's
  symbol and "7/27") whose tap offered "Open on iPhone". That card is watchOS's copy of the
  iPhone's Live Activity, built from the Dynamic Island's two compact views.
- The watch app now declares `WKSupportsLiveActivityLaunchAttributeTypes` (empty: every George
  Live Activity), so a tap opens George on the watch; it goes straight to the running workout
  (`NSUserActivityTypeLiveActivity`), also when the live pages were closed before.
- The Live Activity has its own small card (`.supplementalActivityFamilies([.small])`) for the
  Smart Stack and CarPlay: set n of m or the cardio phase, the exercise, the set or what's next,
  and the countdown big on the right. No buttons: a tap opens George on the watch.
- The iPhone logs when it couldn't start George on the watch (watch locked or off the wrist,
  Health access not granted there) instead of dropping the reason.
- Checked on the device only: the Smart Stack card and the launch can't be drawn in CI.

## Check and release

1. Run the core tests locally (Linux).
2. Push to main. CI builds macOS and iOS and takes the screenshots.
3. Version 1.4.0, then 1.4.1 for the watch pages, 1.4.2 for the phone's heart rate, 1.4.3 for the watch's Live Activity. TestFlight starts once CI is green (the owner's standing OK).
