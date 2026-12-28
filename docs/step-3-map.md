# Step 3: the map (phone)

The map is the base of the phone app. **It is the first screen I see.** Everything else
happens on top of it. The list stays, one tap away.

**Before you code,** read the existing code, say what can stay, show a short plan and
wait for my OK. Earlier code for "New flag" waits for step 4: don't delete it, don't build
on it yet.

## What I see

- **My orienteering map** with contours, from `phone-map.json`. Not Google Maps, no
  online map.
- **Every flag at its place.** A flag that isn't hung is an empty circle with its name. A
  hung flag is a filled circle with its code. Never use colour alone.
- **Me:** a blue dot, with a circle for the accuracy of GPS.
- **Buttons:** "Find me", "List", and later "New flag". Large, at the bottom.

## What I can do

1. Move the map with one finger, zoom with two. No rotation.
2. Tap a flag to open it: name, note, code, status, distance from me, and "Hang" from
   step 2. If two flags are close together, show a short list to choose from.
3. Tap a flag in the list and see it in the middle of the map.
4. "Find me" puts me in the middle once. It doesn't hold the map there.

Without GPS the map still works and says "Looking for your position...". If I'm outside
the map, it says so.

## How it works

**Loading.** I choose `spots.csv` and `phone-map.json`, together or one after the other.
Both belong to the open event and stay there after a restart. Save the picture as a file
in the app's folder, not in the database. Decode the base64 outside the main thread, so
the app doesn't freeze. A new map replaces the old one, the flags stay.

**From position to picture:** the formula is in `CLAUDE.md`.

**From picture to position** (needed in step 4, so write and test it now):

    u = 0;  v = 0
    d = x[1]*y[2] - x[2]*y[1]
    repeat 5 times:
        a = px - x[0] - x[3]*u*v
        b = py - y[0] - y[3]*u*v
        u = (a*y[2] - x[2]*b) / d
        v = (x[1]*b - a*y[1]) / d
    lon = lon0 + u;  lat = lat0 + v

**Drawing.** Use `InteractiveViewer` for the picture, and draw the flags in a layer above
it, so they keep the same size on the screen when I zoom. A flag needs a touch area of at
least 48 dp. Decode the picture once, not on every move.

**Which place to show:** `moved_lat`, `moved_lon` if they are filled in, otherwise
`lat`, `lon`. (Moving comes in step 4.)

## Tests
With `examples/phone-map.json` and `examples/spots.csv`:
- S1 lands at x 837, y 180, and S3 at x 435, y 672 (1 pixel of difference is fine)
- pixel 500, 400 is lat 52.100504, lon 19.598783 (to 0.000002)
- position to picture and back gives the same position

## Not in this step
Moving flags, adding flags, courses, photos, drawing on the map, and any map package.

## Done when (on my phone, in flight mode)
1. I open the app and see my map with the flags on it.
2. My largest real map moves and zooms smoothly, and is sharp enough to read contours.
3. The flags stand exactly where they stand on the laptop.
4. I walk outside and the blue dot follows me.
5. I tap a flag and hang it, and its circle changes at once.
6. After a restart everything is still there.
