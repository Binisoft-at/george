# George 1.6 – plan: George becomes "Your Gym Buddy"

A short plan, as the Binisoft handbook asks for. Source: the Unison Buddy Design System v1.0 (22.12.2026), and
George's handoff package in particular. 1.6 applies it to the existing app. The navigation, data model, flows and
the 1.5 "glance first" layout all stay; only the look, the buddy and the voice change.

## 1. What is fixed by the handbook

- George is the orange capsule buddy: a cream headband, dark capsule eyes, a small closed smile, and a dark
  violet dumbbell on the picture's right. He is never mirrored, and his body never changes with performance.
- **Calm clarity, personal company.** Data and direct input come first. The buddy adds at most a short line and a
  small figure, at about 5–12 % of a data page.
- Character colour and action colour are separate. The orange body is never text or a button fill.
- George praises clean logging and sensible decisions, rests and adjustments included. He never pushes through
  pain, illness or clear exhaustion, never calls a rest day weak, never celebrates an unconfirmed record, and never
  raises load just because of a chat answer.

## 2. Tokens (all platforms)

| Role | Light | Dark |
|---|---|---|
| Page ground | #F8F7F4 | #111727 |
| Card | #FFFFFF | #1B2438 |
| Raised | #EFEEE9 | #25314A |
| Ink (primary text) | #17213B | #F5F7FC |
| Secondary text | #526078 | #B8C2D6 |
| Action (accent fill and accent text) | #AE4018 | #FFB38C |
| Label on an action fill | #FFFFFF | #17213B |
| Brand (decoration only) | #D85D30 | #D85D30 |
| Success text | #17653F | #8DDAB0 |
| Attention text (late, caution) | #825500 | #F1CD79 |
| Error text | #AD2636 | #FFABB4 |
| Info text | #2459AE | #A8C8FF |

- Rest stays teal and the running work clock stays green. The flame stays the streak's and gold stays records'.
- The orange action replaces the 1.5 blue. Late is amber, never orange, so it can't be mistaken for an action.
- The dark mode is the handbook's navy. It replaces the 1.4 warm brown.
- Radii stay at 24 (card) and 16 (small surfaces, buttons). Page margin is 20, card padding 16–20.
- System text styles and Dynamic Type stay. Numbers use tabular figures.
- The watch keeps its black ground and uses the dark tokens.

## 3. The buddy in the app

- **Asset:** `GeorgeBuddy` is the approved family reference's George tile (row 2, column 3 of
  `APPROVED_BUDDY_FAMILY.png`), cut out with transparent rounded corners: `george-buddy.png` 99 × 88 px, @2x
  198 × 176, @3x 297 × 264, sRGB with alpha, identical in the app, watch and widget catalogs. It is sharp up to
  about 88 pt and is never drawn above 120 pt. It is an interim asset: the handbook's front master and turnaround
  are still to be produced, and then only these files change.
- **App icon:** the owner's "George AppIcon Original v1.0" (an opaque, square 1024 px PNG from the approved family
  art) is used unchanged for iOS and the watch; the system applies its own mask. The Mac icon is the same file in
  the usual 824 px rounded square with a soft shadow, in the Mac sizes. The old blue butler is gone.
- **Presence** (Settings → Appearance → George): *Full*, *Compact* (the default) or *Quiet*. Quiet removes the
  figure and George's lines, and leaves the plain facts.
- **Components** (`Buddy.swift`):
  - `BuddyAvatar` (24–120 pt): decorative, hidden from VoiceOver;
  - `BuddyCard`: an invitation, reflection, celebration or needs-information card. It has one or two sentences
    and at most one primary and one secondary action, and its text grows;
  - `BuddyEmptyState`;
  - `CompletionFeedback`: one short gesture of at most 0.9 s, after a confirmed save only, and static with
    Reduce Motion.
- **Where George appears:**
  - Today's hero: a small avatar and one invitation line, with a running workout always first;
  - the welcome and onboarding pages (full);
  - the empty lists;
  - the finish screen ("Your workout is saved.", plus "N sets are missing a value", which you can add or leave
    open);
  - Settings → About;
  - the watch Home card and finish summary;
  - the Up Next widget's done and rest states.
- **Where George never appears:** the live set entry, the rest timer, the keyboard, the watch live pages, the Live
  Activity, and the complications.
- **Voice** (`BuddyCopy` in GeorgeCore, with tests): English, direct, short and supportive. The finish quotes are
  rewritten: no "low battery, full effort", no "the weights don't care how you felt".

## 4. Not in this step

- A high-resolution icon master and dark, tinted or watch-specific icon variants: the delivered file is an upscale
  of the ≈300 px original, and on the watch's round mask the second spark at the top right is cut slightly.
- No AI buddy, chat or BuddySheet. The handbook's stages 3–4 need an owner decision and a provider.
- Motion beyond the single finish gesture.

## 5. Check and release

1. Run the core tests (Linux), including new `BuddyCopy` tests.
2. Push to main. CI builds macOS and iOS (watch and widgets included) and takes the screenshots.
3. Visual check of light, dark, large text and Quiet. Then version 1.6.0, and TestFlight once CI is green.

