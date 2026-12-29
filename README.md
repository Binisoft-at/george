<p align="center"><img src="design/icon-1024.png" width="160" alt="George app icon"></p>

# George – Your Gym Buddy

A workout manager for iPhone, iPad, Mac and Apple Watch that works the way an Apple Notes workout
log does — programs (folders), templates and dated sessions with checkable sets — but with a live
training mode, a real exercise library, smart streaks, Apple Health and a Watch companion. Since 2.0
George is also a smart coach: a fitness score, George AI on your own Anthropic key, and training
partners.

## Highlights

- **Find your way in seconds** — iPhone/iPad: a Liquid Glass tab bar (Today · History · Programs · Progress ·
  Search) with the running workout as a "now playing" bar above it and Settings behind the gear on every
  tab; iPad shows programs and Settings in the sidebar and keeps lists next to the workout or template you
  pick. Today and Muscles use two columns on wide screens.
  Mac: a three-column layout like Notes, with live mode in a window of its own next to your plan and
  history. **Today** shows what's next with one big Start button.
- **One place to create** — the **+** button starts today's workout, an empty one or any template, plans or
  logs a workout, creates templates (straight into the exercise picker) and programs, or imports a CSV. Five
  welcome pages with try-it demos run on first launch (Settings → Help & Tour).
- **Notes-style organisation** — Programs (folders) hold *templates* (UPPER, LOWER, FULLY…) and the
  *workouts* you did. Lists group like Notes (Today, Previous 7 Days, months) or by week, type, template,
  status or priority; sort, search with tokens, pin, favorite, prioritise, tag, plan with dates.
- **One tap instead of duplicate-move-rename** — ▶︎ on a template creates today's session named
  `W44: 3 UPPER - 29.10` (pattern configurable) and starts it. Rotation suggests the next template.
- **Edit anything, anytime** — add/swap/reorder exercises and sets, sections, supersets, circuits,
  EMOM/AMRAP, warm-up/drop/failure sets, per-side, tempo, RPE, band loads — also mid-workout. After a
  changed session George offers to update the template.
- **Live mode** — swipe between exercises (supersets side by side with "Match sets"), every set clearly
  done / now / open, tap a number for a big keypad (62,5 or 62.5) or drag it, a set timer against
  dawdling, momentum flame and a body figure that fills up, a voice coach (rest, "10 seconds", go, PRs),
  "how many reps were left?" in one tap and weight suggestions from it, calm mode for low-energy days,
  automatic rest timer, tutorial playback, keyboard shortcuts on Mac/iPad, mini player while you browse.
  See [docs/COACH.md](docs/COACH.md).
- **Smart Trainer** — switch it on and every exercise starts with a recommendation: weight, reps, sets
  and set type for today, from rules the AI that wrote your program sends back, your history, your
  energy and the load your muscles carry. One tap applies it ([docs/SMART_TRAINER.md](docs/SMART_TRAINER.md)).
- **Finish & share** — "Your workout is saved." once it is, the numbers, records (only once saved),
  muscles worked, sets still missing a value (add them or leave them open) and a share picture.
- **Energy** — a one-tap check-in, weekly patterns, a rhythm if you have one, links with workouts,
  sleep and HRV (Apple Health).
