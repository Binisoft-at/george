# Your fitness score

New in George 2.0: one number out of 100 for how fit you are, made from everything George knows and
weighted for your training goal. It changes over weeks, not days. Formula version `gfs-1` (GeorgeCore
`FitnessScore`).

The score is for training guidance and motivation, not a medical assessment.

## Where it is

- **Today**: the Fitness Score card (score, band and the change since your start). Tap it for the details.
- **Progress → Fitness Score** on iPhone and iPad. **Mac**: the sidebar → Progress → **Fitness Score**.
- **Settings → Fitness Score**: whether body measurements count, **Your Body**, **Share with Hera**
  (iPhone and iPad) and a line on anything George couldn't read from Nina, Hera or Thalia.

The score page shows, top to bottom:

1. Today's score, its band, the change since your start, this week's change ("Strength up 2 · Cardio
   down 1") and how much of the score has data ("Based on data for 85 % of the score"). The change is
   worked out from the two numbers as shown, so a score of 79 and a start of 70 always read "+9".
2. The last 62 days as a line; the dashed line is your start – the average of your first four weeks
   ("the average of your days so far" until the four weeks are in).
3. The five parts with their points, how much data each rests on, how much each weighs for your goal and
   what it uses ("VO₂ max, resting heart rate").
4. **What would help**: the inputs that would make the score fuller, most useful first.
5. **Your Planbasis** from Thalia (below).
6. **Where the values come from**: Apple Health (with **Connect Apple Health** or **Review Apple Health
   Access**), **Your Body**, Hera and Nina.
7. **Your shared score**: the George-only score (below).
8. **How it's calculated**: every input, its weight for each goal (a caption above the goal chips says what
   they mean; yours is checked), which tables are George's own estimates (a line under Cardio and
   Strength) and its sources.

Pull down to work it out again. Before there is enough data, the page says "Your score is on its way":
George needs a few workouts, or values from Apple Health, first.

## The five parts

Each part is 0–100. The score combines them, weighted for your goal, into one number from 0 to 100.

