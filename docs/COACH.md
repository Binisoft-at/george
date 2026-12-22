# George – workout coach, energy and profile

Everything that makes live mode feel like training with a coach. Every extra can be switched off in
**Settings → Live Workout & Coach** (voice: **Settings → Live Workout & Coach → Voice Coach**).

## What v6 changed in live mode

- **Nothing ends by accident.** Every Start button goes through `LiveWorkoutController.requestStart`:
  with another workout running, George asks – *Keep going*, *Finish it first* (opens its finish
  sheet) or *Save it and start* (saved properly, Apple Health included). Watch starts older than two
  minutes, or arriving while a workout runs, are dropped (`WatchCommandEnvelope.isFresh`).
- **"Now" stays put.** The current set is kept by id through edits (add, delete, reorder, swap –
  `WorkoutContent.resolveCurrent`). Unticking a mistaken tick makes that set current again and takes
  back what the tick started (rest, banner, question, pace). After every tick an **Undo** pill shows
  for a few seconds (also in the minimised bar).
- **Coach bar: one number.** Ready shows the rest still left, then “+1:46 over rest”; the headline is
  just NOW (always the accent colour – only lateness is tinted); “2:11 behind plan” appears only
  when it's over a minute (the full pace is in the panel). Rest is teal everywhere. With the Start
  button off, the button is Done in every phase (phone, watch, Live Activity).
- **Pause really pauses**: the clock, the rest and a running hold stop and resume where they were;
  no countdown or notification in between, and the pause doesn't count as rest (`PaceTracker.shift`).
- **Relaunch picks up where you were** (`LiveResume`): the rest still running, a started set, the
  plan's place, a pause. Only the device that runs a workout attaches to it; others show
  “Running on your Mac · Continue Here” instead of writing a stale copy. Continue Here moves it: the
  device that ran it lets go (“Continued on your iPhone”) and its watch, Live Activity and rest alert
  end; sets it saved late are merged in, never written over (see ARCHITECTURE.md, Live ownership).
  Continued on a Mac, the iPhone's Apple Watch keeps recording heart rate and calories until the
  workout ends there (HEALTH.md). “Start … Anyway” on another device ends the workout here with a
  toast (“UPPER was ended on your iPad”). Deleting it on another device asks first (“Running on your
  iPhone” – “It stops there too.”) and then ends it here as well. Undo brings back the record, not
  live mode – Continue Here picks it up again.
- **Stretch, yoga, mobility – a calm flow**: per-side holds run side 1 → “Switch sides” → side 2;
  the next hold starts by itself after the short rest (Settings → Live Workout & Coach → *Next hold starts by itself*); no
  banners, nudges or questions between poses, one short line “Next: Lizard Pose, 45 seconds”.
- **Questions only when they help**: the fatigue / reps-left card asks one thing at a time, saves
  each tap at once, never after holds or cardio, and its ⋯ menu has *Not in this workout* and
  *Stop asking*.
- **Less tapping**: the page scrolls to the set that's due; − / + buttons step reps and weight
  (no drag that fights the page swipe; VoiceOver: swipe up/down); the strip marks the exercise that's
  due with a filled ▶; new exercises start from last time's numbers; *Can't finish?* shows while a set
  runs; a double tap on the picture only acts on the exercise that's due.
- **At the station**: your own notes and links for an exercise (Exercise Library) show in live mode;
  *Band: red* chip for band work; *Add warm-up sets* (empty bar, 50 / 70 / 85 %) for heavy lifts;
  plates per side for barbell weights (bar weight in Settings) – in orange with “≈ 60 kg” when the
  plates at hand can't make up the weight (`PlateMath.load`), no hint above 1,000 kg (about 2,200 lb)
  or 60 plates a side, so a stray number on the keypad stays quick; “Last: …” opens the exercise's history.
  “Last time” and the prefill of a new workout pair sets by role: warm-ups with warm-ups, working
  sets with working sets, drop sets with drop sets (`WorkoutSet.matchingPrevious`).
