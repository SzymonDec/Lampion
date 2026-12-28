#!/usr/bin/env python3
"""Lampion laptop tools: plan courses and move flags between Lampion, Mapper and Corel.

    python lampion.py to-mapper spots.csv flags.omap --scale 10000
    python lampion.py from-mapper map.omap spots.csv
    python lampion.py course spots.csv courses.csv --course TZ --climb 40
    python lampion.py to-corel spots.csv courses.csv TZ map.png tz.svg
    python lampion.py to-corel spots.csv courses.csv TZ map.png tz-key.svg --answer-key
    python lampion.py to-phone map.png phone-map.json
    python lampion.py combine spots.csv kuba.csv ola.csv

Two files hold everything:

spots.csv    every place in the terrain, once. Needs: name, lat, lon.
             Optional: id, code, kind, person, status, note and what the phone adds.
             kind is flag (or empty), start, finish or bend.
             A bend is a point where a course goes around a lake or a fence.
courses.csv  who uses which spot. Columns: course, spot, role, near.
             role is PK, PS or PM. For a PS or PM, near is the name of its PK.
             The order of the rows is the order of the course.

The same spot can be a PK for TZ, a PS for TU and nothing for TD.
"""
import argparse, base64, csv, io, json, math, os, re, struct, sys, time, uuid
import xml.etree.ElementTree as ET
from datetime import datetime
from pathlib import Path
from xml.sax.saxutils import escape, quoteattr

from pyproj import CRS, Geod, Proj, Transformer

EPSG = 2180  # PL-1992, the system used by Geoportal
WGS84 = 4326
EARTH = Geod(ellps="WGS84")
FIELDS = ["id", "name", "code", "kind", "person", "status", "lat", "lon", "note",
          "hung_lat", "hung_lon", "accuracy", "hung_at", "hung_by"]
KINDS = ("flag", "start", "finish", "bend")
ROLES = ("PK", "PS", "PM")

# KInO ZG PTTK rules from 10 January 2020: minutes per km on foot, (day, night).
MINUTES = {"TP": (27.5, 32.5), "TF": (27.5, 32.5), "TD": (27.5, 32.5),
           "TT": (25, 30), "TM": (25, 30), "TU": (22.5, 27.5), "TJ": (22.5, 27.5),
           "TZ": (20, 25), "TS": (20, 25)}
MIN_MM = {"PS": 2, "PM": 5}  # smallest distance from the PK, in mm on the map
NEAR_MM = 10  # a flag this close to a PK may be its decoy, in mm on the map

# Simple line letters on a grid 4 wide and 6 high (y points down).
FONT = {
 "A": ["0,6 2,0 4,6", "0.7,4 3.3,4"], "B": ["0,6 0,0 2.8,0 3.6,.8 3.6,2 2.8,2.9 0,2.9", "2.8,2.9 4,3.8 4,5.2 3,6 0,6"],
 "C": ["4,1 3,0 1,0 0,1 0,5 1,6 3,6 4,5"], "D": ["0,0 0,6 2.5,6 4,4.5 4,1.5 2.5,0 0,0"],
 "E": ["4,0 0,0 0,6 4,6", "0,3 3,3"], "F": ["4,0 0,0 0,6", "0,3 3,3"], "G": ["4,1 3,0 1,0 0,1 0,5 1,6 3,6 4,5 4,3 2.3,3"],
 "H": ["0,0 0,6", "4,0 4,6", "0,3 4,3"], "I": ["2,0 2,6", "1,0 3,0", "1,6 3,6"], "J": ["3.5,0 3.5,5 2.5,6 1,6 0,5"],
 "K": ["0,0 0,6", "4,0 0,3.5", "1.4,2.4 4,6"], "L": ["0,0 0,6 4,6"], "M": ["0,6 0,0 2,3.5 4,0 4,6"], "N": ["0,6 0,0 4,6 4,0"],
 "O": ["1,0 3,0 4,1 4,5 3,6 1,6 0,5 0,1 1,0"], "P": ["0,6 0,0 3,0 4,1 4,2.3 3,3.3 0,3.3"],
 "Q": ["1,0 3,0 4,1 4,5 3,6 1,6 0,5 0,1 1,0", "2.4,4.2 4.3,6.6"], "R": ["0,6 0,0 3,0 4,1 4,2.3 3,3.3 0,3.3", "2,3.3 4,6"],
 "S": ["4,1 3,0 1,0 0,1 0,2 1,3 3,3 4,4 4,5 3,6 1,6 0,5"], "T": ["0,0 4,0", "2,0 2,6"], "U": ["0,0 0,5 1,6 3,6 4,5 4,0"],
 "V": ["0,0 2,6 4,0"], "W": ["0,0 1,6 2,2.5 3,6 4,0"], "X": ["0,0 4,6", "4,0 0,6"], "Y": ["0,0 2,3 4,0", "2,3 2,6"], "Z": ["0,0 4,0 0,6 4,6"],
 "0": ["1,0 3,0 4,1 4,5 3,6 1,6 0,5 0,1 1,0", "3.4,1 .6,5"], "1": ["0.8,1.4 2,0 2,6", "0.8,6 3.2,6"], "2": ["0,1 1,0 3,0 4,1 4,2 0,6 4,6"],
 "3": ["0,0 4,0 1.8,2.5 3,2.5 4,3.5 4,5 3,6 1,6 0,5"], "4": ["3,6 3,0 0,4 4,4"], "5": ["4,0 0,0 0,2.6 3,2.6 4,3.6 4,5 3,6 0,6"],
 "6": ["3.6,0 1.6,0 0,2.5 0,5 1,6 3,6 4,5 4,3.8 3,2.8 0,2.8"], "7": ["0,0 4,0 1.5,6"],
 "8": ["1,0 3,0 4,1 4,2 3,3 1,3 0,2 0,1 1,0", "1,3 0,4 0,5 1,6 3,6 4,5 4,4 3,3"], "9": ["4,3.2 1,3.2 0,2.2 0,1 1,0 3,0 4,1 4,3.5 2.4,6 .4,6"],
 "-": ["0.5,3 3.5,3"], ",": ["1.4,5.4 .8,7"], "(": ["2.6,-.6 1.4,1.4 1.4,4.6 2.6,6.6"], ")": ["1.4,-.6 2.6,1.4 2.6,4.6 1.4,6.6"],
}


def strokes(text, x0, step):
    """The letters of a text as lists of points, starting at x0. step is the grid size."""
    for ch in text.upper():
        for line in FONT.get(ch, []):
            yield [(x0 + float(x) * step, (float(y) - 3) * step) for x, y in (p.split(",") for p in line.split())]
        x0 += (2.5 if ch == " " else 5.6) * step


# ---------- reading and saving ----------

