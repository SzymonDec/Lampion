#!/usr/bin/env python3
"""Writes what lampion.py answers for made-up data to test/fixtures/, as JSON.

    python tools/make_fixtures.py

The Dart tests in test/core must give the same answers. So the rules on the phone and on the
laptop can't drift apart. Run this again after a rule has changed, and look at what is different.
test_fixtures.py fails if you forget it.
"""
import contextlib, io, json, tempfile
from pathlib import Path

from pyproj import Transformer

import lampion as L

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT / "test" / "fixtures"
EXAMPLES = ROOT / "examples"


def example(name):
    return (EXAMPLES / name).read_text(encoding="utf-8")


def ask(function, *values, **named):
    """The answer of a function in lampion.py, or None if it refuses."""
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            return function(*values, **named)
    except SystemExit:
        return None


# ---------- lists of flags ----------

# Not in here, because the phone is stricter and nobody has decided yet which one is right: a cell
# without a column, two columns with one name, an unknown status, letters in a GPS number, half
# of a moved place, and a list without flags. The phone refuses these and the laptop reads them.
LISTS = [  # what is special, and the text of spots.csv
    ("the example", example("spots.csv")),
    ("only the columns that a list needs", "name,lat,lon\n1,52.1,19.6\n"),
    ("Polish Excel: BOM, semicolons, decimal commas, Windows line ends",
     "\ufeffid;name;code;kind;lat;lon;note\r\ns1;START;;start;52,1015;19,5975;\r\ns2;1;AB;;52,1012;19,601;źródło, obok ścieżki\r\n"),
    ("quotes, commas and new lines in a note",
     'id,name,lat,lon,note\ns1,1,52.1,19.6,"a ""big"" tree, left\nside; 3 m"\ns2,2,52.1,19.7,""\ns3,3,52.1,19.8,a 5" pipe\ns4,4,52.1,19.9,"old" tree\n'),
    ("every column, with empty kind and status",
     "id,name,code,kind,person,status,lat,lon,note,hung_lat,hung_lon,accuracy,hung_at,hung_by\n"
     "s1,1,AB,,Łucja,hung,52.1,19.6,bród,52.10001,19.60002,4.5,2027-01-15T07:10:05+01:00,Żaneta\n"
     "s2,2,,flag,,,52.1,19.7,,,,,,\n"
     "s3,3,CD,FLAG,,Collected,52.1,19.8,,,,,2027-01-15T08:00:00+01:00,\n"),
    ("columns that Lampion doesn't know", "id,name,lat,lon,Colour,wysokość\ns1,1,52.1,19.6,red,120\ns2,2,52.1,19.7,,\n"),
    ("capitals and spaces around the cells", "ID , Name,LAT,Lon\n s1 , 1 , 52.1 , 19.6 \n"),
    ("empty rows and rows that are too short", "id,name,lat,lon,note,code\n\ns1,1,52.1,19.6\n,,,,,\ns2,2,52.1,19.7,ditch\n\n"),
    ("a list without ids", "id,name,lat,lon\n,1,52.1,19.6\ns2,2,52.1,19.7\n"),
    ("old Mac line ends", "id,name,lat,lon\rs1,1,52.1,19.6\rs2,2,52.1,19.7\r"),
    ("a line end is missing at the end", "id,name,lat,lon\ns1,1,52.1,19.6"),
    # Both must refuse these.
    ("an empty file", ""),
    ("not a list", "Hello, this is a letter.\n"),
    ("no column lon", "name,lat\n1,52.1\n"),
    ("no name", "name,lat,lon\n,52.1,19.6\n"),
    ("no position", "name,lat,lon\n1,,\n"),
    ("a position that is no number", "name,lat,lon\n1,52.1,east\n"),
    ("lat and lon are swapped", "name,lat,lon\n1,19.6,52.1\n"),
    ("the same name twice", "name,lat,lon\nżaba,52.1,19.6\nŻABA,52.1,19.7\n"),
    ("the same id twice", "id,name,lat,lon\ns1,1,52.1,19.6\ns1,2,52.1,19.7\n"),
    ("a quote that is never closed", 'name,lat,lon,note\n1,52.1,19.6,"big tree\n2,52.1,19.7,\n'),
    ("not UTF-8", "name,lat,lon,note\n1,52.1,19.6,bród\n", "latin1"),
]
NUMBERS = ("hung_lat", "hung_lon", "accuracy")


