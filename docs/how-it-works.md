# How Lampion works

Three pictures: the user journey, the parts of the system, and the data.
If a design decision changes, change this file too.

## 1. User journey

Blue is Lampion on the laptop, green is Lampion on the phone, and grey is
another program.

```mermaid
flowchart TB
  subgraph A["At home"]
    direction LR
    a1["1. Get an<br/>orienteering map"] --> a2["2. Import it<br/>into Lampion"] --> a3["3. Mark spots and plan<br/>a course per category"] --> a4["4. Send the flags<br/>to Mapper"]
  end
  subgraph B["Terrain visit, then back home"]
    direction LR
    b1["5. Fix the map,<br/>move or add flags"] --> b2["6. Read the flags and<br/>the fixed map back"] --> b3["7. Make the final map<br/>in CorelDRAW and print"]
  end
  subgraph C["Event day, before the start"]
    direction LR
    c1["8. Send the list and<br/>map to every phone"] --> c2["9. On the map: fix places,<br/>hang flags, add new ones"] --> c3["10. Combine the phones,<br/>set PK, PS and PM"] --> c4["11. Print a map and<br/>key per category"]
  end
  subgraph D["After the event"]
    d1["12. Collect the flags"]
  end
  A --> B --> C --> D

  classDef laptop fill:#cfe3ff,stroke:#2563b0,color:#10243d
  classDef phone fill:#cdeccf,stroke:#2f7d3a,color:#12301a
  classDef other fill:#e6e6e6,stroke:#777777,color:#222222
  class a2,a3,a4,b2,c1,c3,c4 laptop
  class c2,d1 phone
  class a1,b1,b3 other
```

## 2. Parts of the system

There is no server. Everything moves as files.

Laptops that plan the same event use a shared folder, such as one in Google Drive. Each
laptop only adds lines to its own file in `changes/`, so two laptops never write to the same
file. Every laptop reads all the files and gets the same event from them. If two people
changed the same thing without seeing each other's change, Lampion asks which one is right.
The code is in `tools/sync.py`.

A phone works the same way: it writes down its own changes and sends them with its list. The
laptop puts them in `changes/`, next to its own. So laptops and phones are put together by the
same rules. The details of the files are in `docs/event-format.md`.

The code of the phone app has two folders: `lib/core` has the rules (no screens, no Android)
and `lib/phone` has the screens, the database and GPS. The laptop's rules are in Python. It
writes its answers for made-up examples to `test/fixtures/`, and the phone's tests must give
the same answers.

```mermaid
flowchart LR
  mapper["OpenOrienteering<br/>Mapper"]
  corel["CorelDRAW"]
  subgraph L["Laptop"]
    direction TB
    app["Lampion laptop version<br/>(tools/desktop.py)"]
    files[("spots.csv<br/>courses.csv")]
    app <--> files
  end
  shared[("Shared folder<br/>changes/ and maps/")]
  other["Other laptops"]
  subgraph P["Each phone, offline"]
    direction TB
    phone["Lampion app<br/>(Flutter)"]
    db[("Database<br/>and photos")]
    copy[("Second copy<br/>Documents/Lampion")]
    phone <--> db
    phone -- "after every change" --> copy
  end
  app <--> shared
  shared <--> other
  mapper -- "map image<br/>with its position" --> app
  app <-- "flags in .omap" --> mapper
  app -- "PK on the map, .svg" --> corel
  app -- "one file: map and flags" --> phone
  phone -- "list of flags, .csv" --> app
```

## 3. Data

A flag exists once. What it means depends on the course, so the role is stored
in the course and never on the flag.

```mermaid
erDiagram
  SPOT ||--o{ COURSE_ENTRY : "is used in"
  COURSE ||--|{ COURSE_ENTRY : "is a list of"
  SPOT {
    text id "permanent, hidden"
    text name "temporary, such as 12"
    text code "AB, typed when hung"
    text kind "flag, start, finish, bend"
    text person "who should hang it"
    text hung_by "who really hung it"
    text status "planned, hung, collected"
    text planned_place "lat, lon"
    text hung_place "hung_lat, hung_lon, from GPS"
    text moved_place "moved_lat, moved_lon, phone only"
    text taken_back "phone only"
  }
  COURSE_ENTRY {
    int order "row order, gives the number"
    text role "PK, PS or PM"
    text near "the PK of a PS or PM"
  }
  COURSE {
    text name "E1-TZ: stage E1, category TZ"
  }
```

