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

## Check and release

1. Run the core tests locally (Linux).
2. Push to main. CI builds macOS and iOS and takes the screenshots.
3. Version 1.4.0. TestFlight only after the owner says "TestFlight ok".