def new_id():
    return "s" + uuid.uuid4().hex[:11]  # starts with a letter, so Excel keeps it as text


def number(text):
    return float(text.replace(",", "."))


def numbered(name):
    """A planned flag as people see it: (11). Old lists have S11."""
    return re.sub(r"^S?(\d+(-\d+)*)$", r"(\1)", name, flags=re.I)


def shown(spot):
    """What people call this spot: the code on the flag, or its number until it hangs."""
    return spot.get("code") or numbered(spot["name"])


def stage_of(course):
    """D1-TD is on stage D1. A course without a stage gives an empty text."""
    return course.split("-", 1)[0] if "-" in course else ""


def read_table(path, needed):
    path = Path(path)
    if not path.exists():
        sys.exit(f"There is no file called {path}.")
    try:
        head = path.read_text(encoding="utf-8-sig").partition("\n")[0]
    except UnicodeDecodeError:
        sys.exit(f"{path.name} is not a list of flags. Nothing was changed.")
    comma = ";" if head.count(";") > head.count(",") else ","
    with open(path, encoding="utf-8-sig", newline="") as f:
        lines = list(f)
    if list(csv.reader([*lines, "end"], delimiter=comma))[-1] != ["end"]:  # our extra line became part of a note, so the last flags did too
        sys.exit(f'{path.name}: a quote (") is never closed. Nothing was changed.')
    reader, rows, start = csv.reader(lines, delimiter=comma), [], 2
    columns = [c.strip().lower() for c in next(reader, [])]
    for cells in reader:
        row = dict.fromkeys(filter(None, columns), "")
        for i, cell in enumerate(c.strip() for c in cells):
            if i < len(columns) and columns[i]:
                row[columns[i]] = cell
            elif cell:  # often a comma in a note without quotes
                sys.exit(f"{path.name}, line {start}: '{cell}' is in a column that has no name. Nothing was changed.")
        rows.append((start, row))
        start = reader.line_num + 1
    missing = [c for c in needed if c not in columns]
    if missing:
        sys.exit(f"{path.name} has no column called {', '.join(missing)}.")
    return columns, [(n, r) for n, r in rows if any(r.values())]


def read_spots(path, quiet=False, no_place=None):
    columns, rows = read_table(path, ["name", "lat", "lon"])
    spots, names, ids, codes = [], {}, set(), {}
    for line, r in rows:
        where = f"{Path(path).name}, line {line}"
        if no_place is not None and not r["lat"] and not r["lon"]:
            no_place.append(r)  # a new flag from a phone that had no GPS
            continue
        try:
            r["_lat"], r["_lon"] = number(r["lat"]), number(r["lon"])
        except ValueError:
            sys.exit(f"{where}: lat or lon is missing or is not a number.")
        if not (48.9 < r["_lat"] < 55 and 14 < r["_lon"] < 24.3):
            sys.exit(f"{where}: this position is outside Poland. Are lat and lon swapped?")
        if not r["name"]:
            sys.exit(f"{where}: the spot has no name.")
        if r["name"].upper() in names:
            sys.exit(f"{where}: the name {r['name']} is used twice.")
        r["kind"] = r.get("kind", "").lower() or "flag"
        if r["kind"] not in KINDS:
            sys.exit(f"{where}: unknown kind '{r['kind']}'. Use flag, start, finish or bend.")
        r["id"] = r.get("id") or new_id()
        if r["id"] in ids:
            sys.exit(f"{where}: the id {r['id']} is used twice.")
        code = r.get("code", "").upper()
        if code and code in codes and not quiet:
            print(f"Warning: {numbered(codes[code])} and {numbered(r['name'])} both have the code {code}.")
        codes.setdefault(code, r["name"])
        names[r["name"].upper()] = r
        ids.add(r["id"])
        spots.append(r)
    return columns, spots


def swap_in(path, data):
    """Write a new file, wait until it is really on the disk, and only then swap it with the old one.

    Without the waiting, the file could be empty after the power goes.
    """
    new = path.with_name(path.name + ".new")
    with open(new, "wb") as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())
    for wait in (.05, .1, .2, .4, .8, None):
        try:
            return new.replace(path)
        except PermissionError:  # a virus scanner looks at new files for a moment
            if wait is None:
                raise
            time.sleep(wait)


def save_spots(path, columns, spots, copy_old=True):
    """Keep a copy of the old list, then swap in the new one."""
    path = Path(path)
    columns = FIELDS + [c for c in columns if c and c not in FIELDS]
    comma = ","
    if path.exists():  # Polish Excel uses semicolons, so keep what the file had
        with path.open(encoding="utf-8-sig") as f:
            head = f.readline()
        comma = ";" if head.count(";") > head.count(",") else ","
    text = io.StringIO(newline="")
    w = csv.DictWriter(text, columns, delimiter=comma, extrasaction="ignore", restval="")
    w.writeheader()
    w.writerows(spots)
    if path.exists() and copy_old:
        copy = path.with_name(f"{path.stem}-before-{datetime.now():%Y%m%d-%H%M%S-%f}{path.suffix}")
        copy.write_bytes(path.read_bytes())
        print(f"Your old list is kept as {copy.name}")
    swap_in(path, text.getvalue().encode("utf-8-sig"))


def no_ids(path):
    columns, rows = read_table(path, ["name", "lat", "lon"])
    return "id" not in columns or any(not r.get("id") for _, r in rows)


def load_spots(path):
    """Read your list. The first time, give every spot its hidden id and save it."""
    columns, spots = read_spots(path)
    if spots and no_ids(path):
        save_spots(path, columns, spots)
    return columns, spots


def read_courses(path, spots, strict=True):
    _, rows = read_table(path, ["course", "spot", "role"])
    by_name = {s["name"].upper(): s for s in spots}
    courses = {}
    for line, r in rows:
        where = f"{Path(path).name}, line {line}"
        spot = by_name.get(r["spot"].upper())
        if not r["course"]:
            sys.exit(f"{where}: the course is missing.")
        if not spot:
            sys.exit(f"{where}: there is no spot called '{r['spot']}'.")
        role = r["role"].upper()
        if spot["kind"] != "flag":
            role = spot["kind"]
        elif role not in ROLES and strict:
            sys.exit(f"{where}: {spot['name']} needs a role: PK, PS or PM.")
        course = courses.setdefault(r["course"].upper(), [])
        if role in ROLES and any(s is spot for s, _, _ in course):
            sys.exit(f"{where}: {spot['name']} is already on course {r['course'].upper()}.")
        course.append((spot, role, r.get("near", "").upper()))
    for name, course in courses.items() if strict else ():
        controls = {s["name"].upper() for s, role, _ in course if role == "PK"}
        for spot, role, near in course:
            if role in ("PS", "PM") and near not in controls:
                sys.exit(f"Course {name}: {role} {spot['name']} needs the name of its PK in the column 'near'.")
    return courses