- **Exercise library** — 1,172 exercises: the public-domain [free-exercise-db](https://github.com/yuhonas/free-exercise-db)
  (gym, stretches, bands, with start/end images animated like a GIF) plus 296 curated elastic-band, yoga,
  stretching, mobility and tennis-prehab moves. Every exercise has a one-tap YouTube tutorial search; save your own links.
- **Smart streaks** — weekly goal (days/week, history-aware), saves earned every 2 successful weeks (max 3,
  auto-used), a "rescue workout" that counts double, excused break weeks (neutral: grey in the streak
  history and in Progress → Workout days unless the goal was met anyway), and Apple Health workouts from
  other apps count too.
- **Apple Health** — workouts with the right activity type, calories, heart rate (via Watch) and effort score.
  See [docs/HEALTH.md](docs/HEALTH.md) for what Bevel can read.
- **Apple Watch** — start workouts, check sets, rest countdown, heart rate on every live page (big in cardio phases, against the zone's guide), one glance page that never scrolls; records the HealthKit workout.
  Home leads with your next workout: Start (or Double Tap) and a 3-2-1 you can cancel. Start Workout is also in the
  watch's Control Center, and on Apple Watch Ultra the Action button starts a workout, then logs the next set
  (Action + side button pause and resume). Swipe between controls, the workout and Now Playing. Log weight with the
  Digital Crown (2.5 kg / 5 lb steps), and undo a logged set (tap it in the exercises list). After Finish you see the watch's own summary with its
  Apple Health status. A This Week complication sits beside the workout one.
- **Widgets, Siri and Spotlight** — Home and Lock Screen widgets: *Up Next* (the next workout with
  one-tap Start, or the one running), *This Week* (streak, week strip, what's coming) and *Workout*
  (one template you pick, with its own Start). The running workout's Live Activity, Control Center
  controls (Start Workout, Next Set, Skip Rest) and ten Siri shortcuts: start, start a template, next
  set, add or skip rest, pause, resume, "How's my workout" (a card with the buttons), "Log a set"
  (reps and weight) and "Finish my workout". Templates show up in Spotlight and open in George.
- **CSV import/export** — another AI can write programs in [George's CSV format](docs/CSV_FORMAT.md);
  the app has a "Copy prompt for another AI" button ([docs/AI_PROMPT.md](docs/AI_PROMPT.md)).
- **Muscles** — freshness per muscle, sets per week, muscular load and a body map ([docs/MUSCLES.md](docs/MUSCLES.md)),
  with targets for your age, experience and goal ("Optimal for You", with sources).
- **Sync** — SwiftData + iCloud (CloudKit private database). Free, no account, works like Notes. Settings
  shows the sync status and explains where the data lives.
- **Design** — native SwiftUI on iOS/macOS 26 with Liquid Glass controls, light/dark/system themes, on
  the Unison Buddy design system: one action orange, warm paper in light mode and navy in dark mode.
  One design language across every screen: hero cards in the workout's own colour that carries into
  live mode, big rounded numbers, calm cards that lift off the page, springy motion that respects
  Reduce Motion, and Dynamic Type all the way up (see [ARCHITECTURE.md](docs/ARCHITECTURE.md#design-language)).

### New in 2.0

- **Your fitness score**: one number out of 100 for how fit you are – cardio, strength, consistency,
  body and recovery, weighted for your goal, moving over weeks, not days. On Today and under Progress →
  Fitness Score (Mac: the sidebar), with what each part is made of, what would make it fuller and "How
  it's calculated" with every source. Apple Health (VO₂ max, resting heart rate, HRV, sleep, height,
  waist, body fat) makes it fuller and never leaves the device; only a shared score from your George
  workouts goes to Thalia and partners. Not a medical assessment ([docs/FITNESS_SCORE.md](docs/FITNESS_SCORE.md)).
- **George AI**: chat with George about your training on your own Anthropic key (Settings → George AI,
  you pick the model). It reads your workouts while it answers, builds workouts and programs you add with
  one tap (and take back with one Undo), reviews a workout when you finish, writes tutorials, remembers
  what you tell it to, and answers in one line during a workout. Apple Health values only with their own
  switch, photos never, chats on this device only ([docs/AI.md](docs/AI.md)).
- **Training partners**: make a circle with friends in Settings → Profile & Partners, invite them with a
  one-time link or a QR code, see each other's George workouts, cheer and start friendly challenges, send a
  workout. Everything from George's own training is shared unless you turn it off; nothing from Apple
  Health ever is. Mute, report, leave, or delete your partner data at any time. Circles sync through
  iCloud; friends need George installed ([docs/PARTNERS.md](docs/PARTNERS.md)).
- **Sister apps**: Hera's recovery and sleep scores count in your score and George gives Hera your score
  (on the same iPhone or iPad, never in iCloud); Thalia's Planbasis sets the plan your consistency is measured
  against; Thalia and Hera get each workout's minutes, effort, energy and load; George AI can use your
  Nina calories and protein when you switch it on ([docs/THALIA.md](docs/THALIA.md),
  [docs/HEALTH.md](docs/HEALTH.md)).
- **Testing notes** (TestFlight builds): the ladybug button on every screen writes down a bug or idea
  with a screenshot; send them all at once to Claude with one tap (through the private test-notes repository the Binisoft apps share), as a zip or as text (Mac: Help → New Testing
  Note…). They stay on the device until you send them ([docs/TESTING_NOTES.md](docs/TESTING_NOTES.md)).
- Nothing new on the Apple Watch.

### New in 1.6

- **George, your gym buddy**: George is the orange buddy with the cream headband and the dumbbell.
  He stays small and still and keeps to a short line: on Today's hero, the welcome pages, the empty
  lists, the finish ("Your workout is saved."), Settings → About, the watch's Home and finish, and
  the Up Next widget's done and rest days. Never during your sets or rests.
- **Presence** (Settings → Appearance & George): Full, Compact (the default) or Quiet. Quiet takes
  the figure and George's lines away everywhere, the watch and widgets included, and keeps the facts.
- **New look**: the action orange replaces the blue, dark mode is navy, late is amber, and the app
  icon is George.
- **Watch live pages**: full height, as in the Workout app: no back button or title over your set,
  only the clock; a done set reads navy on orange, late reads amber.
- **Watch glance** (1.6.3): one screen that never scrolls – the heart rate beside the clock, the
  exercise in one line, the set big ("10 × 90 kg", tap it to change it) or the rest countdown with
  the set that comes next, and the one main button. Nothing that comes and goes (no Undo banner, no
  question). +15 s, Skip, the workout time and kcal are on the controls page (swipe right); the
  coach's questions and Mark not done on the exercises page (swipe up). Rests, holds, cardio phases,
  the 3-2-1 start and anything loading run as a thin stripe round the edge of the screen.
- **Cardio, full screen** (1.6.3): on the watch a cardio phase is the heart rate and the time left,
  big; the zone is the colour of the number and of the stripe round the edge. Turn the iPhone on its
  side during a phase and it shows only the heart rate and the time left, a thin line along the top
  for the phase done, Pause and Skip in the corner; turn it back for everything else.
- **Exercise avatar** (1.6.3): in live mode the exercise's picture is a round avatar beside its
  name, so the sets come up sooner. Tap it or touch and hold for the movement big, the how-to steps
  and the tutorial.
- **Calmer words**: no pressure, no guilt. Rest days are part of training, nothing pushes through
  pain or exhaustion, and a record is celebrated only once it's saved.

### New in 1.4

- **Smart Trainer** (Settings → Smart Trainer, off until you switch it on or import rules): George
  puts together a brief for the AI that wrote your program (its instructions, the program, the last
  12 weeks of sets, today's energy and muscular load). The AI answers with a coach CSV: per exercise
  its role, rep range, reps in reserve, progression, set limits, a set type for good days and what to
  do after a stall, on a low-energy day or in a heavy week. Before each exercise George turns that
  into today's weight, reps, number of sets and set type, aimed at the most muscle growth you can
  recover from; one tap applies it ([docs/SMART_TRAINER.md](docs/SMART_TRAINER.md)).
- **Last time's weights**: the next workout starts at the weights you lifted last time (deload and
  test weeks keep the plan's), and every working set still to do shows your best weight for its reps.
- **Warm dark mode**: espresso grounds instead of black and solid body figures (the grounds became
  the handbook's navy in 1.6).
- **Thalia 1.12**: training and cardio minutes per day, and free workouts by kind
  ([docs/THALIA.md](docs/THALIA.md)).
- **Heart rate on the watch** (1.4.1): clock, heart rate and kcal on every live page; rest, hold and
  phase countdowns shrink to a small ring. In cardio phases the heart rate is the big number,
  coloured against the phase's heart-rate guide.
- **Heart rate on the iPhone** (1.4.2): while the watch records, live mode shows its heart rate
  beside the clock, and big against the guide in cardio phases. The set list got calmer: last
  time's numbers on the set that's due, one check per done set, "BW" for body-weight exercises.

### New in 1.3

- **Weeks and a program calendar**: one template per workout holds its week versions and
  alternatives (a short version, easy cardio); the program knows its start, its weeks and its
  deload and test weeks. Every Start surface shows the week it runs, a missed week is never skipped
  on its own, and you can repeat a week, move a session or adjust it once – planned, chosen and done
  stay side by side afterwards.
- **Strength and cardio in one workout**: the two parts are finished and counted separately ("Gym 2
  of 3 · Cardio 1 of 3"), and George writes each part for Thalia on its own.
- **Cardio phases with a phase timer**: warm-up, zone 2, intervals with active recovery and
  cool-down run back to back with their intensity guide (zone, RPE, an optional heart-rate range),
  on the iPhone, the watch and the Lock Screen (which moves on to the next phase by itself while
  the iPhone sleeps); skipped or stopped phases are never marked done, also when a watch's Skip
  arrives late.
- **CSV v2 and the AI prompt**: weeks, parts, phases and RIR in optional columns at the end (v1 files
  import as before), a preview that shows what is updated and what is new before one atomic import,
  loads you set kept on re-import, and a prompt that turns any written plan into the format
  ([docs/CSV_FORMAT.md](docs/CSV_FORMAT.md)).
- **Band strength**: band exercises show and step through band levels instead of kilograms, with a
  lighter band instead of "Lower weight".
- **Circuits at a glance**: supersets and circuits as a round-by-round overview, and long workouts
  with a clear outline.
- **iPad search** with results and detail side by side.
- **Cleaner sync and Health**: a backup restored on two devices is merged back to one copy by a
  single device, a "Stretch & Yoga" routine edited on two devices keeps both versions, and a
  workout moved to its last set takes the overnight calories out of the Move ring too.

Update George on every device before importing a v2 plan: George 1.2 shows such workouts read-only
and can't start them live.

### New in 1.2

- **One workout, many devices**: "Continue Here" hands a running workout to your iPhone, iPad or Mac;
  the other device lets go with a note, sets logged on both are merged, a second parallel workout is
  never started by accident, and a forgotten workout elsewhere ends at its last set.
- **Finish at the right time**: after a long idle stretch the finish sheet ends at your last set,
  Today asks "Still training?", and Apple Health gets one workout per session (the watch's or the
  iPhone's, never both), with pauses, and a continued workout only adds its new part.
- **Safer data**: Discard keeps what was already saved, finished workouts open read-only until Edit,
  Undo after deletes, full backups with automatic weekly copies and restore, CSV import that keeps
  your notes and asks before replacing, and a banner when iCloud sync has a problem.
- **Clearer numbers**: working volume and working sets everywhere, records that beat an earlier best,
  averages over the weeks you trained, break and rescue weeks shown like the streak, and the same
  streak on the watch, widgets and iPhone.
- **Mac and iPad**: a stable sidebar with list and detail side by side, live mode in its own Mac
  window, keyboard entry and Delete, two-column Today and Muscles, and list plus detail on iPad.
- **Faster**: saves and iCloud imports only refresh what changed; typing in past workouts, the
  exercise picker and Today no longer redo the whole history.

### New in 1.1

- **Thalia**: George tells Thalia (Binisoft's planner) which workouts you finished – a small file per
  day in the shared App Group on each iPhone, iPad and Mac, never anything from Apple Health.
  Settings → iCloud & Backups → Thalia; details in [docs/THALIA.md](docs/THALIA.md).

### New in v6

- **Hands-free**: Live Activity on the Lock Screen and in the Dynamic Island (what's due, the rest
  countdown, Start/Done, +15 s, skip rest), Siri and Shortcuts ("Start my workout in George",
  "Next set in George"), the Action Button, Control Center controls (Start Workout, Next Set, Skip
  Rest), Home/Lock Screen widgets (Up Next, This Week) and a watch complication. On Apple Watch the
  Live Activity is a small card of its own (set, exercise, countdown); tapping it opens George on the watch (1.4.3).
- **Apple Watch as a remote**: log the reps and weight you really did, lower the weight, do another
  exercise now, skip, mute, answer the coach's questions, energy check-in, a summary after saving;
  the set is the hero, Double Tap for Start/Done (Resume while paused), wrist taps for 3-2-1 and a
  buzz to switch sides in per-side holds.
- **Live mode you can trust**: nothing ends by accident, "now" stays put through edits, Undo after
  each tick, real pause, relaunch continues where you were, calm stretch/yoga flow with per-side
  holds, − / + steppers, auto-scroll, warm-up sets, plates per side, your exercise notes.
- **Planning**: plan the week in one go, missed plans on Today, starting a template reuses its
  planned session, log tennis or a run without a template, reminders, reorder, "Add to…".
- **Insights that answer questions**: "Beat last time on 3 of 4", strength trends per lift (e1RM),
  muscular load in % of your usual week, honest numbers in the first weeks, other sports count in
  recovery.

## Project layout

George follows the Binisoft handbook, Binisoft's internal app conventions (version in
`.binisoft-handbook`). Architecture: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

| Path | What |
|---|---|
| `Packages/GeorgeCore` | All logic without Apple UI frameworks: workout model, CSV, streaks, naming, stats, muscles, tour catalog, the fitness score, George AI's prompt and tools, partner records, the sister-app formats (tested on Linux) |
| `App/Sources` | iOS + macOS SwiftUI app (SwiftData models, services, views) |
| `Watch/Sources` | watchOS companion app |
| `Widgets/Sources`, `WatchWidgets/Sources` | iPhone widgets, Live Activity and controls; the watch's complications and control |
| `Shared` | Code compiled into the apps and extensions (HealthKit mapping, widget snapshot, intents; the widget views in `Shared/WidgetViews`) |
| `Config/` | Every identifier (`Base.xcconfig`), CI settings (`ci.env`), Info.plists and entitlements per platform |
| `cloudkit/schema.ckdb` | CloudKit schema of `iCloud.at.binisoft.george` |
| `Vendor/BinisoftKit`, `scripts/ci`, handbook workflows | Synced from the handbook – never edited here |
| `App/Resources/exercises.json` | Bundled exercise library (built by `make library`) |
| `project.yml` | XcodeGen spec (the `.xcodeproj` is generated) |

## Build

```bash
make check   # without a Mac: Core tests + syntax check
make open    # on a Mac: generates George.xcodeproj and opens it
```

Requires Xcode 26+. Accounts, secrets, CloudKit and TestFlight: [docs/SETUP.md](docs/SETUP.md).

## Status, privacy, licence

- **Status**: in beta on TestFlight (iPhone, iPad, Mac, Apple Watch).
- **Privacy**: no servers, no accounts, no analytics. Workouts sync through the user's own private
  iCloud; Apple Health numbers – and the fitness score made from them – stay on the device
  ([docs/HEALTH.md](docs/HEALTH.md), [docs/FITNESS_SCORE.md](docs/FITNESS_SCORE.md)). Training partners
  see only what each person shares from George, through iCloud – never Apple Health data
  ([docs/PARTNERS.md](docs/PARTNERS.md)). George AI sends data to Anthropic only with the person's own
  API key and their consent on that device; Apple Health values only behind their own switch, photos
  never ([docs/AI.md](docs/AI.md)).
- **Licence**: © Binisoft LLC, all rights reserved – the source is public to read, not to reuse
  ([LICENSE](LICENSE)). Third-party data: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **Feedback**: bug reports and ideas as GitHub issues are welcome; pull requests aren't accepted at
  the moment. Security problems: [SECURITY.md](SECURITY.md).
