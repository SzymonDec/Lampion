# The files of an event

What phones and laptops send each other. `tools/sync.py`, `tools/lampion.py` and `lib/core`
follow this page. Change it first, then the code.

## The idea: everybody writes down only their own changes

Every laptop and every phone has its own **log**: a list of what was done there. Nobody ever
writes in the log of someone else. **All logs together are the event**, and the same logs
always give the same event, in whatever order they arrive.

So there is one way to put lists together, for laptops and for phones. Nobody compares two
lists and guesses who was right.

## One change

| | Example | Meaning |
|---|---|---|
| `n` | `3` | The third change in this log. There are no gaps |
| `at` | `2027-01-15T07:10:05+01:00` | When. Only for people to read: clocks can be wrong |
| `by` | `Kuba` | Who |
| `seen` | `{"0a1b...": 12}` | How many changes of every other log were known here at that moment |
| `set` | `{"spot/s7c1.../note": "wet"}` | The new values. `null` means it is gone |

`seen` is the important one. If Kuba knew Ola's change, Kuba's change replaces it. If not,
two people did different things without knowing about each other. **Then Lampion asks.**

The parts of a spot:

- `spot/<id>`: `true` if it exists, `null` if it was deleted
- `spot/<id>/+place`: latitude and longitude, always together
- `spot/<id>/+hung`: code, status, hung_lat, hung_lon, accuracy, hung_at and hung_by, always
  together
- `spot/<id>/<column>`: every other column, such as `note`

A phone may only change parts that start with `spot/`. It never changes courses.

## From the laptop to a phone: `<event>-for-phones.json`

The map as before (see `CLAUDE.md`), and:

| | |
|---|---|
| `name` | The name of the event. It may change |
| `event` | The id of the event: 16 hex characters. It never changes |
| `spots` | The text of `spots.csv` |
| `seen` | How many changes of every log are in this list |

The phone takes this list, and puts its own changes that are **not in `seen`** on top.

## From a phone to the laptop: a CSV file

The list of all flags, which Excel can open, with these extra columns. The first four have the
same value in every row:

| | |
|---|---|
| `sent_by`, `sent_at` | Who sent it, and when |
| `sent_from` | The name of the log: 12 hex characters. An event that is deleted and loaded again on the phone gets a new one |
| `event_id` | The id of the event |
| `changes` | The whole log. Every row has some of the lines, because Excel cuts off very long cells |

The laptop puts the log in `changes/<name of the log>.jsonl`, next to its own. If a change was
made after a change of another laptop that hasn't arrived yet, it waits, and Lampion says so.

## Older and unknown files

- **No `event`, `seen` or `changes`?** Then the file is from an older version or from Excel. The
  phone and the laptop compare the lists, as version 0.1.0 did. When the phone gets a list with
  `seen` for the first time, it starts its log there.
- **`Lampion.exe` 0.1.0** can still read a list from a newer phone. It compares the lists.
- **An unknown column** is kept and sent back.
- **An unknown `kind` or `status`** is kept and sent back, but the phone can't show or hang that
  spot. It says so. So a new kind of spot doesn't break older phones.
- `lampion_map` must be `1`. A phone refuses a higher number and asks for a newer Lampion.
