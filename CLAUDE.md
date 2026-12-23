# Lampion

Lampion helps people who organise Polish tourist orienteering events (InO).
Courses are planned on a laptop. Flags are hung with an Android phone, offline,
a few hours before the start. Both use the same list.

Now we build the phone app (Flutter). The desktop app comes later. Until then,
`tools/lampion.py` does the laptop work.

## Who you are working with

I know basic programming, but not Flutter or Dart. I want to learn.
- Show a short plan and wait for my OK before you write code.
- Make one small change at a time and explain it simply.
- After each step, tell me how to check it on my phone.
- Do only the step we agreed on. Suggest extra ideas, don't build them.

## Rules that must not be broken

1. **Never lose an entry.** Save every change on the phone at once. It must
   survive closing the app, a restart and flight mode.
2. **Nothing needs the internet.** No cloud and no accounts.
3. **Never commit real event data.** Real lists, maps and photos belong in
   `private/`, which git ignores. Tests use made-up places only.
4. **Ask for little in the forest.** Large buttons, few taps, usable in the
   cold and the dark.
5. **Never suggest map puzzles or changes to a map.** The map maker does that.

## How the data works

**A spot** is a place in the terrain. It exists once, in `spots.csv`:
`id,name,code,kind,person,status,lat,lon,note,hung_lat,hung_lon,accuracy,hung_at`

- `id` is permanent and hidden. Never change it. It lets Mapper, the laptop and
  several phones agree on which flag is which. New ids are `s` plus 11 random
  hex characters.
- `name` is a temporary label, such as S12. It is NOT the control number.
  Spots added on a phone start with that person's initial, such as K1, so two
  phones never make the same name.
- `code` is the letters on the flag, such as AB. It is empty until the flag is
  hung, because we take any flag from the pile. Warn about a repeated code, but allow it.
- `kind` is flag, start, finish or bend. Only flags are hung.
- `status` is planned, hung or collected.
- `lat`, `lon` are the planned place. `hung_lat`, `hung_lon`, `accuracy` are
  what the phone measured. Never overwrite the planned place: GPS drifts under trees.

**A course** is in `courses.csv`: `course,spot,role,near`

- `role` is PK, PS or PM, and belongs to the course. The same flag can be a PK
  for TZ, a PS for TU and nothing for TD. Never store a role on a spot.
- The control number is the place of the PK in the course. Never store it.
- Roles are chosen on the laptop. The phone doesn't ask for them.

**CSV files:** UTF-8, possibly with a BOM. Polish Excel may save them with
semicolons and decimal commas, so read both. Write dots and commas.
Keep columns you don't know.

**Sync** is one file, sent with the phone's share menu (Quick Share) or a USB
cable. Don't build Bluetooth or a server.

## Technology

- Flutter, Android first. Keep the code ready for iPhone and Windows.
- `sqflite` for the database, `geolocator` for GPS, `file_picker` to open a
  file, `share_plus` to send it, `image_picker` for photos.
- Keep the logic (ids, CSV, checks) in plain Dart files, apart from the
  screens, with tests.
- Ask before you add any other package, and say why it is needed.

## Before you say a step is finished

Run `dart format .`, `flutter analyze` and `flutter test`, and fix what they report.

The order of work is in `docs/plan.md`.