# ---------- Mapper ----------

COLORS = [("Lampion flags", .2, 1, 0, .8, 0, 1), ("Lampion start, finish, bend", 0, 1, 1, .9, 0, 0)]
UNIT = 360  # letter grid on the map, in 1/1000 mm


def symbol(i, name, color, text=""):
    def element(s, o):
        return f"<element>{s}{o}</element>"
    parts = [element(f'<symbol type="1" code=""><point_symbol inner_radius="1100" inner_color="-1" outer_width="250" outer_color="{color}" elements="0"/></symbol>',
                     '<object type="0"><coords count="1">0 0;</coords></object>')]
    for pts in strokes(text, 1900, UNIT):
        coords = "".join(f"{round(x)} {round(y)};" for x, y in pts)
        parts.append(element(f'<symbol type="2" code=""><line_symbol color="{color}" line_width="320" minimum_length="0" join_style="1" cap_style="1" start_offset="0" end_offset="0" dash_length="4000" break_length="1000" dashes_in_group="1" in_group_break_length="500" end_length="0"><borders/></line_symbol></symbol>',
                             f'<object type="1"><coords count="{len(pts)}">{coords}</coords><pattern rotation="0"><coord x="0" y="0"/></pattern></object>'))
    return (f'<symbol type="1" id="{i}" code="900.{i + 1}" name={quoteattr(name)}><description></description>'
            f'<point_symbol inner_radius="250" inner_color="{color}" outer_width="250" outer_color="-1" elements="{len(parts)}">{"".join(parts)}</point_symbol></symbol>')


def to_mapper(a):
    _, spots = load_spots(a.spots)
    if not spots:
        sys.exit("There are no spots in this file.")
    to_pl = Transformer.from_crs(WGS84, EPSG, always_xy=True)
    lat0, lon0 = (sum(s[k] for s in spots) / len(spots) for k in ("_lat", "_lon"))
    e0, n0 = to_pl.transform(lon0, lat0)
    conv = Proj(f"EPSG:{EPSG}").get_factors(lon0, lat0).meridian_convergence
    k = 1_000_000 / a.scale
    symbols, objects = [], []
    for i, s in enumerate(spots):
        e, n = to_pl.transform(s["_lon"], s["_lat"])
        text = shown(s)
        tags = {"lampion_id": s["id"], "name": s["name"], "kind": s["kind"], "code": s.get("code"), "note": s.get("note")}
        tags = "".join(f"<t k={quoteattr(t)}>{escape(v)}</t>" for t, v in tags.items() if v)
        symbols.append(symbol(i, f"Lampion {text}", 0 if s["kind"] == "flag" else 1, text))
        objects.append(f'<object type="0" symbol="{i}"><tags>{tags}</tags><coords count="1">{round((e - e0) * k)} {round((n0 - n) * k)};</coords></object>')
    colors = "".join(f'<color priority="{p}" name="{nm}" c="{c}" m="{m}" y="{y}" k="0" opacity="1"><cmyk method="custom"/><rgb method="custom" r="{r}" g="{g}" b="{b}"/></color>'
                     for p, (nm, c, m, y, r, g, b) in enumerate(COLORS))
    nl = "\n"
    Path(a.output).write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<map xmlns="http://openorienteering.org/apps/mapper/xml/v2" version="9">
