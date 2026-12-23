# Plan

Work on one step at a time. Each step should become one GitHub issue.

## Phone app: ready by 10 January

### 1. Load the list
Open `spots.csv` on the phone. Show the flags in a list with name, note and
person, and keep them after a restart.
**Done when:** `examples/spots.csv` is still there after I restart the phone.

### 2. Hang
Open a spot, type the code and tap "Hung". The app saves the time, GPS position
and accuracy. A photo is optional. A repeated code gives a warning.
**Done when:** ten flags are hung in flight mode and nothing is lost, even if
the app is closed halfway.

### 3. New flag
Add a flag that wasn't planned: code, GPS position and a short note. No role.
**Done when:** a new flag gets a name such as K1 and its own id.

### 4. Send the list back
Share the list as a CSV file with Quick Share, or save it for a USB cable.
**Done when:** `tools/lampion.py` reads the file without changes, and it still
works with mobile data turned off.

### 5. Still to hang
Show what is left for me, nearest first.
**Done when:** the list is right after some flags are hung and one is added.

### 6. Combine phones (laptop script)
Add a `combine` command to `tools/lampion.py` that joins the files from several
phones by `id`. If two phones changed the same flag, it asks and never guesses.
**Done when:** two phones give one correct list in a few minutes.

## Desktop app: from 18 January
- My own map as the background, with spots I can drag
- Courses made by clicking spots in order, with length and time limit
- A role for each flag on each course, and a list of flags close to a PK
- Export to Mapper and CorelDRAW, and maps for each category
- A one-tap sync button over Wi-Fi

## Later
- An arrow and distance to the next flag
- Collecting: which flags are still in the forest
- Updates to people in the forest when there is signal
- Climb worked out from terrain data
- iPhone

## Not in this project
Drawing maps, and suggesting courses or puzzles. Checking participants' cards
and the map archive are separate projects. Reading codes from photos and QR
codes can be tried only if typing two letters turns out to be too slow.
