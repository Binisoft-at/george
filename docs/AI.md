# George AI – the coach chat

New in George 2.0: talk to George about your training. George AI answers with your own numbers – it
reads them from George while it answers –, builds workouts and programs, reviews a workout when you
finish, writes exercise tutorials and answers in one line during a workout. Anything it wants to add
shows up as a **card** first. Nothing changes in George until you tap the card's button, and one **Undo**
takes it back.

It runs on **Claude**, Anthropic's AI, with your own Anthropic API key: you pay Anthropic directly for
what you use, Binisoft sees nothing and there is no subscription. Everyone who uses George brings their
own key.

Nothing of George AI runs on the Apple Watch.

## Where it is

- **iPhone and iPad:** Today → the ✦ button at the top, or the **Ask George** card. Create (+) →
  **Build with George** opens the workout builder.
- **Mac:** the sidebar → **George AI**. Create → **Build with George** works there too.
- **During a workout:** the ✦ button next to ⋯ (or ⋯ → **Ask George…**) – iPhone, iPad and the Mac's
  workout window.
- **After a workout:** the finish screen's **George's review** card.
- **Exercises:** in a workout, touch and hold the exercise's picture, or open its how-to; in the
  Exercise Library, open the exercise → **Ask George for a Tutorial**.

Settings are in **Settings → George AI** (on the Mac: George → Settings… → George AI).

## Setting it up (once)

About ten minutes, once for all Binisoft apps.

1. Open <https://platform.claude.com/> and sign in, or create an account. The Claude Console is
   separate from a claude.ai chat subscription – a chat plan doesn't pay for the API.
2. Add a little credit at <https://platform.claude.com/spending/billing>. Optional: a monthly limit at
   <https://platform.claude.com/spending/spend-limits>.
3. Open <https://platform.claude.com/keys/api-keys> → **Create Key** → name it "Binisoft apps" →
   **Create** → **Copy**. The Console shows the key only once.
4. In George: **Settings → George AI** → paste the key → **Check and Save**. George checks it with
   Anthropic right away.
5. Turn on **Send data to Anthropic**. A sheet shows exactly what is sent (below) – read it, then
   **Agree**. Without this, nothing is ever sent. Each device asks once.
6. Choose a **Model**. The list comes from Anthropic, newest first; George never picks one by itself.
   You can change it any time in Settings → George AI.

You can also start straight in the chat: it shows the next step (key → consent → model) in place.

The key is stored in your **iCloud Keychain** – never in George's data, backups, exports or the App
Log. If you already set up Nina, the key is there: George finds it by itself (it still asks for its own
**Agree** and model, because it sends different things). George only ever shows its last four characters
(`sk-ant-…xyz4`). **Remove Key** removes it from all Binisoft apps on all your devices.

The **Depth** picker in the same section doesn't change George's answers: George picks how much Claude
thinks for each task by itself (a quick line during a workout, more for building a program).

## What to try

The chat starts with four ideas: "How was my week?", "Build me a 45-minute upper body workout", "Why is
my bench stuck?" and "Explain the Romanian deadlift". More:

- "What should I change in my program to grow my shoulders?"
- "Plan me three full-body workouts for a hotel gym with dumbbells up to 20 kg"
- "How does my training look against my Planbasis?" (with Thalia shared, below)
- "Why did my fitness score drop?"
- In German, if you like – George answers in the language you write in.

The chat's ⋯ menu has **New Chat**, **Build a Workout**, **Review My Week**, **Chats** (your earlier
chats) and **George AI Settings**.

## Cards: nothing changes without you

When George wants to add something, a card appears in the chat:

| Card | Its button | What it does |
|---|---|---|
| A new workout | **Add** | A new template, in the program **George AI** unless George named another |
| A workout for today only | **Start Today** | Plans it for today and starts it |
| A change to one of your templates | **Replace** | Opens the import preview first, so you see every change |
| A program | **Add Program** | Imports its templates, like a CSV import |
| A tutorial | **Save Tutorial** | Keeps it with the exercise (below) |
| Something to remember | **Remember** | Adds it to "What George remembers" |
| Smart Trainer rules | **Add Rules** | Puts them into the Smart Trainer ([SMART_TRAINER.md](SMART_TRAINER.md)) |
| A set change during a workout | **Apply** | Changes the open sets |

**Edit** on a workout or program card opens George's normal import preview: pick the program,
see what is new and what is updated, and import from there. **Discard** leaves it out.

Every Add shows a message with **Undo** – one Undo takes the whole card back. Workouts and programs go
through the same importer as a CSV file, with an automatic backup first. George hears what you did with
the card (added, discarded, undone), so it won't propose the same thing twice.

The rules George works by: it **only proposes** – it never changes or deletes anything by itself; numbers
come from your logged workouts, never guessed; it never celebrates a record George hasn't confirmed; it
never pushes through pain, illness or exhaustion; and it isn't a doctor or a physiotherapist and says so
when a question needs one.

## During a workout: Ask George

Tap ✦ in live mode and pick **Go heavier?**, **Swap this exercise** or **How long should I rest?**, or type
a question. George answers in one line above the coach bar, and says it out loud when the voice coach is
on. If George suggests other weights or reps, a button shows the change – one tap applies it, and it can be
undone. If there is no answer within 12 seconds, nothing shows and the workout goes on as usual; George's
own coach lines stay as they are.

