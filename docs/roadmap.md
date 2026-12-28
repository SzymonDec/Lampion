# Roadmap: from prototype to a strong core

Agreed on 28 December 2026. `docs/plan.md` says what the current step is.

**Where we are:** most of the roots and the trunk were built on 28 December, earlier than
planned, and are in version 0.2.0. "Done" below means built and tested on the computer. The real
phone, Google Drive and the forest still have to confirm it.

Think of a tree:

- **Roots:** nothing is ever lost.
- **Trunk:** one set of rules and one file format, used by the phone and the laptop.
- **Branches:** the features people see. Each one needs a healthy trunk.

## The order

| Stage | When | What | Ends when |
|---|---|---|---|
| 0. Close the prototype | 28-30 Dec | Merge, back up, check on real phones | The list below is ticked |
| 1. Roots | 30 Dec-9 Jan | Small repairs that protect entries | The team rehearsal on 9 January loses nothing |
| JAKUZA | 15-17 Jan | Only repairs from 10 January | My notes are written down |
| 2. Trunk | 18 Jan-end of February | Shared rules, one format, one way to merge | The trunk test below passes |
| 3. Branches | From March | One feature at a time | |

**The trunk was meant to wait until after JAKUZA,** because it moves much of the code around.
We built it now. So the tests on 2, 4 and 9 January matter more, and `v0.1.0` is there to go
back to. What is left of the trunk (C2, C3, D4, D5) waits until after JAKUZA.

**What this changes in the old plan:** step 11 (shared rules) and the format from step 12 come
before steps 7-9 (the laptop prototype). So the laptop prototype moves from February to March.
In return it isn't built on rules that we would change right after. The decision about Matnia
on 10 May gets tighter: `Lampion.exe` is the likely tool there, and that is fine.

## Stage 0: close the prototype

- [x] Merge `easier-files` into `proof-of-concept`, and that into `master`. This also brings my
      old README back on `master`.
- [x] Mark that commit as `v0.1.0`, so we can always go back to it.
- [x] Put `tools/`, `docs/` and `CLAUDE.md` on GitHub, in the same public repository (D1).
- [ ] Go through steps 1-6b on my real phone, including a file from WhatsApp and Messenger.
- [x] Stop using `proof-of-concept`. From now on: one short branch for each step.

The prototype was meant to answer one question: can we plan on a laptop and hang with a phone,
without the internet? In tests on the computer the answer is yes. The real phone still has to
confirm it.

## Weak points and what to do

Size: S is one small change, M is a few, L is a step of its own.

### A. Entries on the phone are safe

| | Weak point | Improvement | Size | Stage |
|---|---|---|---|---|
| A1 | The app is signed with the test key of my computer. An app built with another key can't update it. People would have to uninstall first, and that deletes their flags. | Our own key, kept outside git and in two places. **Before** the team installs the app. | S | **Done** |
| A2 | Every build is called 0.1.0+1 and the app never shows it. Nobody can say which version is on which phone. | Raise the number with every build and show it on the Events screen. | S | **Done** |
| A3 | Until I send the list, the phone has the only copy. Android's own backup is turned off. | After each change, also write the list to a file in the phone's Documents folder. It stays there if the app is removed or doesn't open. It doesn't help if the phone is lost, so we still send after each stage. | M | **Done** |
| A4 | If the saved list can't be read, the screen shows a text and no button. One bad row hides every flag. | Show all rows that can be read, say how many can't, and offer "Send what is saved". | M | **Done** |
| A5 | Small traps from the review: the code field of a planned flag accepts commas and spaces, a corrected code is lost when I go back, "photo NOT saved" can show for a saved photo, a quick double tap in the list does things twice, and an error on the Events screen isn't shown. | Repair each one, with a test. | S each | **Done** |
| A6 | The phone keeps the history of every flag, but nobody can see it. | A page "What happened to this flag", with "Bring back". | M | 3 |

### B. One set of rules and formats (the trunk itself)

| | Weak point | Improvement | Size | Stage |
|---|---|---|---|---|
| B1 | The rules are written twice, in Dart and in Python. No test compares them, so they can slowly drift apart. | Python writes its answers for made-up examples to `test/fixtures/`. The Dart tests must give the same answers. This is step 11. | L | **Done** |
| B2 | Course length, time limit and number of PK have no tests, not even in Python, and Python is our reference. | Write those tests first, with a few courses that I have worked out by hand. | M | **Done** |
| B3 | There are three different ways to put lists together: loading a newer list on the phone, "Combine phones", and sync between laptops. Special columns such as `taken_back` are patches between them. | One way for all: every device writes down its **changes**, as the laptops already do. The event is all the changes played in order. Decide this on paper first. | L | **Done** |
| B4 | An event has no id. The phone guesses from the ids of the flags, and for a map from its position. | A permanent id and a name for the event, in every file. Old files still work, with today's guess. | M | **Done** |
| B5 | A list has no format number. One unknown `kind` or `status` makes the phone refuse the whole list, so any new feature breaks older phones. | Keep rows with an unknown kind or status, leave them out of the count, and say so. | M | **Done** |
| B6 | A stage exists only as the start of a course name, such as `E1-TZ`. | A real stage with its own id, map and scale. This is step 12. | L | 3 |

### C. The code of the phone app