<notes></notes>
<georeferencing scale="{a.scale}" auxiliary_scale_factor="1" declination="{conv:.2f}" grivation="0"><projected_crs id="EPSG"><spec language="PROJ.4">+init=epsg:{EPSG}</spec><parameter>{EPSG}</parameter><ref_point x="{e0:.3f}" y="{n0:.3f}"/></projected_crs><geographic_crs id="Geographic coordinates"><spec language="PROJ.4">+proj=latlong +datum=WGS84</spec><ref_point_deg lat="{lat0:.8f}" lon="{lon0:.8f}"/></geographic_crs></georeferencing>
<colors count="{len(COLORS)}">{colors}</colors>
<barrier version="6" required="0.6.0">
<symbols count="{len(symbols)}">
{nl.join(symbols)}
</symbols>
<parts count="1" current="0">
<part name="Flags"><objects count="{len(objects)}">
{nl.join(objects)}
</objects></part>
</parts>
<templates count="0" first_front_template="0"><defaults use_meters_per_pixel="true" meters_per_pixel="0" dpi="0" scale="0"/></templates>
</barrier>
</map>
""", encoding="utf-8")
    print(f"{len(spots)} spots written to {a.output}")


def read_omap(path):
    """Every Lampion object in a Mapper file, with its position in WGS84."""
    path = Path(path)
    if not path.exists():
        sys.exit(f"There is no file called {path}.")
    try:
        root = ET.parse(path).getroot()
    except ET.ParseError:
        sys.exit(f"{path.name} is not an .omap or .xmap file. Save it in Mapper as .omap first.")
    for el in root.iter():
        el.tag = el.tag.split("}")[-1]
    geo = root.find("georeferencing")
    crs = geo.find("projected_crs") if geo is not None else None
    ref = crs.find("ref_point") if crs is not None else None
    spec = (crs.findtext("spec") or "").strip() if crs is not None else ""
    if ref is None or not spec:
        sys.exit("This map is not georeferenced, so Lampion can't tell where the flags are.")
    found = re.search(r"epsg:(\d+)", spec, re.I)
    to_wgs = Transformer.from_crs(CRS.from_epsg(int(found[1])) if found else CRS.from_user_input(spec), WGS84, always_xy=True)
    scale = int(geo.get("scale")) * float(geo.get("grid_scale_factor", 1)) / 1_000_000
    turn = math.radians(float(geo.get("grivation", 0)))
    e0, n0 = float(ref.get("x")), float(ref.get("y"))
    own = geo.find("ref_point")  # the matching point on the paper, in mm
    x0, y0 = (float(own.get("x")) * 1000, float(own.get("y")) * 1000) if own is not None else (0, 0)
    ours = {s.get("id") for s in root.iter("symbol") if s.get("id") and (s.get("name") or "").startswith("Lampion ")}
    result = []
    for part in root.iter("part"):
        for o in part.iter("object"):
            tags = {t.get("k"): (t.text or "").strip() for t in o.iter("t")}
            in_flags = part.get("name", "").strip().lower() == "flags"
            if o.get("type") != "0" or not (tags.get("lampion_id") or o.get("symbol") in ours or in_flags):
                continue
            coords = o.find("coords")
            x, y = (int(v) for v in re.findall(r"-?\d+", coords.text or "")[:2])
            x, y = (x - x0) * scale, -(y - y0) * scale
            e = e0 + x * math.cos(turn) + y * math.sin(turn)
            n = n0 - x * math.sin(turn) + y * math.cos(turn)
            lon, lat = to_wgs.transform(e, n)
            result.append(dict(tags=tags, lat=lat, lon=lon))
    return result


def metres(lat1, lon1, lat2, lon2):
    return EARTH.inv(lon1, lat1, lon2, lat2)[2]


def next_name(spots):
    found = (re.fullmatch(r"S?(\d+)", s["name"], re.I) for s in spots)
    return str(1 + max((int(m[1]) for m in found if m), default=0))


def from_mapper(a):
    found = read_omap(a.omap)
    if not found:
        sys.exit("There are no Lampion flags in this map. Nothing was changed.")
    columns, spots = read_spots(a.spots) if Path(a.spots).exists() else (FIELDS, [])
    by_id = {s["id"]: s for s in spots}
    groups, new = {}, []
    for f in found:
        groups.setdefault(f["tags"].get("lampion_id", ""), []).append(f)
    new += groups.pop("", [])
    doubled = sum(len(c) > 1 for c in groups.values())
    if doubled > 2 and doubled > len(groups) / 2:
        sys.exit("Most flags are in this map twice, so it was probably imported twice.\n"
                 "In Mapper, delete the old set of flags, save, and try again. Nothing was changed.")
    moved = same = 0
    for key, copies in groups.items():
        spot = by_id.get(key)
        if spot is None:  # made by Lampion, but not in this list
            tags = copies[0]["tags"]
            wanted = tags.get("name") or next_name(spots)
            name = wanted if wanted.upper() not in {s["name"].upper() for s in spots} else next_name(spots)
            spots.append(dict(id=key, name=name, code=tags.get("code", ""), kind=tags.get("kind", "flag"),
                              note=tags.get("note", ""), status="planned", lat=f"{copies[0]['lat']:.7f}", lon=f"{copies[0]['lon']:.7f}"))
            print(f"{numbered(name)}: was in the map but not in your list, added")
            new += copies[1:]
            continue
        # Copy and paste in Mapper also copies the id. The nearest one is the original.
        copies.sort(key=lambda f: metres(spot["_lat"], spot["_lon"], f["lat"], f["lon"]))
        f = copies[0]
        for extra in copies[1:]:
            if metres(f["lat"], f["lon"], extra["lat"], extra["lon"]) < 1:
                print(f"{shown(spot)}: is in the map twice at the same place, counted once")
            else:
                new.append(extra)
        gap = metres(spot["_lat"], spot["_lon"], f["lat"], f["lon"])
        if f["tags"].get("note") and f["tags"]["note"] != spot.get("note"):
            spot["note"] = f["tags"]["note"]
            print(f"{shown(spot)}: new note")
        if gap < .2:
            same += 1
        else:
            moved += 1
            spot["lat"], spot["lon"] = f"{f['lat']:.7f}", f"{f['lon']:.7f}"
            print(f"{shown(spot)}: moved {gap:.0f} m" if gap >= 1 else f"{shown(spot)}: moved less than 1 m")
            if spot.get("status", "").lower() == "hung":
                print(f"  Warning: {shown(spot)} is already hung. This changes the planned place only.")
    for f in new:
        name = next_name(spots)
        note = f["tags"].get("note", "") if not f["tags"].get("lampion_id") else ""
        spots.append(dict(id=new_id(), name=name, kind="flag", status="planned", note=note,
                          lat=f"{f['lat']:.7f}", lon=f"{f['lon']:.7f}"))
        print(f"{numbered(name)}: new spot")
    for key, spot in by_id.items():
        if key not in groups:
            print(f"{shown(spot)}: is not in the map. It stays in your list; delete the row yourself if you don't need it.")
    if any("," in s["lat"] for s in by_id.values()):  # keep decimal commas from Polish Excel
        for s in spots:
            s["lat"], s["lon"] = s["lat"].replace(".", ","), s["lon"].replace(".", ",")
    save_spots(a.spots, columns, spots)
    print(f"{same} unchanged, {moved} moved, {len(new)} new. Saved in {a.spots}")


# ---------- courses ----------

def pick(courses, name):
    if name.upper() not in courses:
        sys.exit(f"There is no course {name}. Courses in the file: {', '.join(courses)}.")
    return courses[name.upper()]


def measure(name, course, spots, scale=10000, night=False, climb=None, near=100):
    """Length, time limit, decoys and flags that hang too close, for one course."""
    line = [(s, role) for s, role, _ in course if role not in ("PS", "PM")]
    controls = [s for s, role in line if role == "PK"]
    length = sum(metres(p["_lat"], p["_lon"], q["_lat"], q["_lon"]) for (p, _), (q, _) in zip(line, line[1:]))
    kinds = [role for _, role in line]
    result = dict(length=length, controls=controls, decoys=[], nearby=[], problems=[],
                  per_km=None, basic=None, late=None)
    if not kinds or kinds[0] != "start" or kinds[-1] != "finish":
        result["problems"].append("The course should begin with a start and end with a finish, or the length is too short.")
    group = next((w for w in re.split(r"[^A-Z]+", name.upper()) if w in MINUTES), None)
    if group:
        result["per_km"] = MINUTES[group][night]
        result["basic"] = math.ceil(round(length / 1000 * result["per_km"] + len(controls) + (climb or 0) / 10, 6))
        result["late"] = math.ceil(result["basic"] / 4)
    by_name = {s["name"].upper(): s for s in controls}
    used = {s["id"] for s, _, _ in course}
    for s, role, pk in course:
        if role in MIN_MM:
            if pk not in by_name:
                result["problems"].append(f"{role} {shown(s)} needs a PK on this course.")
                continue
            gap = metres(s["_lat"], s["_lon"], by_name[pk]["_lat"], by_name[pk]["_lon"])
            least = MIN_MM[role] * scale / 1000
            result["decoys"].append(dict(spot=s, role=role, near=by_name[pk], gap=gap, least=least))
    for s in spots:
        if s["kind"] == "flag" and s["id"] not in used:
            for c in controls:
                gap = metres(s["_lat"], s["_lon"], c["_lat"], c["_lon"])
                if gap <= near:
                    result["nearby"].append(dict(spot=s, near=c, gap=gap))
    return result


def suggest(course, spots, scale=10000):
    """Flags that may be decoys: each one near a PK and not on this course, with its nearest PK.

    The role is PM where a PM may hang, PS where only a PS may, and empty if it is too close for both."""
    nearest = {}
    for d in measure("", course, spots, scale, near=NEAR_MM * scale / 1000)["nearby"]:
        other = nearest.get(d["spot"]["id"])
        if not other or d["gap"] < other["gap"]:
            nearest[d["spot"]["id"]] = d
    return [dict(d, role=next((r for r in ("PM", "PS") if d["gap"] >= MIN_MM[r] * scale / 1000), "")) for d in nearest.values()]


def course_info(a):
    _, spots = load_spots(a.spots)
    courses = read_courses(a.courses, spots)
    if a.climb is not None and not a.course:
        sys.exit("Climb is different for each course, so use --climb together with --course.")
    chosen = {a.course.upper(): pick(courses, a.course)} if a.course else courses
    for name, course in chosen.items():
        m = measure(name, course, spots, a.scale, a.night, a.climb, a.near)
        print(f"\nCourse {name}: {m['length'] / 1000:.2f} km, {len(m['controls'])} PK")
        for text in m["problems"]:
            print(f"  Warning: {text}")
        for i, s in enumerate(m["controls"], 1):
            print(f"  {i}. {shown(s)}")
        if m["basic"] is not None:
            print(f"  Suggested time limit ({'night' if a.night else 'day'}): {m['basic']} + {m['late']} min")
            print(f"    {m['per_km']} min per km, 1 min per PK" + (f", {a.climb:g} m of climb" if a.climb is not None else ". Climb is NOT included, add it with --climb"))
            print("    Add time yourself for tasks, a difficult map or bad weather.")
        else:
            print("  No time limit: the course name needs a KInO category, such as TZ or E1-TZ.")
        for d in m["decoys"]:
            short = f"  TOO CLOSE: needs at least {d['least']:.0f} m" if d["gap"] < d["least"] else ""
            print(f"  {d['role']} {shown(d['spot'])} is {d['gap']:.0f} m from {shown(d['near'])}{short}")
        for d in m["nearby"]:
            print(f"  Check: {shown(d['spot'])} is not on this course but hangs {d['gap']:.0f} m from {shown(d['near'])}. PS, PM or fine?")


# ---------- CorelDRAW ----------

def image_size(path):
    if not path.exists():
        sys.exit(f"There is no file called {path}.")
    d = path.read_bytes()
    if d[:8] == b"\x89PNG\r\n\x1a\n":
        return (*struct.unpack(">II", d[16:24]), "image/png", d)
    if d[:2] == b"\xff\xd8":
        i = 2
        while i < len(d) - 9:
            marker, length = d[i + 1], struct.unpack(">H", d[i + 2:i + 4])[0]
            if 0xC0 <= marker <= 0xCF and marker not in (0xC4, 0xC8, 0xCC):
                h, w = struct.unpack(">HH", d[i + 5:i + 9])
                return w, h, "image/jpeg", d
            i += 2 + length
    sys.exit("The map image must be a PNG or JPEG file.")


def read_world(image):
    """The six numbers that say where a map image lies in the terrain."""
    ends = {".png": (".pgw", ".pngw"), ".jpg": (".jgw", ".jpgw"), ".jpeg": (".jgw", ".jpegw", ".jpgw")}
    world = [image.with_suffix(e) for e in (*ends.get(image.suffix.lower(), ()), ".wld")]
    world = next((p for p in world if p.exists()), None)
    if not world:
        sys.exit(f"No world file next to {image.name}. Export the map again with the world file option on.")
    return [number(v) for v in world.read_text().split()[:6]]


def roles_of(spot, courses):
    """What a flag is in every course, such as "TZ 3, TU PM"."""
    found = []
    for name, course in courses.items():
        pks = [s["id"] for s, role, _ in course if role == "PK"]
        found += [f"{name} {pks.index(s['id']) + 1 if role == 'PK' else role}" for s, role, _ in course if s is spot and role in ROLES]
    return ", ".join(found)


def paths(text, x, y, step):
    """A text as the drawing part of an svg path, so Corel needs no font."""
    return " ".join("M" + " L".join(f"{px:.2f},{py + y:.2f}" for px, py in pts) for pts in strokes(text, x, step))


def list_beside(spots, courses, x, height):
    """Every flag with its roles, sorted by code, in columns beside the map. Gives the svg and its right edge."""
    flags = sorted((s for s in spots if s["kind"] == "flag"), key=lambda s: [int(p) if p.isdigit() else p for p in re.split(r"(\d+)", shown(s).upper())])
    rows, out, wide = max(8, int(height // 4)), [], lambda texts: max(len(t) for t in texts) * 5.6 * .35 + 3
    for i in range(0, len(flags), rows):
        part = flags[i:i + rows]
        roles = [roles_of(s, courses) or "-" for s in part]
        gap = wide([shown(s) for s in part])
        for k, (s, r) in enumerate(zip(part, roles)):
            out.append(f'<path d="{paths(shown(s), x, k * 4 + 2, .35)} {paths(r, x + gap, k * 4 + 2, .35)}"/>')
        x += gap + wide(roles) + 4
    return "\n".join(out), x


def to_corel(a):
    """The map with one course. Without a course: every flag, or those of one stage, and a list of their roles."""
    _, spots = load_spots(a.spots)
    courses = read_courses(a.courses, spots)
    stage = getattr(a, "stage", None)  # with "all controls": only this stage
    if stage is not None:
        courses = {name.split("-", 1)[-1]: c for name, c in courses.items() if stage_of(name) == stage}
        used = {s["id"] for c in courses.values() for s, _, _ in c}
        spots = [s for s in spots if s["id"] in used]
    course = pick(courses, a.course) if a.course else [(s, s["kind"], "") for s in spots]
    image = Path(a.map)
    w, h, mime, data = image_size(image)
    xa, xd, xb, xe, xc, xf = read_world(image)
    det, mm = xa * xe - xb * xd, math.hypot(xa, xd) * 1000 / a.scale  # mm on paper per pixel
    to_map = Transformer.from_crs(WGS84, a.epsg, always_xy=True)
    groups, outside, count, r = [], [], 0, a.circle / 2
    for s, role, _ in course:
        count += role == "PK"
        if role == "bend" or (role in ("PS", "PM") and not a.answer_key):
            continue
        lat, lon = s["_lat"], s["_lon"]
        x, y = to_map.transform(lon, lat)
        col, row = (xe * (x - xc) - xb * (y - xf)) / det + .5, (xa * (y - xf) - xd * (x - xc)) / det + .5
        if not (0 <= col <= w and 0 <= row <= h):
            outside.append(shown(s))
            continue
        text = str(count) if role == "PK" else role if a.answer_key and role in MIN_MM else ""
        if a.answer_key and role in ROLES:
            text += f" {shown(s)}"
        if role == "flag":
            text = shown(s)
        if a.no_numbers and not a.answer_key:
            text = ""
        if role == "start":
            shape = f'<path d="M0,{-r * 1.2:.2f} L{r * 1.04:.2f},{r * .6:.2f} L{-r * 1.04:.2f},{r * .6:.2f} Z"/>'
        elif role == "finish":
            shape = f'<circle r="{r}"/><circle r="{r * .7:.2f}"/>'
        else:
            shape = f'<circle r="{r}"/>'
        lines = paths(text, r + 1, 0, .5)
        color = {"PS": "#0072ff", "PM": "#e60000"}.get(role, "#c800b4")
        if role == "flag":  # white below the letters, so they can be read on every map
            shape += f'<path stroke="#fff" stroke-width="1.2" d="{lines}"/>'
        groups.append(f'<g id="item-{len(groups) + 1}" stroke="{color}" transform="translate({col * mm:.3f} {row * mm:.3f})">{shape}' + (f'<path d="{lines}"/>' if lines else "") + "</g>")
    if not groups:
        sys.exit("No control is inside the map image. Check the coordinate system of your map and use --epsg.")
    if outside:
        print(f"Warning: outside the map image and left out: {', '.join(outside)}")
    nl, W, H = "\n", w * mm, h * mm
    beside, page, tall = "", W, H
    if not a.course:
        beside, page = list_beside(spots, courses, W + 12, H)
        beside, tall = f'\n<g id="list" fill="none" stroke="#000" stroke-width="0.3" stroke-linecap="round" stroke-linejoin="round">\n{beside}\n</g>', max(H, 36)
    Path(a.output).write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="{page:.3f}mm" height="{tall:.3f}mm" viewBox="0 0 {page:.3f} {tall:.3f}">
<g id="map"><image width="{W:.3f}" height="{H:.3f}" preserveAspectRatio="none" xlink:href="data:{mime};base64,{base64.b64encode(data).decode()}"/></g>
<g id="controls" fill="none" stroke-width="0.35" stroke-linecap="round" stroke-linejoin="round">
{nl.join(groups)}
</g>{beside}
</svg>
""", encoding="utf-8")
    kind = ("every flag with its roles, keep it secret" if not a.course else
            "ANSWER KEY, keep it secret" if a.answer_key else "map for participants, no codes or decoys")
    print(f"{'Course ' + a.course.upper() if a.course else 'All controls'}: {len(groups)} items written to {a.output} ({kind})")


