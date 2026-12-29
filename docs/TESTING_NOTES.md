# Testing notes

While trying a TestFlight build, write down what you notice – a bug, an idea, a note – with a
screenshot, right where it happens. Collect as many as you like, then send them all at once to the
Claude chat that builds George.

## Where it is

- **iPhone and iPad**: the small ladybug button at the edge of the screen. It sits above everything
  (sheets, live mode, the tour) and isn't in its own screenshots.
  - **Tap**: a new note with a screenshot of the screen you're on.
  - **Touch and hold**: New Note · New Note Without Screenshot · All Notes (with the number to send) ·
    Hide for Now (until you come back to George from another app or the Home Screen).
  - **Drag**: it rests on the nearer edge, at the height you leave it.
  - **Took a screenshot with the buttons?** An "Add to Testing Note" button appears next to the ladybug
    for a few seconds; tap it for a note with that screen.
  - The number on the button is how many notes are still to send.
- **Mac**: Help → New Testing Note… (⌃⌘T) takes a picture of George's window and opens the Testing
  Notes window with the new note (if a note is open there already, the new one follows when you close
  it). Help → Testing Notes opens the list.
- **Everywhere**: Settings → Testing Notes – the list, and on iPhone and iPad the Testing Button switch.
- The button is on in TestFlight builds – friends in the external TestFlight group see it too and can
  switch it off – and not in the App Store build, where Settings → Testing Notes isn't there either.
  StoreKit can't tell App Review from TestFlight, so a build for App Review is made with the button off
  (`TestingNotesStore.onInTestBuilds`, docs/PUBLISHING.md §4): on iPhone and iPad Settings → Testing
  Notes stays, to switch it on; the Help menu (Mac, iPad with a keyboard) has no testing items there. The switch is kept per kind of
  build, so a TestFlight choice never reaches the App Store build. After Hide for Now, Settings → Testing
  Notes shows "Hidden for now" with Show Again. Nothing on the Apple Watch.

## A note