| | Weak point | Improvement | Size | Stage |
|---|---|---|---|---|
| C1 | All 23 files are in one folder, with rules and screens side by side. | `lib/core` (plain Dart, no screens) and `lib/phone`. A test fails if `core` uses a screen. | S | **Done** |
| C2 | `map_screen.dart` has 921 lines. It draws the map, but it also opens files, decides which event they belong to, sends and undoes. | Move opening files to `core`: it gets a file and says what should happen. The screen only asks and shows. | M | 2 |
| C3 | `spot_store.dart` looks up "the open event" again in almost every action. If another event is opened halfway, a map could be saved to the wrong one. I haven't seen it happen. | Every action is told which event it is for. | M | 2 |
| C4 | About a dozen error texts about lists are in `spots_csv.dart`, not in `texts.dart`. They would stay English in a Polish app. | Move them. | S | **Done** |
| C5 | The map is one picture of at most 4000 pixels, so a large map gets blurry. | First measure with my largest real map. Cut it into tiles only if we need to. | L | 3 |

### D. The laptop app and working together

| | Weak point | Improvement | Size | Stage |
|---|---|---|---|---|
| D1 | **The biggest risk today.** `tools/`, `docs/` and `CLAUDE.md` are only on this computer. `sync.py` has never been in git. The older copies are in `build/`, which `flutter clean` deletes. | They are now in the public repository, next to the phone app. The signing key stays in `private/`. | S | **Done** |
| D2 | Sync was tested only on one computer, never with Google Drive or a friend. | The sync test on 4 January, on an invented event. If it fails, one person edits at a time. | S | 1 |
| D3 | Only the log of changes is forced onto the disk. If the power goes, `spots.csv` or `courses.csv` could end up empty. | Do the same for all files of a project. | S | **Done** |
| D4 | "Combine phones" is one very long function that mixes rules and questions. | Repairs only. Write it properly once, in Dart, together with B3. | | 2 |
| D5 | The checks of the laptop screen are loose scripts in `build/work/`. | Keep the useful ones as real tests in `tools/`. | M | 2 |

### E. Checking and releasing

| | Weak point | Improvement | Size | Stage |
|---|---|---|---|---|
| E1 | Most of it was checked only on the emulator: no real GPS under trees, no cold hands, no real WhatsApp. | The forest test on 2 January: ten planned flags, move three, add five, in flight mode. | S | 1 |
| E2 | Errors are written nowhere, so after JAKUZA nobody could say what went wrong. | Keep the last 200 errors on the phone, with a button to send them. Without places, codes or names. | M | 1, if there is time |
| E3 | The checks run only when someone remembers them. | GitHub runs format, analyze and test for every pull request. | S | **Done** |
| E4 | There is no written way to release a version. | A page of ten lines: raise the number, run the checks, build, install over the old version, look that the flags are still there. | S | **Done** |

## Stage 1, in order

Built, except 7.

One branch each. If time runs out, drop from the bottom.

1. A1 and A2: our own key and a version number. *Everyone who has the app now must send their
   list and uninstall once. After that never again.*
2. A5: the small traps
3. A4: a way out when the list can't be read
4. A3: the extra copy in Documents
5. D3: laptop files forced onto the disk
6. E4: how to release
7. E2: errors that can be sent

**2 January** is the forest test, **4 January** the sync test, **9 January** the rehearsal.
What they find comes before anything in this list. **From 10 January only repairs.**

## Stage 2, in order

Built: 2, 3, 4, and E3 from 6. Left: 1, 5 and D5.

1. **Read my JAKUZA notes** (step 10). Change this list if the forest taught us something else.
2. B2, then B1: tests for the rules in Python, then the same rules in `lib/core`
3. C1, C4: move the files. Nothing changes for the user.
4. B3, B4, B5: write `docs/event-format.md` first. **No code before I agree to it,**
   because every later feature depends on it.
5. C3, C2: the database and the map screen use the new core
6. E3, D5: the checks run by themselves

**The trunk test.** It is strong enough when all of this is true:
- Dart and Python give the same lengths (to 0.1 m) and exactly the same time limits
- the same changes in any order always give the same event, with two and three devices
- a phone with a database from version 0.1.0 is updated and keeps everything
- a list with an unknown column, kind or status loses nothing
- `lib/core` runs in tests without a phone or a screen
- a new column can be added by changing one file in `lib/core`

## Stage 3: branches

Each needs some part of the trunk. We choose the order after JAKUZA; this is my suggestion.

| | Branch | For | Needs |
|---|---|---|---|
| 1 | Laptop prototype in Flutter: map, flags, courses (steps 7-9) | Laptop | B1, C1 |
| 2 | Collecting flags, and which are still in the forest | Phone | B3 |
| 3 | Polish version | Both | C4 |
| 4 | Stages with Draft, Ready and Printed (steps 12 and 14) | Laptop | B4, B6 |
| 5 | Who hangs what | Both | B3 |
| 6 | Full-size maps (step 13) | Both | C5 |
| 7 | Sync, phones and Mapper in the new laptop app (steps 15-18) | Laptop | B3 |
| 8 | A course on the phone's map, view only | Phone | B4 |
| 9 | Photos sent with the list, map notes | Phone | B3, B5 |
| 10 | iPhone | Phone | A Mac to build on |

## Rules for growing

1. A new rule or column goes into `lib/core`, with a test, before any screen uses it.
2. A file from an older version must always open. Keep one example of each version in the tests.
3. One branch at a time. Repairs in the trunk come before new branches.
4. If a branch needs a special case in the trunk, stop and look at the format again.

## What only I can decide

- ~~A private repository for the laptop app and the plans (D1)?~~ No, all of it is public.
- The app id is `io.github.SzymonDec.lampion`, with capital letters. It works, but it can only be
  changed before the team installs the app. Suggestion: keep it.
- ~~Does the trunk come before the laptop prototype?~~ Yes.
