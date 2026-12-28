# Plan

For Claude Code: read this file, then `CLAUDE.md`. Work only on the current step.

**The prototype is closed** (28 December, `v0.1.0`). Version 0.2.0 has the strong core: see
`docs/roadmap.md`.

**Current step: checking version 0.2.0** on my real phone and laptops, before JAKUZA. Everything is
built. Don't start step 7 before I say so.

| Step | What | Where | Status |
|---|---|---|---|
| 1 | Load the list | Phone | Built. Check it again, see below |
| 2 | Hang a flag | Phone | Built, new rules added 24 Dec. Check it on my phone |
| 3 | The map, with my flags on it | Phone | Built 24 Dec. Check it on my phone |
| 4 | Move a flag, add a new one on the map | Phone | Built 24 Dec. Check it on my phone |
| 5 | Sync between laptops | Laptop, `Lampion.exe` | Built 24 Dec, tested with two windows on one computer. Check it with a friend and a real Google Drive |
| 6 | Send the list back, keep events apart | Phone | Built 24 Dec, tested on the emulator. Check Quick Share on my phone |
| 6b | Easier files: one file, events and loading on one screen, a tap in WhatsApp | Phone and laptop | Built 25 Dec, tested on the emulator. Check WhatsApp and Messenger on my phone |
| 6c | The core: one way to put lists together, our own signature, a second copy of every list | Phone and laptop | Built 28 Dec (0.2.0), tested on the emulator. Check it on my phone, see below |
| 6d | The laptop screen: controls as in Mapper, a card with the changes of an import, suggested PS and PM | Laptop, `Lampion.exe` | Built 28 Dec. Try it before the sync test on 4 January |
| | **JAKUZA, 15-17 January 2027** | | |
| 7-20 | The new laptop app | Laptop, Flutter | `docs/plan-laptop.md` |

When a step is done, change its status here and set the next current step.

## Goal

A semi-working phone app that my team tries at JAKUZA on 15-17 January 2027, together
with the laptop app `Lampion.exe` (Python: planning works, sync comes in step 5). It is a
test in real conditions, not a launch. Everything may be ugly, but **no entry may ever be
lost**. Paper stays the official record.

**Laptops must sync.** Several people design the courses of one event at home, each on
their own laptop, and see each other's work.

**The three things the phone must do:**

1. Show my orienteering map as the base of everything.
2. Show the planned flags on it, and let me fix the place of a flag easily.
3. Record flags I hang, planned or new.

- **The laptop** is for the plan: flags, courses, roles (PK, PS, PM), printing.
- **The phone** is for the forest: the map, moving flags, hanging flags. It never edits
  courses or roles.

## How we work

1. One step, one GitHub issue, one short branch from `master`. The branch `proof-of-concept` is closed.
2. Before coding: read the existing code, say what already fits and what doesn't,
   show a short plan, and **wait for my OK**.
3. Build only this step. Write other ideas at the end of your message.
4. Never delete the phone's database to make a change work. Add a migration.
5. A step is done when every "Done when" line is true **on my real phone or
   laptops**. Tell me exactly what to tap to check it.

## Phone steps

### 1. Load the list (built, check again)
Open `spots.csv` and show the flags with name, note, person and whether they are
hung. "Still to hang" comes first, then "Hung".
**Done when:**
- `examples/spots.csv` is still there after I restart the phone
- unknown columns are kept
- start and finish are shown on the map and in the list, but can't be hung and are not counted
- bends are not shown

### 2. Hang a flag (built, check on my phone)
Open a flag, type its code, tap "Hung". GPS is measured from the moment I open the flag.
If it is worse than 15 m, save anyway and offer "Stand still for a better position" for up
to 15 seconds. Stop when I tap anything, so the position doesn't follow me.
**Done when:**
- ten flags are hung in flight mode and nothing is lost if the app is closed halfway
- the planned place (`lat`, `lon`) hasn't changed
- a flag without GPS can be hung too
- a wrong tap can be undone

### 3. The map (built, check on my phone)
See `docs/step-3-map.md`.

### 4. Move a flag, add a new one (built, check on my phone)
See `docs/step-4-move-and-new.md`.

## Laptop, in Lampion.exe

### 5. Sync between laptops (built, check with a friend)
This is Python and HTML (`tools/`), not Flutter. Keep all existing files readable.

**What I want:** I share an event, my friends join it on their laptops, and we plan the
courses at the same time from home. No server and no cost.

**How:** a shared folder, such as one in Google Drive, that every laptop has.
- **Each laptop writes only its own file** of changes and only adds to it. Two laptops
  never write to the same file.
- Every laptop puts all changes together, and the same files always give the same event.
- **Work goes on without a connection.** Changes are sent when the folder is back.
- **Different flags and different courses** merge by themselves.
- **The same flag or the same course,** changed by two people who hadn't seen each other's
  change: never choose silently. Show both and let a person decide.
- Undo takes back only my own change, never someone else's.
- The map image is shared too, also when it is replaced by a corrected one.
- Events never mix. A person joins one event and gets only that one.

