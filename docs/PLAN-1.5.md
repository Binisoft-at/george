# George 1.5 – plan

A short plan, as the Binisoft handbook asks for: what changes, where the logic lives and how it is checked.

1.5 is a redesign of the iPhone, watch, widget and system surfaces around one idea: **glance first**. Every screen
answers one question you can read in about a second, and offers one obvious next step. Everything else is at most
two taps away. The architecture, the data model and the brand stay as they are.

## 1. Principles

- One hero fact per screen, and it is the largest text on it.
- At most one accent-filled control per state. Rest and done states have none. Everything else is a secondary or
  icon button. There is no glass on content.
- A card has a title, one meta line and at most one more line. "Why" is one coach sentence, not a card.
- Each colour means one thing everywhere:
  - accent: action and done;
  - workout colour: identity;
  - teal: rest;
  - green: a running work clock;
  - orange, then red: running late;
  - flame: streak;
  - yellow: paused (watch);
  - red: destructive, and heart rate.
- Live mode is one continuous object. Today's hero zooms into it, and the finish crossfades into the celebration
  in the same cover. Each event gets one haptic.
- The same words everywhere. `LiveGlance` and `GlanceCopy` (GeorgeCore) feed the coach bar, the watch, the Live
  Activity, the complications and Siri.

## 2. iPhone

- Tabs: Today · History · Programs · Progress · Search. Every root has the Settings gear (leading) and Create
  (trailing). Create is a grouped sheet: Start now · Plan · Log · Build.
- Today:
  - a hero card in the workout colour with one Start and "Other workout";
  - the This Week agenda: a day strip with the selected day's rows, then Plan Week;
  - an Energy and Recovery glance, and Recent;
  - first run shows a Getting Started checklist instead.
- Live mode:
  - slim top chrome, and the exercise strip hides when you scroll;
  - the due-set card shows NOW · SET 2 OF 4, value tiles, and Last and Best. The best for the rep count stays on
    every open working set, superset rounds included;
  - one notice slot that always keeps Undo reachable;
  - a coach bar with one big number per phase;
  - a quick tray;
  - the page opens at the exercise, not scrolled past its name.
- Detail pages (workout, template, program) share `DetailHero`. Under a finished workout's hero there is a single
  recap, never a second hero.
- Progress is an overview grid that pushes the full screens. Settings is an index of focused pages: Your Training
  (the profile row on top), Workouts, Live Workout & Coach, Smart Trainer, Streak, Apple Health, Apple Watch,
  iCloud & Backups, Appearance, Help & Tour, About & Diagnostics.

## 3. Apple Watch

- Home leads with a next-workout card. Start (and Double Tap) opens a 3-2-1 countdown you can cancel. A streak row
  sits under the card.
- Live mode is a pager: Controls | Workout (Metrics ⇅ Exercises) | Now Playing. It has:
  - a floating bar with one blue primary, Edit and +15 or Skip;
  - a big teal rest countdown;
  - a banner for the logged set, with Undo;
  - a rest that starts on the wrist at once, ahead of the phone (`WatchLiveState+Optimistic`).
- The set log sheet sets the weight with the Digital Crown. When a workout finishes on the watch, its own summary
  shows whether Apple Health saved it.
- App Intents:
  - Start Workout (with a "Next workout" entity), the primary action (Next Set), pause and resume;
  - a Start Workout control for the watch's Control Center and the Ultra's Action button.

## 4. Widgets and system

- Widgets:
  - Up Next has a one-tap Start, a Done-today state and an exercise preview;
  - This Week, medium and large;
  - a configurable Workout widget;
  - a widget gallery (debug) that shows them all.
- The Live Activity shows the workout, the clock, the exercise and a big teal countdown, with a Finish link.
- Complications show the hold, phase or rest countdown and the set line. There is also a This Week complication.
- Controls: Next Set, Skip Rest and Start on iPhone; Start Workout on the watch.
- One link scheme, `binisoft-george` (`AppLink`, GeorgeCore), for widgets, notifications and the watch.
- Spotlight indexes templates, and a Siri snippet shows the live status.

## 5. Performance

- No fetch on a live tick: one aligned 1 Hz tick, and nothing at all while paused.
- Clocks use `Text(timerInterval:)`, and the watch draws from explicit timelines.
- The watch sends metrics every 5 s, and only while the phone shows them.
- Planned sessions are cached and list queries are scalar.
- The muscle engine is built off the main thread (`engineIfReady`). The suggestion chip reads the muscle load once
  per exercise.

## 6. Waiting for the owner's OK or a device

- Needs the owner's OK because it adds an entitlement or changes behaviour:
  - time-sensitive notifications for rest alerts;
  - HealthKit background delivery;
  - recording on the watch alone, without the phone;
  - a hands-free start in the background.
- To check on a device (CI can't draw these):
  - the zoom from the accessory bar;
  - Double Tap and the Action button;
  - Digital Crown steps in the set log sheet;
  - the watch Control Center control;
  - the nested watch pager against the Crown;
  - the Smart Stack relevance;
  - the Live Activity's Finish link.
- Not planned: a light "paper" theme, and the coach line on the watch.

## Check and release

1. Run the core tests locally (Linux): 677 tests.
2. Push to main. CI builds macOS and iOS (watch and widgets included) and takes the screenshots. The manual
   Watch screens workflow draws the watch's live pages; it waits longer than the CI step.
3. Version 1.5.0. TestFlight starts once CI is green (the owner's standing OK).