- **Next time starts where last time ended** (George 1.4): a new workout's sets take the weights you
  really lifted in the same sets last time – in a normal week (or a workout without a plan) they
  replace the plan's weights; a deload or test week keeps its own weights and only fills empty ones.
  Reps stay as planned (`WorkoutContent.applyPrevious`, Settings → Workouts → *Start at last time's weights*).
- **Your best for these reps**: each working set still to do shows “🏆 Best for 8 reps: 82.5 kg”
  (“× 10” when it was done for more reps) – the heaviest weight ever done for at least the reps the set
  asks for, test weeks included; the keypad has it as a *best × 8* chip (`RepRecordIndex`).
- **The day steers the advice**: on a low-energy day or with high muscular load “Go up” becomes
  “Hold last time's numbers”, with overtraining-level load “A step lighter” (`ProgressionAdvisor`).
- **Supersets keep their rounds** after a swap or a drop set (`WorkoutContent.roundSlots`); a swap in
  straight sets gets its own block (never a fake superset). Rounds count working sets only: warm-ups
  run first as a lead-in (no round rest after them), a drop set stays in its round, and a swapped
  exercise's replacement continues its rounds (`WorkoutBlock.lanes`) – none of these is a set-count
  mismatch, and *Match sets* pads only the replacement, only with working sets.
- **Progression ignores drop sets**: top weight, missed reps and reps in reserve are judged on the
  working sets, and the effort question after a drop set is stored on the set before it.
- **Rest alerts are exact**: a skipped or finished rest never buzzes later; “10 seconds” isn't said
  when the app woke up late; the countdown and “Go” cut off a less important line.
- **Voice: Speak through** headphones & speaker / headphones only / follow silent mode, asked once in
  the first workout.
- **Saving is light**: typed values are saved after a short pause (and before ticks, finishing or
  leaving the app), live edits are not on the undo stack, and dashboards refresh at start and finish.
- **Finish**: Done (the accent) and Share right away at the bottom, a tap shows everything, Reduce Motion turns
  the animation off; *Beat last time on 3 of 4* with a “vs. last time” card (`StatsEngine.compare`);
  heavier loads offer *Update Loads* (only heavier weights go into the matching working sets; sets
  and rep ranges stay), changed sets or exercises offer *Update Template* – both list the exact
  changes first and can be undone; drop sets and warm-ups added during the workout, a missed rep
  target and fatigue answers never go into the template (`WorkoutContent.asTemplate(mode:base:)`);
  a workout without a template can become one; a
  matching **cool-down** routine is offered (`RoutineLibrary.coolDown`). Effort defaults by kind.
- **Empty workout** (tennis, a run): add exercises, use a routine's moves, or just track the time; it
  finishes as completed, not “stopped early”.
- **iPad and Mac**: the plan as a list next to the exercise; keyboard: ␣ Start/Done, ←/→ look,
  ⌥←/→ move the plan, menu bar Workout and Go menus.

## Flow of a set (v3)

Each set goes **ready → working → resting**:

| Phase | Bottom bar | Ring |
|---|---|---|
| **Ready** | NOW + exercise, set 2 of 4; “+0:23” once the rest is over; round **Start** | time since the last set, accent → amber → red against the planned rest |
| **Working** | SET IN PROGRESS + the set time, or the hold / phase countdown in green; round **Done** | a timed set (warm-up bike, plank) counts down and ticks itself off at zero; a rep set shows how long it's going |
| **Resting** | REST · UP NEXT + what's next, the rest left in teal, −15 s / +15 s; **Start** skips the rest | the rest countdown (teal) |

- **Start** is the moment you really begin – George compares that with the planned rest (gap =
  end of last set → start of this one) and keeps a running total: “2:10 behind plan”. Ticking a set
  without Start works too: the start is then estimated from the set's typical work time. Off in
  Settings → Live Workout & Coach → *Start button*.
- **The plan leads, swiping only looks** (v4). Swiping pages or tapping the strip shows another
  exercise without changing what's due; a "Just looking · Back" pill (the coach bar right below names what's due) takes
  you back, and each exercise shows where it sits: *Due now*, *Later in the plan*, *Still open –
  skipped earlier* or *Done*. Supersets go round by round (A1 → A2 → A1 …).
