# Lampion

Lampion helps people who organise Polish tourist orienteering events (InO).
Courses are planned on a laptop. Flags are hung with an Android phone, offline,
a few hours before the start. Both use the same list.

**Start here:** `docs/plan.md` says what the current step is. Work only on that step.
Some steps have their own page in `docs/`. From step 7 the details are in
`docs/plan-laptop.md`. The weak points and what comes later are in `docs/roadmap.md`.

- **Laptop:** the heart of planning and editing. People open it as
  `Lampion.exe` (built by `tools/build_windows.py`). Today it is the browser version in
  Python: `tools/lampion.py` holds the rules and file formats, `tools/desktop.py` and
  `desktop.html` show them. Change those only when the current step says so.
- **Phone (Flutter):** a light, fast tool for the forest. My orienteering map is the first
  screen and the base of everything. On it I see the flags, fix their places, hang them
  and add new ones. The phone never edits courses or roles.

**Folders:** `lib/core` has the rules in plain Dart, without screens or packages. `lib/phone`
has the screens, the database and GPS. `tools/` is the laptop app. A rule that both use is in
both: change both, then run `python tools/make_fixtures.py`, so the tests compare them.

`docs/how-it-works.md` has the drawings. Update it when a decision changes.

## Who you are working with

I know basic programming, but not Flutter or Dart. I want to learn.
- Show a short plan and wait for my OK before you write code.
- Make one small change at a time and explain it simply.
- After each step, tell me how to check it on my phone.
- Do only the step we agreed on. Suggest extra ideas, don't build them.

## Rules that must not be broken

1. **Never lose an entry.** Save every change on the phone at once. It must
   survive closing the app, a restart and flight mode.
2. **Nothing needs the internet.** No server and no accounts of our own. Sync between
   laptops uses a shared folder, and work goes on when it isn't there.
3. **Never commit real event data.** Real lists, maps and photos belong in
   `private/`, which git ignores. Tests use made-up places only. This repository is public, with
   the plans and the laptop app. The signing key is in `private/signing/`: never commit,
   print or send it.
4. **Ask for little in the forest.** Large buttons, few taps, usable in the
   cold and the dark.
5. **Never suggest map puzzles or changes to a map.** The map maker does that.
6. **Never mix events.** Flags, codes and names of people belong to one event. Two lists
   with no `id` in common are two events.

## How the data works

**An event** is one project. It can have several stages, made by different people.

**A stage** is the first part of a course name: `E1-TZ` is stage E1, category TZ.

**A spot** is a place in the terrain. It belongs to the event, not to a stage, and exists
once, in `spots.csv`, even if several stages use it:
`id,name,code,kind,person,status,lat,lon,note,hung_lat,hung_lon,accuracy,hung_at,hung_by`

- `id` is permanent and hidden. Never change it. It lets Mapper, the laptop and
  several phones agree on which flag is which. New ids are `s` plus 11 random
  hex characters.
- `name` is a temporary label, such as S12. It is NOT the control number.
  A flag added on a phone is called New-1, New-2 and so on. The user never types or
  sees it, because that flag already has a code.
- `person` is who should hang the flag, `hung_by` is who really did. The phone doesn't
  use them yet: keep the columns as they are.
- `code` is the letters on the flag, such as AB. It is empty until the flag is
  hung, because we take any flag from the pile. Warn about a repeated code, but allow it.
- `kind` is flag, start, finish or bend. Only flags are hung.
- `status` is planned, hung or collected.
- `lat`, `lon` are the planned place. The phone writes them once for a new flag and never
  changes them after that. If I move a flag on the phone's map, the new place goes to
  `moved_lat`, `moved_lon`. Show the flag there. These two columns exist only on phones
  and in the lists they send. The laptop turns them into the new plan.
- `hung_lat`, `hung_lon`, `accuracy` are what GPS measured when the flag was hung. They
  never change the place on the map, because GPS drifts under trees. Without GPS they
  are empty. Never invent a measurement.
- `hung_at` is local time with its offset: `2027-01-15T07:10:05+01:00`.

**Moving a flag and adding a new one** work as described in `docs/step-4-move-and-new.md`.

**A course** is in `courses.csv`: `course,spot,role,near`

- `role` is PK, PS or PM, and belongs to the course. The same flag can be a PK
  for TZ, a PS for TU and nothing for TD, and something else in another stage. Never
  store a role on a spot.
- The control number is the place of the PK in the course. Never store it.
- Roles are chosen on the laptop. The phone doesn't ask for them.

**CSV files:** UTF-8, possibly with a BOM. Polish Excel may save them with
semicolons and decimal commas, so read both. Write dots and commas.
Keep columns you don't know.

**The map** is `phone-map.json`, made by `tools/lampion.py to-phone`. It holds a
JPEG in base64 (`jpeg`), its `width` and `height`, `metres_per_pixel`, and what
is needed to place a position on the picture. No map package is needed:

    dlon = lon - lon0;  dlat = lat - lat0
    px = x[0] + x[1]*dlon + x[2]*dlat + x[3]*dlon*dlat
    py = y[0] + y[1]*dlon + y[2]*dlat + y[3]*dlon*dlat

  With `examples/phone-map.json` and `examples/spots.csv` (use this as a test):
  S1 must land at x 837, y 180.
  S3 must land at x 435, y 672.
  Show it with `InteractiveViewer` and draw the flags on top. The way back, from the
  picture to a position, is in `docs/step-3-map.md`.

**The files between laptops and phones** are in `docs/event-format.md`: the id of the event, the
changes of every device, and what happens to older files and unknown words. Change that page
first, then the code.

**Between phone and laptop** goes one file, sent with the phone's share menu (Quick
Share) or a USB cable. Don't build Bluetooth or a server.

## Technology

- Flutter, Android first. Keep the code ready for iPhone and Windows.
- `sqflite` for the database, `geolocator` for GPS, `file_picker` to open a
  file, `share_plus` to send it, `image_picker` for photos.
- Keep the logic (ids, CSV, checks) in plain Dart files, apart from the
  screens, with tests.
- Use standard Material widgets and one shared theme file. No custom design
  before version 1.
- Shrink photos to about 1600 px on the longer side before saving them.
- Keep all texts the user sees in one file, so the app can be translated to Polish.
- Ask before you add any other package, and say why it is needed.

## Git

Work on one branch per step, never directly on `master`. Ask me before you merge or
push. How to release a version is in `docs/release.md`.

## Before you say a step is finished

Run `dart format .`, `flutter analyze` and `flutter test`, and fix what they report. If you
changed `tools/`, also run `python -m unittest discover -s tools -p "test_*.py"`.

Then update the status of the step in `docs/plan.md`.
