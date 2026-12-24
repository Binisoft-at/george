# Thalia exchange (Binisoft exchange format v1)

George tells Thalia (Binisoft's planner for weekly plans and yearly goals) which workouts were done
– and, for a workout with a strength and a cardio part, which parts were done –, and since George 1.4
(Thalia 1.12.0) how many minutes were trained per day and how many of them were cardio.
Since George 2.0 the same files also carry each workout's minutes, effort, energy and load for Hera,
and the shared fitness score per day (see "George 2.0" below).
It writes small JSON files into the shared App Group on the same device; Thalia reads them, keeps
them in its own iCloud inbox and counts from them. No network, no server, no permission prompt.
George only reads Thalia's catalog (structure only) and, since 2.0, Thalia's Planbasis, and never
changes Thalia's data.

## Mapping

| George | Exchange |
|---|---|
| A finished workout (status *Completed* or *Stopped early*, the same as streaks and stats count) | one fact `workout.done` on the calendar day of its end (device time zone); a workout with parts: see below |
| `WorkoutSession.id` (synced UUID) | `id` = `"wo-" + UUID` |
| `WorkoutSession.templateID` / the template's name | `ref` / `refTitle` |
| no template, with a kind (every free workout has one: "tennis", "gym", "cardio" for a run …) | `ref` `"frei-<kind>"` (`frei-tennis`, `frei-gym`, `frei-tennis-drills`), `refTitle` `"Frei · <kind's name>"` (`Frei · Tennis`) |
| no template, kind "other" | `ref` `"frei"`, `refTitle` `"Freies Workout"` – as before |
| `WorkoutSession.title` | `title` |
| `WorkoutSession.endedAt` (or its start if no end was logged) | `at` |
| the workout's minutes (George 2.0) | `value` = whole minutes, `unit` `"min"` (left out at 0); `origin` `"app"`; no `metric`. Thalia counts the fact once and doesn't read `value`; Hera reads the minutes |
| all templates | `source.json` → `refs` (`"kind":"workout"`) plus `"frei"` and one `"frei-<kind>"` per kind of free workout George has (all time, not only the 62 days) |

Never written: planned, running and skipped workouts; workouts George only reads from Apple Health
(other apps, or George's own Watch workouts as Health stores them); any number from Apple Health
(heart rate, energy, distance, duration). Workouts recorded on the Watch arrive through George's
own sync (Watch → iPhone transfer, CloudKit) and are then written like any other workout.

### Free workouts by kind (Thalia 1.12.0)

`<kind>` is the workout's kind (`WorkoutKind.rawValue`), made a stable slug: lower case, only `a–z`, `0–9`
and `-`, accents dropped (`Rückenschule` → `ruckenschule`, `ß` → `ss`). The kind "other" (and an empty
one) stays `frei`. Templates' workouts keep the template as their ref whatever their kind. A free
workout with parts carries `frei-<kind>` on both facts. Thalia 1.12.0 counts `frei` and every `frei-…`
for a link `app:george:workout=frei`, and only tennis for `app:george:workout=frei-tennis`. Older Thalia
versions count `frei-…` facts only for links to exactly that ref – a measure linked to `…=frei` there
stops counting free workouts; update Thalia first.

## Minutes per day (Thalia 1.12.0)

| Metric | Fact |
|---|---|
| `training_min` | `kind` `"value"`, `metric` / `ref` `"training_min"`, `refTitle` `"Trainingsminuten"`, `unit` `"min"`, `value` = the day's minutes, `id` `"training_min-YYYY-MM-DD"`, `origin` `"app"`, no `at`, no `title` |
| `cardio_min` | the same with `"cardio_min"`, `refTitle` `"Cardio-Minuten"` |

- **Which workouts:** every finished George workout (the same as `workout.done`: completed or stopped
  early, recorded in George or on the Watch, never from Apple Health), once per workout (a sync
  duplicate counts once), on the day it ended.
- **Training minutes:** the duration George shows for the workout – active time, pauses excluded
  (`WorkoutSession.durationSeconds`), rounded to whole minutes like George's own display
  (`Format.minutes`) –, summed per day.
- **Cardio minutes:** of a workout with parts, the cardio part's done time (`PartSummary.doneSeconds`:
  its done and stopped phases and timed sets, warm-up and cool-down included); of a workout without
  parts, all of it when George counts its kind as cardio (cardio, HIIT – `WorkoutKind.unitCategory`).
  Never more than the workout's own minutes.
- Only days with more than 0 minutes get the fact (a day with workouts but no cardio has no
  `cardio_min`). The switch "Send to Thalia" covers them too.
- In Thalia: `app:george:training_min` and `app:george:cardio_min` (sum).

## Workouts with parts

A workout can have a strength part and a cardio part (gym, then cardio, in one appointment; set in
the workout's blocks, never guessed from names – [CSV_FORMAT.md](CSV_FORMAT.md)). Each part counts on its own:

| Workout | Facts George writes |
|---|---|
| Without parts (every workout from before parts existed, plain workouts, standalone cardio or HIIT templates), finished | one `workout.done`, `id` `"wo-" + UUID`, `ref` template UUID / `"frei"` – as before, plus its minutes (`value`, `unit` `"min"`) since George 2.0 |
| With parts, strength part performed | `workout.done`, `id` `"wo-" + UUID`, the same `ref`, `refTitle`, `title` and `at` as above |
| With parts, cardio part performed (also when adapted, e.g. easy cardio instead of intervals) | `cardio.done`, `id` `"cardio-" + UUID`, `ref` template UUID / `"frei"`, `refTitle` the template's name, `title` `"<workout title> · Cardio"`, `at` the workout's end, `origin` `"app"`, `value` the cardio part's minutes with `unit` `"min"` (George 2.0; left out at 0) |
| A part not performed, or the workout not finished | nothing for that part |

A part counts as performed when some of its main work was done (a cardio phase stopped after it
ran counts too); warm-ups – the bike before lifting, the cardio warm-up and cool-down – never make a
part performed, and never add a fact. There is no fact for the whole appointment besides its parts:
a full appointment is one `workout.done` plus one `cardio.done`, gym only is one `workout.done`,
cardio only is one `cardio.done`. Within the 62 days a fact counts once by its `id` (a workout that
sync duplicated writes each fact once).

So `app:george:workout=<template UUID>` keeps working: it counts the template's workouts without
parts as before, and the strength part of its workouts with parts. `cardio.done` comes only from
cardio parts – a standalone cardio template still writes `workout.done`, so its existing links keep
counting it.

### In Thalia (the version after 1.11.0)

Thalia counts `cardio.done` from its version after 1.11.0; Thalia 1.11.0 and older store the facts
but show them as "not used" and count nothing from them. In Thalia:

1. `cardio.done` is a known kind, counted 1 per fact like the other `*.done` kinds (`value` is not
   read), once per `id`.
2. The measure links `app:george:cardio` (every cardio part) and `app:george:cardio=<template UUID>`
   (one template's cardio parts) work like `app:george:workout` and `app:george:workout=<ref>`; the
   measure editor offers them as "Cardio-Einheiten" right after "Workouts". The refs are the
   existing `source.json` refs; no new ref kind.

George shows a measure with such a link on the template's page only when Thalia's catalog on the
device contains one (`ThaliaExport.cardioLink`); nothing in George depends on it otherwise.

### Risks

- **A cardio-only appointment no longer writes `workout.done`.** A measure linked to
  `app:george:workout=<template UUID>` doesn't count it any more; link the measure to
  `app:george:cardio=<template UUID>` instead (Thalia after 1.11.0).
- **Older George versions.** George 1.2 and earlier don't know parts and still write one
  `wo-<UUID>` `workout.done` for every finished workout, also for a cardio-only appointment. Two
  devices with different versions write different facts for the same workout – update George on
  every device, or switch "Send to Thalia" off on the old ones.
- **The last 62 days are rewritten.** Each sync rebuilds them from the synced store; unchanged
  workouts give the same bytes as before, so their days don't change. The first George 2.0 run
  rewrites the 62 days once (minutes on the done facts, the details for Hera, the fitness facts);
  Thalia counts the same as before.
- **George's "Cardio" count vs Thalia's cardio count.** George's Stats count a workout without
  parts by its type (a cardio or HIIT workout is a cardio unit); Thalia counts only
  `cardio.done` facts from cardio parts. The two numbers can differ.

## George 2.0: details for Hera and the fitness score

Hera (Binisoft's health app) reads the same day files (hera/docs/SISTER-APPS.md §George). George 2.0
adds facts that only Hera uses; Thalia keeps them as metrics it doesn't know and counts nothing from
them. All are `kind` `"value"`, `origin` `"app"`, plain-string metrics (not in `ExchangeMetric.table`),
German titles like the rest of the exchange, and all behind the same switch "Send to Thalia".

**Per finished workout** – next to its `workout.done` / `cardio.done`, with its `ref` and `refTitle`, `at`
= its end, `id` `<metric>-<workout UUID>` (Hera joins them on the UUID):

| Metric | `title` | `value` | Left out when |
|---|---|---|---|
| `session_effort` | Anstrengung | the effort rating 1–10 | not rated (below) |
| `energy_before` | Energie vorher | the energy check-in before the workout, 1–5 | not asked or skipped |
| `hard_sets` | Harte Sätze | hard sets (warm-ups and stretching don't count) | 0 |
| `volume_kg` | Bewegtes Gewicht | working volume in whole kg, `unit` `"kg"` (no warm-ups, no band kilograms) | 0 |
| `muscle_load` | Muskellast · the muscle ("Muskellast · Brust") | hard-set equivalents for one muscle, 2 decimals; `id` `muscle_load-<UUID>-<muscle>`, `ref` `muscle-<muscle>`, `refTitle` the muscle's German name (Hera's names); at most 19 per workout | 0 |

```json
{"at":"2026-12-22T18:40:00+01:00","id":"session_effort-<UUID>","kind":"value","metric":"session_effort",
 "origin":"app","ref":"<template UUID>","refTitle":"UPPER","title":"Anstrengung","value":7}
```

- **Effort only when really rated** (`ThaliaExport.reportedEffort`): a workout without a rating stores
  0 and sends nothing. "Log Activity" saves the kind's default when the slider wasn't touched, so a
  logged activity (no template, no sets) whose effort equals the default counts as not rated – no
  effort is better than a made-up one. The finish sheet's value counts as rated (it is shown and saved
  with Finish). Known gap: starting the next workout straight from a running one stores the default
  unasked; without a model change that can't be told apart from a rating, so it is sent.
- **Load from George's own sets only**: the same engine and contributions as Progress → Muscles
  (`ThaliaWorkoutLoad.byWorkout`, `MuscleAnalytics.contributions`), never other sports read from
  Apple Health.

**Per day** – the shared fitness score ([FITNESS_SCORE.md](FITNESS_SCORE.md)), George only:

| Metric | `title` | `value` |
|---|---|---|
| `fitness_score` | Fitnesswert | the shared score as George shows it (smoothed), 0–100 |
| `fitness_strength` | Kraft | the strength part's points, 0–100 |
| `fitness_consistency` | Beständigkeit | the consistency part's points, 0–100 |

```json
{"id":"fitness_score-2026-11-22","kind":"value","metric":"fitness_score","origin":"app",
 "ref":"george-fitness","refTitle":"Fitnesswert","title":"Fitnesswert","value":72}
```

`ref` `"george-fitness"`, `refTitle` `"Fitnesswert"`, `id` `<metric>-YYYY-MM-DD`, no `at`. These come
only from the George-only score – strength and consistency from George's own records, with a body
weight typed in George. The full score, which uses Apple Health and Hera, never goes into the exchange.
A past day's values are frozen on the device once written (`FitnessScoreCache`, Application Support,
not in backups), so a late-synced workout or a formula change never rewrites history in Thalia; today's
values follow the day until it ends. A day without a shared score has no fitness facts. Right after
launch the first write can come before the score is worked out; the days are written again once it is.

## Thalia's Planbasis (George reads)

The owner decided (2026-12-24) that George's "Ziel Basis" is Thalia's **Planbasis**. Thalia writes its
live Planbasis sections to

`<group.at.binisoft.shared>/Thalia/exchange/planbasis.json`

```json
{"v":1,"source":"thalia","generatedAt":"2026-12-24T09:00:00+01:00","entries":[
 {"id":"…","title":"Sport","text":"- Dreimal pro Woche Bewegung, je mindestens 30 Minuten.","kind":"regel",
  "from":null,"to":null,"order":0,"modifiedAt":"2026-12-20T18:00:00+01:00"}]}
```

- **Thalia's own chat ships the writer** – George only reads the file and never changes it. Until
  Thalia writes it, George says "Thalia doesn't share your Planbasis yet." (on the fitness score's
  Planbasis card and in Settings → George AI).
- George reads it tolerantly (`ThaliaPlanBasis.read`): unknown fields are ignored, a missing `v` is 1,
  a missing `entries` is an empty list, a bad entry is skipped with a plain English reason (Settings →
  Fitness Score lists it) and the rest still count. A newer `v` or another `source` is refused.
- Only sections about training count (Sport, Training, Bewegung, Kraft, Gym, Laufen, Run, Strength,
  Cardio …). From their German or English words George reads weekly targets: sessions a week, minutes
  a session, minutes a week and a weekly step up ("Jede Woche fünf Minuten länger, höchstens 45
  Minuten") (`PlanBasisTargets`). What it can't read is not a target; daily and monthly patterns are left
  out.
- George's workouts are counted against them (`PlanFit`): a session is a training day (a day's
  workouts add up). This week's progress and the share of the last four weeks that met the targets
  show on the score page, and that share is the fitness score's "plan done".
- The Planbasis is the owner's own text. It stays on this device and goes to George AI only behind its
  device switch **Share Thalia goals and Planbasis** ([AI.md](AI.md)).
- George reads it again on the exchange's Darwin notification `at.binisoft.exchange.changed`, when it
  comes to the foreground and when the day changes (`SisterData`).

## Files

`<group.at.binisoft.shared>/George/exchange/`

- `source.json`: heartbeat and the list of templates; written when the templates or the app
  version change, otherwise at most once a day.
- `days/YYYY-MM-DD.json`: one complete file per day. A day that had a file and now has nothing gets
  `"facts":[]`; a day that never had anything gets no file. Files older than 62 days are deleted.

JSON is UTF-8, compact, sorted keys, unescaped slashes; dates are ISO 8601 with the device's offset
and no fractional seconds. Writes are atomic, and the Darwin notification
`at.binisoft.exchange.changed` follows each write.

## When George writes

The last 62 days are rebuilt from the synced store and only changed days are written (compared
without `generatedAt`, so unchanged files keep their bytes):

- about 2 s after George saves a change (store `revision` / `historyRevision` – not on every set of a
  running workout),
- right after an iCloud import (`NSPersistentCloudKitContainer` import event),
- when George comes to the foreground, and when the day changes.

Never on the Watch, never from the demo/screenshot store (`-Demo`), the tour's practice store,
SwiftUI previews, an in-memory or a local-only store. Writing happens off the main thread, never delays launch or
saving, and only logs problems. On the Mac, George first checks (off the main thread, not at launch)
that the signed app has the App Group entitlement; without the group (unsigned CI builds) nothing
is written.

## Code

- `Packages/GeorgeCore/Sources/GeorgeCore/ExchangeFormat.swift`: Thalia's reference file of the format,
  copied **verbatim** from Thalia (`Packages/ThaliaCore/Sources/ThaliaCore/ExchangeFormat.swift`, last
  copied for Thalia 1.12.0) – never edit it here; to update, copy it again.
- `Packages/GeorgeCore/Sources/GeorgeCore/ExchangeFormat+George.swift`: George's own additions on top
  of it (they were part of George's earlier copy): `BinisoftExchange.sourceFileURL`, the day file
  order `ExchangeFact.sorted`, `ExchangeSourceInfo.encoded()` / `sameContent(as:)`,
  `ExchangeCatalog.measures(linkedTo:)`.
- `Packages/GeorgeCore/Sources/GeorgeCore/ThaliaExport.swift`: George's facts (`facts(for:)`, which
  parts were performed and the cardio part's time: `ThaliaParts`; a day's minutes in `factsByDay`;
  free refs `freeRef(kind:)`) and refs, and `ThaliaExchangeWriter` (day files and `source.json`),
  tested on Linux in a temporary folder (`ThaliaExportTests`, `ThaliaMinutesTests`, `V8CountingTests`).
- `Packages/GeorgeCore/Sources/GeorgeCore/ThaliaExport+Hera.swift` (George 2.0): the details for Hera
  (`detailFacts`, `ThaliaWorkoutLoad`) and the fitness facts (`fitnessFacts`, `FitnessDayFacts`);
  `ThaliaExport+Effort.swift`: which effort and energy are sent; `FitnessScore+Exchange.swift`: the
  shared score's days and how past days are frozen.
- `Packages/GeorgeCore/Sources/GeorgeCore/ThaliaPlanBasis.swift`, `PlanBasisTargets.swift`,
  `PlanFit.swift` (George 2.0): reading the Planbasis, its training targets, George's weeks against them.
- `App/Sources/Services/ThaliaExchange.swift`: App Group folder, entitlement check, Darwin
  notification, catalog, triggers. The 62 days' workouts are read on the main thread with their
  stored content; which parts were performed is decoded by the writer, off the main thread, and
  only for content that has parts. Since 2.0 `ThaliaSync.connect(muscles:fitness:)` (after `start()`)
  adds each workout's load from the muscle analytics and the shared score's days from
  `FitnessScoreModel`.
- `App/Sources/Services/SisterData.swift` (George 2.0): reads the Planbasis (and Nina's and Hera's
  files) off the main thread.
- Settings → iCloud & Backups → **Thalia**: the switch "Send to Thalia" (on by default), when George last wrote, and a
  hint that Thalia picks the workouts up when it is opened on this device. A template's page shows
  the Thalia measure that counts it (or its cardio parts), if Thalia's catalog has one.

Turning the switch off counts as "nothing there": the next sync rewrites the affected days with
`"facts":[]`, and Thalia removes them. The switch syncs: it is stored as `"thalia.deliver"` in the
synced settings' JSON field `SyncedSettings.extrasData` (GeorgeCore `SettingsExtras`), so every
device writes the same files. Future settings go into the same JSON object without another
CloudKit schema change.

George writes only while its store syncs with iCloud. A device whose iCloud store could not be
opened (local only) may hold stale data and would remove workouts in Thalia that other devices
delivered, so it writes nothing.
