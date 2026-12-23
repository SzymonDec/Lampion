# Lampion

Plan orienteering courses on a laptop, then hang the flags from the same list
on your phone. Made for Polish tourist orienteering events (InO).

**Status: early development.** The phone app can't be used yet. The laptop
script in `tools/` works.

*Po polsku: Lampion pomaga organizatorom InO planować trasy na komputerze
i rozwieszać lampiony z tej samej listy w telefonie. Projekt jest na początku drogi.*

## Why

Control spots are marked on paper, drawn again on the map, then checked and
written down once more while hanging flags. It is slow, and a flag sometimes
gets forgotten. Lampion keeps one list from the first idea to the last flag
collected, and it works without internet.

It never suggests how to change a map. That part belongs to the map maker.

## How it works

1. Mark the spots and plan a course for each category on the laptop.
2. Take the plan into the terrain in OpenOrienteering Mapper, and move flags while you update the map.
3. Read the flags back, then place the controls in CorelDRAW.
4. Hang the flags with the phone and record the code on each one.
5. Back at base, print a map for each category with its PK, PS and PM.

One flag can be a PK for TZ, a PS for TU and nothing for TD. That is why the
role belongs to the course, not to the flag.

## Laptop script

You need Python. Install one package, then try the example (a made-up place):

```
pip install -r tools/requirements.txt
cd examples
python ../tools/lampion.py course spots.csv courses.csv --course TZ --climb 40
python ../tools/lampion.py to-mapper spots.csv flags.omap --scale 10000
python ../tools/lampion.py from-mapper flags.omap spots.csv
python ../tools/lampion.py to-corel spots.csv courses.csv TZ example-map.png tz.svg
python ../tools/lampion.py to-corel spots.csv courses.csv TZ example-map.png tz-key.svg --answer-key
```

| Command | What it does |
|---|---|
| `course` | Length, suggested time limit, and flags that hang close to a PK |
| `to-mapper` | One movable object for each spot, in an `.omap` file |
| `from-mapper` | Reads moved and new flags back into your list |
| `to-corel` | Your map with the start, controls and finish, as an `.svg` |
| `to-corel --answer-key` | The same map with codes, PS and PM. Keep it secret |

Time limits use the KInO ZG PTTK rules from 10 January 2020. Check them
against the current rules before an event.

**In Mapper:** make a map part called "Flags", select it, then use
File > Import. New flags can be any point symbol in that part. Before you
import a newer list, delete the old flags.

## Words used here

| Word | Meaning |
|---|---|
| PK | a real control |
| PS | a decoy near a real control |
| PM | a wrong control (punkt mylny) |
| code | the letters on a flag, such as AB |

## Contributing

Ideas and bug reports are welcome as GitHub issues, in Polish or English.
Please open an issue before you write a larger change.

**Never post real control lists, or maps and photos of an upcoming event.**

## License

MIT, see [LICENSE](LICENSE).