Bug, Idea or Note; your words (dictation works); where in the app – filled in for you ("Live workout ·
Bench Press", "Today › Workout"), change it if it's wrong; the screenshots – tap one to see it big, ✕ to
remove it, Add from Photos for more (Mac: also Add Picture Files…). Each note also keeps the version,
the device, iOS/macOS, light or dark and the text size, so a screenshot can be matched to the build.
Save keeps it (it waits while photos are still being added); Cancel throws a new note away with its
screenshot. A sent note that you change is to send again.

## Sending them

Settings → Testing Notes (or the button's All Notes):

- **Send to Claude** (once connected, below) sends the notes and screenshots straight into the chat that
  builds George – one tap. They count as sent once GitHub has them (a note edited while it was on its
  way stays to send); a failure says why (token, access, a public repository, GitHub's rate limit, offline …)
  and the notes stay to send. iPhone/iPad: a send keeps going for a little while when George is left;
  when that time runs out it stops, and nothing is marked as sent.
- **Send as File** makes one zip, `George-Testing-<date>-<time>.zip`, with `NOTES.md` and an
  `images/` folder. iPhone/iPad: the share sheet – Save to Files, then attach the zip in the Claude chat
  (the paper clip), or send it by Mail or Messages. Mac: save it, then drag it into the chat. When the
  share sheet or the save finished, the notes count as sent; the zip's copy in George's temporary
  folder is deleted when the share sheet closes.
- **Copy as Text** copies the same notes as text – paste it into the chat field, as if you had typed
  it. Screenshots only travel in the zip. George can't see whether you pasted it, so the notes stay
  to send until you tap **Pasted? Mark the … Copied as Sent** (only the copied ones).
- **Mark All as Sent**, and under Sent **Delete Sent Notes…**. Swipe a note to delete it (with Undo).
- Without notes to send, the buttons send all notes again.

`NOTES.md` reads like a message: a header with the version and device, then one section per note,
oldest first:

```
# George testing notes

2.0.0 (120) · iPhone · iPhone17,1 · iOS 26.2 · exported 29 Dec 2026, 14:32
2 notes · 2 screenshots in the images folder

## 1 · Bug · Live workout · Deadlift
29 Dec, 14:02 · 2.0.0 (119) · Dark · Text size Accessibility XL

The rest timer jumps when I tick the last set.

Screenshots: images/01-1.jpg, images/01-2.jpg
```

The time line says how the app looked (light or dark, a text size other than the default) and what
differs from now (another build, device, system version or language).

## Privacy

Notes and screenshots stay on this device: `Application Support/TestingNotes` (`notes.json`,
`images/`), left out of the device backup, never in iCloud, the exchange with Nina, Hera and Thalia,
partners or George AI. They leave only when you send them yourself – Send to Claude puts them (and
George's log) into the owner's private test-notes repository on GitHub, nowhere else. Screenshots show what was on
screen – Apple Health values too if they were there – so look at them before you send (the list's
footer says so too). Photos added from the library are drawn again, so their location and camera
data stay behind. Pictures no note keeps are deleted – at the latest at a later launch, once they are
an hour old, notes.json was read cleanly and no damaged file is kept aside (never before the first unlock after a restart, when the
file can't be read; a damaged notes.json is kept aside as `notes-unreadable-….json`, never overwritten).

## Send to Claude

An app can't post into a Claude chat directly. The chat can watch a pull request on GitHub, though:
every comment there reaches it as a message. So Send to Claude uses the test-notes protocol all
Binisoft apps share (version 1, `README.md` of the owner's **private** repository
`Binisoft-at/test-notes`):

1. GitHub is asked whether the repository is private – before every send. If it isn't, nothing is
   sent.
2. One commit on the branch `inbox-george` (made from the default branch when it isn't there yet):
   `george/<yyyy-MM-dd-HHmmss>/` with `notes.md` (the same text as the zip's), the screenshots in
   `images/` and `log.txt` (George's log, as Settings → About & Diagnostics → App Log copies it). Made
   with GitHub's Git Data API – a blob per screenshot, a tree (the two texts in it as they are), a
   commit, the branch moved, never forced; when another device sent in between, it is built again on
   top, once.
3. A comment on the open draft pull request from `inbox-george` ("George: Testnotizen", the George
   chat watches it; found by `GET /pulls?state=open&head=<owner>:inbox-george`): the first line
   `<!-- binisoft-test-notes v1 app=george -->`, then the notes' text with each screenshot linked to its
   file in the commit (every `@` followed by a zero-width space, so nobody is mentioned; 60,000
   characters at most, then cut with a pointer to `notes.md`), then the folder.

The chat reads the comment as a message and opens the screenshots from the repository. While no inbox
pull request is open, the commit is all: George says the notes are saved there but the chat doesn't
see them yet, links the folder, and keeps them to send – a later send reaches the chat.

**Connecting** (Testing Notes → Send to Claude, once for all Binisoft apps and – through iCloud
Keychain – all devices): a fine-grained token on github.com (Settings → Developer settings → Personal
access tokens → Fine-grained tokens → Generate new token: resource owner Binisoft-at, an expiry date,
only the test-notes repository, **Contents** and **Pull requests** Read and write; the organization may
have to approve it), pasted into George. Only fine-grained tokens (`github_pat_…`) are taken – a
classic token reaches all of the owner's repositories. George checks it with GitHub first (the
repository readable and private). Change Token… puts in a new one.

**The token** is kept only in the Keychain item the Binisoft apps share: service
`at.binisoft.test-notes`, account `github`, the shared keychain group (George's own group in unsigned
builds), synchronizable, readable after the first unlock, value
`{"repository":"Binisoft-at/test-notes","token":"…"}`; George's own group is read only where the shared
group can't be used. Never in UserDefaults, a file, a log or on screen,
and sent only to `api.github.com`. **Disconnect All Apps…** takes it out for every Binisoft app on every
device (the app says so); deleting the token on github.com ends it for good. George's log only gets
counts and status codes from this – and since `log.txt` is George's whole log, the lines that went
along with it (testing-notes errors, a few workout lines) now hold no texts or values either. Other
TestFlight testers can't send: they have no token.

Not offered in a build for App Review (`onInTestBuilds` false) unless it is connected.

## Code

- GeorgeCore: `TestingNote` (+`Kind`, `Context`), `TestingNotesFile` (the notes file, a broken note is
  skipped), `TestingButtonRule` (on in TestFlight/Xcode builds unless switched off), `TestingButtonSpot`
  (where the button rests), `TestingNotesExport` (NOTES.md, the text to paste, the zip's picture names
  and file name), `ZipWriter` and `CRC32` (copied unchanged from Nina), `TestingInbox` (Send to Claude by
  the test-notes protocol v1: the folder, the comment, the GitHub calls through BinisoftKit's `AITransport`). Tests:
  `TestingNotesTests`, `TestingInboxTests` (a fake GitHub).
- App: `Services/TestingNotes/TestingNotesStore.swift` (the device-only store, pictures as JPEG at most
  2,000 px, the build kind from StoreKit's `AppTransaction`, demo notes), `TestingOverlay.swift` (iPhone
  and iPad: the button's window, one per window scene from `GeorgeSceneDelegate`; it takes only the
  touches on the button and hands the status bar, home indicator and rotation back to the app's window),
  `TestingNotesApp.swift` (`TestingPlace`, the Help menu items, the Mac window capture),
  `TestingInboxSender.swift` (Send to Claude: `TestNotesKeychain`, the shared item; one send at a time, a little background
  time on iPhone/iPad), `Views/Settings/TestingNotesViews.swift` (the list, the editor, the share sheet,
  the Mac file export, the Send to Claude setup).
- Screens: `-Demo -DemoScreen testing-button | testing-notes | testing-note` (made-up notes, nothing
  read or written).
