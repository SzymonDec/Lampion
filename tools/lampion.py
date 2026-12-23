#!/usr/bin/env python3
"""Lampion laptop tools: plan courses and move flags between Lampion, Mapper and Corel.

    python lampion.py to-mapper spots.csv flags.omap --scale 10000
    python lampion.py from-mapper map.omap spots.csv
    python lampion.py course spots.csv courses.csv --course TZ --climb 40
    python lampion.py to-corel spots.csv courses.csv TZ map.png tz.svg
    python lampion.py to-corel spots.csv courses.csv TZ map.png tz-key.svg --answer-key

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
import argparse, base64, csv, math, re, shutil, struct, sys, uuid
import xml.etree.ElementTree as ET
from datetime import datetime
from pathlib import Path
from xml.sax.saxutils import escape, quoteattr

from pyproj import CRS, Geod, Proj, Transformer

EPSG = 2180  # PL-1992, the system used by Geoportal
WGS84 = 4326
EARTH = Geod(ellps="WGS84")
FIELDS = ["id", "name", "code", "kind", "person", "status", "lat", "lon", "note",
          "hung_lat", "hung_lon", "accuracy", "hung_at"]
KINDS = ("flag", "start", "finish", "bend")
ROLES = ("PK", "PS", "PM")

# KInO ZG PTTK rules from 10 January 2020: minutes per km on foot, (day, night).
MINUTES = {"TP": (27.5, 32.5), "TF": (27.5, 32.5), "TD": (27.5, 32.5),
           "TT": (25, 30), "TM": (25, 30), "TU": (22.5, 27.5), "TJ": (22.5, 27.5),
           "TZ": (20, 25), "TS": (20, 25)}
MIN_MM = {"PS": 2, "PM": 5}  # smallest distance from the PK, in mm on the map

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
 "-": ["0.5,3 3.5,3"],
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


def read_table(path, needed):
    path = Path(path)
    if not path.exists():
        sys.exit(f"There is no file called {path}.")
    with open(path, encoding="utf-8-sig", newline="") as f:
        head = f.readline()
        f.seek(0)
        reader = csv.DictReader(f, delimiter=";" if head.count(";") > head.count(",") else ",")
        columns = [(c or "").strip().lower() for c in reader.fieldnames or []]
        reader.fieldnames = columns
        rows = [(n, {k: (v or "").strip() for k, v in r.items() if k and not isinstance(v, list)})
                for n, r in enumerate(reader, 2)]
    missing = [c for c in needed if c not in columns]
    if missing:
        sys.exit(f"{path.name} has no column called {', '.join(missing)}.")
    return columns, [(n, r) for n, r in rows if any(r.values())]


def read_spots(path):
    columns, rows = read_table(path, ["name", "lat", "lon"])
    spots, names, ids, codes = [], {}, set(), {}
    for line, r in rows:
        where = f"{Path(path).name}, line {line}"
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
        if code and code in codes:
            print(f"Warning: {codes[code]} and {r['name']} both have the code {code}.")
        codes.setdefault(code, r["name"])
        names[r["name"].upper()] = r
        ids.add(r["id"])
        spots.append(r)
    return columns, spots


def save_spots(path, columns, spots):
    """Write a new file first, keep a copy of the old one, then swap them."""
    path = Path(path)
    columns = FIELDS + [c for c in columns if c and c not in FIELDS]
    new, comma = path.with_name(path.name + ".new"), ","
    if path.exists():  # Polish Excel uses semicolons, so keep what the file had
        head = path.open(encoding="utf-8-sig").readline()
        comma = ";" if head.count(";") > head.count(",") else ","
    with open(new, "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, columns, delimiter=comma, extrasaction="ignore", restval="")
        w.writeheader()
        w.writerows(spots)
    if path.exists():
        copy = path.with_name(f"{path.stem}-before-{datetime.now():%Y%m%d-%H%M%S-%f}{path.suffix}")
        shutil.copy2(path, copy)
        print(f"Your old list is kept as {copy.name}")
    new.replace(path)


def read_courses(path, spots):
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
        elif role not in ROLES:
            sys.exit(f"{where}: {spot['name']} needs a role: PK, PS or PM.")
        course = courses.setdefault(r["course"].upper(), [])
        if role in ROLES and any(s is spot for s, _, _ in course):
            sys.exit(f"{where}: {spot['name']} is already on course {r['course'].upper()}.")
        course.append((spot, role, r.get("near", "").upper()))
    for name, course in courses.items():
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
    columns, spots = read_spots(a.spots)
    if not spots:
        sys.exit("There are no spots in this file.")
    if "id" not in columns or any(not r.get("id") for _, r in read_table(a.spots, [])[1]):
        save_spots(a.spots, columns, spots)  # keep the new ids, so flags are recognised later
    to_pl = Transformer.from_crs(WGS84, EPSG, always_xy=True)
    lat0, lon0 = (sum(s[k] for s in spots) / len(spots) for k in ("_lat", "_lon"))
    e0, n0 = to_pl.transform(lon0, lat0)
    conv = Proj(f"EPSG:{EPSG}").get_factors(lon0, lat0).meridian_convergence
    k = 1_000_000 / a.scale
    symbols, objects = [], []
    for i, s in enumerate(spots):
        e, n = to_pl.transform(s["_lon"], s["_lat"])
        text = s["name"] + (f"-{s['code']}" if s.get("code") else "")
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
    used = {s["name"].upper() for s in spots}
    n = 1 + max([int(m[1]) for m in (re.fullmatch(r"S(\d+)", u) for u in used) if m] or [0])
    return f"S{n}"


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
            print(f"{name}: was in the map but not in your list, added")
            new += copies[1:]
            continue
        # Copy and paste in Mapper also copies the id. The nearest one is the original.
        copies.sort(key=lambda f: metres(spot["_lat"], spot["_lon"], f["lat"], f["lon"]))
        f = copies[0]
        for extra in copies[1:]:
            if metres(f["lat"], f["lon"], extra["lat"], extra["lon"]) < 1:
                print(f"{spot['name']}: is in the map twice at the same place, counted once")
            else:
                new.append(extra)
        gap = metres(spot["_lat"], spot["_lon"], f["lat"], f["lon"])
        if f["tags"].get("note") and f["tags"]["note"] != spot.get("note"):
            spot["note"] = f["tags"]["note"]
            print(f"{spot['name']}: new note")
        if gap < .2:
            same += 1
        else:
            moved += 1
            spot["lat"], spot["lon"] = f"{f['lat']:.7f}", f"{f['lon']:.7f}"
            print(f"{spot['name']}: moved {gap:.0f} m" if gap >= 1 else f"{spot['name']}: moved less than 1 m")
            if spot.get("status", "").lower() == "hung":
                print(f"  Warning: {spot['name']} is already hung. This changes the planned place only.")
    for f in new:
        name = next_name(spots)
        note = f["tags"].get("note", "") if not f["tags"].get("lampion_id") else ""
        spots.append(dict(id=new_id(), name=name, kind="flag", status="planned", note=note,
                          lat=f"{f['lat']:.7f}", lon=f"{f['lon']:.7f}"))
        print(f"{name}: new spot")
    for key, spot in by_id.items():
        if key not in groups:
            print(f"{spot['name']}: is not in the map. It stays in your list; delete the row yourself if you don't need it.")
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


def course_info(a):
    _, spots = read_spots(a.spots)
    courses = read_courses(a.courses, spots)
    if a.climb is not None and not a.course:
        sys.exit("Climb is different for each course, so use --climb together with --course.")
    chosen = {a.course.upper(): pick(courses, a.course)} if a.course else courses
    for name, course in chosen.items():
        line = [(s, role) for s, role, _ in course if role not in ("PS", "PM")]
        controls = [s for s, role in line if role == "PK"]
        length = sum(metres(p["_lat"], p["_lon"], q["_lat"], q["_lon"]) for (p, _), (q, _) in zip(line, line[1:]))
        print(f"\nCourse {name}: {length / 1000:.2f} km, {len(controls)} PK")
        kinds = [role for _, role in line]
        if not kinds or kinds[0] != "start" or kinds[-1] != "finish":
            print("  Warning: the course should begin with a start and end with a finish, or the length is too short.")
        for i, s in enumerate(controls, 1):
            print(f"  {i}. {s['name']}" + (f" ({s['code']})" if s.get("code") else ""))
        group = next((w for w in re.split(r"[^A-Z]+", name) if w in MINUTES), None)
        if group:
            per_km = MINUTES[group][a.night]
            basic = math.ceil(round(length / 1000 * per_km + len(controls) + (a.climb or 0) / 10, 6))
            print(f"  Suggested time limit ({'night' if a.night else 'day'}): {basic} + {math.ceil(basic / 4)} min")
            print(f"    {per_km} min per km, 1 min per PK" + (f", {a.climb:g} m of climb" if a.climb is not None else ". Climb is NOT included, add it with --climb"))
            print("    Add time yourself for tasks, a difficult map or bad weather.")
        else:
            print("  No time limit: the course name needs a KInO category, such as TZ or E1-TZ.")
        by_name = {s["name"].upper(): s for s in spots}
        used = {s["id"] for s, _, _ in course}
        for s, role, near in course:
            if role in MIN_MM:
                gap = metres(s["_lat"], s["_lon"], by_name[near]["_lat"], by_name[near]["_lon"])
                least = MIN_MM[role] * a.scale / 1000
                short = f"  TOO CLOSE: needs at least {least:.0f} m" if gap < least else ""
                print(f"  {role} {s['name']} is {gap:.0f} m from {near}{short}")
        for s in spots:
            if s["kind"] == "flag" and s["id"] not in used:
                for c in controls:
                    gap = metres(s["_lat"], s["_lon"], c["_lat"], c["_lon"])
                    if gap <= a.near:
                        print(f"  Check: {s['name']} is not on this course but hangs {gap:.0f} m from {c['name']}. PS, PM or fine?")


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


def to_corel(a):
    _, spots = read_spots(a.spots)
    course = pick(read_courses(a.courses, spots), a.course)
    image = Path(a.map)
    w, h, mime, data = image_size(image)
    ends = {".png": (".pgw", ".pngw"), ".jpg": (".jgw", ".jpgw"), ".jpeg": (".jgw", ".jpegw", ".jpgw")}
    world = [image.with_suffix(e) for e in (*ends.get(image.suffix.lower(), ()), ".wld")]
    world = next((p for p in world if p.exists()), None)
    if not world:
        sys.exit(f"No world file next to {image.name}. Export the map again with the world file option on.")
    xa, xd, xb, xe, xc, xf = (number(v) for v in world.read_text().split()[:6])
    det, mm = xa * xe - xb * xd, math.hypot(xa, xd) * 1000 / a.scale  # mm on paper per pixel
    to_map = Transformer.from_crs(WGS84, a.epsg, always_xy=True)
    groups, outside, count, r = [], [], 0, a.circle / 2
    for s, role, _ in course:
        count += role == "PK"
        if role == "bend" or (role in ("PS", "PM") and not a.answer_key):
            continue
        lat, lon = s["_lat"], s["_lon"]
        if a.answer_key and s.get("hung_lat") and s.get("hung_lon"):
            lat, lon = number(s["hung_lat"]), number(s["hung_lon"])
        x, y = to_map.transform(lon, lat)
        col, row = (xe * (x - xc) - xb * (y - xf)) / det + .5, (xa * (y - xf) - xd * (x - xc)) / det + .5
        if not (0 <= col <= w and 0 <= row <= h):
            outside.append(s["name"])
            continue
        text = str(count) if role == "PK" else role if a.answer_key and role in MIN_MM else ""
        if a.answer_key and role in ROLES:
            text += f" {s.get('code') or s['name']}"
        if a.no_numbers and not a.answer_key:
            text = ""
        if role == "start":
            shape = f'<path d="M0,{-r * 1.2:.2f} L{r * 1.04:.2f},{r * .6:.2f} L{-r * 1.04:.2f},{r * .6:.2f} Z"/>'
        elif role == "finish":
            shape = f'<circle r="{r}"/><circle r="{r * .7:.2f}"/>'
        else:
            shape = f'<circle r="{r}"/>'
        lines = " ".join("M" + " L".join(f"{px:.2f},{py:.2f}" for px, py in pts) for pts in strokes(text, r + 1, .5))
        color = {"PS": "#0072ff", "PM": "#e60000"}.get(role, "#c800b4")
        groups.append(f'<g id="item-{len(groups) + 1}" stroke="{color}" transform="translate({col * mm:.3f} {row * mm:.3f})">{shape}' + (f'<path d="{lines}"/>' if lines else "") + "</g>")
    if not groups:
        sys.exit("No control is inside the map image. Check the coordinate system of your map and use --epsg.")
    if outside:
        print(f"Warning: outside the map image and left out: {', '.join(outside)}")
    nl, W, H = "\n", w * mm, h * mm
    Path(a.output).write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="{W:.3f}mm" height="{H:.3f}mm" viewBox="0 0 {W:.3f} {H:.3f}">
<g id="map"><image width="{W:.3f}" height="{H:.3f}" preserveAspectRatio="none" xlink:href="data:{mime};base64,{base64.b64encode(data).decode()}"/></g>
<g id="controls" fill="none" stroke-width="0.35" stroke-linecap="round" stroke-linejoin="round">
{nl.join(groups)}
</g>
</svg>
""", encoding="utf-8")
    kind = "ANSWER KEY, keep it secret" if a.answer_key else "map for participants, no codes or decoys"
    print(f"Course {a.course.upper()}: {len(groups)} items written to {a.output} ({kind})")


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
    a = p.parse_args()
    a.run(a)


if __name__ == "__main__":
    main()
