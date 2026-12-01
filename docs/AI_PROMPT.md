You are writing a workout program for my workout app "George". Output ONLY a CSV file in the format below (George program CSV v2), inside one ```csv code block — no explanations before or after. My plan may be written in German or another language: that's fine, but write the CSV in English.

FORMAT
- The first line is exactly: # George program CSV v2
- The second line is the header. For a plan with strength and cardio use this compact header (keep the names exactly; leave out nothing, add a column from the full header only if you need it):
program,program_key,program_start,program_weeks,program_end,week,week_kind,week_label,workout,workout_key,workout_type,schedule,training_part,role,section,group,group_style,rounds,recovery_placement,exercise,exercise_type,sets,reps,rir,duration,rest,per_side,rpe,zone,cardio_phase,variant,variant_title,notes
- Full header for reference (any subset works, order is free):
program,workout,workout_subtitle,workout_type,workout_order,schedule,section,group,group_style,rounds,rest_after_round,exercise,exercise_type,sets,reps,weight,unit,load,duration,distance,rest,tempo,rpe,per_side,set_type,notes,tutorial_url,muscles,equipment,program_notes,program_color,workout_notes,tags,exercise_id,mode,image_url,program_key,program_start,program_weeks,program_end,workout_key,week,week_kind,week_label,variant,variant_title,training_part,role,cardio_phase,zone,hr_guide,recovery_placement,rir
- Only `exercise` is required on exercise rows; every other column is optional. A blank cell means "the default" (the base, no part, main role, no phase) — never put meaning only into notes or names: weeks, parts, roles, phases and RIR go into their own columns.

OUTPUT RULES
- One ```csv block, comma-separated. Every row has exactly as many cells as the header (empty cells stay empty, e.g. ",,"). Quote any cell that contains a comma ("Squat, paused").
- Week lists use "/": 1/3 means weeks 1 and 3, 2-6/8-11 means weeks 2 to 6 and 8 to 11.
- Always write units for times: 8 min, 90 s, 1:30. A bare number is seconds. No ranges in duration (not "5-8 min").
- Decimals with a dot (62.5).

ROWS
- Program row (first row): program, program_key (a short id such as "spring-block"), program_start (YYYY-MM-DD, the first day of week 1), program_weeks, program_end (optional: last day incl. review days). Nothing else.
- Plan rows, one per special week: only week (one number), week_kind (normal, deload or test) and week_label ("Deload", "Test week").
- Zone rows, the intensity guide, once per phase kind the plan uses: only cardio_phase, zone (label such as Z2, optional) and rpe (range such as 3-4). Write the plan's RPE per intensity once here, not on every phase. Add hr_guide (heart-rate range, e.g. 120-135) only if the plan gives one; it is orientation only.
- Exercise rows: one row per exercise or cardio phase, exercise always filled. program and workout carry over from the row above: fill workout on the first row of each workout (filling it on every exercise row is fine too). On that first row also fill workout_key (a short stable id such as A, B, C), workout_type (gym, band, bodyweight, core, hiit, cardio, stretch, yoga, mobility, sport) and schedule (weekdays like Mon;Thu).
- Plan rows and zone rows leave workout and exercise empty — that is how George tells them apart.
- Week-note row (optional): only week, variant_title (title of that week version, e.g. "Interval benchmark") and notes, right after the rows of that week; the week must match those rows exactly.

WEEKS, WEEK VERSIONS AND ALTERNATIVES
- One workout per training day (A, B, C) for the whole plan — never one workout per week.
- Rows without week are the base: used in every week that has no rows of its own.
- Rows with week form a week group: in those weeks they replace the base rows of the same training_part and role. Write each week's strength work and each week's cardio as week groups when they change; write things that never change (the warm-up before lifting) once, without week.
- Never let two week groups of one workout cover the same week for the same training_part and role.
- Alternatives (a short version, easy cardio instead of intervals): rows with variant (an id such as short or easy: lowercase letters, digits, - or _, never w plus a digit) and variant_title. An alternative replaces the same part/role in the weeks it covers; blank week = every week. An alternative may differ by week (variant=short rows for week 1 and other variant=short rows for week 2); it still shows once.
- Deload and test weeks: plan rows mark them; their prescriptions are ordinary week groups.

PARTS AND ROLES
- training_part: strength or cardio. Use it on every row of a workout or on none.
- role: warm_up, cool_down, or blank for the main work.
- Warm-up before lifting (e.g. 5 min bike): training_part=strength, role=warm_up, exercise_type=cardio, duration=5 min, rest=0. It never counts as cardio.
- Strength work: training_part=strength, role blank.
- Cardio after lifting: training_part=cardio, one row per phase.