| Part | What it measures | What it uses |
|---|---|---|
| **Cardio** | How fit your heart and lungs are, against people of your age and sex | VO₂ max from your Apple Watch (80 %): the median of the last 30 days against the FRIEND 2022 median for your age and sex – the median gives 60 points, about the 90th percentile around 90. Resting heart rate (20 %): your typical value over the last 60 days – 50 bpm gives 100 points, 70 bpm gives 70, 90 bpm gives 20. A VO₂ max reading older than a month counts less; one older than half a year doesn't count. Resting heart rate always counts – George can't see heart-rate-lowering medicines in Health. |
| **Strength** | Your best lifts against your body weight, plus push-ups | The best estimated one-rep max (Epley, sets of 1–10 reps only) of the last 12 weeks for squat, deadlift, bench press and barbell row (a front squat counts × 1.15, an overhead press × 1.33), divided by your body weight and compared with strength standards: beginner 20, novice 40, intermediate 60, advanced 80, elite 100 points. The best three of the four count. From 40 on, lifts count 1 % more for every year (at most 30 %). Most push-ups in one set: 20 % of the part (50 % with the goal Muscular endurance). Never George's 75 kg placeholder weight. |
| **Consistency** | How regularly you trained over the last four weeks | Active minutes a week (vigorous minutes count twice; 150 minutes or more give 100, Life's Essential 8), strength days a week (1 gives 50, 2 gives 90, 3 or more 100) and how much of your plan you did. With the goals Get stronger and Build muscle, strength days count more. |
| **Body** | One body measure | Waist to height first (0.40–0.49 gives 100, 0.55 gives 70, 0.60 gives 45), then body fat (the American Council on Exercise ranges for your sex), then BMI – only when nothing else is there, and trusted less, because it misjudges people who lift. You can leave the body part out. |
| **Recovery** | Your recovery habits over the last two weeks – not how ready you are today | Sleep duration (40 %, 7–9 hours give 100), sleep regularity (20 %), heart rate variability against your own usual of 60 days (25 %) and resting heart rate against your own usual (15 %). When Hera shares its scores, its sleep score stands in for sleep and its recovery score for HRV and resting heart rate. |

"Plan done" in Consistency: Thalia's Planbasis when it has training targets George can count (below);
otherwise your weekly goal (Settings → Streak), with break weeks left out; without either, the weeks with
a workout among the last eight.

Fitness and recovery are kept apart on purpose: Hera's recovery and readiness are states of the day, the
fitness score is a trait that moves over weeks. George never mixes them into one number – the recovery
part only averages two weeks of habits.

## How much each part counts

Your goal in **Settings → Your Training** decides the weights:

| Part | Build muscle | Get stronger | Stay fit & healthy | Muscular endurance |
|---|---|---|---|---|
| Cardio | 15 % | 15 % | 30 % | 20 % |
| Strength | 30 % | 40 % | 20 % | 30 % |
| Consistency | 25 % | 20 % | 20 % | 25 % |
| Body | 15 % | 10 % | 15 % | 10 % |
| Recovery | 15 % | 15 % | 15 % | 15 % |

Muscular endurance leans on strength (with push-ups counting more), not on cardio.

- **Missing data is never a zero.** A part without data doesn't count, and the others share its weight.
  A part with little data (an old VO₂ max, a single lift) counts less – its *confidence*.
- **Coverage** is the share of the score with data behind it (weighted for your goal). Under 50 % there
  is no score yet; George says what to add instead.
- **It moves slowly.** The score you see follows the day's score by about 13 % a day, so one odd day
  hardly moves it. New data – a first VO₂ max, a first barbell lift – can move it at once; George then
  says "Updated with new data".
- **Your start** is the average of your first 28 days with a score. Progress is shown against it ("Your
  start settles after four weeks").
- **Bands**: Excellent 85+ · Strong 70+ · Solid 55+ · Building 40+ · Getting started under 40. There
  is no "poor".

## Your score and your shared score

George works out two scores and keeps them apart:

| | **Your score** (full) | **Your shared score** (George only) |
|---|---|---|
| Parts | All five | Strength and consistency |
| Uses | George's workouts, Apple Health, Hera's scores, the body values you type | Only what you record in George: your sets, a body weight typed in George, your workouts' minutes |
| Weights | The table above | The same goal weights for the two parts, scaled up: Build muscle 55 / 45, Get stronger 67 / 33, Stay fit & healthy 50 / 50, Muscular endurance 55 / 45 |
| Where it goes | Stays on this device: shown in George, kept in a device file (not in iCloud, not in backups), given to Hera on the same iPhone or iPad, and to George AI only with **Share Apple Health values** on | Thalia's day files (with **Send to Thalia** on), your partners (with **Fitness score** on in What Partners See) and George AI |

Nothing from Apple Health or Hera ever goes into the shared score (App Store guideline 5.1.3(ii)).

The **Mac** has no Apple Health: there the score uses your George workouts and the body values you type.

## What to add for a fuller score

"What would help" lists the most useful of these first:

- **VO₂ max**: take your Apple Watch on an outdoor walk, run or hike now and then – it estimates your
  cardio fitness, the main piece of the cardio part.
- **Resting heart rate and HRV**: wear your Apple Watch through the day and at night (about three weeks
  for HRV, which is compared with your own usual).
- **Sleep**: wear your Apple Watch to bed, or let Hera share its scores.
- **Lifts**: log a squat, deadlift, bench press or barbell row with 1–10 reps. No barbell? One set of as
  many push-ups as you can counts too. With only one or two of the four lifts, George suggests the others.
- **Body weight**: type it in Settings → Your Training (or have it in the Health app). The shared score
  uses only the one typed in George.
- **Waist and height** in the Health app or under **Your Body** – waist to height says more than BMI.
- **Birth year** in Settings → Your Training (or in the Health app), so cardio is compared with people
  your age.
- **Sex** under **Fitness Score → Your Body**, or in the Health app, so the tables fit you. Until then
  George uses values between the men's and women's tables.
- **Workouts**: consistency looks at your last four weeks.
- **Apple Health access**: someone who allowed Apple Health before 2.0 taps **Connect Apple Health** (or
  **Review Apple Health Access**) on the score page or in Settings → Apple Health once, to allow the new
  values ([HEALTH.md](HEALTH.md)).

### Your Body

Fitness Score → **Your Body** (or Settings → Fitness Score → Your Body): height, waist, body fat and sex,
for people without a scale or a watch that measures them. They count only in your own score on this
device – never in the shared score. When Apple Health has a newer value, that one counts. Leave a field
empty to remove it. The values you type are your own entries and sync with George's settings through
iCloud.

**Include body measurements** (Settings → Fitness Score) off leaves the Body part out of the score.

## Thalia's Planbasis

The Planbasis is Thalia's base plan, the "Ziel Basis" ([THALIA.md](THALIA.md)). When Thalia shares it on
this device, George reads its training sections – words such as "Dreimal pro Woche Bewegung, je
mindestens 30 Minuten" or "Jede Woche fünf Minuten länger, höchstens 45 Minuten" – and counts your George
workouts against them: sessions a week, minutes a session, minutes a week, and a weekly step up. A session
is a training day: a day's workouts add up. What George can't read is simply not a target; George never
guesses a number.

The **Your Planbasis** card then shows this week ("This week: 2 of 3 sessions of 30+ min") and the share of the
last four weeks done as planned, and that share is the "plan done" in Consistency.

Until then the card says "Once Thalia shares it on this device, George counts your workouts against its
training goals.", and George AI's settings say "Thalia doesn't share your Planbasis yet." Thalia's own
chat ships the writer of the file; George needs no update for it.

## Hera, both ways

Hera is Binisoft's health app. On an iPhone or iPad with both apps:

- **George → Hera**: George writes your score (both the number and its five parts, coverage, band, your
  start and the last 62 days) to `<App Group>/George/hera/fitness.json`. Hera shows it on George's row
  and page. Only while Hera is set up on this device, and only on iPhone and iPad. **Settings → Fitness
  Score → Share with Hera** (on by default, this device only) off removes the file.
- **Hera → George**: Hera writes its day scores of the last 14 days to
  `<App Group>/Hera/sisters/scores.json`: recovery, sleep, stress, energy, strain and nutrition (0–100),
  mood, minutes asleep, HRV and resting heart rate. A day can also carry its **day type** (`mode`:
  normal, rest, sick or travel) and its **target load range** (`strainLow`–`strainHigh`, a light range
  from 0 on rest and sick days). George uses Hera's recovery and sleep scores in the Recovery part, and gives the
  file's values to George AI only with **Share Apple Health values** on. The day type and the target
  load range go to George AI the same way (so it can suggest a lighter day on a rest or sick day); the
  score itself doesn't use them.

Both files stay on the device: not in iCloud, not in backups, never on the watch – they come from Apple
Health. A file Hera hasn't renewed for two days counts as old. The formats are `HeraFitnessFormat.swift`
and `HeraScoresFormat.swift` in GeorgeCore, copied unchanged into Hera.

Hera also reads George's day files of the exchange: the minutes, effort, hard sets and muscle load of each
workout, and the shared score per day ([THALIA.md](THALIA.md)).

## Nina

Nina's meals never change the score. With **Share Nina data** on (Settings → George AI), George AI can use
your recent calories and protein when you ask ([AI.md](AI.md)).

## Sources

The score page's **How it's calculated** lists them per part:

- Cardio: Kaminsky LA et al., FRIEND registry reference standards for cardiorespiratory fitness, Mayo
  Clinic Proceedings 2022;97:285 · Zhang D et al., resting heart rate meta-analysis, CMAJ 2016;188:E53 ·
  Apple, About Cardio Fitness levels on Apple Watch (support.apple.com/HT211856).
- Strength: Epley B., Poundage chart, 1985 (estimated one-rep max) · practitioner strength standards such
  as StrengthLevel · Yang J et al., push-up capacity, JAMA Network Open 2019;2:e188341.
- Consistency: WHO guidelines on physical activity and sedentary behaviour, 2020 · Lloyd-Jones DM et al.,
  Life's Essential 8, Circulation 2022;146:e18.
- Body: NICE guideline NG246 (waist-to-height ratio) · American Council on Exercise body fat ranges ·
  Life's Essential 8 (BMI points).
- Recovery: Life's Essential 8 (sleep points) · Windred DP et al., sleep regularity, Sleep 2024;47:zsad253 ·
  Australian Institute of Sport, heart rate variability guide.

Where the tables are estimates, George says so – under Cardio and Strength in **How it's calculated**
("George's own estimates: …"), and here in full:

- **Cardio**: the FRIEND medians for men in their 60s and for everyone in their 70s are estimated from
  the neighbouring age groups, and the points between the published percentiles follow George's own
  curve (slightly generous at the top for women and older men). Check them against the paper's table
  before relying on them.
- **Strength**: the standards are practitioner tables, approximate, not research norms; the barbell row's
  ladder is George's own, a little below the bench press. The push-up ladders and the extra 1 % a year
  from 40 are heuristics.
- **Without a sex** the tables use the middle of the men's and women's values and are trusted less; without
  an age, cardio is compared with 40-year-olds.
- A heart-rate-lowering medicine would leave resting heart rate out of cardio. George 2.0 has no way to
  read that from Apple Health, so resting heart rate always counts.

When the formula changes, its version changes (`gfs-1` now) and every day is worked out again, so the
trend stays comparable.