- **Off plan**: tick a set of another exercise and it counts – George says so ("Off plan: Rows. Next
  on plan: Bench Press.") and asks: *Stay on plan* or *Continue with Rows* (the plan then goes on
  from there). The panel's **Back / Skip** move the plan on purpose; skipped sets stay open.
- **Tap the bar (or swipe up)** for the full panel: the big ring, NOW / NEXT / THEN, previous /
  pause / next, ±15 s and skip rest, Start/Done, and **Pace**: behind or ahead of plan, this break
  (planned vs. took), the average break, the finish time at this pace against the planned time, a
  chart of every break (bar = actual, line = planned) and tips (“your breaks run 0:45 over – set up
  the weight in the last 15 seconds”; rest guideline from your profile). Swipe down to close.
- **Can't finish a set?** (v5) *Lower the weight* under the current set (and in the panel): tap the
  reps you managed, pick a lighter weight (−1 step, −2 steps, −20 %, −30 %) – the set counts, a
  drop set starts right away without rest, and (by default) the remaining sets get the lighter
  weight too. `WorkoutContent.dropWeight`.
- **Exercise not available?** (v5) *Swap* on the exercise card (long-press a superset column, or
  the panel): alternatives for the same muscles, a different machine first
  (`ExerciseCatalog.alternatives`), or the whole library. Sets already done stay with the old
  exercise; the open ones move over with their reps (weights cleared). `WorkoutContent.swapRemaining`.
- Countdowns say “Three – Two – One” one per second, each with a tap.
- After an exercise's last set: **how fatigued are your chest and triceps?** 25 / 50 / 75 / 100 % (and,
  for rep sets, reps left). The fatigue scales that exercise's muscular load (50 % neutral, 100 %
  ×1.4) – so freshness reflects how hard it really was.
- Apple Watch: the same **Start set** button after a rest, the planned rest with the delta, and the
  running total. Every live page keeps the clock, heart rate and kcal on top; a rest, hold or phase
  counts down in a small ring beside what's next, never across the whole screen. In cardio phases
  the heart rate is the big number – green inside the phase's heart-rate guide, cyan below, orange
  above (the phone sends the guide while *Show heart-rate guides* is on; orientation only, no alerts).
- iPhone, while the watch records: its heart rate beside the live clock (gone after 20 s without a
  new reading), and in cardio phases big on a capsule against the phase's guide – blue below, green
  inside, orange above. Pace & Controls also shows the watch's kcal.

### The coach bar (v8)

One floating bar at the bottom of live mode: a small eyebrow, the name, one big number, one short
line, and a 64-pt round primary with its ring. The number counts by itself; it rolls only when it
really changes (a new phase), not every second. With larger text it stacks: the line, a bar
instead of the ring, ±15 s on their own row, a full-width primary. ␣ presses the primary.

