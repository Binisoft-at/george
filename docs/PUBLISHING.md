# Publishing George

Two parts: George 2.0 on TestFlight and the App Store (what changes and the owner's clicks), and making
the repository public (done 2026-11-09, further down).

## George 2.0: TestFlight and the App Store

2.0 brings two things that matter for publishing: **partners** (name and George training data shared
with other people through iCloud, [PARTNERS.md](PARTNERS.md)) and **George AI** (data sent to Anthropic,
only with the person's own key and consent, [AI.md](AI.md)). The fitness score changes nothing here: it
stays on the device, and the shared score only goes where George's data already went
([FITNESS_SCORE.md](FITNESS_SCORE.md)).

The owner's steps, in order:

### 1. Deploy the CloudKit schema (before the first 2.0 TestFlight build)

Claude imports the new record types into Development first (the CloudKit schema workflow) and says when
it's done. Then:

1. Open <https://icloud.developer.apple.com/dashboard> and sign in with the developer Apple ID.
2. **CloudKit Database** → `iCloud.at.binisoft.george`.
3. Make sure **Development** is selected at the top.
4. **Deploy Schema Changes…** → check the list (`GCircle`, `GMember`, `GDay`, `GSession`, `GChallenge`,
   `GEntry`, `GCheer`, `GWorkout` and the share type) → **Deploy**.

The TestFlight workflow's schema check fails until this is done (on purpose). No SwiftData record type
changes in 2.0.

### 2. App Privacy answers (App Store Connect → George → App Privacy)

Nina's docs don't cover this; this follows the Binisoft handbook (AI.md, "App Store notes").

| Data | What happens | Answer |
|---|---|---|
| **George AI** – workouts, programs, notes, check-ins, the shared fitness score, what the person types | Sent to Anthropic to answer a question, only with the person's own API key, after the consent sheet on that device | Declare as collected: **Health & Fitness → Fitness** and **User Content → Other User Content**; purpose **App Functionality**; **not linked** to the user's identity; **not used for tracking** |
| **George AI** – Apple Health values, Hera's scores | Only with "Share Apple Health values" on (device switch, off at first) | Also **Health & Fitness → Health**, the same answers |
| **Partners** – the display name, avatar and George training data (workout days, minutes, sets, volume, records, workout details, the shared score) | Copied from the person's own iCloud to the people they invited (CloudKit sharing). Binisoft has no servers and can't read it | Recommended (**A**): no new type – Apple counts data as "collected" only when the developer or its partners can access it, and here only the people the person invited can. **B**, if you'd rather be cautious: also declare **Contact Info → Name** and **Health & Fitness → Fitness**, purpose **App Functionality**, **linked** to the user, **not used for tracking** |
| Apple Health values, the full fitness score, Hera's and Nina's files | Stay on the device | Nothing to declare |

Open question for the owner: partners **A** (recommended) or **B**.

The app's privacy manifest (`App/Resources/PrivacyInfo.xcprivacy`) needs one new entry for 2.0, added
with the integration: the file timestamp API with reason `C617.1` (the sister-app readers check a file's
size). It declares no collected data types and no tracking – Binisoft itself collects nothing.

### 3. The privacy policy

Add two paragraphs to George's privacy policy (the page linked from the App Store listing):

> **George AI (optional).** George AI works only with your own Anthropic API key and after you agree on
> each device. To answer, George sends your question and what it needs – your workouts, programs, notes,
> energy check-ins and George's fitness score from your own records – to Anthropic. Apple Health values go
> only if you turn on "Share Apple Health values"; photos never. Your chats stay on your device. Anthropic's
> privacy policy: https://www.anthropic.com/legal/privacy

> **Training partners (optional).** If you start or join a circle, the name you choose and the George
> training data you share (each item can be turned off) are copied through your iCloud to the people in
> that circle. Nothing from Apple Health is shared. Binisoft has no servers and can't read it. Settings →
> Profile & Partners → What Partners See → Delete Partner Data removes it.

### 4. Notes for review (App Store Connect → the version → App Review Information → Notes)

> George AI is optional and needs the user's own Anthropic API key; without one the app shows the setup
> steps (Settings → George AI). Nothing is sent before the consent sheet's Agree. Accountability partners:
> people invite friends with an iCloud share link. Partners see George training data only (workout days,
> minutes, sets, records, workout details) – never Apple Health data. Each person can turn any of it off
> (Settings → Profile & Partners → What Partners See), mute or report a partner, leave a circle and delete
> all partner data.

Never put an API key into review notes, screenshots or demo data.

**The testing button and App Review.** StoreKit reports App Review like TestFlight (both are its
sandbox), so a reviewer would see the ladybug button on every screen. The build you submit for review is
made with `TestingNotesStore.onInTestBuilds = false` (one line; ask the chat for that build): the button
is then off in it, in TestFlight too, unless someone switches it on in Settings → Testing Notes
([TESTING_NOTES.md](TESTING_NOTES.md)). A reviewer still sees that Settings row on iPhone and iPad; the Help
menu (Mac, iPad with a keyboard) shows no testing items. The App Store build never shows the button (the switch is kept per kind of
build).

### 5. Friends on TestFlight: an external group

Friends who aren't in the team install George through an **external** TestFlight group. The first build of
each version goes through Apple's beta review (usually within a day).

1. Open <https://appstoreconnect.apple.com/apps> → **George - Your Gym Buddy** → **TestFlight**.
2. In the sidebar, under **General Information**: **Test Information**. Fill in **Beta App Description**
   (one or two sentences on what George is), **Feedback Email** (an address of yours – testers see it),
   **Privacy Policy URL** (the page from step 3) and, under **Beta App Review Information**, your contact
   details. **Sign-in required**: off – George has no accounts. **Save**.
3. In the sidebar: **+** next to **External Testing** → name the group "Friends" → **Create**.
4. In the group: **Builds** → **+** → pick the newest 2.0 build → **What to Test**: for example "Fitness
   score, George AI and training partners – start a circle in Settings → Profile & Partners and invite
   me. The ladybug button writes down what you notice, with a screenshot: send the notes to me as a zip
   (Settings → Testing Notes → Send as File), or switch the button off there." → **Submit for Review**.
5. Testers, either way:
   - **Testers** → **+** → **Add New Testers** → first name, last name and email for each friend → **Add**;
   - or **Public Link** → **Enable Public Link** (optionally a tester limit) → **Copy** and send the link.
6. Once the review is through, invited friends get an email. They install **TestFlight** from the App
   Store, open the email or the link → **Accept** → **Install**. On a Mac it's the same with TestFlight for
   Mac.

Later builds: add each new build to the group (or turn on automatic distribution for it in the group's
settings, if offered). A TestFlight build expires after 90 days.

To use partners, each friend also needs iCloud on their device; for George AI, their own Anthropic key.

## Making the repository public

**Status (2026-11-09): public.** Fresh single-commit history; old CI branches and runs deleted;
handbook v1.1; both rulesets active; secret scanning and push protection on. Nothing open.

Follows the handbook's SETUP_CHECKLIST 7 (v1.1). Public repos run GitHub Actions – including the
Mac builds – for free; the code becomes readable by everyone.

### What becomes public – and what doesn't

| Public | Stays private |
|---|---|
| Code, docs, exercise data, icon, sample CSV | Repository secrets (API key, CloudKit token) – never readable, not even for collaborators |
| CI logs, artifacts and the `ci-*` branches (screenshots use demo data) | App Store Connect, the Developer account, TestFlight testers |
| Identifiers (bundle ID, iCloud container, App Store app id) – these are in every shipped app anyway | Users' data – it lives in their own iCloud and Apple Health, never in this repo |
| `Vendor/BinisoftKit` and `scripts/ci` (copies from the private handbook) | The handbook repository itself |
| Commit history (fresh since going public; the earlier history stays in the owner's private backups) | |

### Done (Claude, 2026-11-08)

- Audit of all files and the full history of every branch: no keys, certificates, tokens or private
  workout data. Exercise data is public domain (free-exercise-db) or original.
- Handbook v1.1 (tagged after a green Handbook CI run, synced): saved CI logs are redacted (API key ID, issuer ID, CloudKit token → `***`;
  the old archive logs contained the key ID and issuer ID), the certificate list counts instead of
  naming team members and other projects (the old `asc/status.txt` named them), workflows run
  read-only except their publish jobs, fork pull requests don't publish.
- `LICENSE` (all rights reserved, source readable), `THIRD_PARTY_NOTICES.md`, `SECURITY.md`, README
  section "Status, privacy, licence".
- Owner (done 2026-11-09): the old `ci-*` branches and
  workflow runs were made **before** the redaction. `ci-output/asc/status.txt` names team members and
  other projects' pass IDs; the archive logs on `ci-testflight` and in the TestFlight runs' artifacts
  contain the API key ID and issuer ID (not usable without the private key, but not for the public).
  → Owner checklist 3 and 4.

### Owner checklist

1. **Decide the licence.** Default: all rights reserved (people can read, not reuse). Alternative: MIT
   (anyone may reuse, also commercially) – then replace `LICENSE`.
2. **Decide the history.** Keep it (recommended – nothing sensitive, only the old bundle prefix with
   your name), or ask Claude for a fresh single-commit history before going public.
3. **Delete the old CI branches**: <https://github.com/Binisoft-at/george/branches> → `ci-output`,
   `ci-testflight`, `ci-cloudkit` → 🗑 each. The next CI, TestFlight and CloudKit runs recreate them
   with the cleaned-up output.
4. **Delete the old workflow runs** (logs + artifacts): <https://github.com/Binisoft-at/george/actions>
   → open each run → ⋯ (top right) → **Delete workflow run** – or once in a terminal with `gh` (below).
5. **Billing.** Fix the failed payment / spending limit:
   <https://github.com/organizations/Binisoft-at/settings/billing>. Public repos don't use paid
   minutes, but a blocked account can stop all Actions.
6. **Settings → Actions → General** (<https://github.com/Binisoft-at/george/settings/actions>):
   - *Fork pull request workflows from outside collaborators* → **Require approval for all outside
     collaborators**
   - *Workflow permissions* → **Read repository contents and packages permissions** → Save
7. **Settings → Advanced Security** (<https://github.com/Binisoft-at/george/settings/security_analysis>):
   **Private vulnerability reporting** and **Dependabot alerts** on; at the bottom **Secret
   Protection → Enable**, then **Push protection → Enable** (free for public repos). CodeQL and
   Dependabot updates aren't needed – George has no third-party packages.
8. **Settings → Rules → Rulesets** (<https://github.com/Binisoft-at/george/settings/rules>) – both with
   **Enforcement status: Active** (a fresh history needs the `main` one disabled for one push):
   - *New branch ruleset* "main": Enforcement **Active**, target **Default branch**, rules **Restrict
     deletions** and **Block force pushes** → Create
   - *New tag ruleset* "release tags": target pattern `v*`, rules **Restrict creations**, bypass list
     **Repository admin** → Create (a `v*` tag uploads to TestFlight)
9. **Settings → General → Danger Zone → Change repository visibility → Change to public**
   (<https://github.com/Binisoft-at/george/settings>). Confirm with the repo name.
10. **Check as a stranger**: open <https://github.com/Binisoft-at/george> in a private browser window;
   after the next CI run, open its log and the `ci-output` branch.
11. **Tell Claude "public"** – Claude reruns CI with screenshots, checks the outputs once more and
   updates this file.

### Cleanup commands (for later, or for the other apps)

```bash
# Delete every workflow run (logs + artifacts) of a repo
gh run list --repo Binisoft-at/<app> --limit 1000 --json databaseId --jq '.[].databaseId' \
  | xargs -n1 gh run delete --repo Binisoft-at/<app>
# Delete the CI output branches (the next runs recreate them)
git push origin --delete ci-output ci-testflight ci-cloudkit
```
