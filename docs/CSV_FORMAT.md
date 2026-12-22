# George program CSV — format v2

One CSV file describes one or more **programs** (folders) with their **workouts** (templates).
Header names are case-insensitive, column order doesn't matter, and lines starting with `#` are
comments. Comma, semicolon or tab separated files all work. Use `.` for decimals.

There are two versions, and George reads both:

- **v1** — one row per exercise; what George has always read. A v1 file is read exactly as before.
- **v2** — v1 plus optional columns at the end for **multi-week plans** (weeks, week versions,
  deload and test weeks, alternatives such as a short version), **strength and cardio parts** in one
  workout, **cardio phases** (warm-up, zone 2, tempo, hard intervals, active recovery, cool-down) with
  an intensity guide, and **RIR** targets. Every v1 column keeps its meaning.

**Update George on every device before importing or using a v2 plan.** An older George ignores the
new columns and puts every week's rows into one workout; it can still plan and log a v2 workout, but
not edit or start it live.

## Which version a file is

A file is **v2** when a comment line above the header reads `# George program CSV v2` (any case),
or when its header has one of these columns: `program_key`, `program_start`, `program_weeks`,
`program_end`, `workout_key`, `week_kind`, `training_part`, `cardio_phase` (`phase_type`),
`recovery_placement`. Everything else is v1.

The other v2 columns — `week` (`weeks`, `program_week`), `week_label`, `variant`, `variant_title`,
`role`, `zone` (`target_zone`), `hr_guide` (`heart_rate_guide`), `rir` (`reps_in_reserve`,
`target_rir`) — are generic names a spreadsheet may already use, so they are read **only in v2
files**. In a v1 file they are ignored like any unknown column (a "Week" column keeps working as
before); the import preview lists them as ignored columns. Write the `# George program CSV v2` line
to use them.

## v1: one row per exercise

Only `exercise` is required. Everything else is optional.

```csv
program,workout,workout_subtitle,workout_type,workout_order,schedule,section,group,group_style,rounds,rest_after_round,exercise,sets,reps,weight,unit,load,duration,rest,per_side,set_type,notes
Elastic Bands – Tennis,UPPER,UPPER BODY + SHOULDER/WRIST HEALTH,band,2,Tue;Thu,PREHAB,,,,,External Rotation with Band,2,15,,,light band,,30,yes,warmup,Elbow tucked
Elastic Bands – Tennis,UPPER,,,,,PREHAB,,,,,External Rotation with Band,2,12,,,light band,,30,yes,,
Elastic Bands – Tennis,UPPER,,,,,MAIN,A,superset,4,75,Band Bent-Over Row,4,"15,12,12,10",,,heavy band,,,,,
Elastic Bands – Tennis,UPPER,,,,,MAIN,A,,,,Band Chest Press,4,"15,12,12,10",,,heavy band,,,,,
Elastic Bands – Tennis,UPPER,,,,,MAIN,,,,,Band Face Pull,3,15,,,medium band,,45,,,Pull to eyes
Elastic Bands – Tennis,UPPER,,,,,CORE,,,,,Side Plank,3,,,,,30s,30,yes,,
```

A complete sample lives in `samples/elastic-bands-tennis.csv`.

**Decimals and lists in semicolon files.** Excel and Numbers in a comma locale (Austria, Germany …)
save `;` files with `62,5`. In a semicolon file a comma in `weight`, `duration` and `distance` is
therefore a decimal point, and per-set lists are written with `/`: `60/62,5/65`. A cell with several
commas (`15,12,10`) is still a list. In a comma file a quoted `"62,5"` is read as 62.5 too (one digit
after the comma, or two when `sets` is 1); `"20,25"` with more sets stays a list of 20 and 25. `/`
works as a list separator in every file.

## Columns