def cells(spot):
    """The cells of one spot that are not empty. Numbers as numbers, and no status is planned."""
    out = {k: L.number(v) if k in NUMBERS else v for k, v in spot.items() if v and k[0] != "_"}
    return {**out, "lat": spot["_lat"], "lon": spot["_lon"], "status": spot.get("status", "").lower() or "planned", "label": L.shown(spot)}


def lists(folder):
    out = []
    for about, text, *encoding in LISTS:
        file = folder / "spots.csv"
        file.write_bytes(text.encode(*encoding))
        _, rows = ask(L.read_table, file, []) or (None, [])
        found = ask(L.read_spots, file)
        spots = found and [cells(s) for s in found[1]]
        for (_, row), s in zip(rows, spots or []):
            if not row.get("id"):
                s["id"] = "new"  # a new id is random
        out.append(dict(about=about, encoding=(encoding or ["utf-8"])[0], text=text, spots=spots))
    return out


def labels():
    names = ["1", "12", "S4", "s4", "4-2", "S4-2-3", "S", "4a", "S-4", "START", "New-1", "SOWA", "ŻABA 3"]
    return [dict(name=n, code=c, label=L.shown(dict(name=n, code=c))) for n in names for c in ("", "AB")]


# ---------- places ----------

def distances():
    pairs = [(52.1, 19.6, 52.1, 19.6), (52.1, 19.6, 52.1, 19.6001), (52.1, 19.6, 52.1002, 19.6), (52.1, 19.6, 52.101, 19.6),
             (52.1, 19.6, 52.1, 19.601), (49.2, 20.1, 49.21, 20.12), (54.7, 18.4, 54.69, 18.3), (52.1, 14.2, 52.15, 14.3), (50, 24, 50.1, 24)]
    return [dict(places=p, metres=L.metres(*p)) for p in pairs]