# ---------- phone ----------

def best_fit(rows, values):
    """The numbers k that make sum(row * k) closest to each value (least squares)."""
    size = [max(abs(row[i]) for row in rows) or 1 for i in range(len(rows[0]))]  # keeps the sums accurate
    rows = [[v / s for v, s in zip(row, size)] for row in rows]
    n = range(len(size))
    m = [[sum(r[i] * r[j] for r in rows) for j in n] + [sum(r[i] * v for r, v in zip(rows, values))] for i in n]
    for i in n:
        top = max(range(i, len(m)), key=lambda k: abs(m[k][i]))
        m[i], m[top] = m[top], m[i]
        m[i] = [v / m[i][i] for v in m[i]]
        for k in n:
            if k != i:
                m[k] = [a - m[k][i] * b for a, b in zip(m[k], m[i])]
    return [m[i][-1] / size[i] for i in n]


def pack_map(path, epsg=EPSG, longest=4000):
    """The map as a JPEG and four numbers per axis, so nobody else needs map maths."""
    try:
        from PIL import Image
    except ImportError:
        sys.exit("Install the packages first: pip install -r tools/requirements.txt")
    path = Path(path)
    image_size(path)
    xa, xd, xb, xe, xc, xf = read_world(path)
    Image.MAX_IMAGE_PIXELS = None  # large map exports are normal here
    picture = Image.open(path)
    w, h = picture.size
    to_wgs = Transformer.from_crs(epsg, WGS84, always_xy=True)

    def place(col, row):
        return to_wgs.transform(xa * (col - .5) + xb * (row - .5) + xc, xd * (col - .5) + xe * (row - .5) + xf)
    lon0, lat0 = place(w / 2, h / 2)
    if not (48.9 < lat0 < 55 and 14 < lon0 < 24.3):
        sys.exit("This map is not in Poland. Check the coordinate system of your map and use --epsg.")
    shrink = min(1, longest / max(w, h))
    if shrink < 1:
        picture = picture.resize((round(w * shrink), round(h * shrink)), Image.LANCZOS)
    pw, ph = picture.size
    grid = [(w * i / 8, h * j / 8) for i in range(9) for j in range(9)]
    d = [(lon - lon0, lat - lat0) for lon, lat in (place(*p) for p in grid)]
    terms = [(1, x, y, x * y) for x, y in d]
    pixels = [(x * pw / w, y * ph / h) for x, y in grid]
    metre = math.hypot(xa, xd) * w / pw
    fit = [best_fit(terms, [p[axis] for p in pixels]) for axis in (0, 1)]
    worst = max(math.hypot(*(sum(t * k for t, k in zip(row, fit[axis])) - p[axis] for axis in (0, 1)))
                for row, p in zip(terms, pixels)) * metre
    if worst > 3:
        sys.exit(f"The position would be up to {worst:.0f} m wrong at the edges. Export a smaller part of the map.")
    if picture.mode in ("RGBA", "LA", "P"):
        picture = picture.convert("RGBA")
        white = Image.new("RGBA", picture.size, "white")
        picture = Image.alpha_composite(white, picture)
    out = io.BytesIO()
    picture.convert("RGB").save(out, "JPEG", quality=88)
    return dict(lampion_map=1, name=path.stem, width=pw, height=ph, metres_per_pixel=round(metre, 4), lat0=lat0, lon0=lon0,
                  x=fit[0], y=fit[1], jpeg=base64.b64encode(out.getvalue()).decode())


