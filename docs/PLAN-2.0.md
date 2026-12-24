# George 2.0 – plan: the smart coach

A short plan, as the Binisoft handbook asks for. The owner's list (Kv8), in order:

1. A **fitness score** from everything George knows, fitted to the person's goals and sent to Hera.
2. **George the AI** on the Claude API with the person's own key. It learns from workouts, gives tips, analyses
   performance, answers questions, builds workouts and tutorials, and coaches during and outside training.
3. **Other people** can use George with their own profile and build their own workouts.
4. **Accountability partners**: invite friends, share training, run competitions, check goals.
5. Everything works in English (and the AI answers in the language you write in).
6. **Nina and Hera**: nutrition from Nina; recovery, sleep, stress and mood from Hera.

What stays: the data model, the navigation, the 1.6 look and the watch's one-screen glance. The watch gets no new
pages and no new transient banners (owner rule from 1.6.3). There is no SwiftData model change.

## 1. Fitness score ("gfs-1", GeorgeCore `FitnessScore`)

- **Two numbers, kept apart.** The *fitness score* (0–100) is a slow trait that changes over weeks. Hera's
  *recovery* and *readiness* are fast states. George never mixes them into one number.
- **Five parts, each 0–100:**
  - **Cardio:** VO₂max against FRIEND 2022 age and sex percentiles, plus resting heart rate.
  - **Strength:** best e1RM (Epley, 1–10 reps) divided by body weight, for four lift patterns (squat, hinge,
    push, pull), against published strength standards.
  - **Consistency:** aerobic minutes against the Life's Essential 8 targets (150 min a week), strength days a week,
    and how much of the plan was done over the last four weeks.
  - **Body:** waist to height first, then body fat, then BMI.
  - **Recovery:** sleep duration and regularity, HRV against its own baseline, and resting heart rate (or Hera's
    scores when Hera shares them).
- **Fitted to the goal.** The parts are weighted by George's training goal (muscle, strength, fitness,
  endurance). The person's own **baseline** is the score of their first 28 days with enough data. Progress is shown
  against that baseline and against Thalia goals linked to George.
- **Missing data.** Weights are renormalised over the parts that have data, and the result carries a
  `coverage` value. There is no score below 50 % coverage; George says what to add instead. Each part also has a
  confidence.
- **Display.** The shown score moves smoothly (α ≈ 0.133 a day). Bands: 85+ Excellent, 70–84 Strong,
  55–69 Solid, 40–54 Building, under 40 Getting started.