Example: flag AB is a PK for TZ, a PS for TU and has no entry for TD. A flag belongs to
the whole event, so a course of another stage can use it too. On the laptop you first choose
a stage, then one of its courses. The file still says `E1-TZ`. All stages use one map. The
phone doesn't know about stages: it shows every flag.

**The laptop screen** works like OpenOrienteering Mapper, so people who draw maps feel at home: the
same menus (File, Edit, View, Tools, Help), a toolbar, a status bar with tips, and the same mouse
and keys, such as E for Select, S for Flag and P for Course. Help, Mouse and keys lists them. Two
things differ on purpose: dragging an empty place with the left button moves the map, and there are
no tools that change the map. The icons are our own, because Mapper has another licence.

The map fills the window. Stages and courses are at the top. The card of a course or a flag shows
only when one is chosen. Rename, delete and move are under the three dots. Drag a flag in the list of a
course to change the order, or a course onto a stage to move it there. Lampion sorts stages by
name and courses by category, because an order set by hand would not reach the other laptops.

**On the laptop's map** purple, blue and red are only for the chosen course. With only a stage
chosen, its flags are dark and the others pale. Flags keep their size from "Whole map" inwards.
Further out they shrink with the map, so they don't cover it.

**Circles and decoys.** Every PK of the chosen course has a dashed circle of 10 mm on the map (100 m at
1:10 000). A flag inside it that is not on the course may be a decoy, so Lampion suggests a role: PS
from 2 mm, PM from 5 mm, and only a warning if it is closer than 2 mm. A flag inside two circles goes
with the nearest PK. Nothing is set until someone clicks "Add all", PS or PM, because moving a flag
must not quietly change the answer key. "Not a decoy" is saved with the course. While the course is
being drawn with the Course tool there are no buttons, because the next PK may be one of these flags.

**After an import** (Combine phones, or Flags from Mapper) a card shows every flag that was moved,
from where to where, and every question with all its answers. A move can be put back and an answer
changed. The card stays until someone clicks Done. It is in `last-import.json` in the project
folder, and only on that laptop.

Until a flag hangs, people call it by its number in brackets, such as (4). After that they see only its
code. The answer key and "All controls" draw a flag at its place on the map, never where GPS
measured it.

**Two copies on the phone.** After every change the app also writes the list to a file in
Documents/Lampion. It stays there if the app is removed or can't open its database. If the
phone is lost, both copies are lost, so send the list after each stage.

The phone can hold several events. An event has a hidden id. In an older file without it, the
ids of the flags say which event a list belongs to: one common id is enough. A newer list changes the plan, but never what was hung on the phone. A
map has no ids, so the phone refuses a map that shows none of the flags of the open event.

**The file for phones** is `<event>-for-phones.json`: the map as before, with the text of
`spots.csv` in `spots`. A map alone or a `spots.csv` alone still works. A tap on a file in
WhatsApp, Messenger or the files app opens it in Lampion.

**File names don't matter,** because apps such as WhatsApp change them. The phone looks at the
contents. A list from a phone has three more columns, the same in every row: `sent_by` (the
name of the person), `sent_at` and `sent_from` (a hidden id of the phone). The laptop reads
them and doesn't keep them. A list from version 0.2.0 or newer also has `event_id` and
`changes`, everything that was done on that phone. The rest of this section and the next one
are only for lists without `changes`, from an older phone or from Excel. If one phone sent two lists, the newer one counts where they
differ, but a flag that hangs in only one of them stays hung. A phone asks before it loads a
list from another phone.

**"Not hung" on a phone:** the phone writes the `hung_at` of that hanging in the column
`taken_back` (several are split with `|`). When the laptop combines the lists, it takes back
only a hanging with exactly that time. So a flag that someone else has hung stays hung.

**Notes:** the phone only adds to a note. If the note on the laptop is different, the laptop
keeps both, split with `;`, and says so.