def to_phone(a):
    m = pack_map(a.map, a.epsg, a.pixels)
    m["name"] = getattr(a, "name", None) or m["name"]  # the phone shows it as the name of the event
    if getattr(a, "event", None):  # a name can change, the id never does
        m["event"] = a.event
        m["seen"] = getattr(a, "seen", {})  # which changes are in this list, so nobody has to guess later
    if getattr(a, "flags", None):  # the list travels in the same file, so nobody forgets it or mixes two events
        m["spots"] = Path(a.flags).read_text(encoding="utf-8-sig")
    Path(a.output).write_text(json.dumps(m), encoding="utf-8")
    print(f"{a.output}: {m['width']} x {m['height']} pixels, {m['metres_per_pixel']:.2f} m per pixel, {Path(a.output).stat().st_size / 1e6:.1f} MB")


HANG = ("code", "status", "hung_lat", "hung_lon", "accuracy", "hung_at", "hung_by")
MOVED = ("moved_lat", "moved_lon")  # where someone put the flag on the phone's map, only in lists from phones
TAKEN = "taken_back"  # when the hangings were that someone took back with "Not hung", only in lists from phones
SENT = ("sent_by", "sent_at", "sent_from", "event_id", "changes")  # who sent a list, when, from which phone, of which event, and its log for sync.py
SAME_FLAG = 25  # metres: a new flag this close to one that is not hung is suspicious