| Eyebrow | When | Number | Line |
|---|---|---|---|
| **GET READY** | the first set, before anything was ticked | – | set 2 of 4 · the numbers |
| **NOW** · **NOW · WARM-UP** · **NOW · DROP SET** · **NOW · ROUND 2 OF 4** | the set that's due, waiting for Start | what's left of the planned rest, then the time over it (“+1:34”) | the numbers and the planned rest |
| **NEXT IN ROUND · NO REST** | a superset hands over straight to the next exercise | – | the letter (A2) and “Straight on” |
| **SET IN PROGRESS** | a rep set runs | the set time | set 2 of 4 |
| **HOLD** · **SIDE 1 OF 2** · the phase | a timed set or a cardio phase runs | the countdown (green) | what's next |
| **REST · UP NEXT** | resting | the rest left (teal) | −15 s / +15 s and what's next |
| **NEXT** | the page shows the countdown itself (a cardio run, a hold's dial) | – | “Active recovery · 3:00”, “Lizard Pose · 45 s” or “Last phase” |
| **NEXT PART** | strength done, the cardio waits | – | the cardio's title; the primary is **Start Cardio** |
| **PAUSED** | paused | the clock, grey | “Clock and rest stopped”; the primary is **Resume** |

With every set done the bar is one full-width **Finish Workout** (an empty workout: Finish and
*Add Exercise*). The first state is GET READY, never “+0:00”.

**Lateness** (the waiting number and its ring, after the planned rest): the accent up to the
slack, amber past it (never orange, the action colour – 1.6), red only past the slack + 90 s. The slack follows the day's pace: calm
90 s, normal 30 s, full energy 15 s (`CoachIntensity.paceSlack`,
`LiveWorkoutController.lateness(waiting:)`). The coach bar never turns red for a set that's just
a little late.

### One notice at a time (v8)

Above the coach bar there is room for one notice, by priority: off plan / “Just looking”, the
fatigue or reps-left question, the energy check-in, the voice intro, “Apple Watch stopped
recording”, a celebration line. Nothing floats over the page. After a tick, *Undo* sits in the
card when the card came from that tick (the question after the last set, an off-plan tick);
otherwise the Undo pill shows on its own, or as a compact row under another notice. VoiceOver
reads each new notice once (`LiveNoticeSlot`).

### The top and the page (v8)

The top bar holds the title and the workout clock (it counts by itself, grey while paused), with
the watch's heart rate beside it; *Add Exercise* is the ⋯ menu's first item. Under it one quiet row:
“3 of 17 sets”, a thin progress bar and the pace chip. The exercise strip steps aside while the
page scrolls down and comes back on the way up (iPhone only). The muscles worked so far are a tile
in Pace & Controls. The set that's due has its eyebrow, “Last … · Best for 8 reps: …” on one
line and its numbers big (− / + 48 pt wide); every other set to do keeps its best line, and done
sets are one line. A superset shows the due round in full (A1 → A2, NOW on the cell that's due),
the next round dimmed, and folds the rounds done (“Rounds 1–2 · A1 15 × 16 kg · A2 20”) and the
later ones (“+2 more rounds”). A cardio run has one countdown with Pause and Skip Phase right under
it, “12:03 of 35:00 · Next: …” and End Cardio below the steps; the coach bar starts it.

The screen stays awake only while live mode is on screen and George is in the foreground
(Settings → Live Workout & Coach → Keep screen awake – switching it takes effect at once); minimised or
in the background it locks as usual.

### Opening and the tray (v9)

On the iPhone live mode grows out of what opened it: Today's hero card or the bar at the bottom of
the tabs zooms into the full screen and back (`LiveZoomSource`, `LiveCoverRoot`). Opened from a list,
Siri or the Lock Screen it slides up as before, and only then can the title be pulled down to
minimise (with the zoom, the system's own swipe does that); the chevron and Esc always work.

**Pace & Controls** is a tray that opens at half height: a small ring with what's happening and the
workout clock, then the controls (Back, Pause, Skip, Lower weight, Swap, the rest's ±15 s and the one
accent primary), then now / next / then, the pace and the numbers with *Muscles so far*. Pulled up
it shows everything. On the Mac it stays a column with the big ring.

The page's own buttons are quiet (`.georgeSecondary`): Swap, Add Set, the tutorial row (red only on
the play icon), warm-up and band chips, *Can't finish?* (its icon in the caution colour). The accent
fill is the coach bar's primary – and in the tray, the finish sheet and the finish screen their one
primary. Live mode's tips (how a set works, Start, Swap, Lower the weight) take turns, one at a
time, and wait while a notice card shows (`EnvironmentValues.liveTips`, `GeorgeTips.liveNoticeShowing`).

### Haptics (v9)

One haptic per event. Taps that land within 0.15 s of each other play once: a stronger one replaces a
weaker one, a weaker one is dropped (`Haptics` in `Prefs.swift`; Settings → Live Workout & Coach →
Haptics turns all of them off). They play from the controller, so they also come while live mode
is minimised.

| iPhone | Haptic |
|---|---|
| Start (a workout) | heavy |
| Start (a set), back to the set that's due, Skip / Back, a question answered, a band or keypad chip | light tap |
| Set done | success |
| Set done that's a new best weight for its reps | one heavy bump (no success on top) |
| Lower the weight (the drop set begins) | heavy |
| Swap, warm-up sets added, off-plan set kept, Match sets, Apply | success |
| A set done off plan | warning |
| − / + on a number | selection click; a firm click when it lands on last time's value or the best for the reps |
| Swiping to another exercise, the exercise strip, ←/→ | selection |
| Rest: 10 s left · 3-2-1 · rest over | light tap · light tap each · heavy |
| Hold: switch sides · done | heavy · success |
| Over the planned rest (up to two nudges, never on calm days) | warning |
| Start refused, another workout running | warning |
| Finish Workout | success (once the workout is saved) |
| Finish screen: the check springs in · records light up | success · heavy |

| Apple Watch | Haptic |
|---|---|
| Set done (ticked or logged) | success |
| Set unticked, ±15 s, skip rest, other small changes | click |
| Set started, resume | start |
| Pause | stop |
| Rest over, switch sides, next cardio phase | notification |
| Hold or last phase done, Finish | success |
| A start from the phone that never came | failure |
| A set done on the phone (not within 4 s of the wrist's own action) | success, at most every 2 s |

### Rest alerts while the phone is away

When the rest ends with George in the background, the phone shows a notification. If Apple Watch
is recording (heard within 90 s) and no headphones are connected, the wrist already buzzes: the
phone's alert is then **passive** – it lands silently in Notification Centre with no sound and no
spoken “Go!” (`RestAlertPolicy`). It turns active again as soon as the watch stops recording. A
workout's alerts are grouped in one thread and cleared when it ends; starting a workout clears
today's training reminder.

Rest guidelines behind the tips: rests longer than ~60–90 s are at least as good for muscle growth
as short ones (Singer et al. 2024, Bayesian meta-analysis; Grgic et al. 2017 review), heavy compound
lifts profit from 2–3 min (Schoenfeld et al. 2016). Your range comes from Settings → Your Training →
Your Profile.

## Voice coach (v3)

- **One queue, no chatter about the past**: every line belongs to a set; when you move on, lines
  about other sets are dropped, and anything that waited more than a few seconds is skipped.
- **You choose when it speaks** (Settings → Live Workout & Coach → Voice Coach → When the coach speaks): next set, rest
  starts, countdown (10 s, 3-2-1), go, timed sets, exercise done, records, halfway/last set, over the
  rest, cheers (off by default), start/finish.
- **Music**: lower it while speaking (iOS ducking, given back 0.4 s after the last line), keep it as
  it is, or pause it. Voice volume and speed sliders. **Mute** for one workout: ⋯ menu or the panel.
- **Voices**: the best installed iPhone voice (premium/enhanced first, male preferred – download
  “Evan (Premium)” or “Nathan (Premium)” in iPhone Settings → Accessibility → Spoken Content → Voices),
  or **Natural (ElevenLabs)** with your own API key, stored only in this device's Keychain. Lines
  are generated once and cached; if a line isn't ready in 1.6 s (or there's no internet) the iPhone
  voice says it. Code: `VoiceCoach.swift`, `NaturalVoice.swift`, `GeorgeCore/CoachScript.swift`.
- **Phone locked**: with *Keep coaching when the phone is locked* on and no Apple Watch recording,
  George starts an iPhone workout session (iOS 26 HealthKit, no builder – nothing extra is saved;
  `PhoneWorkoutSession.swift`) and has the `audio` background mode, so cues can keep coming while
  locked. (`workout-processing` is a watchOS-only background mode – App Store Connect rejects it on
  iOS.) Whether iOS keeps George running between cues has to be checked on a device. As a fallback
  the rest-end notification plays the spoken “Go!” as its sound (rendered into Library/Sounds);
  while George is open, that notification stays silent.

## Stretch & yoga (v3)

The library has 162 stretches, 107 yoga poses (with Sanskrit names, Sun Salutation A/B and their
parts, flows) and 56 mobility drills. **Programs → Stretch & Yoga Routines** (Mac: sidebar →
Stretch & Yoga): nine ready-made routines
(Morning Mobility, Desk Break, After the Gym, After the Run, Hip Openers, Sun Salutation Flow,
Evening Wind-Down, Tennis Warm-Up, Shoulders & Upper Back) – *Start Now* or *Add to My Templates*
(program “Stretch & Yoga”), then edit, start or share like any template. Definitions:
`GeorgeCore/Routines.swift` (a test checks every move exists in the library).

**How to** (v6.1): every stretch, yoga pose and mobility drill shows its steps in live mode right
under the name (a "How to" card, foldable): starting position, how to get into it, where you feel it,
breathing and hold, one common mistake or easier option – plus a safety line where sources warn
(neck in Plow and Shoulder Stand, knees in Frog, pregnancy in Corpse …). "Photos · Yoga Journal" /
ACE / NHS … opens a checked how-to page with photos or video in the app; "Video" searches YouTube.
Routines unfold each move to its steps. The guidance was checked against reputable pages for all 325
moves and written in George's own words (`data/howto.json`, see `data/README.md`).

## Sharing routines (v3)

Any template → **Share** (toolbar): a **PDF** for anyone (numbered exercises with sets/holds, muscles
and the key cues), a **George file** (`.csv` – opens straight in George as a template) or plain text.

## Live mode

| What | How it works | Code |
|---|---|---|
| **No big Done button** | Each set is clearly *done* (filled, ✓), *current* (highlighted, "NOW", big numbers) or *open*. Tick whichever you did. The bottom bar shows what's next and a set timer instead. ␣ still completes the current set on a keyboard. | `LiveWorkoutView`, `LiveSetRow` |
| **Typing numbers** | Tap a number → big keypad with the phone's decimal key; "62,5" and "62.5" both work. Chips: last time, previous set, plan, best for the set's reps, ± one step. "Same for the rest" copies to the following open sets. Drag a number sideways to step it. Long-press a set for every field. | `ValuePadSheet`, `ValueTile`, `NumberParser` |
| **On the Mac** | Live mode is a window of its own ("Workout"), so templates, history and muscles stay usable next to it. Closing it only hides live mode; the bar at the bottom of the main window or ⌘↩ bring it back, and the Workout menu (Add Exercise, Finish, Discard …) brings it forward. The keypad opens as a popover on the clicked number, Pace & Controls as a column on the right. | `LiveWindowRoot`, `ValuePadPopover`, `LivePanelPresentation` |
| **Edits that stick** | In a workout a number changes what was done; while the set is still open the plan follows, so the set always shows what you typed. Templates change their plan. Finished sets show "Plan was …" when they differ. | `WorkoutSet.setValue(_:_:inSession:)` |
| **Supersets side by side** | One page per superset/circuit: exercises as columns (A1, A2), a warm-up row first, then one row per round, the current cell highlighted. "Match sets" evens out different round counts (adds copies of the last working set to each exercise's last part – a swapped exercise's replacement, never the one it replaced – and removes only open sets). Also in the editor's group header. | `SupersetCard`, `WorkoutContent.matchSetCounts`, `WorkoutBlock.matchRounds` |
| **Set timer against dawdling** | Time over the planned rest in the coach bar: accent up to the slack (calm 90 s, normal 30 s, full energy 15 s), orange past it, red past the slack + 90 s. Up to two gentle nudges per gap (haptic + voice), never on calm days. | `PaceTracker`, `CoachBar` |
| **Momentum** | One quiet row under the title: sets done of all, a thin progress bar, and a flame that breathes when sets come on time (“Easy day” / “Calm flow” on calmer days). The muscles worked so far fill in Pace & Controls. Bursts on each tick; one line for "exercise done", new best weight and halfway. | `MomentumHeader`, `FlameBadge`, `MiniBodyFill`, `BurstView`, `CelebrationBanner` |
| **Voice coach** | "Let's go. First up …", "Rest 90 seconds", "10 seconds", "Go! Bench Press, 8 reps at 62.5 kilos", "Bench Press done", "New personal best!", the finish summary. Ducks music while speaking. | `VoiceCoach` |
| **Smart questions** | After the last working set of an exercise (at most 4× per workout): how fatigued the muscles are, then "How many more reps could you have done?" 0 / 1 / 2 / 3+ → stored as RPE (10 − reps in reserve). One question at a time in the notice slot, with *Undo* for the tick that asked it. | `EffortRequest`, `FeedbackCard`, `LiveNoticeSlot` |
| **What to try today** | Before the first set: "Go up: 8 × 65 kg – last time 3+ reps were left". Double progression with reps in reserve: add weight at the top of the rep range or with 3+ left, add a rep with 1–2 left, match an all-out set, go lighter after missed reps at full effort. Tap to apply to the open sets. Hidden while the open sets already hold the advice (last time's prefill), so it shows only when a tap would change something. | `ProgressionAdvisor`, `ProgressionChip` |
| **Smart Trainer** (Settings → Smart Trainer, off by default) | Replaces "What to try today" with a card per exercise: weight, reps, number of sets and set type for today, from the rules the AI that wrote the program sends back (George coach CSV v1), the exercise's history, today's energy and the muscular load. Apply sets the open sets; "Not today" keeps the plan. Deload and test weeks follow the plan. See [SMART_TRAINER.md](SMART_TRAINER.md). | `SmartTrainer`, `SmartTrainerCard`, `SmartTrainerView` |
| **Low-energy days** | Energy check-in before the first set (1–5, skipped if you answered on Today). 1–2 → *Calm*: no nudges, more slack, "Easy day". The ⋯ menu → Today's Pace switches any time. Celebrations (Lots / Subtle / None) in Settings → Live Workout & Coach. | `CoachIntensity`, `EnergyCheckInCard` |

## Finish

Finish sheet (a half-height sheet over live mode on the iPhone, v9): an accent progress ring with
“15 of 18 sets · 52:10” (*End early?* while sets are still open), effort pre-filled from the
reps-in-reserve answers, and one accent **Finish Workout** at the bottom (*Keep Going* closes it). **Left running?** (v7) After half an hour without a set the sheet offers *End at
last set* (on by default: last set + its rest, the time can be changed), so a workout finished the
next morning doesn't become a 12-hour, 5,000 kcal one; without a chosen time a gym, band or bodyweight
workout whose clock passed 4 h ends at its last set anyway, and a watch's Finish counts from its tap
(also when it arrives hours late). After three hours without a set Today asks *Still training?* –
*Finish at 18:45* or *Continue* – instead of reopening live mode (`FinishTime`, `StillTrainingBanner`).
Finish reads the history from the shared index before it saves (records, "compared with last time")
and moves the store's counters once, before the summary and the watch's snapshot; Start opens live
mode first and works out the best weights at the first weighted tick. A tick sends the watch and Lock
Screen one update and writes where the workout stands once (`syncLive` runs once per main-actor turn).
Then **full screen** (v4, `FinishCelebrationView`) – on the iPhone it crossfades in the same cover
as live mode (v9, `LiveCoverRoot`), so Today never flashes in between; the Lock Screen card turns
into “Workout saved · 52 min · 18 sets · 2 records”. Since 1.6 the finish is calm, by the Unison
Buddy handbook: it follows the app's light or dark appearance on plain cards, and everything shows at
once. George (88 pt in Compact, 108 pt in Full, none in Quiet) stands on a soft orange glow, and once
the save is confirmed he lifts once (under a second; not with Reduce Motion or Celebrations *None*),
with “Your workout is saved.” If the save didn't go through, the screen says so instead, without
George's line or records. Sets still missing a
value show as “N sets are missing a value”, with *Add Values*, which opens the workout in Edit; you can
also leave them open. Then the numbers, how they compare with last time, records in gold (only those
the saved workout set, `StatsEngine.newRecords`), the muscles worked in a warm heat ramp on a solid
body (never an X-ray look), and a line that fits the workout (`FinishQuote` – written for George:
records, low-energy days, streaks, stopping early, long sessions; never "push through"). Then View
Workout, "update the template?", and at the bottom **Done** (the accent) beside a clear-glass
**Share**.

**Share** (v4): a picture – *Orange* (George's deep orange, the default), *Navy* (the handbook's navy)
or *Light* (white paper), as a post (4:5,
1080 × 1350) or story (9:16, 1080 × 1920): George's tile, date, title, time / sets / lifted, the
body map (a warm heat ramp on Orange and Navy, peach to deep orange on Light), top lifts, a record in
gold, the streak. Only the picture is shared.
The routine PDF uses the same palette (`BrandPalette`), with a deep orange band and George's tile. Finished workouts show an overview at the top
of their page (`RecapOverviewSection`); Share is in that page's toolbar.

## Energy over the weeks

- Check-ins come from **Today** ("How's your energy today?", once a day, changeable) and before a
  workout. Stored as `EnergyCheckIn` (synced; self-reported, not Health data).
- **Progress → Energy**: weekly averages, trend, best/lowest weekday, a **rhythm** (autocorrelation of
  the detrended daily series over 5–40 day lags; needs ≥ 30 check-ins over ≥ 6 weeks with at least 60 %
  of the days logged, and a real peak: r ≥ max(0.3, 2/√(n − lag)), the highest within a quarter of the
  lag, a dip below zero before it, still positive at twice the lag, covered 2.5 times – random check-ins,
  a step or a slow decline show no rhythm), the link with workout performance (volume against the usual
  for the same workout), and – with Apple Health – with sleep and HRV. Only a clear rhythm (r ≥ 0.5)
  becomes the "Energy often dips around Wed" hint on Today and the low-energy day in Plan Week.
- **Apple Health signals** (Settings → Live Workout & Coach and the Energy page): HRV, resting heart rate and
  sleep vs. your own 30-day median → "Your body says: take it easy today", shown in the check-in with a
  suggested level. **State of Mind** moods can fill in days without a check-in. Both are read on demand
  and kept in memory only – Health data never goes to iCloud (App Store guideline 5.1.3).

Code: `GeorgeCore/Energy.swift`, `GeorgeCore/HealthSignals.swift`, `EnergyView.swift`,
`HealthKitManager+Signals.swift`.

## Your profile – what's optimal for you

Settings → Your Training → Your Profile: birth year (or the age from Apple Health, kept on the device), experience and
goal. From it (`TrainingProfile`):

| | Example (intermediate, muscle) |
|---|---|
| Hard sets per muscle and week | 10–16 (beginner 6–10, advanced 12–20; strength 6–12) |
| Reps per set / reps in reserve | 6–15 / 1–3 (60+: 8–15) |
| Rest between sets | 1.5–3 min |
| Recovery before the same muscle works hard again | 48–72 h, ×1 up to 30 then +0.8 %/year (max ×1.35) |
| Muscular load | 80–130 % of the usual (80–120 % for beginners and 60+) |

The muscle screens use these targets (bands, "below/in/above target"), the freshness model stretches
recovery with age, and muscle detail, muscular load and Settings show an **Optimal for You** section
with the sources (Schoenfeld 2016/2017, Pelland 2024, ACSM 2009). Guidelines, not rules.

## Settings → Live Workout & Coach

**Between Sets**: Start button · Start the rest timer by itself · Default rest · Next hold starts by
itself · Keep screen awake. **Questions**: Energy check-in · Use sleep and HRV from Apple Health ·
Ask how fatigued the muscles are · Ask how many reps were left. **Cardio**: Show heart-rate guides.
**Feedback**: Voice Coach (its own page: the voice, when it speaks, the music) · Celebrations
(Lots / Subtle / None) · Sound when rest ends · Haptics · Nudge when I'm over the rest. The switches
are device-local (`Prefs`) and on by default; the default rest and the heart-rate guides sync.
