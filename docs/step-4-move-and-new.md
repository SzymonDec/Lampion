# Step 4: move a flag and add a new one (phone)

Both work the same way: **a cross stays in the middle of the screen and I move the map
under it.** My finger never covers the place, and it works with cold hands.

**Before you code,** compare the existing "New flag" code with this page. List what fits,
what must change and what can be deleted. Then show a short plan and wait for my OK.

## A. Move a flag

I see that a flag is drawn in the wrong place, or I decide to hang it somewhere better.

1. Tap the flag, then "Move". The flag jumps to the cross in the middle.
2. Move the map until the cross is right. The old place stays visible as a pale circle, and
   a line of text shows the distance: "14 m from the plan".
3. "Set here" saves. "Cancel" changes nothing. "Use my position" puts the cross where I am.
4. Show "S3 moved 14 m" with "Undo" for 10 seconds. Later, "Back to the planned place" is
   on the flag's own page.

I can move any flag, hung or not. A flag must never move by accident, so there is no
dragging without "Move".

## B. New flag

**Target: under 10 seconds from "New flag" to "Saved" when GPS is good.**

One large button on the map: "New flag". It opens one screen:

- the map, with the cross on my position
- below it the code (keyboard ready, capital letters, 1 to 6 letters or digits), an
  optional note, and one large "Save"

1. If the cross is right, I only type the code and save.
2. If not, I move the map under the cross. After that, GPS doesn't change it any more.
3. Until I touch the map, the cross follows the most accurate GPS measurement.
4. **No GPS, or worse than 30 m:** start in the middle of the part of the map I was looking
   at and say "GPS is not good here. Put the cross in the right place." Save works when I
   have moved the map once, so a flag never lands somewhere by chance.

Don't ask for my name, a role (PK, PS, PM), control number, category, stage, course or
photo.

**After Save,** ask at most one of these, and nothing if all is well:
- **The code is already used:** "AB is already on S3. Save anyway?"
- **A flag that isn't hung is within 25 m of the cross:** "Is this S12, top of the knoll?"
  with "Yes, hang S12" and "No, new flag". With several, show the nearest three.

Then go back to the map, where the new flag is visible, and show "Saved: AB" with "Undo".

## C. What is saved

Everything goes to the database at once, in one transaction.

| | A flag I move | A new flag |
|---|---|---|
| `moved_lat`, `moved_lon` | the place under the cross | empty, until I move it later |
| `lat`, `lon` | **never change them** | the place under the cross |
| `hung_lat`, `hung_lon`, `accuracy` | don't change | what GPS measured, or empty |
| `id` | stays | `s` plus 11 random hex characters |
| `name` | stays | `New-1`, `New-2`... Show the code instead |
| `status`, `hung_at` | don't change | `hung`, time with offset |
| `kind`, `code`, `note` | don't change | `flag`, what I typed |

`lat`, `lon` is the plan the phone received. The laptop compares it with its own plan, so
it can tell if someone moved the same flag there too. "Undo" and "Back to the planned
place" empty `moved_lat` and `moved_lon`.

**"Yes, hang S12"** makes no new row. It hangs S12 as in step 2. If I had moved the map by
hand, it also fills in `moved_lat` and `moved_lon` of S12.

Add missing columns with a migration. Flags that are already on the phone must stay.

## D. Never lose an entry
- If the app closes while I'm typing, the code, note and place are there when I open it.
- "Undo" hides an entry and keeps it in the history. Nothing is really erased.
- If saving fails, keep the screen open and say so in plain words.

## Tests
Put the logic in plain Dart files, without screens:
- a moved flag keeps `lat`, `lon`, and undo empties `moved_lat`, `moved_lon`
- GPS doesn't change the cross after I touched the map
- a planned flag 20 m away is offered, one 30 m away isn't, a hung one isn't
- a repeated code is found, also in small letters
- the next name after `New-1` and `New-3` is `New-4`
- the migration keeps old flags

## Not in this step
Sending the list, names of people, photos, courses.

## Done when (on my phone, in flight mode)
1. I move S3 to another place on the map. It is still there after a restart.
2. "Undo" and "Back to the planned place" work.
3. I add five new flags in the forest, each in under 10 seconds with good GPS.
4. With GPS turned off I add a flag by hand, in the right place.
5. I stand next to a planned flag, tap "New flag" and get the question.
6. I close the app in the middle of typing and nothing is lost.