**Automatic cues** (Settings → George AI → **Live coaching**) are all off at first. Turn on the ones you
want: **After an exercise's last set**, **When a set is off the plan**, or **When heart rate recovers
slowly** (needs **Share Apple Health values**). At most 6 per workout.

## After a workout: George's review

The finish screen has **George's review**: what went well, what to watch and what to change next time.
Tap **Ask George for a Review**, or turn on Settings → George AI → **Review each workout** (off at first)
and George writes it by itself when you finish. **Talk About It** opens the review as a chat.

The review card shows once an Anthropic key is saved; without one, the finish screen is as before.

## Tutorials

**Ask George for a Tutorial** writes the setup, the steps, the cues and the common mistakes for an
exercise, with breathing, an easier and a harder version and safety notes where they help. The card also
has **Find a Video** (a YouTube search, as before). **Save Tutorial** keeps it with the exercise: Exercise
Library → the exercise → **Your Tutorial**, and in the workout's how-to. **Ask George for a New Tutorial**
writes it again; **Remove Tutorial** takes it away.

## What George remembers

Tell George something lasting – "my left knee doesn't like deep lunges", "I train at home with a rack and
dumbbells" – and it asks first with a **Remember** card. Settings → George AI → **What George remembers**
lists the notes: swipe one to delete it, or **Add a Note** yourself (up to 200 characters, 40 notes; **Only
for a while** gives a note an end date). The notes sync to your devices through iCloud and go with each
chat.

## What is sent, and what isn't

When you ask something, George sends your question to **Anthropic** so it can answer, together with what
the answer needs. This is the list on the consent sheet:

- your workouts: exercises, sets, weights, reps, times, notes and how hard they felt;
- your programs, templates and Smart Trainer coach rules;
- your energy check-ins, weekly goal and training profile (goal, experience, age);
- George's fitness score from your own records (the shared score: strength and consistency);
- what George remembers – the notes you added;
- what you write or say to George AI, and the exercises it looks up in the library.

Only with their switch on (Settings → George AI → **What George may read**; each switch is for this device
only and off at first):

- **Share Apple Health values**: heart rate, active energy, sleep and recovery from Apple Health, your full
  fitness score and Hera's day scores (they come from Apple Health too). Off: no Apple Health values go to
  George AI.
- **Share Nina data**: your recent calories and protein from Nina, to judge energy and recovery.
- **Share Thalia goals and Planbasis**: your Thalia goals linked to George, and Thalia's Planbasis once
  Thalia shares it ("Thalia doesn't share your Planbasis yet" until then).

**Never sent:** photos, your partners' training, your Apple ID, contacts or location.

When this list changes, George asks for your **Agree** again on each device. Under Anthropic's terms,
what is sent through the API isn't used to train its models (<https://www.anthropic.com/legal/privacy>).
**Send data to Anthropic** off (Settings → George AI) withdraws the consent on this device and nothing is
sent from it.

## Your chats

Chats stay **on this device** – not in iCloud and not in device backups. Settings → George AI → **Chats on
this device** shows how many there are and how much space they take; **Delete All Chats** removes them
(your workouts, templates and what George remembers stay). In the chat, **Chats** lists them – swipe to
delete one. A chat from an earlier George opens read-only ("From an earlier George"); **Continue in a New
Chat** carries on from it.

What you added from a chat stays in George.

## What it costs

Anthropic charges per use, by the amount of text ("tokens"). George shows no prices – they change, and the
Claude Console is always right: <https://platform.claude.com/spending/api-usage> (usage) and
<https://platform.claude.com/spending/cost> (costs). Settings → George AI shows this month's use on this
device; **Show token use** (Settings → George AI → Replies) adds the count under each chat.

A long chat costs more than a short one, because the whole chat is read again with every question. To keep
it low: start a **New Chat** for a new topic, choose a smaller model for everyday questions, and set a
monthly spend limit in the Console if you want a hard stop.

## When something goes wrong

The chat says what happened in plain words, with the one button that helps:

| Message | What to do |
|---|---|
| No API key yet | Settings → George AI → paste the key |
| Choose a model | Settings → George AI → Model |
| The API key isn't valid | Settings → George AI → Remove Key, then paste a new one from the Console |
| No credit left / Monthly limit reached | Add credit or raise the limit in the Console |
| Model not available | Pick another model in Settings → George AI |
| Too many requests / Claude is busy | Wait a moment and tap **Try Again** – your message is kept |
| You're offline / Connection lost / No answer in time | Connect and tap **Try Again** |
| This chat is full | Start a new chat (⋯ → **New Chat**) |
| Cut off | Tap **Continue** |
| "From an earlier George" | **Continue in a New Chat** |

During a workout, an answer that doesn't come within 12 seconds is simply dropped.

## Trying it without a key

The demo shows a made-up chat: a question, George's answer and a workout card waiting for **Add**; the
finish screen's demo shows a review. Nothing is sent or saved there. Screenshots: `-Demo -DemoScreen coach`,
`coach-empty`, `ai-settings`, `live-ask`, `live-ask-sheet`, `finish-review`.
