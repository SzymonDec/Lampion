# Plan: the laptop app in Flutter

For Claude Code: this continues `docs/plan.md`, which says what the current step is.
Work only on that step. **Don't start step 7 before I say so.**

**Already done in version 0.2.0:** most of step 11 (shared rules, checked against Python; the check
for other flags that hang near a PK is missing) and the id of an event from step 12. See `docs/roadmap.md`.

**This starts after JAKUZA.** At JAKUZA I use `Lampion.exe`, which already does more than
the first steps here. Until then all building time goes to the phone.

**First goal, in February 2027 (steps 7 to 9):** a prototype. It shows my map, lets me
move and add flags, and builds courses with their length and time limit.

**Second goal, by 10 May 2027 (steps 10 to 16, and the rehearsal in 19):** an app for planning an event with
several stages, made by several people on their own laptops, without a server.

## Rules for this plan

1. **The browser version, in Python, is the reference and the backup.** Its users open
   it as `Lampion.exe`, in its own window (`tools/build_windows.py` makes the download). `tools/lampion.py`
   says how things must work. Don't change or delete it. If the two disagree,
   stop and ask me which one is right.
2. **I can always go back.** Until step 12 the app uses the same project folder as
   the browser version. From step 12 it has its own event folder, but it can import
   an old project and export any stage as an old project.
3. **One project, one set of rules.** Phone and laptop live in the same Flutter
   project. The rules are written once, in `lib/core`, in plain Dart without
   any screens.
4. **Never lose work.** Save after every change. Write a new file first, then
   swap it with the old one. Keep a copy of the old files once per session.
   Never overwrite a file that another program has changed.
5. **The phone app must keep working** after every step. Build and test both.
6. One step, one branch, one GitHub issue. Read the existing code, show a plan and
   wait for my OK.

Folders:

```
lib/core/     spots, courses, CSV, ids, lengths, map maths. No screens.
lib/phone/    phone screens
lib/laptop/   laptop screens
test/fixtures/  answers made by the Python version
```

Packages I agree to: `proj4dart` (coordinates), `file_picker` (choose files and
folders), `xml` (read .omap), `pdf` (printable pages). Ask before adding others.

## Prototype

What makes it small enough: it opens a project that was **made in the browser
version** and uses the map file for phones, `export/phone-map.json`. So the map
screen from phone step 3 can be used again, without any new map maths. Mapper,
CorelDRAW, phone files and combining all stay in the browser version.

| | |
|---|---|
| **Must work** | Open a project, show the map and flags, move and add flags, save |
| **Should work, may be rough** | Courses: order, length, time limit, PK, PS and PM |
| **Not now** | New projects, exports, combining, undo of more than one step, a nice look |

Until step 19 is done, use it only on a **copy** of a real project.

### 7. Window with the map
Add Windows to the project (`flutter create --platforms=windows .`). Move the map
screen from the phone into a shared place. Choose a project folder and show the
map with zoom and pan, and the flags from `spots.csv`.
**Done when:** the example project looks the same as in the browser version, my
largest real map moves smoothly, and the phone app still works.

### 8. Move and add flags
Drag a flag, add one by clicking, and edit its name, person and note. Save at
once: write a new file, then swap it. Keep unknown columns and hidden ids.
**Done when:** I move three flags and add two, close the app, and the browser
version opens the project and shows exactly the same.

### 9. Courses
Build a course by clicking spots in order. Set PK, PS or PM for each flag on each
course. Show length, number of PK and the suggested time limit.
**Done when:** course TZ in `examples/`, by day, with 40 m of climb, shows 0.93 km,
3 PK and 26 + 7 min, and the browser version opens the changed courses.

## Part A: a safe base

### 10. Decide from the prototype (no code)
Read my notes from JAKUZA. Write `docs/laptop-decisions.md`: what to keep from the
prototype and the browser version, what to change, and the three things that
annoyed me most. Say honestly which prototype code should be written again.
**Done when:** I have agreed to the list. Later steps are adjusted to match it.

### 11. Shared rules, checked
Put every rule in `lib/core` and add what the prototype left out:
- read and write `spots.csv` and `courses.csv`, also from Polish Excel
  (semicolons, decimal commas, BOM), and keep unknown columns
- course length, number of PK, time limit, day and night, climb
- decoys that are too close, and other flags that hang near a PK