def moved_place(s, phone):
    """The new place of a flag that was moved on a phone, or None."""
    lat, lon = (s.get(c, "") for c in MOVED)
    if not lat and not lon:
        return None
    try:
        place = number(lat), number(lon)
        if 48.9 < place[0] < 55 and 14 < place[1] < 24.3:
            return place
    except ValueError:
        pass
    print(f"{shown(s)}: {phone} moved it, but the new place can't be read. It was not moved.")
    return None


def places(spot, rows):
    """Where this flag may belong now. More than one answer means a person must choose.

    Each phone also sends the planned place it started from. So a flag that was moved on
    the laptop in the meantime is noticed and never moved back silently.
    """
    now = spot["_lat"], spot["_lon"]
    found, plan_is_old = [], True
    for phone, s in rows:
        new = moved_place(s, phone)
        if new is None or metres(*now, *new) < .5:
            continue
        if metres(*now, s["_lat"], s["_lon"]) > .5:
            plan_is_old = False  # the laptop has moved it too
        if all(metres(*new, *p) > 1 for _, p in found):
            found.append((phone, new))
    return found if plan_is_old else [("your list", now), *found]


def combine(a):
    """Join the lists from several phones: what was hung, new flags and flags moved on the map."""
    for p in (a.spots, *a.phones):
        if no_ids(p):
            sys.exit(f"{Path(p).name} has spots without a hidden id, so they can't be matched safely. Nothing was changed.")
    columns, spots = read_spots(a.spots, quiet=True)
    by_id = {s["id"]: s for s in spots}
    lists, records = [], {}
    for i, p in enumerate(a.phones):
        lost = []
        cols, rows = read_spots(p, quiet=True, no_place=lost)
        columns += [c for c in cols if c not in columns and c not in (*MOVED, TAKEN, *SENT)]
        by, at, phone = ((rows or lost or [{}])[0].get(c, "") for c in SENT[:3])
        lists.append((at, phone or i, by or Path(p).stem, rows, lost))
    names, phones = {}, []
    for at, phone, by, rows, lost in sorted(lists, key=lambda x: x[0]):  # the newest list of a phone comes last
        again, name, n = phone in names, by, 2
        while not again and name in names.values():  # two people called Kuba
            name, n = f"{by} ({n})", n + 1
        name = names.setdefault(phone, name)
        if at:
            print(f"{name}, sent {at[:16].replace('T', ' ')}" + (". This is a newer list from the same phone, so it counts where they differ." if again else ""))
        for s in lost:
            print(f"NO POSITION: {shown(s)}, code {s.get('code') or '(none)'}, from {name}. It was not added. Note: {s.get('note') or 'none'}. Add it on the map by hand.")
        phones.append((name, rows))

    def done(s):
        return s.get("status", "").lower() in ("hung", "collected")
    updated, taken = set(), {}
    for phone, rows in phones:
        for s in rows:
            for time in filter(None, s.get(TAKEN, "").split("|")):
                taken[s["id"], time] = phone
    for s in [*spots, *(s for _, rows in phones for s in rows)]:
        phone = done(s) and taken.get((s["id"], s.get("hung_at")))
        if phone:  # exactly this hanging was a mistake, one by someone else stays
            if s is by_id.get(s["id"]):
                print(f"{numbered(s['name'])}: not hung after all, says {phone}. It had the code {s['code'] or '(none)'}.")
                updated.add(s["id"])
            s.update(dict.fromkeys(HANG, ""), status="planned")
    for s in spots:
        if done(s):
            records[s["id"]] = [("your list", s)]
    people = {n.casefold(): n for s in spots for n in (s.get("hung_by"), s.get("person")) if n}
    for phone, rows in phones:
        if rows and rows[0].get("event_id") and rows[0]["event_id"] == getattr(a, "event", None):
            continue  # it says itself that it is ours, for example with only new flags
        if spots and rows and not any(s["id"] in by_id for s in rows):
            sys.exit(f"{phone} has no flag in common with your list, so it belongs to another event. Nothing was changed.")
    added, fresh = 0, []
    for phone, rows in phones:
        for s in rows:
            for c in ("person", "hung_by"):  # "kuba " and "Kuba" are the same person
                n = " ".join(s.get(c, "").split())
                if n and n.casefold() not in people:
                    people[n.casefold()] = n
                    print(f"New person: {n} (from {phone}). If this is someone already on your list, correct the name.")
                s[c] = people.get(n.casefold(), "")
            if s["id"] not in by_id and not done(s):
                print(f"{shown(s)}: skipped. It is on {phone}, but not on your list any more, and it was not hung.")
                continue
            if s["id"] not in by_id:
                taken = {x["name"].upper() for x in spots}
                old, n = s["name"], 2
                while s["name"].upper() in taken:
                    s["name"] = f"{old}-{n}"
                    n += 1
                print(f"{shown(s)}: new flag from {phone}" + (f" (was {old})" if s["name"] != old else ""))
                by_id[s["id"]] = s
                spots.append(s)
                fresh.append((phone, s))
                added += 1
            if done(s):
                records[s["id"]] = [r for r in records.get(s["id"], []) if r[0] != phone] + [(phone, s)]
            elif s.get("note") and s["note"] != by_id[s["id"]].get("note"):
                print(f"{shown(s)}: note from {phone}, not hung yet: {s['note']}")
    for key, found in records.items():
        spot, choices = by_id[key], []
        for phone, s in found:
            value = tuple(s.get(c, "") for c in HANG)
            same = next((c for c in choices if (c[1][0].upper(), c[1][2:6]) == (value[0].upper(), value[2:6])), None)
            if same is None:
                choices.append([phone, value])
            else:
                status = "collected" if "collected" in (value[1].lower(), same[1][1].lower()) else value[1]
                same[1] = (*same[1][:1], status, *same[1][2:6], same[1][6] or value[6])
        pick_ = 0
        answers = getattr(a, "answers", None)  # used by the desktop window
        if len(choices) > 1 and answers is not None:
            if key not in answers:
                a.conflicts.append(dict(id=key, name=shown(spot), lat=spot["_lat"], lon=spot["_lon"], choices=[
                    dict(list=p, code=v[0], status=v[1], time=v[5], by=v[6]) for p, v in choices]))
                continue
            pick_ = int(answers[key])
            a.decided.append(dict(part=f"spot/{key}/+hung", answers=[dict(by=p, at=v[5], value=list(v)) for p, v in choices]))
        elif len(choices) > 1:
            print(f"\n{shown(spot)} is different on {len(choices)} lists:")
            for i, (phone, v) in enumerate(choices, 1):
                print(f"  {i}. {phone}: code {v[0] or '(none)'}, {v[1]}{' by ' + v[6] if v[6] else ''}, {v[5] or 'no time'}")
            answer = ""
            while not (answer.isdigit() and 1 <= int(answer) <= len(choices)):
                try:
                    answer = input("Which one is right? Type its number: ").strip()
                except (EOFError, KeyboardInterrupt):
                    sys.exit("\nStopped. Nothing was changed.")
            pick_ = int(answer) - 1
        value = choices[pick_][1]
        if tuple(spot.get(c, "") for c in HANG) != value:
            spot.update(zip(HANG, value))
            updated.add(key)
        for phone, s in found:  # the phone only adds to a note, so one that differs was changed here: keep both
            mine, theirs = spot.get("note", ""), s.get("note", "")
            if theirs in mine:
                continue
            have = mine.split("; ") if mine else []
            spot["note"] = "; ".join(have + [x for x in theirs.split("; ") if x not in have])
            updated.add(key)
            if mine not in theirs:
                print(f"{shown(spot)}: {phone} has another note. Both are kept: {spot['note']}")
    moves = []
    for s in spots:
        options = places(s, list({phone: r for phone, rows in phones for r in rows if r["id"] == s["id"]}.items()))
        if not options:
            continue
        texts = [f"{p}: where it is now" if p == "your list" else
                 f"{p}: {metres(s['_lat'], s['_lon'], *new):.0f} m from where it is now" for p, new in options]
        pick_, answers = 0, getattr(a, "answers", None)
        if len(options) > 1 and answers is not None:
            key = s["id"] + "@place"
            if key not in answers:
                a.conflicts.append(dict(id=key, name=f"{shown(s)}, its place", lat=s["_lat"], lon=s["_lon"], choices=[
                    dict(text=t, lat=new[0], lon=new[1]) for t, (_, new) in zip(texts, options)]))
                continue
            pick_ = int(answers[key])
            a.decided.append(dict(part=f"spot/{s['id']}/+place", answers=[
                dict(by=p, at="", value=[s["lat"], s["lon"]] if p == "your list" else [f"{v:.7f}" for v in new]) for p, new in options]))
        elif len(options) > 1:
            print(f"\n{shown(s)} was moved to different places:")
            for i, t in enumerate(texts, 1):
                print(f"  {i}. {t}")
            answer = ""
            while not (answer.isdigit() and 1 <= int(answer) <= len(options)):
                try:
                    answer = input("Which one is right? Type its number: ").strip()
                except (EOFError, KeyboardInterrupt):
                    sys.exit("\nStopped. Nothing was changed.")
            pick_ = int(answer) - 1
        phone, new = options[pick_]
        if phone != "your list":
            moves.append(f"{shown(s)}: moved {metres(s['_lat'], s['_lon'], *new):.0f} m on the map by {phone}")
            s["_lat"], s["_lon"] = new
            s["lat"], s["lon"] = (f"{v:.7f}" for v in new)
            if getattr(a, "moved", None) is not None:  # for the desktop window
                a.moved[s["id"]] = phone, ""
    if getattr(a, "conflicts", None):
        return
    save_spots(a.spots, columns, spots)
    if moves:
        print("\n".join(moves) + "\nIf a map with these flags is already printed, check them on it.")
    print(f"{len(updated)} updated, {added} new.")
    look_over(spots, fresh)