- **Health rule.** The *full* score uses Apple Health values and never leaves the device. A *George-only* score
  (strength and consistency from George's own records) is the only one that may go to the exchange, iCloud or
  partners.
- **No medical claims.** "How it's calculated" lists every input, its weight and its source.

## 2. Hera and Nina

- **To Hera, through the exchange** (Hera's order in hera/docs/SISTER-APPS.md §George):
  - `value` / `unit` "min" on `workout.done` and `cardio.done`;
  - `session_effort`, `energy_before`, `hard_sets`, `volume_kg` and `muscle_load` per finished workout;
  - day facts `fitness_score`, `fitness_strength` and `fitness_consistency` from the George-only score.
  - All of them are plain-string metrics, origin "app", behind the existing "Deliver to Thalia" switch.
- **To Hera, device-only** (`<group>/George/hera/fitness.json`, format file `HeraFitnessFormat.swift`, copied
  verbatim into Hera). This carries the full score with its parts, coverage, band and the last 62 days. It follows
  the Serena → Hera pattern:
  - written only while `<group>/Hera/` exists;
  - excluded from backup, never in iCloud, never on the watch;
  - removed when switched off.
- **From Hera, device-only** (`<group>/Hera/sisters/scores.json`, format file `HeraScoresFormat.swift`, copied
  verbatim into George). This carries Hera's day scores (recovery, sleep, stress, energy, strain, nutrition) and
  mood for the last 14 days. Hera writes it next to its snapshot, and George reads it for the score's recovery part
  and, behind the Health switch, for the AI.
- **From Nina** (no change in Nina): George reads Nina's exchange day files (`kcal`, `protein_g`, `carbs_g`,
  `fat_g`, `water_ml`, `body_weight_kg`, the `habit.done` checks) through the shared `ExchangeFormat` reader.
- **Thalia** stays as it is. George's catalog reader already knows which Thalia goals link to George.

## 3. George the AI (BinisoftAI kit, `docs/AI.md` in the handbook)

- **The kit.** The kit goes from handbook v1.1 to main (v1.2), which brings the AI module. Info.plist gets
  `BinisoftSharedKeychainGroup`, so a key pasted once in any Binisoft app works in all of them. No model names
  anywhere: the list comes from the API and the person picks a model in Settings → George AI.
- **GeorgeCore `GeorgeAI`:**
  - a byte-stable English system prompt (persona from `BuddyCopy`; "answer in the language of the latest
    message");
  - a fixed `Tool` enum;
  - JSON schemas and result builders;
  - proposals;
  - routes with their effort and token limits;
  - the athlete brief, the transcript and the demo.
- **Read tools:** `get_workouts`, `get_exercise_stats`, `get_training_summary`, `get_fitness_score`,
  `get_recovery`, `get_nutrition`, `get_goals`, `search_exercises`, `get_memory`.
- **Proposal tools:**
  - `propose_workout`: JSON becomes program CSV v2 rows and goes through the existing `ProgramCSV` →
    `ImportPlanner` preview, so there is one validator and one preview;
  - `propose_tutorial`: saved into `UserExercise.instructions`;
  - `propose_memory_note`: "what George remembers", synced in `SettingsExtras` and editable in Settings;
  - `propose_coach_rules`: Smart Trainer coach CSV.
  - The AI only proposes; the person taps Add, and a single Undo takes it back.
- **Routes:**
  - chat (medium effort);
  - workout builder and weekly review (high);
  - post-workout review and tutorial (medium);
  - live cue (low, ≤ 140 characters, 12 s deadline, no retries; George's own scripted cues stay the fallback).
- **Live.** "Ask George" sits on the phone's live screen. The answer appears as one line and is spoken by the
  voice coach when it is on. A suggested load change is a one-tap chip, never applied on its own. Nothing runs on
  the watch.
- **Privacy:**
  - the consent sheet lists what is sent;
  - Apple Health values (and Hera's scores, which come from Health) go only with a device-only switch, off by
    default;
  - Nina and Thalia have their own switches;
  - photos are never sent;
  - chats are device-only files, one fingerprint per prompt version, so an app update opens old chats read-only
    with "Continue in a new chat".

## 4. Other people and accountability partners

- **Profile.** Each Apple ID already has its own George through its own iCloud. 2.0 adds a profile (display name
  and a buddy avatar) in `SettingsExtras`, a "Your name" step in Welcome and Settings → Profile & Partners. Other
  people bring their own Anthropic key.
- **Circles** (zone-wide `CKShare` in George's own container, synced with `CKSyncEngine` next to SwiftData; handbook
  CONVENTIONS §6):
  - one zone `circle-<UUID>` per circle;
  - invites are one-time links, also shown as a QR code;
  - each member writes only their own records;
  - record types `GCircle`, `GMember`, `GDay`, `GChallenge`, `GEntry`, `GCheer`, each a JSON payload with
    `modifiedAt` and `schemaVersion`.
- **What partners see** comes from George's own records only: workout days, minutes, sessions, hard sets, PR count,
  weekly-goal status and the George-only score if turned on. Nothing from Apple Health, Hera or Nina.
- **Competitions** run for 7 days or 4 weeks, on workout days, minutes, sets or sessions, or as a team "everyone
  hits their goal". Cheers are presets only, with no free text. People can mute, remove, leave or report
  (App Review 1.2), and "Delete partner data" covers 5.1.1(v).
- **Needs the owner:** a CloudKit schema deploy to Production, `CKSharingSupported` in Info.plist, and an external
  TestFlight group so friends can install George.

## 5. Order of work

1. Base: kit sync, exchange format, keychain group, version 2.0.0.
2. GeorgeCore lanes with tests: score, exchange and sister formats, AI, partner logic.
3. App lanes: score and Health reads, AI, partners, then the integration (navigation, Settings, demo screens, tour,
   docs).
4. Hera: read George's fitness file and show it; write the scores file.
5. Review, CI green with screenshots, TestFlight, report.