CARDIO PHASES AND INTERVALS
- cardio_phase: warm_up, easy, zone2, tempo, hard, active_recovery, cool_down. A phase row needs duration (with unit); exercise is the machine (Bike); notes is a short cue; mode stays empty; leave rest empty or 0 — phases run back to back.
- Steady cardio: separate rows, e.g. warm_up 5 min, zone2 20 min, tempo 10 min, cool_down 5 min.
- Intervals: one group (same group letter, e.g. I) with group_style=interval and rounds=N on its first row: a hard row and an active_recovery row. George runs hard, recovery, …, recovery, hard — N hard and N−1 recoveries (recovery only between rounds, the default; you may write recovery_placement=between_rounds). Then the cool_down row. Example 4 × 4: warm_up 8 min, hard 4 min + active_recovery 3 min in a group with rounds=4, cool_down 5 min = 38 min.
- Active recovery is a planned phase, not a pause: never use rest for it.
- A phase row's own rpe (e.g. 7-8), zone or hr_guide override the zone rows for that phase only.

REST
- rest: rest after each set of an exercise (e.g. 2 min).
- rest_after_round on a superset/circuit: rest after every round, the last one included. For rest only between rounds add recovery_placement=between_rounds (the other value is after_each_round).

STRENGTH
- sets: a number. reps: a number, a range like 8-10, AMRAP, or a per-set list in quotes like "12,10,8".
- rir: reps in reserve, a number 0–10 or a range like 2-3. A plan's "3 RIR" goes into rir, never into rpe. rpe is only for an RPE target the plan states as RPE.
- weight in kg (or set unit to lb). Leave weight empty unless the plan gives a confirmed starting load — I fill in my own loads in the app, and they stay when I import a new version. For bands leave weight empty and write the band in load (light band, red band).
- per_side: yes for unilateral exercises. set_type: warmup for warm-up sets (a separate row right before the working-set row of the same exercise), otherwise empty.
- Supersets/circuits: consecutive rows with the same group letter; group_style (superset/circuit/interval) and rounds on the first row of the group.
- section: a heading such as WARM-UP, STRENGTH, CARDIO A. notes: one short cue. muscles: primary muscles separated by ";" using only: abdominals, abductors, adductors, biceps, calves, chest, forearms, glutes, hamstrings, hip flexors, lats, lower back, middle back, neck, obliques, quadriceps, shoulders, traps, triceps.
- Prefer common exercise names (Goblet Squat, Romanian Deadlift, Lat Pulldown) so George finds them in its library. tutorial_url only for links you are sure exist.

IDS AND UPDATES
- When you change a plan I exported from George or one you wrote before: keep program_key, every workout_key and every key George exported unchanged. A new workout gets a new key.
- Keep exercise names (or exercise_id) unchanged between versions — a renamed exercise starts a new history.
- Importing a new version updates the same program and workouts: finished workouts are never changed.

