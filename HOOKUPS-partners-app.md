# Hookups – partners-app lane (accountability partners)

Everything below goes into files this lane must not edit. Each item names the file, an anchor
line that is there today, and the exact code. Nothing here touches the watch target.

New files of this lane (already on the branch):

- `App/Sources/Services/Partners/` – `PartnerCloudRecords.swift`, `PartnerSync.swift` (actor, two
  `CKSyncEngine`s), `PartnerShareInbox.swift` (app/scene delegates that receive accepted shares),
  `PartnerStore.swift`, `PartnerStore+Demo.swift`, `PartnerNotifications.swift`.
- `App/Sources/Views/Partners/` – `PartnersView`, `CircleDetailView` (+`CircleDetailParts`),
  `InviteSheet` (ShareLink + QR code), `JoinWithLinkView`, `ChallengeEditor`, `SharingChoicesView`
  (with Delete Partner Data), `ProfileEditorView`, `PartnerAvatarView`, `PartnerTodayCard`,
  `ReportSheet`, `SendWorkoutSheet`, `PartnersDemoView`.
- Edited (owned by this lane): `Views/Onboarding/WelcomeView.swift` (optional "Your name for
  partners" card on the setup page), `Services/NotificationDelegate.swift` (category
  `george.partner`, `onOpenPartners`), `Config/iOS/Info.plist` and `Config/macOS/Info.plist`
  (`CKSharingSupported`), `cloudkit/schema.ckdb` (8 record types + `cloudkit.share`).

`PartnerStore` needs `FitnessScoreModel` (score-app lane). It reads only
`scores.georgeOnly` and shares the score only when `georgeOnly.mayLeaveDevice == true`.

---

## 1. `App/Sources/GeorgeApp.swift`

### 1a. App delegates (replace lines 9–11)

Anchor:

```swift
    #if os(macOS)
    @NSApplicationDelegateAdaptor(MainWindowGuard.self) private var windowGuard
    #endif
```

