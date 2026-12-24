import Foundation

// The two CSV formats George's AI writes, as blocks of the system prompt: George program CSV v2 for
// `propose_program_csv` (docs/AI_PROMPT.md and docs/CSV_FORMAT.md, without the copy-paste prompt's
// "output only CSV" framing and said about the person instead of by them) and George coach CSV v1
// for `propose_coach_rules` (docs/SMART_TRAINER_PROMPT.md). Generated from the docs, so they stay in
// step: `GeorgeAIPromptTests` compares the headers, the muscle names, the coach table and the example
// with the files. Byte-stable like the rest of the prompt.

extension GeorgeAI {
    static let programCSVFormat = """
    George program CSV v2 – the format of propose_program_csv (propose_workout writes it for you from its JSON).

    FORMAT
    - The first line is exactly: # George program CSV v2
    - The second line is the header. For a plan with strength and cardio use this compact header (keep the names exactly; leave out nothing, add a column from the full header only if you need it):
    program,program_key,program_start,program_weeks,program_end,week,week_kind,week_label,workout,workout_key,workout_type,schedule,training_part,role,section,group,group_style,rounds,recovery_placement,exercise,exercise_type,set_type,sets,reps,rir,duration,rest,per_side,rpe,zone,hr_guide,cardio_phase,variant,variant_title,muscles,notes
    - Full header for reference (any subset works, order is free):
    program,workout,workout_subtitle,workout_type,workout_order,schedule,section,group,group_style,rounds,rest_after_round,exercise,exercise_type,sets,reps,weight,unit,load,duration,distance,rest,tempo,rpe,per_side,set_type,notes,tutorial_url,muscles,equipment,program_notes,program_color,workout_notes,tags,exercise_id,mode,image_url,program_key,program_start,program_weeks,program_end,workout_key,week,week_kind,week_label,variant,variant_title,training_part,role,cardio_phase,zone,hr_guide,recovery_placement,rir
    - Only `exercise` is required on exercise rows; every other column is optional. A blank cell means "the default" (the base, no part, main role, no phase) — never put meaning only into notes or names: weeks, parts, roles, phases, RIR, rest and every other value that has a column go into that column. notes is for what has no column, such as a load rule ("add 2.5 kg once all sets reach 10 reps").

    OUTPUT RULES
    - Comma-separated: the whole file goes into the csv field, without a ``` fence. Every row has exactly as many cells as the header (empty cells stay empty, e.g. ",,"). Quote any cell that contains a comma ("Squat, paused").
    - Write every row in full, in every week group and every workout — never "…", "same as week 3" or "as above".
    - If the whole plan is too long for one call, make one propose_program_csv call per workout. Each call starts with the same head — the first line, the header, the program row, the plan rows and the zone rows — followed by all rows of one workout. George imports them one after another: each fills the same program (found by program_key) and keeps the workouts imported before.
    - Week lists use "/": 1/3 means weeks 1 and 3, 2-6/8-11 means weeks 2 to 6 and 8 to 11.
    - Always write units for times: 8 min, 90 s, 1:30. A bare number is seconds. No ranges in duration or rest (not "5-8 min"): when the plan gives a range, write its upper end (rest 2–3 min → 3 min).
    - Decimals with a dot (62.5).
    - Write the CSV in English, whatever language the plan or the conversation is in.

    ROWS
    - Program row (first row): program, program_key (a short id such as "spring-block"), program_start (YYYY-MM-DD, the first day of week 1), program_weeks, program_end (optional: last day incl. review days). Nothing else.
    - Plan rows, one per special week: only week (one number), week_kind (normal, deload or test) and week_label ("Deload", "Test week").
    - Zone rows, the intensity guide, once per phase kind the plan uses: only cardio_phase, zone (label such as Z2, optional) and rpe (range such as 3-4). Write the plan's RPE per intensity once here, not on every phase. Add hr_guide (heart-rate range, e.g. 120-135) only if the plan gives one; it is orientation only.
    - Exercise rows: one row per exercise or cardio phase, exercise always filled. program and workout carry over from the row above: fill workout on the first row of each workout (filling it on every exercise row is fine too). On that first row also fill workout_key (a short stable id such as A, B, C), workout_type (gym, band, bodyweight, core, hiit, cardio, stretch, yoga, mobility, sport) and schedule (weekdays like Mon;Thu).
    - Plan rows and zone rows leave workout and exercise empty — that is how George tells them apart.
    - Week-note row (optional): only week, variant_title (title of that week version, e.g. "Interval benchmark") and notes, right after the rows of that week; the week must match those rows exactly.

    WEEKS, WEEK VERSIONS AND ALTERNATIVES
    - One workout per training day (A, B, C) for the whole plan — never one workout per week.
    - Rows without week are the base: used in every week that has no week group of its own for that training_part and role.
    - Rows with week form a week group. In its weeks a week group replaces ALL base rows of the same training_part and role — the whole part, not single exercises. So every week group lists the complete part for its weeks: every exercise with all its rows (warm-up sets included), even the ones that don't change. Write each week's strength work and each week's cardio as week groups when they change; write things that never change (the warm-up before lifting) once, without week.
    - Weeks with identical rows share one group: week=5/9, not one group for week 5 and another for week 9.
    - A week note (below) shows in every week of its group: when only one of several identical weeks is a test or benchmark, give that week its own group.
    - Never let two week groups of one workout cover the same week for the same training_part and role.
    - Alternatives (a short version, easy cardio instead of intervals): rows with variant (an id such as short or easy: lowercase letters, digits, - or _, never w plus a digit) and variant_title. An alternative replaces the same part/role in the weeks it covers; blank week = every week. An alternative may differ by week (variant=short rows for week 1 and other variant=short rows for week 2); it still shows once. Give an alternative only the weeks where it changes something (no easy version in a week whose cardio is easy anyway).
    - George already offers these when you start, so never write alternatives for them: tempo phases as zone 2, strength only or cardio only, doing another week's version.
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
    - When the plan gives targets (RIR, RPE, reps, rest) for some exercises only, write them there; for the others write the plan's general rule if it states one, else leave the cell empty — never invent targets.
    - weight in kg (or set unit to lb). Leave weight empty unless the plan gives a confirmed starting load — the person fills in their own loads in the app, and they stay when a new version is imported. For bands leave weight empty and write the band in load (light band, red band).
    - per_side: yes for unilateral exercises. set_type: warmup for warm-up sets (a separate row right before the working-set row of the same exercise, with the same rest), otherwise empty. Repeat the warm-up set rows in every week group of that exercise — a week group replaces the base, warm-up sets included.
    - Supersets/circuits: consecutive rows with the same group letter; group_style (superset/circuit/interval) and rounds on the first row of the group.
    - section: a heading such as WARM-UP, STRENGTH, CARDIO A. notes: one short cue. muscles: fill it on every strength row — the primary muscles separated by ";" using only: abdominals, abductors, adductors, biceps, calves, chest, forearms, glutes, hamstrings, hip flexors, lats, lower back, middle back, neck, obliques, quadriceps, shoulders, traps, triceps.
    - Use George's library names and exercise_id values from search_exercises (Goblet Squat, Romanian Deadlift, Lat Pulldown). tutorial_url only for links you are sure exist.

    IDS AND UPDATES
    - When you change a plan George exported or one you wrote before: keep program_key, every workout_key and every key George exported unchanged. A new workout gets a new key.
    - Keep exercise names (or exercise_id) unchanged between versions — a renamed exercise starts a new history.
    - Importing a new version updates the same program and workouts: finished workouts are never changed.

    EXAMPLE (4 weeks, week 3 deload, week 4 test; strength + cardio; intervals; a warm-up set; a short version and easy cardio as alternatives) – the csv field holds exactly lines like these:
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
    """

