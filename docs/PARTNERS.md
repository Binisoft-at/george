# Training partners

New in George 2.0: train with a few friends. A **circle** is a small group that sees each other's George
workouts, cheers each other on and can start friendly challenges. Circles sync through each person's own
iCloud; Binisoft has no servers and can't read them.

Partners only ever see George's own training – **never anything from Apple Health**, Hera or Nina.

## What everyone needs

- **George on their iPhone, iPad or Mac.** Friends install it from TestFlight (an external test group –
  the owner's steps are in [PUBLISHING.md](PUBLISHING.md)) or, later, from the App Store.
- **iCloud** on that device, with iCloud turned on for George. Without it, Partners says "Partners need
  iCloud – Sign in to iCloud in Settings and turn on iCloud for George."
- Each person keeps their own George: their own workouts, their own profile and, for George AI, their own
  Anthropic key.

Nothing of this runs on the Apple Watch.

## Your name and avatar

**Settings → Profile & Partners** (Mac: the sidebar → **Partners**) → your name and avatar at the top.
Only people in your circles see them; a first name or a nickname is enough (up to 30 characters; names
and circle names with insults or slurs aren't taken). Pick an avatar and a colour. The welcome pages offer the same "Your name for partners" step. Your profile and your
choices of what to share sync to your own devices through iCloud.

## Start a circle

1. Settings → **Profile & Partners** (Mac: **Partners** in the sidebar).
2. **Start a Circle** → pick a name ("Gym crew", "Morning workouts" …) or type one → **Start Circle**.
   Everyone in the circle sees its name.
3. In the circle: ⋯ → **Invite a Partner**.
4. **Send Invite Link** (Messages, Mail …), or, when you're together, let them scan the **QR code** with
   their camera. **Copy Link** works too. Each link works for one person – make a new one for the next
   friend.

Only the person who made a circle invites people into it.

## Join a circle

Tap the link a friend sent you, or scan their QR code with the camera – George opens and adds you. If you
haven't chosen a name yet, George asks for one first. If the link came another way, use Partners → **Join
with a Link** and paste it.

## What partners see

Everything from George's own training is shared by default; each item can be turned off in **What Partners
See** (Partners, or a circle's ⋯ menu):

| Item | What it is |
|---|---|
| Workout days | Which days you trained |
| Minutes | Active minutes of your workouts, cardio included |
| Workouts | How many workouts you finished |
| Hard sets | Done working sets of strength exercises |
| Weekly goal | Your weekly goal and how your week is going |
| Records | New records and the exercises they were on |
| Volume | Weight × reps of your working sets |
| Fitness score | Your George-only score from strength and consistency – never the one that uses Apple Health ([FITNESS_SCORE.md](FITNESS_SCORE.md)) |
| Workout details | Each workout's title, exercises, best set, sets done and effort |

A change reaches your circles within a minute and covers the last 12 weeks.

**Never shared**: anything from Apple Health – no heart rate, calories, body values or workouts from other
apps –, Hera's scores, Nina's meals, your notes from past workouts, photos and your George AI chats.

## In a circle

- **This week**: each member's days against their goal and their minutes, with a cheer button.
- **Challenges**: standings or the team's progress, with **I'm In** / **I'm Out**.
- **Workouts sent to you**, with **Add** – it opens George's normal import preview.
- **Finished workouts**, yours and your partners'. Tap one for its exercises, best sets, sets done and the
  effort if rated.
- The cheers you got, and the members.

Today shows a small card while you're in a circle: who trained today and how a running challenge stands.

## Cheers, challenges and workouts

- **Cheer**: High five, Fire, Let's go or Nudge – no free text. Up to three a day to the same person.
- **New Challenge** (⋯): Most workout days, Most minutes, Most hard sets, Most workouts, Most volume, or
  **Everyone hits their goal** as a team. It runs for 7 days or 4 weeks, from today or (with **Start
  tomorrow**) from tomorrow. Partners join with **I'm In**. Anyone in the circle can start one.
- **Send a Workout** (⋯): pick one of your templates. Your partners get the exercises, sets and
  targets – not your history or notes from past workouts – and add it through the import preview.

## Notifications

George tells you when a partner finishes a workout or sets a record, when someone cheers you, sends you a
workout, starts or finishes a challenge or overtakes you in one, and on Mondays with last week in your
circle. The first sync of a circle stays quiet, and muted partners never notify.

These are best effort: George posts them after iCloud wakes it up. There is no Binisoft server, so a
notification can come late or not at all while George is closed.

## Mute, report, remove, leave

A member's menu in the circle:

- **Mute** – no notifications about them and their cheers are hidden, on this device only. They aren't told.
  **Unmute** brings them back.
- **Report or Remove…** – mute them, remove them from the circle (only the person who made it; what they
  shared in it is deleted), or leave it. **Write a Report** opens a mail with the circle and the name: send
  it to the support address on George's App Store page and say what happened.

At the bottom of a circle: **Leave Circle** (what you shared in it is deleted; you can join again with a new
invite) or, for the person who made it, **End Circle for Everyone** (everything in it is deleted for all
members).

## Delete partner data

**What Partners See → Delete Partner Data** leaves every circle, ends the circles you made, deletes what you
shared and your partner name. Your workouts stay. It can't be undone.

## Privacy

- Each circle lives in the iCloud of the person who made it and is shared with the members through iCloud
  sharing. Each member writes only their own entries.
- Binisoft has no servers and can't read circles.
- What you share is kept for 12 weeks; older days, challenges and sent workouts are removed.
- What this device keeps for the circles (its copy of the records, mutes, which news it already showed) stays
  on the device and out of backups.

## The owner's one manual step: the CloudKit schema

Circles need new record types in George's iCloud container. TestFlight and App Store builds use iCloud's
**Production** environment, which only a person can update. Once Claude has imported the schema into
Development (the CloudKit schema workflow) and before the first TestFlight build with partners:

1. Open <https://icloud.developer.apple.com/dashboard> and sign in with the developer Apple ID.
2. **CloudKit Database** → choose `iCloud.at.binisoft.george`.
3. Make sure **Development** is selected at the top.
4. **Deploy Schema Changes…** → check the list (the new types `GCircle`, `GMember`, `GDay`, `GSession`,
   `GChallenge`, `GEntry`, `GCheer`, `GWorkout` and the share type) → **Deploy**.

Until this is done, the TestFlight workflow's schema check stops the build (on purpose). No existing data
changes: the workouts' own record types stay as they are.

## Open question for the owner

App Review wants a way to report people. There is no support address in George yet, so **Write a Report**
opens a mail without an address and tells people to use the support address on George's App Store page.

- **A**: give George a support address; the report mail then goes straight to it (one line in
  `App/Sources/Services/Partners/PartnerStore.swift`, `supportAddress`).
- **B** (for now): keep it empty, as it is.

## Things only real devices can check

- Accepting an invite on iPhone and iPad (George closed, and George open) and on the Mac.
- One-time links: each link adding one person (George falls back to the circle's plain share link if iOS
  doesn't give a one-time one).
- A circle made on one of your devices showing up on your others.
- Notifications arriving after iCloud wakes George.