Replace with (the Mac delegate keeps the kit's `MainWindowGuard` inside and forwards to it):

```swift
    #if os(macOS)
    @NSApplicationDelegateAdaptor(GeorgeMacAppDelegate.self) private var appDelegate
    #else
    /// Receives accepted circle invitations (a tapped iCloud link) through its scene delegate.
    @UIApplicationDelegateAdaptor(GeorgeAppDelegate.self) private var appDelegate
    #endif
```

### 1b. The store property (after `@State private var thalia: ThaliaSync`)

```swift
    /// Accountability partners: circles through CloudKit sharing (docs/PARTNERS.md).
    @State private var partners: PartnerStore
```

### 1c. `init()` – the SyncMonitor as a local, then the store

Replace

```swift
        _sync = State(initialValue: SyncMonitor(mode: opened.mode, appName: AppInfo.name))
```

with

```swift
        let sync = SyncMonitor(mode: opened.mode, appName: AppInfo.name)
        _sync = State(initialValue: sync)
```

and after `thalia.start()` (the score lane makes `scores` before this point):

```swift
        // Partners: nothing runs for -Demo (a made-up circle), previews or a store that isn't in iCloud.
        let partners = PartnerStore(store: store, scores: scores, demo: LaunchOptions.current.isDemo)
        _partners = State(initialValue: partners)
        partners.start(mode: opened.mode, library: library, monitor: sync)
        // A circle's notification tapped: Partners.
        NotificationDelegate.shared.onOpenPartners = { [router] in router.showPartners() }
```

(`registerCategories()` already registers `george.partner` – it's in NotificationDelegate.)

### 1d. Environment – all three chains

Add `.environment(partners)` next to `.environment(thalia)` in:

1. `WindowGroup(id: "main")` → `RootView()` chain (after line `.environment(thalia)` ~101),
2. macOS `Window("Workout", id: LiveWindow.id)` → `LiveWindowRoot()` chain (~184),
3. macOS `Settings { NavigationStack { SettingsView() } … }` chain (~208).

---

## 2. `App/Sources/Views/Root/RootView.swift` (Router)

### 2a. `SidebarItem` – after `case routines`

```swift
    case partners
```

and in `isDashboard` (full screen, no list + detail):

```swift
        case .today, .muscles, .stats, .energy, .streak, .partners: return true
```

### 2b. `Router.show(_:)` iOS switch – after `case .routines: select(.plans, path: [.screen(item)])`

```swift
        case .partners: select(.today, path: [.screen(item)])
```

### 2c. Router helper (next to `show(_:)`)

```swift
    /// Partners (a circle's notification, an accepted invitation). Sheets close first.
    func showPartners() {
        let hadSheet = showSettings || showCreate || showImport || showNewProgram || demoSheet != nil
        showSettings = false
        showCreate = false
        showImport = false
        showNewProgram = false
        demoSheet = nil
        if hadSheet {
            afterDismiss { [weak self] in self?.show(.partners) }
        } else {
            show(.partners)
        }
    }
```

### 2d. `ScreenView` switch – after `case .routines: RoutinesView()`

```swift
        case .partners:
            PartnersView()
```

### 2e. `DemoSheet` – a case, its id

```swift
    /// `-DemoScreen circle | invite | profile`: a partner screen of the demo circle.
    case partners(String)
```

```swift
        case .partners(let screen): return "partners-\(screen)"
```

### 2f. `applyLaunchOptions` – after `case "routines": show(.routines)`

```swift
        case "partners":
            show(.partners)
        case "circle", "invite", "profile":
            demoSheet = .partners(launch.screen ?? "partners")
```

### 2g. The demo sheet switch (`.sheet(item: $router.demoSheet)`, after `case .smartTrainer:`)

```swift
                case .partners(let screen):
                    PartnersDemoView(screen: screen)
                        .macSheet(width: 640, height: 760)
```

### 2h. `RootPresentation` – an invitation accepted while Partners isn't open

Add `@Environment(PartnerStore.self) private var partners` to `RootPresentation`, and on `content`
(next to `.onOpenURL`):

```swift
            // A tapped invite link: Partners opens the circle, or asks for a name first.
            .onChange(of: partners.justJoined) { _, joined in
                if joined != nil { router.showPartners() }
            }
            .onChange(of: partners.needsProfileForInvitation) { _, needs in
                if needs { router.showPartners() }
            }
```

(`PartnersView` reacts to both with `initial: true`, so it also works when it opens afterwards.)

---

## 3. `App/Sources/Views/Root/SidebarView.swift` (Mac sidebar)

In `Section("Progress")`, after the Streak row:

```swift
                row(.partners, title: "Partners", symbol: "person.3.fill", count: nil)
```

---

## 4. `App/Sources/Views/Settings/SettingsView.swift`

Add `@Environment(PartnerStore.self) private var partners`. Then a section after the first one
("Your Training"), before `Section { NavigationLink { trainingPage } … }`:

```swift
            Section {
                NavigationLink { PartnersView() } label: {
                    SettingsIndexRow(title: "Profile & Partners", symbol: "person.2.fill", value: partnersValue)
                }
            }
```

and the value:

```swift
    /// "Gym crew", "2 circles" or nothing.
    private var partnersValue: String? {
        switch partners.circles.count {
        case 0: return partners.displayName
        case 1: return partners.circles[0].name
        default: return "\(partners.circles.count) circles"
        }
    }
```

---

## 5. `App/Sources/Views/Home/TodayView.swift` (Today card)

The card reads `PartnerStore` from the environment itself. Wide layout: in the right column
after `WhatsNewCard().reveal(2)`:

```swift
                            PartnerTodayCard { _ in router.show(.partners) }.reveal(2)
```

Narrow layout: after `WeekAgendaCard().reveal(1)`:

```swift
                        PartnerTodayCard { _ in router.show(.partners) }.reveal(2)
```

The card draws nothing without circles. (Its `UUID?` is the one circle when there is only one –
if the integration wants to open that circle directly, `Route` needs a circle case; `.partners` is
enough for now.)

---

## 6. `Config/ci.env`

Append to `SCREENSHOT_SCREENS`: `partners circle invite profile`.

---

## 7. Tour

The hands-on tour runs on a practice template and checks real edits (`TourGoal`), so a partners
step can't be "done" there. Two options for the owner:

- **A (recommended):** no tour step; the What's New card text of 2.0 mentions partners: "Train
  with friends: make a circle in Settings → Profile & Partners, cheer each other on and start
  friendly challenges."
- **B:** a step in `GeorgeTour.swift` with `since: version + 1` that only explains (goal
  `.isTrue(\.startTapped)` of the next step would end it), e.g. title "Train together", body "In
  Settings → Profile & Partners you can make a circle with friends: see each other's workouts,
  cheer and start friendly challenges. Nothing from Apple Health is shared." – then bump
  `GeorgeTour.version`.

---

## 8. `PrivacyInfo.xcprivacy`

No change needed. Partner data goes from the person's device to their partners through the
person's own iCloud (CloudKit private and shared databases); Binisoft can't read it, so it isn't
"collected" in Apple's sense. The only new device-only storage is UserDefaults (already declared,
`NSPrivacyAccessedAPICategoryUserDefaults`) and a file in Application Support (excluded from
backups).

App Store Connect → App Privacy stays as it is. Review notes for 2.0 (paste into "Notes for
review"): "Accountability partners: people invite friends with an iCloud share link. Partners see
George training data only (workout days, minutes, sets, records, workout details) – never Apple
Health data. Each person can turn any of it off (Settings → Profile & Partners → What Partners
See), mute or report a partner, leave a circle and delete all partner data."

---

## 9. CloudKit schema – the owner's one manual step

`cloudkit/schema.ckdb` now has `GCircle`, `GMember`, `GDay`, `GSession`, `GChallenge`, `GEntry`,
`GCheer`, `GWorkout` (each: `modifiedAt TIMESTAMP`, `payload ENCRYPTED BYTES`,
`schemaVersion INT64`) and `cloudkit.share`. No SwiftData model changed.

1. After merging: start the import –
   `gh api -X POST repos/Binisoft-at/george/actions/workflows/cloudkit-schema.yml/dispatches -f ref=main`
   and read `git show origin/ci-cloudkit:status.txt` (it validates first; if the `cloudkit.share`
   block or `ENCRYPTED BYTES` is refused, the report says which line – fix and run again).
2. Owner, before the TestFlight build: https://icloud.developer.apple.com/dashboard → CloudKit
   Database → `iCloud.at.binisoft.george` → Development → Deploy Schema Changes… → Deploy.
3. The TestFlight workflow's schema check fails until step 2 is done (that's intended).

---

## 10. Docs – draft for `docs/PARTNERS.md` (owner words)

```markdown
# Training partners

Train with a few friends in George: a **circle** is a small group that sees each other's
George workouts, cheers each other on and can start friendly challenges.

## Start a circle

1. Settings → Profile & Partners (Mac: Partners in the sidebar).
2. Choose the name your partners see and an avatar.
3. Start a Circle → pick a name (or type one).
4. ⋯ → Invite a Partner → Send Invite Link (Messages, Mail …). Together? Let them scan the QR code
   with their camera. Each link works for one person.

## Join a circle

Tap the link a friend sent you – George opens and adds you. If the link came another way, use
Partners → Join with a Link and paste it.

## What partners see

Everything from George's own training, unless you turn it off in What Partners See: workout days,
minutes, workouts, hard sets, volume, records, your weekly goal, your George-only fitness score
and each workout's details (title, exercises, best set, sets done, duration, effort).

**Never anything from Apple Health** – no heart rate, calories, body values or workouts from other
apps.

## Cheers, challenges and workouts

- Cheer a partner from the circle (a few a day per person).
- ⋯ → New Challenge: most workout days, minutes, hard sets, workouts, volume, or everyone hits
  their own goal. Partners join with "I'm in".
- ⋯ → Send a Workout: your partner adds it through the import preview.

## Mute, report, leave

A partner's ⋯ → Mute (only on this device), or Report or Remove…. The maker of a circle can
remove people and end the circle; everyone can leave. What Partners See → Delete Partner Data
leaves every circle and deletes what you shared.

## Privacy

Circles sync through your own iCloud. Binisoft has no servers and can't read them. What you share
is kept for 12 weeks.
```

README → "What's in 2.0": one line – "Training partners: circles with friends, cheers, challenges
and shared workouts (docs/PARTNERS.md)."

---

## 11. Open question for the owner – where reports go

App Review 1.2 wants a way to report people. `ReportSheet` opens a mail with the circle and the
member's name. The repo has no support address.

- **A:** give a support address; set `PartnerStore.supportAddress` (one line in
  `App/Sources/Services/Partners/PartnerStore.swift`) and the mail goes there.
- **B:** keep it empty: the mail opens without an address and the sheet says to send it to the
  support address on George's App Store page.

---

## 12. Things only a device can check

- Accepting an invite: iPhone/iPad through `GeorgeSceneDelegate` (cold launch and running), Mac
  through `GeorgeMacAppDelegate`. Test: make a circle on one Apple ID, open the link on another.
- `CKShare.oneTimeURL(for:)` (one link per person, iOS/macOS 26) – falls back to the share's URL.
- Notifications arrive after CloudKit's silent push wakes George (best effort, no server).