def look_over(spots, fresh):
    """What a person should check after combining. fresh: new flags, each with the phone it came from."""
    def done(s):
        return s.get("status", "").lower() in ("hung", "collected")
    codes = {}
    for s in spots:
        if s.get("code"):
            codes.setdefault(s["code"].upper(), []).append(numbered(s["name"]))
    for code, names in codes.items():
        if len(names) > 1:
            print(f"Warning: the code {code} is on {' and '.join(names)}.")
    for phone, s in fresh:
        close = [(metres(s["_lat"], s["_lon"], p["_lat"], p["_lon"]), shown(p)) for p in spots if p["kind"] == "flag" and not done(p)]
        if close and min(close)[0] <= SAME_FLAG:
            print(f"Check: the new flag {shown(s)} from {phone} hangs {min(close)[0]:.0f} m from {min(close)[1]}, which is not marked as hung. Is it the same flag?")
    missing = [shown(s) for s in spots if s["kind"] == "flag" and not done(s)]
    print(f"NOT hung yet: {', '.join(missing)}" if missing else "Every flag is hung.")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="command", required=True)

    def command(name, run, text):
        c = sub.add_parser(name, help=text, description=text)
        c.set_defaults(run=run)
        c.add_argument("--scale", type=int, default=10000, help="map scale, e.g. 10000 or 15000")
        return c

    c = command("to-mapper", to_mapper, "Make an .omap file with one movable object per spot.")
    c.add_argument("spots"); c.add_argument("output")
    c = command("from-mapper", from_mapper, "Read moved and new flags back from a Mapper file.")
    c.add_argument("omap"); c.add_argument("spots")
    c = command("course", course_info, "Show the length, time limit and decoys of each course.")
    c.add_argument("spots"); c.add_argument("courses")
    c.add_argument("--course"); c.add_argument("--climb", type=float, help="metres of climb")
    c.add_argument("--night", action="store_true")
    c.add_argument("--near", type=float, default=100, help="report other flags within this many metres of a PK")
    c = command("to-corel", to_corel, "Put a course on top of your map image, as an .svg.")
    c.add_argument("spots"); c.add_argument("courses"); c.add_argument("course")
    c.add_argument("map", help="PNG or JPEG with a world file"); c.add_argument("output")
    c.add_argument("--answer-key", action="store_true", help="add codes, PS and PM (secret)")
    c.add_argument("--no-numbers", action="store_true")
    c.add_argument("--circle", type=float, default=5, help="circle size in mm")
    c.add_argument("--epsg", type=int, default=EPSG, help="coordinate system of the map image")
    c = command("to-phone", to_phone, "Put your map in one file for the phone app.")
    c.add_argument("map", help="PNG or JPEG with a world file"); c.add_argument("output")
    c.add_argument("--flags", help="your list, to put it in the same file")
    c.add_argument("--pixels", type=int, default=4000, help="longest side of the picture on the phone")
    c.add_argument("--epsg", type=int, default=EPSG, help="coordinate system of the map image")
    c = command("combine", combine, "Join the lists from several phones into yours.")
    c.add_argument("spots", help="your list"); c.add_argument("phones", nargs="+", help="one file per phone")
    a = p.parse_args()
    for stream in (sys.stdout, sys.stderr):  # Windows consoles can't show every letter
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(errors="replace")
    a.run(a)


if __name__ == "__main__":
    main()