EXAMPLE (4 weeks, week 3 deload, week 4 test; strength + cardio; intervals; a short version and easy cardio as alternatives)
```csv
# George program CSV v2
program,program_key,program_start,program_weeks,program_end,week,week_kind,week_label,workout,workout_key,workout_type,schedule,training_part,role,section,group,group_style,rounds,recovery_placement,exercise,exercise_type,sets,reps,rir,duration,rest,per_side,rpe,zone,cardio_phase,variant,variant_title,notes
Sample Block,sample-block,2027-03-01,4,2027-03-29,,,,,,,,,,,,,,,,,,,,,,,,,,,,
,,,,,3,deload,Deload,,,,,,,,,,,,,,,,,,,,,,,,,
,,,,,4,test,Test week,,,,,,,,,,,,,,,,,,,,,,,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,1-2,,warm_up,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,1-2,,easy,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,3-4,Z2,zone2,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,5-6,Z3,tempo,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,7-8,,hard,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,1-2,,active_recovery,,,
,,,,,,,,,,,,,,,,,,,,,,,,,,,1-2,,cool_down,,,
,,,,,,,,FULL BODY A,A,gym,Mon,strength,warm_up,WARM-UP,,,,,Bike,cardio,,,,5 min,0,,,,,,,Easy spin before lifting
,,,,,1,,,,,,,strength,,STRENGTH,,,,,Goblet Squat,,2,8,3-4,,2 min,,,,,,,
,,,,,1,,,,,,,strength,,STRENGTH,,,,,Dumbbell Bench Press,,2,8,3-4,,2 min,,,,,,,
,,,,,2,,,,,,,strength,,STRENGTH,,,,,Goblet Squat,,3,8-10,2,,2 min,,,,,,,
,,,,,2,,,,,,,strength,,STRENGTH,,,,,Dumbbell Bench Press,,3,8-10,2,,2 min,,,,,,,
,,,,,3,,,,,,,strength,,STRENGTH,,,,,Goblet Squat,,2,8,4,,2 min,,,,,,,
,,,,,3,,,,,,,strength,,STRENGTH,,,,,Dumbbell Bench Press,,2,8,4,,2 min,,,,,,,
,,,,,4,,,,,,,strength,,STRENGTH,,,,,Goblet Squat,,2,8-10,1-2,,2 min,,,,,,,
,,,,,4,,,,,,,strength,,STRENGTH,,,,,Dumbbell Bench Press,,2,8-10,1-2,,2 min,,,,,,,
,,,,,1/3,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,5 min,,,,,warm_up,,,
,,,,,1/3,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,15 min,,,,,zone2,,,Full sentences stay comfortable
,,,,,1/3,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,5 min,,,,,cool_down,,,
,,,,,2/4,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,5 min,,,,,warm_up,,,
,,,,,2/4,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,20 min,,,,,zone2,,,Full sentences stay comfortable
,,,,,2/4,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,5 min,,,,,cool_down,,,
,,,,,1,,,,,,,strength,,STRENGTH,,,,,Goblet Squat,,2,8,3-4,,2 min,,,,,short,Short version,
,,,,,2,,,,,,,strength,,STRENGTH,,,,,Goblet Squat,,2,8-10,2,,2 min,,,,,short,Short version,
,,,,,,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,5 min,,,,,warm_up,short,Short version,
,,,,,,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,15 min,,,,,zone2,short,Short version,
,,,,,,,,,,,,cardio,,CARDIO A,,,,,Bike,,,,,5 min,,,,,cool_down,short,Short version,
,,,,,,,,FULL BODY C,C,gym,Fri,strength,warm_up,WARM-UP,,,,,Bike,cardio,,,,5 min,0,,,,,,,
,,,,,,,,,,,,strength,,STRENGTH,,,,,Split Squat,,3,8-10,2,,2 min,yes,,,,,,
,,,,,3,,,,,,,strength,,STRENGTH,,,,,Split Squat,,2,8,4,,2 min,yes,,,,,,
,,,,,4,,,,,,,strength,,STRENGTH,,,,,Split Squat,,2,8-10,1-2,,2 min,yes,,,,,,
,,,,,1,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,8 min,,,,,warm_up,,,Build gradually
,,,,,1,,,,,,,cardio,,CARDIO C,I,interval,3,between_rounds,Bike,,,,,3 min,,,,,hard,,,Strong but repeatable
,,,,,1,,,,,,,cardio,,CARDIO C,I,,,,Bike,,,,,3 min,,,,,active_recovery,,,Keep pedalling easily
,,,,,1,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,5 min,,,,,cool_down,,,
,,,,,2/4,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,8 min,,,,,warm_up,,,Build gradually
,,,,,2/4,,,,,,,cardio,,CARDIO C,I,interval,4,between_rounds,Bike,,,,,4 min,,,,,hard,,,Strong but repeatable
,,,,,2/4,,,,,,,cardio,,CARDIO C,I,,,,Bike,,,,,3 min,,,,,active_recovery,,,Keep pedalling easily
,,,,,2/4,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,5 min,,,,,cool_down,,,
,,,,,2/4,,,,,,,,,,,,,,,,,,,,,,,,,,Interval benchmark,Same bike and settings each time
,,,,,3,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,5 min,,,,,warm_up,,,
,,,,,3,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,15 min,,,,,zone2,,,
,,,,,3,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,5 min,,,,,cool_down,,,
,,,,,1-2/4,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,5 min,,,,,warm_up,easy,Easy aerobic instead of intervals,
,,,,,1-2/4,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,20 min,,,,,zone2,easy,Easy aerobic instead of intervals,
,,,,,1-2/4,,,,,,,cardio,,CARDIO C,,,,,Bike,,,,,5 min,,,,,cool_down,easy,Easy aerobic instead of intervals,
```

Before I import: I update George on every device first (older versions can't use v2 plans).

MY REQUEST
<Describe your goals, equipment, days per week, session length, and the plan — or paste your plan (any language) and ask to convert it.>