The full header in its documented order (George exports it this way; when you write a file, leave
out the columns you don't need — the order is free):

```
program,workout,workout_subtitle,workout_type,workout_order,schedule,section,group,group_style,rounds,rest_after_round,exercise,exercise_type,sets,reps,weight,unit,load,duration,distance,rest,tempo,rpe,per_side,set_type,notes,tutorial_url,muscles,equipment,program_notes,program_color,workout_notes,tags,exercise_id,mode,image_url,program_key,program_start,program_weeks,program_end,workout_key,week,week_kind,week_label,variant,variant_title,training_part,role,cardio_phase,zone,hr_guide,recovery_placement,rir
```

The first 29 columns are the original v1 header, the next 7 have been read since v1 and exported
since George 1.2, and the last 17 are v2. Also read (not exported): `weight_lb` and
`estimated_minutes` (ignored — George computes the duration).

**Program & workout** (blank `program` and `workout` cells inherit from the row above)

| Column (also accepted) | Meaning | Example |
|---|---|---|
| `program` (`project`, `plan`, `program_name`, `programme`) | Program (folder) name | `Elastic Bands – Tennis` |
| `program_notes` (`program_description`) | Notes for the program (one row is enough) | `12 weeks, deload in week 4` |
| `program_color` (`color`, `colour`) | Program color as hex | `#FF9500` |
| `workout` (`workout_name`, `template`, `routine`, `day_name`, `session`) | Workout/template name | `UPPER` |
| `workout_subtitle` (`subtitle`, `focus`, `description`) | Focus line shown under the name | `UPPER BODY + SHOULDER/WRIST HEALTH` |
| `workout_type` (`type`, `kind`, `category`) | `gym`, `band`, `bodyweight`, `core`, `hiit`, `cardio`, `stretch`, `yoga`, `mobility`, `sport`, `other` — or any word (e.g. `tennis`) | `band` |
| `workout_order` (`order`, `day_number`) | Position in the program's rotation (1, 2, 3…) | `2` |
| `schedule` (`schedule_days`, `days`, `weekday`, `weekdays`) | Usual weekdays, separated by `;` | `Tue;Thu` |
| `workout_notes` | Notes for the whole workout | `Keep rest short` |
| `tags` (`tag`, `labels`) | Tags separated by `;` | `tennis;prehab` |
| `estimated_minutes` (`minutes`, `duration_min`, `est_minutes`) | Ignored: George computes the duration | |

**Structure**

| Column (also accepted) | Meaning | Example |
|---|---|---|
| `section` (`part`, `phase`, `segment`) | Heading the exercise sits under | `WARM-UP`, `MAIN` |
| `group` (`superset`, `block`, `superset_group`, `group_id`) | Same letter on consecutive rows = superset / circuit. `A1`, `A2` also work. Empty for straight sets. | `A` |
| `group_style` (`block_style`, `style`, `group_type`) | `superset`, `circuit`, `emom`, `amrap`, `interval` (default: 2 exercises = superset, 3+ = circuit) | `superset` |
| `rounds` (`round_count`) | Rounds of the group: each exercise gets this many working sets. Warm-ups and drop sets don't count and stay; extra working sets are left out with a warning. | `3` |
| `rest_after_round` (`round_rest`, `rest_between_rounds`) | Rest after each round of the group (time notation below) | `60` |

**Exercise & sets**

| Column (also accepted) | Meaning | Example |
|---|---|---|
| `exercise` (`exercise_name`, `name`, `movement`, `exercise_title`) | Exercise name (**required**). Library names get images automatically. | `Band Face Pull` |
| `exercise_id` (`library_id`) | George's exercise id (exported; keeps the history together when a name changes) | |
| `exercise_type` (`exercise_kind`) | Type for this exercise if different from the workout | `stretch` |
| `mode` (`measure`, `tracking`) | `reps`, `time` or `distance` (inferred if empty) | `time` |
| `sets` (`set_count`) | Number of sets | `3` |
| `reps` (`repetitions`, `rep`, `target_reps`) | `12`, a range `8-12`, `AMRAP`, or a per-set list `15,12,10` | `8-12` |
| `weight` (`weight_kg`, `kg`, `load_kg`) | Weight per set, or a per-set list `20/22.5/25`. 0–1000 kg; other values are clamped with a warning. | `20` |
| `weight_lb` (`weight_lbs`, `lbs`, `lb`) | Weight in lb, used when `weight` is empty | |
| `unit` (`weight_unit`, `units`) | `kg` (default) or `lb` | `kg` |
| `load` (`band`, `resistance`, `intensity`, `band_color`) | Free-text load: a band, a machine level | `red band` |
| `duration` (`time`, `hold`, `duration_sec`, `seconds`, `duration_s`, `hold_sec`) | Time per set (time notation below) | `45 s` |
| `distance` (`distance_m`, `meters`) | `400`, `400m`, `1.5km`, `1 mi` | `400m` |
| `rest` (`rest_sec`, `rest_seconds`, `rest_s`) | Rest after each set of the exercise (time notation below) | `90` |
| `tempo` | Tempo notation | `3-1-1` |
| `rpe` (`target_rpe`, `effort`) | Target RPE (1–10; other values are clamped with a warning) | `8` |
| `per_side` (`each_side`, `unilateral`, `per_leg`, `per_arm`) | `yes` if done per side/arm/leg | `yes` |
| `set_type` (`settype`) | `warmup`, `working` (default), `drop`, `failure` | `warmup` |
| `notes` (`note`, `cue`, `cues`, `comment`, `comments`, `exercise_notes`) | Coaching cue | `Elbows tucked` |
| `tutorial_url` (`tutorial`, `video`, `video_url`, `link`, `url`, `links`, `youtube`) | One or more links (space separated) | `https://youtu.be/…` |
| `image_url` (`image`, `gif`, `gif_url`) | Picture or GIF for the exercise | `https://…/face-pull.gif` |
| `muscles` (`primary_muscles`, `target`, `target_muscles`, `muscle`) | Primary muscles, `;` separated | `chest;triceps` |
| `equipment` (`gear`) | Equipment | `bands` |

**v2 columns** (read only in v2 files)

| Column (also accepted) | Level | Values | Meaning |
|---|---|---|---|
| `program_key` | program | text up to 64 characters | Stable identity of the program: a re-import updates the program with this key |
| `program_start` | program | `2027-03-01` or `01.03.2027` | First day of week 1 |
| `program_weeks` | program | 1–52 | Number of training weeks |
| `program_end` | program | a date on or after the last day of the last week | Last day including review days (optional) |
| `workout_key` | workout | text up to 64 characters | Stable identity of the workout (template) |
| `week` (`weeks`, `program_week`) | row | `3`, `3-6`, `1/3`, `2-6/8-11` | The weeks the row belongs to; blank = the base (every week without its own version). Lists use `/` (also `,` `;` `\|` or spaces between parts) |
| `week_kind` | plan row | `normal`, `deload`, `test` | Kind of the week |
| `week_label` | plan row | text | `Deload`, `Test week` |
| `variant` | row | `a-z`, `0-9`, `-`, `_`; up to 32; not `w` and a digit (those name weeks) | The row belongs to this alternative (e.g. `short`), not to the normal workout |
| `variant_title` | row | text | Title of the alternative (the first one written counts; default: the id). On a week-note row: the title of that week version |
| `training_part` | row | `strength`, `cardio` | Part of the workout. Use it on every row of a workout or on none |
| `role` | row | `warm_up`, `main`, `cool_down` | Blank = `main`. `warm_up` for the warm-up before lifting |
| `cardio_phase` (`phase_type`) | row | `warm_up`, `easy`, `zone2`, `tempo`, `hard`, `active_recovery`, `cool_down` | Exercise row: the row is a timed cardio phase. Zone row: the phase kind the guide is for |
| `zone` (`target_zone`) | zone/phase row | text up to 12 characters | Zone label shown, e.g. `Z2` |
| `hr_guide` (`heart_rate_guide`) | zone/phase row | `120-135` (bpm) | Heart-rate guide — orientation only: the watch colours the live heart rate against it, nothing is checked or logged |
| `recovery_placement` | group | `after_each_round`, `between_rounds` | Where a group's recovery or rest goes (see Rest below) |
| `rir` (`reps_in_reserve`, `target_rir`) | strength row | `0`–`10` or a range `2-3` | Target reps in reserve. Never written into `rpe` |

What v1 columns mean on v2 rows: on a **phase row** `exercise` is the machine (`Bike`), `duration`
is required, `notes` is the cue, `load` is optional (`Level 6`), `exercise_type` defaults to
`cardio`, `mode` must be empty or `time`, `rpe` may be a range (`7-8`) and overrides the zone table
for this phase, and `rest`/`rest_after_round` are left at 0 (phases chain). On a **zone row** `rpe`
is the guide's RPE range. On every other row `rpe` is read exactly as in v1.

## Time notation (`duration`, `rest`, `rest_after_round`)

A bare number is **seconds**. Write units to be clear (`8 min`, `90 s`).

| Written | Seconds | |
|---|---|---|
| `30`, `30s`, `30 sec`, `30 seconds` | 30 | bare numbers are seconds |
| `2m`, `2 min`, `2 minutes`, `2'` | 120 | |
| `1h`, `1 hr`, `1 hour`, `1h30m` | 3600, 5400 | |
| `90''`, `90"` | 90 | |
| `1:30`, `1:02:05` | 90, 3725 | m:ss, h:mm:ss |
| `2,5 min`, `2.5 min` | 150 | decimal comma or dot |
| `4 Min.`, `30 Sek.`, `20 Minuten`, `1 Std.`, `2 Stunden` | 240, 30, 1200, 3600, 7200 | German units, with or without a dot |
| `5-8 min`, `4x4`, `abc` | — | not read: ranges and sets×time aren't durations |

Write one time, not a range: for a plan's "rest 2–3 min" write its upper end, `3 min`.

Results are whole seconds (0 up to 1 000 000 000). George exports whole seconds. In v2 files an
unreadable `rest`, `rest_after_round`, `rounds` or `workout_order` gets a warning (v1 files keep
ignoring it silently).

## Rules worth knowing (all files)

- **Warm-up + working sets of the same exercise:** put them on consecutive rows with the same
  exercise name in the same section; George merges them into one exercise (e.g. 2 warm-up rows +
  3 working rows). The same exercise under a new `section` (WARM-UP, then MAIN) stays separate. In v2
  rows merge only when `week`, `variant`, `training_part` and `role` are the same too; phase rows
  never merge.
- **Export of mixed sets:** George writes an exercise on several consecutive rows when its sets
  differ in what a list can't say – a set kind, band, RPE or RIR, or a weight (time in reps mode,
  reps in time mode) only some sets have (a list can't hold a gap). A set without its mode's own
  target (reps, time, distance) stays on its neighbours' row and takes their value on import; on a
  row of its own the empty cell would read as the default (10 reps, 30 s, 400 m).
- **Pyramids:** use lists in `reps`/`weight` (`15,12,10,8`). The set count grows to match the list
  (with a warning when that's more than `sets` says – often a decimal comma read as a list).
- **Numbers that can't be stored** (`nan`, `inf`, `1e999`) are skipped with a warning; the rest of
  the workout imports.
- **Supersets:** consecutive rows with the same `group` value. Different groups (`A`, `B`, `C`) are
  separate blocks.
- **Timed holds** (planks, stretches, yoga): give a `duration` and leave `reps` empty.
- Muscle names George understands: abdominals, abductors, adductors, biceps, calves, chest,
  forearms, glutes, hamstrings, hip flexors, lats, lower back, middle back, neck, obliques, quadriceps,
  shoulders, traps, triceps. They drive the muscle map, freshness and muscular load (see `docs/MUSCLES.md`);
  leave the column empty to use the exercise library's muscles.

## v2: multi-week plans, parts and cardio phases

### Row types

What a row is follows from its cells (before inheritance):

| Row | Cells | What it does |
|---|---|---|
| Exercise row | `exercise` filled | An exercise or a cardio phase |
| Plan row | `exercise` and `workout` empty, `week_kind` or `week_label` filled; `week` is one number | Marks a special week (deload, test) of the program |
| Zone row | `exercise` and `workout` empty, `cardio_phase` filled, `week` empty | One line of the intensity guide (`zone`, `rpe`, `hr_guide`) for a phase kind |
| Week-note row | `exercise` empty, `week` (or `variant`) filled, `variant_title` or `notes` filled, no `week_kind`/`week_label` | Title and note of the current workout's version with exactly this `week` (and `variant`) |
| Program row | `exercise` and `workout` empty, none of the above | Program values only |
| Workout row | `exercise` empty, `workout` filled | Workout values only (as in v1) |

Only `program` and `workout` inherit from the row above. `training_part`, `role`, `week`, `variant`
and `cardio_phase` never do: blank means the base, no part, `main`, no phase. Program values
(`program_key`, `program_start`, `program_weeks`, `program_end`, notes, color) may be written on any
row of the program; two different values are an error.

### Weeks, week versions and alternatives

A workout keeps **one template** however many weeks the plan has; its rows go into:

- the **base** — rows without `week` and `variant`: what every week uses unless it has a version of
  its own;
- **week groups** — rows with the same `week` and no `variant`. A week group replaces **all** base
  rows of the same part and role (`training_part`, `role`) in its weeks — the whole part, not single
  exercises — and the other parts keep the base. So a week group lists the complete part for its
  weeks: every exercise with all its rows, warm-up sets (`set_type=warmup`) included, even the ones
  that don't change. The strength warm-up written once in the base stays in every week, while each
  week's strength work and cardio come from their week groups;
- **alternatives** — rows with the same `variant` (and the same `week`; blank = every week). You
  choose an alternative before you start (a short version, easy cardio instead of intervals). An
  alternative may differ by week (`short` rows for week 1 and for week 2) and still shows once.

Two week groups covering the same week for the same part and role are an error, and so are two
groups of one alternative. A part that only week groups fill (no base rows) takes the lowest week's
rows as its base. Write a week list with `/`: `1/3` is weeks 1 and 3, `2-6/8-11` weeks 2 to 6 and 8
to 11. Weeks with identical rows share one group (`week=5/9`). A week note shows in every week of its
group, so a test or benchmark week that needs a note of its own gets its own group.

The program's calendar: `program_start` (first day of week 1), `program_weeks` and optional
`program_end` (review days after the last week), and **plan rows** for special weeks:
`week=7, week_kind=deload, week_label=Deload`. Nothing about deload or test weeks is built into
George — it all comes from the file. Without `program_start` George can't show the current week; you
then choose the week before Start.

### Parts and roles

| Want | Write |
|---|---|
| Warm-up before lifting (e.g. 5 min bike) | `training_part=strength`, `role=warm_up`, `duration=5 min`, `rest=0` — it never counts as cardio |
| Strength work | `training_part=strength` (role blank) |
| Cardio after lifting | `training_part=cardio`, one row per phase with `cardio_phase` and `duration` |

Gym and cardio of one workout are finished and counted separately (one gym unit, one cardio unit).
Nothing is counted from a name such as FINISHER or from a bike exercise.

### Cardio phases, intervals and rest

| Want | Write |
|---|---|
| Intensity guide (once per program) | zone rows: `cardio_phase=zone2, zone=Z2, rpe=3-4` (`hr_guide` only if your plan gives one) |
| Steady phases | separate rows: `warm_up 5 min`, `zone2 20 min`, `tempo 10 min`, `cool_down 5 min` |
| Intervals, recovery only between | one `group` with `group_style=interval`, `rounds=N`: a `hard` row and an `active_recovery` row → hard, recovery, … recovery, hard (N hard, N−1 recovery). `recovery_placement=between_rounds` is the default for a group with an `active_recovery` phase and may be written |
| Rest after every round (v1) | `rest_after_round`: the rest follows every round, the last one included, whenever anything follows (`recovery_placement=after_each_round`, the default without a recovery phase) |
| Strength circuit, rest only between rounds | `rest_after_round=60`, `recovery_placement=between_rounds` |

`rest` is the rest after each set of an exercise, as in v1. Phases have no rest: they run back to
back, and George writes 0. A `rest` or `rest_after_round` above 0 on a phase row is left out with a
warning (add an `active_recovery` phase instead); 0 or blank is silent. Active recovery is planned
training, not a pause. So a 4 × 4 interval is 8 min warm-up, 4 × (4 min hard) with 3 × 3 min
recovery between, 5 min cool-down = **38 minutes**.

Phase intensity comes from the zone rows (one per phase kind); a phase row's own `zone`, `rpe` or
`hr_guide` overrides them for that phase. RPE and heart-rate guides are orientation only.

### RIR is not RPE

`rir` holds reps in reserve (`3`, `2-3`) and is shown as "RIR 2–3". A plan's "3 RIR" goes into `rir`,
never into `rpe`.

## Updating a program with a new file

- **Identity.** A re-import finds the program by `program_key` (or the program id George exported),
  then by name; a workout by `workout_key` (or the exported template id), then by name. Found
  workouts are **updated in place**: the same template, so your history, its "last time" values and
  links to other apps stay, even when the file renames it. Keep every key unchanged between versions
  of a file; a new workout gets a new key. Keep exercise names (or `exercise_id`) unchanged too — a
  renamed exercise starts a new history.
- **The preview** says for every program whether it updates an existing one ("matched by key" or
  "by name"), is new, or goes into a program you choose, and for every workout "Update", "New" or
  "Rename". When workouts change, Import asks once more. Choose **New program** to get a copy instead.
- **Also for v1 files:** a file whose program name matches one of yours updates it after that
  confirmation (it no longer adds "UPPER (2)" copies); choose New program for copies.
- **Your loads stay.** A weight or load left empty in the file keeps the one in the template (same
  week version, part, exercise and set). Plans can leave unconfirmed loads empty.
- **What is kept:** workouts of the program that aren't in the file stay as they are. Program notes
  from the file go below yours ("— Imported <date> —"), unless they're already there. A plan-less
  (v1) file keeps the program's plan.
- **History is frozen.** Finished and started workouts never change. Planned workouts that nobody has
  touched yet are made again from the new plan (same week, date and title).
- **All or nothing.** Problems that would make a wrong plan stop the import (the Import button stays
  off); nothing is written until there are none, and an import that fails half-way leaves nothing
  behind. George saves a full backup before every import (Settings → iCloud & Backups → Import & Export), and Undo
  right after the import puts everything back.
- **One program from several files.** A plan too long for one file can come as one file per
  workout, each with the same head: the `# George program CSV v2` line, the header, the program row,
  the plan rows and the zone rows. Import them one after another: each finds the program by its
  `program_key`, adds or updates its workout and keeps the others; the calendar, the intensity guide
  and every workout key stay. Importing one of them again later updates just that workout.
- Two devices importing the same new file before they have synced create two programs. Import on one
  device.

## Errors and warnings

**Errors** (v2 files; the import is refused, each with its line):
- `program_start`/`program_end` that isn't a date, `program_weeks` outside 1–52, `program_end` before
  the end of the last week, two different values for one program value;
- `week` that can't be read or lies outside 1–`program_weeks` (1–52 without it); a plan row without
  one week; a week-note row whose week matches no rows of the workout;
- unknown values in `week_kind`, `training_part`, `role`, `cardio_phase`, `recovery_placement`;
  `rir` that isn't 0–10 or a range; an invalid `variant` id; two zone rows for one phase kind;
- a phase row without a readable `duration`, or with `mode` reps or distance;
- a workout with rows with and without `training_part`;
- week groups (or groups of one alternative) that cover the same week for the same part and role;
- one `workout_key` on two workouts, or two keys on one workout;
- a row with filled cells beyond the header ("a comma inside a cell needs quotes").
Store-level errors: two programs (or two workouts in one program) with the same name and no key to tell
them apart, a workout key that belongs to a template in another program, a program whose plan a
newer George wrote.

**Warnings** (never block): a phase shorter than 60 seconds ("write 8 min for minutes"), rest on a
phase, `between_rounds` without a recovery phase or round rest, `after_each_round` that puts a
recovery right before the cool-down, weeks without `program_start`, base rows of a part that week
groups replace in every week up to `program_weeks` (they are never used), unreadable rest or rounds,
`week_kind`/`week_label` on a row with a workout, a lone `cardio_phase` on a row with a workout or a
week (they are read only on plan and zone rows), `zone`/`hr_guide`/`rir` where they don't apply, and
the v1 warnings (unreadable numbers, more values than sets).

## Example (v2)

4 weeks, week 3 deload, week 4 test; an intensity guide for 7 phase kinds. Cardio A is 25 / 30 / 25 /
30 min; C has 3 × 3 hard (28 min) in week 1, 4 × 4 hard (38 min) in weeks 2 and 4 ("Interval
benchmark"), easy cardio in week 3 (25 min); C offers "easy" (30 min) in weeks 1, 2 and 4, A a short
version (strength differs in weeks 1 and 2, cardio 25 min every week). It imports without warnings
and uses the compact header the AI prompt recommends (`docs/AI_PROMPT.md`).
`samples/strength-cardio-weeks.csv` is the same plan with a shorter header (no muscles, no warm-up
set).

```csv
# George program CSV v2
program,program_key,program_start,program_weeks,program_end,week,week_kind,week_label,workout,workout_key,workout_type,schedule,training_part,role,section,group,group_style,rounds,recovery_placement,exercise,exercise_type,set_type,sets,reps,rir,duration,rest,per_side,rpe,zone,hr_guide,cardio_phase,variant,variant_title,muscles,notes
Sample Block,sample-block,2027-03-01,4,2027-03-29,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,
,,,,,3,deload,Deload,,,,,,,,,,,,,,,,,,,,,,,,,,,,
,,,,,4,test,Test week,,,,,,,,,,,,,,,,,,,,,,,,,,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,,1-2,,,warm_up,,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,,1-2,,,easy,,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,,3-4,Z2,,zone2,,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,,5-6,Z3,,tempo,,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,,7-8,,,hard,,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,,1-2,,,active_recovery,,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,,1-2,,,cool_down,,,,
,,,,,,,,FULL BODY A,A,gym,Mon,strength,warm_up,WARM-UP,,,,,Bike,cardio,,,,,5 min,0,,,,,,,,,Easy spin before lifting
,,,,,1,,,,,,,strength,,STRENGTH,,,,,Goblet Squat,,,2,8,3-4,,2 min,,,,,,,,quadriceps;glutes,
,,,,,1,,,,,,,strength,,STRENGTH,,,,,Dumbbell Bench Press,,,2,8,3-4,,2 min,,,,,,,,chest;triceps,
,,,,,2,,,,,,,strength,,STRENGTH,,,,,Goblet Squat,,,3,8-10,2,,2 min,,,,,,,,quadriceps;glutes,
,,,,,2,,,,,,,strength,,STRENGTH,,,,,Dumbbell Bench Press,,,3,8-10,2,,2 min,,,,,,,,chest;triceps,
,,,,,3,,,,,,,strength,,STRENGTH,,,,,Goblet Squat,,,2,8,4,,2 min,,,,,,,,quadriceps;glutes,
,,,,,3,,,,,,,strength,,STRENGTH,,,,,Dumbbell Bench Press,,,2,8,4,,2 min,,,,,,,,chest;triceps,
,,,,,4,,,,,,,strength,,STRENGTH,,,,,Goblet Squat,,,2,8-10,1-2,,2 min,,,,,,,,quadriceps;glutes,
,,,,,4,,,,,,,strength,,STRENGTH,,,,,Dumbbell Bench Press,,,2,8-10,1-2,,2 min,,,,,,,,chest;triceps,
,,,,,1/3,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,,5 min,,,,,,warm_up,,,,
,,,,,1/3,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,,15 min,,,,,,zone2,,,,Full sentences stay comfortable
,,,,,1/3,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,,5 min,,,,,,cool_down,,,,
,,,,,2/4,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,,5 min,,,,,,warm_up,,,,
,,,,,2/4,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,,20 min,,,,,,zone2,,,,Full sentences stay comfortable
,,,,,2/4,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,,5 min,,,,,,cool_down,,,,
,,,,,1,,,,,,,strength,,STRENGTH,,,,,Goblet Squat,,,2,8,3-4,,2 min,,,,,,short,Short version,quadriceps;glutes,
,,,,,2,,,,,,,strength,,STRENGTH,,,,,Goblet Squat,,,2,8-10,2,,2 min,,,,,,short,Short version,quadriceps;glutes,
,,,,,,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,,5 min,,,,,,warm_up,short,Short version,,
,,,,,,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,,15 min,,,,,,zone2,short,Short version,,
,,,,,,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,,5 min,,,,,,cool_down,short,Short version,,
,,,,,,,,FULL BODY C,C,gym,Fri,strength,warm_up,WARM-UP,,,,,Bike,cardio,,,,,5 min,0,,,,,,,,,
,,,,,,,,,,,,strength,,STRENGTH,,,,,Split Squat,,warmup,1,8,,,2 min,yes,,,,,,,quadriceps;glutes,
,,,,,,,,,,,,strength,,STRENGTH,,,,,Split Squat,,,3,8-10,2,,2 min,yes,,,,,,,quadriceps;glutes,
,,,,,3,,,,,,,strength,,STRENGTH,,,,,Split Squat,,warmup,1,8,,,2 min,yes,,,,,,,quadriceps;glutes,
,,,,,3,,,,,,,strength,,STRENGTH,,,,,Split Squat,,,2,8,4,,2 min,yes,,,,,,,quadriceps;glutes,
,,,,,4,,,,,,,strength,,STRENGTH,,,,,Split Squat,,warmup,1,8,,,2 min,yes,,,,,,,quadriceps;glutes,
,,,,,4,,,,,,,strength,,STRENGTH,,,,,Split Squat,,,2,8-10,1-2,,2 min,yes,,,,,,,quadriceps;glutes,
,,,,,1,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,,8 min,,,,,,warm_up,,,,Build gradually
,,,,,1,,,,,,,cardio,,CARDIO C,I,interval,3,between_rounds,Bike,,,,,,3 min,,,,,,hard,,,,Strong but repeatable
,,,,,1,,,,,,,cardio,,CARDIO C,I,,,,Bike,,,,,,3 min,,,,,,active_recovery,,,,Keep pedalling easily
,,,,,1,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,,5 min,,,,,,cool_down,,,,
,,,,,2/4,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,,8 min,,,,,,warm_up,,,,Build gradually
,,,,,2/4,,,,,,,cardio,,CARDIO C,I,interval,4,between_rounds,Bike,,,,,,4 min,,,,,,hard,,,,Strong but repeatable
,,,,,2/4,,,,,,,cardio,,CARDIO C,I,,,,Bike,,,,,,3 min,,,,,,active_recovery,,,,Keep pedalling easily
,,,,,2/4,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,,5 min,,,,,,cool_down,,,,
,,,,,2/4,,,,,,,,,,,,,,,,,,,,,,,,,,,,Interval benchmark,,Same bike and settings each time
,,,,,3,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,,5 min,,,,,,warm_up,,,,
,,,,,3,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,,15 min,,,,,,zone2,,,,
,,,,,3,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,,5 min,,,,,,cool_down,,,,
,,,,,1-2/4,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,,5 min,,,,,,warm_up,easy,Easy aerobic instead of intervals,,
,,,,,1-2/4,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,,20 min,,,,,,zone2,easy,Easy aerobic instead of intervals,,
,,,,,1-2/4,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,,5 min,,,,,,cool_down,easy,Easy aerobic instead of intervals,,
```

The first row is a program row, the next two are plan rows, the next seven zone rows. A has no base
strength rows, so week 1 is its base. C's base strength rows — a warm-up set and the working sets —
are used in weeks 1 and 2; weeks 3 and 4 repeat the warm-up set, because their groups replace the
whole strength part. The bike in the warm-up is `exercise_type=cardio` but belongs to the strength
part, so it never counts as cardio. The row with only `week`, `variant_title` and `notes` is the week
note of C's weeks 2 and 4.

## Spreadsheets and older versions

- **Excel and Numbers** turn `1/3`, `3-4` and `2-3` into dates. Format the `week`, `reps`, `rir` and
  `rpe` columns as **Text** before typing, or edit the file in a text editor.
- **An older George** (before v2) ignores the v2 columns and imports every week's rows into one
  workout. Import v2 files only with a George that reads v2, and update George on every device first.

## Export

Program menu → **Export as CSV…** writes a v2 file with the full header: program values on the
first row, plan rows, zone rows, then per workout its base rows, a group of rows per week version
(`week` with `/`), week-note rows for versions with a title or note, and the alternatives' rows.
`program_key` is the plan's key (else the program id) and `workout_key` the workout's key (else the
template id), so importing the file again updates the same program. Times are whole seconds; phases
rest 0. Sharing a single workout writes the same rows without program values and zone rows (each
phase carries its intensity guide instead).

## Workout log export

Settings → iCloud & Backups → Import & Export → **Export Workout Log (CSV)** writes what you did, for Numbers, Excel or
another AI to analyse. It is a readable log, **not a backup**: it can't be imported back (your
workouts live on your devices and in iCloud).

One row per set of every finished workout (completed or stopped early). A workout without sets —
tennis, a run or a class logged with Log Activity — gets one row of its own with the exercise
columns empty. The workout columns repeat on every row of that workout.

| Column | Meaning | Example |
|---|---|---|
| `date` | The day you trained, in your time zone (not UTC) | `2026-11-20` |
| `session` | Workout title | `W47: 2 UPPER - 20.11` |
| `program` | Program name (empty without one) | `Gym – Strength Block` |
| `type` | Workout type | `gym`, `tennis` |
| `duration_min` | Active minutes (pauses left out) | `48` |
| `status` | `completed` or `partial` (stopped early) | `completed` |
| `exercise`, `set`, `set_type` | Exercise name, set number, `working` / `warmup` / `drop` / `failure` | `Bench Press`, `2`, `working` |
| `done` | `yes` when the set was ticked | `yes` |
| `reps`, `weight`, `unit` | What you did (weight in your unit) | `8`, `60`, `kg` |
| `duration`, `distance`, `rpe` | Seconds, metres, RPE for timed, distance or rated sets | `45` |
| `target_reps`, `target_weight` | What the plan said | `8-10`, `60` |
| `started_at` | Local start date and time | `2026-11-20T18:05` |
| `effort` | Your effort rating, 1–10 (empty when not rated) | `7` |
| `kcal` | George's calorie estimate (body weight × time × activity). Measured calories from Apple Health stay on the device and aren't exported. | `312` |
| `notes` | The workout's notes | `Felt strong` |
| `part` | `strength` or `cardio` in a workout with parts | `cardio` |
| `phase` | The cardio phase of the row | `hard` |
| `outcome` | `done`, `stopped` (ended early; its seconds are kept) or `skipped` | `stopped` |
| `rir` | Reps in reserve you logged | `2` |
| `stage_week` | The plan week the workout used | `9` |

## Coach rules (Smart Trainer)

The Smart Trainer reads a separate file, the George coach CSV v1: one rule per exercise, written by
the AI that wrote the program from the training brief George puts together. Its columns and the
logic behind them are in [SMART_TRAINER.md](SMART_TRAINER.md); the instructions the AI gets are in
[SMART_TRAINER_PROMPT.md](SMART_TRAINER_PROMPT.md).