Write a small Python script that runs `tools/lampion.py` on made-up data and
saves its answers in `test/fixtures/`. The Dart tests compare with them.
**Done when:** Dart and Python agree on every length to within 0.1 m and on
every time limit exactly. The phone app still
passes its tests.

### 12. Events and stages
One folder for each event. Nothing is shared between events. I can copy people and
map settings from an old event on purpose, but never flags, codes or courses.

- **The event** has a permanent id, a name, flags and people.
- **A stage** has a permanent id, a name such as E1, an owner, its own map and scale,
  a state (Draft, Ready, Printed) and courses.
- **A flag belongs to the event.** It hangs once and has one code. Its home stage is
  the one that added it.
- Any stage can use any flag, with its own roles. Only the home stage moves, renames
  or deletes it. A flag that another stage uses can't be deleted.
- Distances in mm on the map (2 mm for a PS, 5 mm for a PM) use the scale of the stage.

First write the format in `docs/event-format.md` and wait for my OK. Every flag, stage,
course and entry on a course needs a permanent id, because step 15 depends on it.
**Done when:** an old project with `E1-TZ` and `E2-TU` is imported as one event with two
stages, a shared flag exists once, and each stage exported as an old project opens in
the browser version with the same lengths.

## Part B: the map

### 13. Any map, at full size (the test that decides)
Read the map image itself instead of the phone file. Turn positions into places on
the map with the world file and the coordinate system of the stage:

```
2180  +proj=tmerc +lat_0=0 +lon_0=19 +k=0.9993 +x_0=500000 +y_0=-5300000 +ellps=GRS80 +towgs84=0,0,0 +units=m +no_defs
2176  +proj=tmerc +lat_0=0 +lon_0=15 +k=0.999923 +x_0=5500000 +y_0=0 +ellps=GRS80 +towgs84=0,0,0 +units=m +no_defs
```

2177, 2178 and 2179 are like 2176 with lon_0 18, 21, 24 and x_0 6500000,
7500000, 8500000. 32633 and 32634 are UTM zones 33N and 34N.
Check: lat 52.1012, lon 19.6010 is E 541153.34, N 470732.00 in 2180.

**Done when:** every flag is within 0.5 m of its place in the browser version,
also on a rotated map, and my **largest real map** moves smoothly with 150 flags.
**If it isn't smooth,** cut the image into tiles. If that doesn't help within
two sessions, stop. We then keep the browser version and improve that instead.

### 14. Finish flags, courses and stages
Add what the prototype left out: start, finish and bends, codes and status, who hangs
what, delete, undo with Ctrl+Z, the measured place with a button to accept it, the PK a
decoy belongs to, night and climb. Add Draft, Ready, Printed and the "To check" list
across all stages, as described below. Also show:
- a flag that moved in its home stage, in every stage that uses it
- how long a flag must stay up, when several stages use it

A stage is the first part of a course name: `E1-TZ` belongs to stage `E1`. Courses
without a stage belong to one stage with no name. A flag belongs to the whole event,
so any stage may use it.

| State | Meaning |
|---|---|
| Draft | Everything can change. Problems are listed, nothing is blocked |
| Ready | Someone else checks it. Every problem is fixed or accepted |
| Printed | Every flag that is a PK on a course of this stage is locked |

- **Locked flags** can't be moved or deleted. "Move anyway" is possible and is written
  down with the time. PS and PM stay free. New PS and PM can be added.
- **To check** is one list for each stage: PS or PM too close to its PK, decoys without
  a PK, repeated codes, other flags near a PK (also from other stages), missing start
  or finish, a flag hung more than 2 mm on the map from its printed place, and one
  category that visits the same PK in two stages. Each line can be fixed or accepted.

**Done when:** I can rebuild all courses of JAKUZA without the browser version, every
length and time limit matches it, and a PK of a printed stage is locked everywhere.

## Part C: several people

### 15. Sync between laptops
`Lampion.exe` already has this from step 5 of `docs/plan.md`. Use the same files and
rules, so both apps can work on one event. Change them only where step 12 needs it.

People plan their stages at home, and sometimes edit different courses at the base.
Use a folder that Google Drive, a USB stick or anything else keeps the same on every
laptop. The app never talks to Google itself.