Changes arrive after some seconds or minutes, as fast as Google Drive is. Seeing each
other's mouse live is not part of this.

My name is asked once, so everyone sees who changed what. Dividing the flags between
people is **not** in this step.

**Done when:**
- two laptops start with the same event, change different things, and both see everything
- one laptop works offline for an hour, and nothing is lost when it comes back
- two people move the same flag offline, and both see the question and then the same answer
- two people add a flag with the same name, and both flags are still there
- a friend at home joins with their own Google account, without my help
- "Combine phones" on one laptop shows up on the others

## Phone, after the sync

### 6. Send the list back, keep events apart (built, check on my phone)
**Send:** share the open event as one CSV file with the phone's share menu, or save it for
a USB cable. Include `moved_lat` and `moved_lon`. The app suggests a file name, such as
`jakuza-kuba.csv`, and I can change it. It remembers the last part, because every phone
needs a different name.
**Events:** a list with no `id` in common with the open event becomes a new event. Flags,
codes and maps never move between events. Loading a newer list of the same event updates
the plan and keeps everything I hung. If the new plan already has a flag where I moved it,
empty `moved_lat` and `moved_lon`.
**Done when:**
- "Combine phones" in `Lampion.exe` reads the file: hung flags, new flags and moved flags
- sending works with mobile data turned off
- two events are on the phone and nothing is mixed
- deleting an event that hasn't been sent back needs a clear second confirmation

### 6c. The core (built, check on my phone)
Every phone writes down its own changes, as the laptops do, and sends them with its list. The
laptop puts all of them together. See `docs/event-format.md`.
**Before the first install:** send the list from the old app and remove the old app. It has the
old test signature, so the new one can't update it. This is needed only once.
**Done when:**
- the new app is on my phone, and the next version installs over it without losing a flag
- after I hang a flag, there is a file in Documents/Lampion on the phone
- "Combine phones" reads the lists of two phones, and asks when both hung the same flag
- the same list read twice changes nothing
- an older plan loaded by mistake is refused

## Dates

| When | Build | Also due |
|---|---|---|
| 24-28 Dec | 1-6c, all built | 26 Dec: online map update |
| 29 Dec-1 Jan | Install 0.2.0 on my phone, repairs | |
| 31 Dec-3 Jan | Repairs | 2 Jan: field map update |
| 2 Jan | **Forest test:** ten planned flags, move three, add five new ones, in flight mode | |
| 4 Jan | **Sync test** with a friend at home, on an invented event | |
| 5 Jan | No building | Courses designed together, in `Lampion.exe` |
| 6-7 Jan | Repairs. Install 0.2.0 or newer on every phone of the team | |
| 8 Jan | Repairs | |
| 9 Jan | **Team rehearsal:** two or three phones and two laptops, combine the lists | |
| 10 Jan | **Freeze:** only repairs from now on | |
| 11-13 Jan | Repairs from the rehearsal | 11 Jan: maps printed |
| 14 Jan | No building. Real list and map on every phone | Base ready |
| 15-17 Jan | **JAKUZA** | |

**If time runs out,** drop "New flag" without GPS, then the questions after Save. Never
drop the map, moving flags, sync between laptops, sending the list back, or testing.
**If the sync test fails on 4 January,** one person at a time edits the event and sends the
project folder on, until it is repaired.
**If 0.2.0 fails the forest test,** we use `v0.1.0` at JAKUZA. Decide this by 4 January.
**If the app has lost an entry by 10 January,** only I try it at JAKUZA.

## JAKUZA

Stages that share flags go into **one project**, with courses named `E1-TZ`, `E2-TU`.
Never copy a shared flag into a second project. Everyone who plans has joined the same
shared event (step 5).

1. **Before each stage:** send the one file from "File for phones" to every phone. People
   with an iPhone pair up with someone on Android.
2. **While hanging:** record each flag in the app and on paper. If the app gets in the
   way, use only paper.
3. **At base:** combine the phones and compare with the paper. Check moved flags on the
   printed map.
4. **Collecting:** leave a flag up if a later stage still uses it.

**Write down after each stage:** flags missing or wrong in the app, minutes until one
finished list, where people got stuck, battery used, how often two people needed to
edit the plan at once, and one thing to fix first.

**The trial worked if** no entry was lost, the list matched the paper, and the team
would use it again.

## Later, not before JAKUZA
In no fixed order. We choose after the trial.
- **Names and dividing the work:** who hangs what, chosen on the laptop. Useful for a
  bigger team.
- **Stages with the states Draft, Ready and Printed,** where the PK of a printed stage are
  locked. Described in step 14 of `docs/plan-laptop.md`.
- **A course on the phone's map:** order and lines, view only.
- **Map notes:** mark a place where the map is wrong, with a short text.
- **A photo of the flag,** later reading the code from it.
- iPhone, and a Polish version. Keep all texts in one file, so it can be translated.
- Live updates in the forest, QR codes, checking participants' cards, the map generator
  and the archive.