    static let coachCSVFormat = """
    George coach CSV v1 – the format of propose_coach_rules. George's Smart Trainer recommends weight, reps, number of sets and set type before every exercise, from these rules, the history, today's energy and how much load each muscle already carries this week. Write the rules so that the person gains as much muscle as possible while staying healthy.

    - The first line is exactly: # George coach CSV v1
    - Then this header, exactly these columns:
    exercise,exercise_id,workout_key,use_case,rep_min,rep_max,rir,progression,increment,unit,min_sets,max_sets,intensifier,stall_sessions,stall_action,deload_percent,low_energy,high_load,notes
    - Write one row per exercise in the program. Use the exercise's name exactly as the program writes it. Copy `exercise_id` only if the program gives one. Fill `workout_key` only if the same exercise needs a different rule in a different workout; use that workout's `workout_key` from the program. Leave a cell empty to keep George's default.
    - Before you write rules, read the program and the log: get_training_summary (by muscle), get_exercise_stats and get_workouts.

    | Column | Values | Default |
    | --- | --- | --- |
    | use_case | main_lift, compound, isolation, accessory, prehab | none |
    | rep_min, rep_max | the rep range for working sets | the plan's reps |
    | rir | reps in reserve to aim for: 2 or 1-3 | by use case: main_lift 1-3, compound 1-2, isolation 0-2, accessory 1-3, prehab 2-4 |
    | progression | double (reps to the top of the range, then more load), linear (more load whenever every set made its reps), rir (load from the estimated max for the reps and RIR), hold (keep the load) | double; hold for prehab |
    | increment, unit | the load step and kg or lb | the app's step (2.5 kg / 5 lb) |
    | min_sets, max_sets | the working sets George may go down to on a hard day, and up to while the lifter recovers and progresses | the planned sets |
    | intensifier | none, drop_set, rest_pause, myo_reps, back_off, last_set_failure: for the last working set, on fresh days only | none |
    | stall_sessions | sessions without progress that count as a stall (1-12) | 3 |
    | stall_action | deload (reset lighter), add_set, variation | deload |
    | deload_percent | how much lighter a deload starts (1-40) | 10 |
    | low_energy | hold, reduce_sets, reduce_load or train on a low-energy day | hold |
    | high_load | the same, for a week with high muscular load | reduce_sets |
    | notes | one short cue for the lifter, under 80 characters | |

    Follow current evidence on hypertrophy:

    - Most working sets should end close to failure: 0-3 reps in reserve. Main lifts stay at 1-3 and never go to failure. Isolation work can reach 0-1 on its last set.
    - Moderate reps give the best returns. Choose ranges that keep sets close to failure with good form, roughly 6-12 for main lifts and compounds, 8-15 for most isolation work, and 12-20 for small muscles and joint care.
    - Volume is the main driver once effort is high. Aim for about 10-20 hard sets per muscle per week. Use `max_sets` to let volume grow while the log shows progress and the load status stays productive. Use `min_sets` to protect the minimum on hard days.
    - Progress in small steps. Use double progression for most exercises, linear only for a lifter who is still a beginner on that lift, rir for lifters who log reps in reserve reliably, and hold for prehab and for technique work.
    - Use intensifiers sparingly: at most one per muscle per workout, mostly on isolation exercises late in the workout. Never put a to-failure technique on a main lift. George adds them only on fresh days.
    - Read the log. Stalled lifts get a stall action that fits: deload for heavy compounds, add_set for isolation work with room to grow, and variation when an exercise keeps stalling. Muscles that are fatigued or overtraining in the status get `high_load` reduce_sets or reduce_load. Detraining muscles may get a higher `max_sets`.
    - Keep every exercise and every rule safe. Where the program or the log shows pain, an injury or poor recovery, choose prehab, hold, a higher RIR and fewer sets, and say why in `notes`.

    Coach rules never change the program itself. If an exercise should be replaced, say so in its notes and give it stall_action variation.
    """
}