- **Each laptop writes only its own file** of changes, `changes/<laptop id>.jsonl`, and
  only adds lines at the end. No two laptops ever write to the same file.
- One line is one change: its number, time, laptop, person, what it changes, the old
  and new value, and the last line it had seen from every other laptop.
- The event is what you get when all changes are played in a fixed order. The same files
  always give the same event on every laptop.
- **A conflict** is when two people changed the same thing without having seen each
  other's change. Never choose silently. Show both under "To check" and let a person
  decide. The order of a course counts as one thing and is never merged.
- Different stages, courses or flags never cause a conflict.
- Work goes on without a connection. Show when each person's last change arrived.
- Ignore a half-written last line until the rest arrives. A newer file format stops
  with a clear message.
- Map images are copied once and never changed. A new map gets a new file name.

Write the rules in `lib/core` with tests before any screen: two laptops, three laptops,
changes arriving in a different order, a week offline, a wrong clock, and a broken line.
**Done when:** all orders of arrival give the same event in the tests, and two real
laptops with a shared Drive folder work through an evening: different stages, the same
course, and one laptop offline, with nothing lost.

### 16. Phones
Make the files for the phones, and combine the lists that come back. When two lists
disagree, show both and let me choose. Refuse lists from another event.
**Done when:** the results equal the Python version for: no conflict, one conflict, new
flags with the same name, the same file twice, another event, and no position.

## Part D: other programs

### 17. Mapper, both ways
Write `flags.omap` with one object per flag, and read a saved map back: moved, new,
copied and missing flags. Copy the behaviour of `to_mapper` and `from_mapper`,
including the stop when flags were imported twice.
**Done when:** files made here open in my Mapper, and a real map changed on my phone or
laptop gives the same result as Python.

### 18. CorelDRAW and printing
Write the `.svg` for Corel: map, start, numbered PK and finish. Never codes, decoys or
notes, also not hidden inside the file. Then a **secret PDF for each category:** the map
with PK, PS and PM, and a table with their codes in order.
**Done when:** the svg opens in CorelDRAW at the right size, a test searches it for
secrets and finds none, and the PDF prints clearly on one A4 page with Polish letters.

### 19. Rehearsal
Plan one practice event with two stages, two people and two laptops, from the map to the
combined phones. Build with `flutter build windows` and test the zipped `Release` folder
on a laptop that has never seen Flutter.
**Done when:** the results match the browser version, and a friend can plan a course
without my help. After this, the browser version is only the backup.

### 20. One-tap sync with phones
Send the list and map to a phone, and bring the list back, over the same Wi-Fi or a
phone's hotspot. Pair with a QR code. Files stay as the backup.
**Done when:** it works without internet, only paired phones can connect, and a broken
connection never leaves half a list.

## When

| When | Steps | What I use at events |
|---|---|---|
| 15-17 Jan | JAKUZA | Browser version |
| 18-31 Jan | Phone repairs | Browser version |
| 1-14 Feb | 7, 8, 9, 10 | Browser version |
| 15 Feb-7 Mar | 11, 12, 13, and a forest test with the phones | Browser version |
| 8-31 Mar | 14. Lampion version 1: the phone app and the browser version | Browser version |
| April | 15 (sync), then 16 | Browser version |
| 1-9 May | 19, without the parts that aren't ready | |
| **10 May** | **Decide** | |
| 27-30 May | Matnia, with paper as the backup | New app for planning, or the browser version |
| June | 17, 18, 20 | |

**On 10 May:** use the new app at Matnia only if steps 11 to 16 passed a rehearsal.
Mapper and CorelDRAW files can still come from the browser version, through the export
from step 12. If sync isn't safe, one person per stage sends their folder, as at JAKUZA.

This assumes about 4 hours of building a week from 18 January, and it is very tight. If
it slips, use `Lampion.exe` at Matnia too. Drop step 20 first, then 18 and 17. Never shorten steps 11, 15 and 19.

## Not in this plan
Drawing maps, suggesting courses or puzzles, checking participants' cards,
the archive, reading .ocd files directly, accounts, a server, and seeing each other's
mouse or typing live.

## Ideas for later
- Climb worked out from terrain data
- Colours for who hangs what, and splitting flags between people
- A view for collecting: which flags are still in the forest
- Mac and Linux