def map_places():
    """Places on the picture. The pixels come from the full map maths, not from the numbers for the phone."""
    image = EXAMPLES / "example-map.png"
    m = L.pack_map(image)
    del m["jpeg"]
    xa, xd, xb, xe, xc, xf = L.read_world(image)
    to_wgs = Transformer.from_crs(L.EPSG, L.WGS84, always_xy=True)
    out = []
    for x in range(0, m["width"] + 1, m["width"] // 4):
        for y in range(0, m["height"] + 1, m["height"] // 4):
            col, row = x - .5, y - .5  # a world file counts from the middle of the first pixel
            lon, lat = to_wgs.transform(xa * col + xb * row + xc, xd * col + xe * row + xf)
            out.append(dict(lat=lat, lon=lon, x=x, y=y))
    return dict(map=m, places=out)


# ---------- courses ----------

SPOTS = """id;name;code;kind;lat;lon
s0;START;;start;52,1;19,6
s1;1;AB;;52,103;19,6
s2;2;;;52,103;19,604
s3;S3;;flag;52,1032;19,604
s4;4;CD;;52,1034;19,6
s5;ŻABA;;;52,1031;19,601
s6;6;;;52,0992;19,6003
s7;BEND;;bend;52,1015;19,606
s8;FINISH;;finish;52,1;19,604
"""
HEAD = "course,spot,role,near\n"
EVERY_NAME = ["TP", "TF", "TD", "TT", "TM", "TU", "TJ", "TZ", "TS", "E1-TZ", "tz 2", "TRASA TU", "TZTU", "E1", "Rodzinna", "Żtz", "D1-TD-TZ"]
COURSES = [  # what is special, spots.csv and courses.csv
    ("the example", example("spots.csv"), example("courses.csv")),
    ("two stages, a bend, decoys and other flags near a PK", SPOTS, HEAD +
     "E1-TZ,START,,\nE1-TZ,1,PK,\nE1-TZ,2,PK,\nE1-TZ,S3,PS,2\nE1-TZ,4,PM,1\nE1-TZ,BEND,,\nE1-TZ,FINISH,,\n"
     "E2-TU,START,,\nE2-TU,żaba,pk,\nE2-TU,1,PM,Żaba\nE2-TU,S3,PK,\nE2-TU,FINISH,,\n"
     "e2-td,START,,\ne2-td,6,PK,\ne2-td,START,,\ne2-td,FINISH,,\n"),
    ("Polish Excel, unknown columns, empty rows", SPOTS, "\ufeffCourse;Spot;Role;Uwagi\r\ne1-tz;start;;\r\ne1-tz;1;pk;\"łatwy; blisko\"\r\n;;;\r\ne1-tz;finish;;\r\n"),
    ("every category in the name", SPOTS, HEAD + "".join(f"{n},START,,\n{n},1,PK,\n{n},2,PK,\n{n},FINISH,,\n" for n in EVERY_NAME)),
    ("no courses yet", SPOTS, HEAD),
    # The laptop screen shows these, so that people can finish them. Everything else needs a finished course.
    ("no start and no finish", SPOTS, HEAD + "TZ,1,PK,\nTZ,2,PK,\n"),
    ("a flag without a role", SPOTS, HEAD + "TZ,START,,\nTZ,1,,\nTZ,2,PK,\nTZ,FINISH,,\n"),
    ("a decoy without its PK", SPOTS, HEAD + "TZ,START,,\nTZ,1,PK,\nTZ,S3,PS,2\nTZ,4,PM,\nTZ,FINISH,,\n"),
    # Both must always refuse these.
    ("a flag that isn't on the list", SPOTS, HEAD + "TZ,77,PK,\n"),
    ("a flag twice on a course", SPOTS, HEAD + "TZ,1,PK,\nTZ,1,PS,1\n"),
    ("no course", SPOTS, HEAD + ",1,PK,\n"),
    ("no column role", SPOTS, "course,spot\nTZ,1\n"),
]
SETTINGS = [dict(night=False, climb=None, scale=10000, near=100), dict(night=True, climb=40, scale=10000, near=100),
            dict(night=False, climb=12.5, scale=15000, near=25)]


def answers(name, course, spots, how):
    m = L.measure(name, course, spots, **how)
    return dict(**how, length=m["length"], pk=len(m["controls"]), per_km=m["per_km"], basic=m["basic"], late=m["late"], problems=m["problems"],
                decoys=[dict(spot=d["spot"]["name"], role=d["role"], near=d["near"]["name"], gap=d["gap"], least=d["least"], too_close=d["gap"] < d["least"]) for d in m["decoys"]],
                nearby=[dict(spot=d["spot"]["name"], near=d["near"]["name"], gap=d["gap"]) for d in m["nearby"]],
                suggest=[dict(spot=d["spot"]["name"], role=d["role"], near=d["near"]["name"], gap=d["gap"]) for d in L.suggest(course, spots, how["scale"])])


def courses(folder):
    out = []
    for about, spots_text, text in COURSES:
        (folder / "spots.csv").write_bytes(spots_text.encode())
        (folder / "courses.csv").write_bytes(text.encode())
        _, spots = L.read_spots(folder / "spots.csv", quiet=True)
        found = ask(L.read_courses, folder / "courses.csv", spots, strict=False)
        out.append(dict(
            about=about, spots=spots_text, text=text, finished=ask(L.read_courses, folder / "courses.csv", spots) is not None,
            courses=None if found is None else [
                dict(name=n, stage=L.stage_of(n), entries=[[s["name"], role, near] for s, role, near in c],
                     answers=[answers(n, c, spots, how) for how in SETTINGS]) for n, c in found.items()]))
    return out


def make():
    """Every file in test/fixtures, and what belongs in it."""
    with tempfile.TemporaryDirectory() as t:
        return {"lists.json": lists(Path(t)), "labels.json": labels(), "distances.json": distances(),
                "map.json": map_places(), "courses.json": courses(Path(t))}


def main():
    FIXTURES.mkdir(parents=True, exist_ok=True)
    for name, data in make().items():
        text = json.dumps(data, indent=1, ensure_ascii=False).replace("\ufeff", "\\ufeff")  # so a BOM can be seen
        (FIXTURES / name).write_text(text + "\n", encoding="utf-8", newline="\n")
        print(f"test/fixtures/{name}")


if __name__ == "__main__":
    main()
