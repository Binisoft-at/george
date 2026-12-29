# Testing notes

While trying a TestFlight build, write down what you notice – a bug, an idea, a note – with a
screenshot, right where it happens. Collect as many as you like, then send them all at once to the
Claude chat that builds George.

## Where it is

- **iPhone and iPad**: the small ladybug button at the edge of the screen. It sits above everything
  (sheets, live mode, the tour) and isn't in its own screenshots.
  - **Tap**: a new note with a screenshot of the screen you're on.
  - **Touch and hold**: New Note · New Note Without Screenshot · All Notes (with the number to send) ·
    Hide for Now (until George opens again).
  - **Drag**: it rests on the nearer edge, at the height you leave it.
  - **Took a screenshot with the buttons?** An "Add to Testing Note" button appears next to the ladybug
    for a few seconds; tap it for a note with that screen.
  - The number on the button is how many notes are still to send.
- **Mac**: Help → New Testing Note… (⌃⌘T) takes a picture of George's window and opens the Testing
  Notes window. Help → Testing Notes opens the list.
- **Everywhere**: Settings → Testing Notes – the list, and on iPhone and iPad the Testing Button switch.
- The button is on in TestFlight builds and off in the App Store build (switch it on in Settings →
  Testing Notes if you ever need it there). Nothing on the Apple Watch.

## A note

Bug, Idea or Note; your words (dictation works); where in the app – filled in for you ("Live workout ·
Bench Press", "Today › Workout"), change it if it's wrong; the screenshots – tap one to see it big, ✕ to
remove it, Add from Photos for more (Mac: also Add Picture Files…). Each note also keeps the version,
the device, iOS/macOS, light or dark and the text size, so a screenshot can be matched to the build.
Save keeps it; Cancel throws a new note away with its screenshot.

## Sending them

Settings → Testing Notes (or the button's All Notes):

- **Send as File** makes one zip, `George-Testing-<date>-<time>.zip`, with `NOTES.md` and an
  `images/` folder. iPhone/iPad: the share sheet – Save to Files, then attach the zip in the Claude chat
  (the paper clip). Mac: save it, then drag it into the chat. When the share sheet or the save finished,
  the notes count as sent.
- **Copy as Text** copies the same notes as text – paste it into the chat field, as if you had typed
  it. Screenshots only travel in the zip.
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

Screenshots: images/01-1.jpg, images/01-2.png
```

The time line names only what differs from now (another build, device or language) and what changes
how screens look (dark mode, a text size other than the default).

## Privacy

Notes and screenshots stay on this device: `Application Support/TestingNotes` (`notes.json`,
`images/`), left out of the device backup, never in iCloud, the exchange with Nina, Hera and Thalia,
partners or George AI. They leave only when you send them yourself. Screenshots show what was on
screen – Apple Health values too if they were there – so look at them before you send.

## Automatic delivery – not built

An app can't post into a Claude chat. The one route that would work: George posts the notes as
comments on a pull request in a **private** GitHub repository that the chat watches. It needs a
private repository and an access token from the owner, entered in George. Not built until the owner
says so (owner question).

## Code

- GeorgeCore: `TestingNote` (+`Kind`, `Context`), `TestingNotesFile` (the notes file, a broken note is
  skipped), `TestingButtonRule` (on in TestFlight/Xcode builds unless switched off), `TestingButtonSpot`
  (where the button rests), `TestingNotesExport` (NOTES.md, the text to paste, the zip's picture names
  and file name), `ZipWriter` and `CRC32` (copied unchanged from Nina). Tests: `TestingNotesTests`.
- App: `Services/TestingNotes/TestingNotesStore.swift` (the device-only store, pictures as JPEG at most
  2,000 px, the build kind from StoreKit's `AppTransaction`, demo notes), `TestingOverlay.swift` (iPhone
  and iPad: the button's window, one per window scene from `GeorgeSceneDelegate`; it takes only the
  touches on the button and hands the status bar, home indicator and rotation back to the app's window),
  `TestingNotesApp.swift` (`TestingPlace`, the Help menu items, the Mac window capture),
  `Views/Settings/TestingNotesViews.swift` (the list, the editor, the share sheet, the Mac file export).
- Screens: `-Demo -DemoScreen testing-button | testing-notes | testing-note` (made-up notes, nothing
  read or written).