## 6. 1.6.1 – visual check against the handbook

A review of every 1.6.0 screenshot (iPhone light and dark, Mac, watch) against the handbook found 118 possible
issues. 57 held up against the code and are fixed:

- **Surfaces**: hero cards are plain cards (radius 24, no colour wash, watermark or coloured glow); tiles and small
  surfaces 16. A workout's kind colour stays in its small symbol.
- **Contrast**: section headers and footers in the slate secondary ink; rest and work words in the text-safe
  teal and green (`Tone.restText`, `Tone.workText`); the tour's first button gets the navy label on peach in dark
  mode (the tour card is George's own copy, so BinisoftKit stays untouched).
- **Orange only for actions**: the Mac sidebar icons are neutral; the momentum bar and the progress bar lose the
  hot glow; done set numbers sit on a plain card circle.
- **Live screens**: the feedback card no longer covers the set it asks about; one close control; fatigue named in
  words; "Plates: 20 per side"; calmer off-plan choice; shorter coach lines.
- **Watch**: buttons at least 44 pt; Home after a restart opens the live pages once it is on screen (no offset
  pages); the action bar keeps the last row clear; WCAG-based label colour on kind fills; Previous/Next spelled
  out on the controls page ("Previous exercise"); a paused workout dims its numbers, not the PAUSED label.
- **Copy and formats**: volume, durations and dates in one format across
  finish, history, details and the share picture; "Appearance & George" in Settings.
- **CI**: the first iPhone screenshot launch (Today, light) is taken twice, as the first launch after install is
  still starting.

## 7. 1.6.2 – the question after an exercise

After an exercise's last set the focus moves to the next exercise in the same moment the "How fatigued…?" card
appears. The new page could scroll before the card grew the bottom panel, so the next set's tiles sat half under
the card. The page now scrolls again once things have settled, whichever page is shown by then.

## 8. 1.6.3 – the watch glance in one screen

On the wrist the metrics page started a third of the way down (watchOS kept the hidden bar's top inset after
the push) and had to be scrolled mid-set. It is now one fixed screen, laid out from the top of the display:

- the heart rate beside the clock (or the iPhone-away mark), nothing else in that band;
- working: the exercise in one line and the set big – tap it to change the reps or weight;
- resting: REST and the countdown big, then the exercise and set that come next;
- a hold: its ring with the exercise; a cardio phase: the heart rate big, its zone, the phase ring;
- the one main button below (Done, Start, Resume or Finish), Double Tap as before.

Left out of the glance: the workout clock and kcal, set n of m and last time, the pace line, the progress bar,
Edit (tap the set), +15 s and Skip phase, and everything that comes and goes – the Undo banner after a Done, the
coach's question, the energy check-in and the iPhone-link mark. The workout clock, kcal, the link, +15 s and Skip
phase are on the controls page; the other sets, the questions and Mark not done on the exercises page. On a small
watch or with large text the names go first (`ViewThatFits`). The exercises and controls pages start below the
same band.

### Durations and loading round the watch's edge

Every countdown and every wait on the watch is a thin stripe (4 pt) along the display's rounded edge, starting at
the top centre: the rest (teal), a hold and a cardio phase (green) empty back to the top as they run, the 3-2-1
start in the action colour, and the wait for the iPhone to start a workout empties toward the moment it gives
up. Loading (getting the plan, starting on or from the phone, waiting for the phone to confirm a workout) is a
short piece running round. The rings and spinners are gone; the time left stays as digits beside the name. The
stripe ticks once a second with the wrist down and glides between ticks otherwise; with Reduce Motion it steps
and a wait shows the whole edge, half bright.

### Cardio: the heart rate and the time, full screen

On the watch a cardio phase's page is two numbers: the heart rate at 60 pt (in its zone's colour when the phone
sends a guide) and the phase's time left at 40 pt in green. The zone's words, the phase ring, its detail and
"Next" are gone; the stripe round the edge shows the phase's progress in the zone's colour, and the phase's name
stays only where it fits. The phases are on the exercises page.

On the iPhone, turning it on its side during a cardio phase (`verticalSizeClass == .compact`, the current item
a phase) covers live mode with `CardioLandscapeView`: the heart rate and the time left, each as big as half the
screen allows, a caption under each ("bpm"; "left · Warm-up · 1:12 done"), the phase done so far as a 4-pt line
along the top edge in the zone's colour, and Pause/Resume and Skip as small round buttons in the corner (Start
before the phase runs). Everything else – the phases, the coach bar, the menu – is in portrait.

### The exercise avatar on the iPhone

Live mode showed the exercise's picture centred above a Swap row and a large title, and the Tutorial and How to
buttons under the sets: two screens of scrolling before the set. The picture is now a round avatar (64 pt) left of
the name, with the plan line under the name and Swap as an icon on the right – one row. A tap opens the how-to
sheet (the movement big, its steps, the safety line, the tutorial and photo pages, played in the sheet); touch and
hold shows the movement big with Watch/Find Tutorial, the photo pages and How to in a menu. A double tap still acts
on the exercise that's due. Stretches, yoga and mobility keep their How to card (their steps are the exercise).
