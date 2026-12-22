# Smart Trainer

Before every exercise in a live workout, the Smart Trainer recommends the weight, reps, number of working sets and set type for today. The goal is as much muscle growth as the lifter can recover from. The rules come from the AI that wrote the program. George applies them to the exercise's history, the day's energy and the muscular load.

It is off until it is switched on (Settings → Smart Trainer → *Recommendations*) or until coach rules are imported.

## The round trip

1. **Brief.** Settings → Smart Trainer → Create Brief for Your AI. The brief is one text that holds:
   - the bundled instructions (docs/SMART_TRAINER_PROMPT.md);
   - the status today: energy, and the hard sets in 7 days per muscle compared with the usual week and its load status;
   - the active program as a George program CSV v2;
   - the training log of the last 12 weeks, one row per set, without the workouts' own notes;
   - the current rules.

   The user copies or shares it into the chat with their AI. George sends nothing by itself.
2. **Rules.** The AI answers with a George coach CSV v1, which the user imports by pasting it or choosing a file. A ```csv fence and text around it are fine. Cells George can't read keep their default and produce a warning with the line number. Importing replaces the rules and switches recommendations on.
3. **Recommendation.** In the live workout, the Smart Trainer card replaces the progression chip until the first working set is done. Apply sets the open sets; "Not today" keeps the plan for that exercise in this workout.

## George coach CSV v1

```
# George coach CSV v1
exercise,exercise_id,workout_key,use_case,rep_min,rep_max,rir,progression,increment,unit,min_sets,max_sets,intensifier,stall_sessions,stall_action,deload_percent,low_energy,high_load,notes
Barbell Bench Press,,,main_lift,6,10,1-3,double,2.5,kg,3,5,back_off,3,deload,10,hold,reduce_sets,Pause the first rep
Cable Lateral Raise,,,isolation,12,20,0-1,double,1,kg,3,6,myo_reps,3,add_set,,reduce_sets,reduce_sets,
```

The columns and their values are in docs/SMART_TRAINER_PROMPT.md, the same table the AI gets.

- A rule matches an exercise by `exercise_id`, else by name without case.
- A rule with a `workout_key` matches only in that workout and wins over a rule without one.
- An exercise without a rule gets the general rule: double progression in the plan's rep range, with the RIR from the plan or 1-3.

George stores the rules as the CSV it writes back (every column, blanks for defaults) under `smartTrainer.rules` in the synced settings extras (JSON in `SyncedSettings.extrasData`). This needs no CloudKit schema change. `smartTrainer.enabled` holds the switch and `smartTrainer.importedAt` the import time.

## How it decides

`SmartTrainer.recommend` (GeorgeCore, tested in SmartTrainerTests). History means the exercise's sets in its last performed sessions, newest first. Deload and test weeks are left out, just as for "last time".

1. **No recommendation** in a deload or test week (the plan leads; the progression chip shows), for timed, distance or cardio work, and once every set is done.
2. **First time** with no history: find the weight for the rule's reps at its RIR.
3. **Progression.**
   - double: once every set reaches the top of the range at the target effort, the next load step (also when it felt clearly too easy). After missed reps at full effort, a step lighter. Otherwise the same load and one rep more than the weakest set.
   - linear: the next step whenever every set made its reps.
   - rir: the load comes from the estimated max (Epley, with the logged reps in reserve) for the middle of the range at the target RIR.
   - hold: the same load.
   - Bodyweight and band exercises progress by reps. At the top of the range, the recommendation says to add load or slow the tempo.
4. **Stall.** When the best set of the last `stall_sessions` sessions (estimated max, or reps for bodyweight) is not above the one before them, the stall action applies:
   - deload: `deload_percent` lighter;
   - add_set: one more set, up to `max_sets`;
   - variation: ask the AI for a swap.
5. **Volume.** When the lifter adds reps, the last session beat the one before, the day is fresh and the rule has a `max_sets`, one more working set (up to `max_sets`).
6. **The day.**
   - A low-energy day (check-in or "Low energy" in the workout) applies `low_energy`.
   - A fatigued load status of the exercise's main muscles applies `high_load`.
   - Overtraining (a big jump) always eases off: a step lighter and one set fewer.
   - Sets never go below `min_sets`.
7. **Intensifier.** Only on fresh days, never on a deload, lighter or ease-off day, and never for prehab. A to-failure technique on a main lift becomes a back-off set. A drop set starts about 25 % lighter and a back-off set about 15 % lighter, both rounded to the load step.

Applying (`WorkoutItem.applySmart`) sets the weight, reps and target RIR of the open working sets and adds or removes open working sets at the end. It then puts the intensifier on the last working set: a drop or back-off set is added, or the last set is marked as a failure set with a note. Done sets are never touched. Applying again replaces what the last recommendation added, so the card shows "Applied" once the sets match.

## Privacy

The brief contains the program and the training log. It leaves the device only when the user copies or shares it. The workouts' own notes are left out, and so are heart rate, sleep and HRV. The muscular load counts other sports from Apple Health only when "Count other sports in muscle recovery" is on. The coach CSV holds no personal data.
