#!/usr/bin/env python3
"""Lampion on the laptop: your map, flags and courses.

    python tools/desktop.py            opens in your browser, projects in private/
    python tools/desktop.py --window   opens in its own window, projects in Documents/Lampion

Lampion.exe uses --window. Nothing leaves your computer. The rules and file
formats live in lampion.py; this file only shows them.
"""
import argparse, base64, contextlib, csv, html, io, json, os, re, secrets, shutil, subprocess, sys, tempfile, threading, time, traceback, urllib.request, webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

import lampion as L
import sync

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent / "private"
TOKEN = secrets.token_urlsafe(24)
LOCK = threading.Lock()
NET = threading.Lock()  # held while we talk to a shared folder, which may be slow
IMAGES = (".png", ".jpg", ".jpeg")
WORLDS = (".pgw", ".pngw", ".jgw", ".jpgw", ".jpegw", ".wld")
maps, saved_once, map_names, offline = {}, set(), {}, {}
open_windows = {"now": 0, "last": time.monotonic(), "ever": False}


class Problem(Exception):
    """A message for the person, not a bug."""


class Outdated(Problem):
    """The screen shows old files, so only loading them again helps."""


def folder(name):
    if not re.fullmatch(r"[\w][\w .\-]{0,60}", name or "") or ".." in name:
        raise Problem("Use letters, digits, spaces and - in the project name.")
    return ROOT / name


def world_file(image):
    return next((image.with_suffix(e) for e in WORLDS if image.with_suffix(e).exists()), None)


def map_file(path):
    for f in sorted(path.iterdir()):
        if f.suffix.lower() in IMAGES and world_file(f):
            return f
    raise Problem("This project has no map image with a world file.")


def settings(path):
    f = path / "settings.json"
    s = json.loads(f.read_text(encoding="utf-8")) if f.exists() else {}
    return {"scale": 10000, "epsg": L.EPSG, "courses": {}, **s}


def event_id(path):
    """The permanent id of the event. Phones and laptops use it to know that a file belongs to it."""
    shared, conf = sync.load(path), settings(path)
    if shared:
        return shared["event"]
    if not conf.get("event"):
        conf["event"] = secrets.token_hex(8)
        write_safely(path / "settings.json", json.dumps(conf, indent=1, ensure_ascii=False))
    return conf["event"]


def write_safely(path, text):
    L.swap_in(path, text.replace("\n", os.linesep).encode())


def run(function, **values):
    """Run a lampion.py command and return what it says."""
    said = io.StringIO()
    args = argparse.Namespace(**values)
    try:
        with contextlib.redirect_stdout(said):
            function(args)
    except SystemExit as e:
        raise Problem(str(e.code)) from None
    return said.getvalue().strip(), args


def quietly(function, *values, **named):
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            return function(*values, **named)
    except SystemExit as e:
        raise Problem(str(e.code)) from None


def version(path):
    return "-".join(str(f.stat().st_mtime_ns) if f.exists() else "0" for f in (path / "spots.csv", path / "courses.csv"))


def get_map(path):
    f, epsg = map_file(path), settings(path)["epsg"]
    key = (str(f), f.stat().st_mtime_ns, epsg)
    if key not in maps:
        maps.clear()
        maps[key] = quietly(L.pack_map, f, epsg, 6000)
    return maps[key]


def clean(spot):
    return {k: v for k, v in spot.items() if not k.startswith("_")}


def info(name, course, spots, conf):
    own = conf["courses"].get(name, {})
    m = L.measure(name, course, spots, conf["scale"], bool(own.get("night")), own.get("climb"))
    return dict(length=m["length"], pk=len(m["controls"]), basic=m["basic"], late=m["late"], per_km=m["per_km"], problems=m["problems"],
                decoys=[dict(id=d["spot"]["id"], role=d["role"], near=d["near"]["id"], gap=d["gap"], least=d["least"]) for d in m["decoys"]],
                nearby=[dict(id=d["spot"]["id"], near=d["near"]["id"], gap=d["gap"], role=d["role"]) for d in L.suggest(course, spots, conf["scale"])])


def read_all(path):
    conf = settings(path)
    if not (path / "spots.csv").exists():
        quietly(L.save_spots, path / "spots.csv", L.FIELDS, [])
    if not (path / "courses.csv").exists():
        write_safely(path / "courses.csv", "course,spot,role,near\n")
    columns, spots = quietly(L.load_spots, path / "spots.csv")
    courses = quietly(L.read_courses, path / "courses.csv", spots, strict=False)
    courses = {**{n: [] for n in conf["courses"]}, **courses}
    return conf, columns, spots, {n: courses[n] for n in sorted(courses, key=lambda n: (list(conf["courses"]) + [n]).index(n))}


def course_list(conf, spots, courses):
    ids = {s["name"].upper(): s["id"] for s in spots}
    out = []
    for name, entries in courses.items():
        own = conf["courses"].get(name, {})
        out.append(dict(name=name, climb=own.get("climb"), night=bool(own.get("night")), fine=own.get("fine", []),
                        entries=[dict(id=s["id"], role=role, near=ids.get(near, "")) for s, role, near in entries]))
    return out


def state(path):
    conf, _, spots, courses = read_all(path)
    m = {k: v for k, v in get_map(path).items() if k != "jpeg"}
    return dict(project=path.name, map=m, scale=conf["scale"], circle=L.NEAR_MM * conf["scale"] / 1000, least_ps=L.MIN_MM["PS"] * conf["scale"] / 1000, version=version(path), spots=[clean(s) for s in spots],
                courses=course_list(conf, spots, courses), info={n: info(n, c, spots, conf) for n, c in courses.items()},
                map_id=str(map_file(path).stat().st_mtime_ns), shared=about_sharing(path), imported=imported(path))


def check_free(path):
    """Windows locks a file that is open in Excel. Find out before anything is written."""
    for f in (path / "spots.csv", path / "courses.csv"):
        if f.exists():
            with open(f, "r+b"):
                pass


def save(path, new):
    check_free(path)
    shared = sync.load(path)
    seen = new.get("applied")  # nothing if the log was started after this window was opened, by "File for phones"
    if (not shared or seen is None) and new.get("version") != version(path):
        raise Outdated("The files were changed by another program or window. Reload this page before you change anything else.")
    conf, columns, _, _ = read_all(path)
    spots = new["spots"]
    for s in spots:
        s["lat"], s["lon"] = str(s["lat"]).replace(",", "."), str(s["lon"]).replace(",", ".")
    names = {s["id"]: s["name"] for s in spots}
    text = io.StringIO()
    w = csv.writer(text, lineterminator="\n")
    w.writerow(["course", "spot", "role", "near"])
    conf["courses"] = {}
    for c in new["courses"]:
        name = c["name"].strip().upper()
        if not name or name in conf["courses"]:
            raise Problem("Every course needs its own name.")
        conf["courses"][name] = dict(climb=c.get("climb"), night=bool(c.get("night")), fine=c.get("fine", []))
        for e in c["entries"]:
            if e["id"] in names:
                role = e["role"] if e["role"] in L.ROLES else ""
                w.writerow([name, names[e["id"]], role, names.get(e.get("near"), "") if role in ("PS", "PM") else ""])
    with tempfile.TemporaryDirectory() as t:  # check first, so a mistake never replaces good files
        quietly(L.save_spots, Path(t) / "spots.csv", columns, spots)
        (Path(t) / "courses.csv").write_text(text.getvalue(), encoding="utf-8")
        _, checked = quietly(L.read_spots, Path(t) / "spots.csv")
        courses = quietly(L.read_courses, Path(t) / "courses.csv", checked, strict=False)
    if shared:  # write down what this person changed, compared with what was on their screen
        notice_changes(path, shared)
        seen = shared["applied"] if seen is None else seen  # it showed what is in the files now
        before = sync.play(sync.read_logs(path), seen)["parts"]
        write_down(path, shared, sync.difference(before, sync.flatten(spots, new["courses"])), dict(seen))
        update_files(path, shared)
        return state(path)
    write_files(path, conf, columns, spots, text.getvalue())
    return dict(version=version(path), info={n: info(n, courses.get(n, []), checked, conf) for n in conf["courses"]})


def write_files(path, conf, columns, spots, courses):
    quietly(L.save_spots, path / "spots.csv", columns, spots, copy_old=path not in saved_once)
    saved_once.add(path)
    write_safely(path / "courses.csv", courses)
    write_safely(path / "settings.json", json.dumps(conf, indent=1, ensure_ascii=False))


# ---------- several laptops, see sync.py ----------

def me(name=None):
    """Who works on this laptop. The name is asked once."""
    f = ROOT / "me.json"
    who = json.loads(f.read_text(encoding="utf-8")) if f.exists() else dict(laptop=sync.new_log(), name="")
    if name is not None:
        who["name"] = " ".join(name.split())[:30]
        if not who["name"]:
            raise Problem("Type your name, so the others see who changed what.")
    if name is not None or not f.exists():
        ROOT.mkdir(parents=True, exist_ok=True)
        write_safely(f, json.dumps(who, ensure_ascii=False))
    return who


def map_now(path):
    """The map of this project: the name made from its contents, and its two files."""
    image = map_file(path)
    world = world_file(image)
    key = [(str(f), f.stat().st_mtime_ns, f.stat().st_size) for f in (image, world)]
    if map_names.get(path, (None,))[0] != key:  # reading a large map each time would be slow
        map_names[path] = key, sync.map_name(image, world)
    return map_names[path][1], [image.name, world.name]


def write_down(path, shared, changed, seen):
    if changed:
        n = sync.write(path, shared, me()["name"] or "This laptop", changed, seen)
        shared["applied"][shared["mine"][-1]] = n
        sync.store(path, shared)


def notice_changes(path, shared):
    """The files may have changed without this window: Mapper, phones, Excel or a new map."""
    if shared["laptop"] != me()["laptop"] or shared["project"] != path.name:  # a copied project gets its own log
        shared.update(laptop=me()["laptop"], project=path.name, mine=[*shared["mine"], sync.new_log()])
        sync.store(path, shared)
    changed = {}
    if shared["version"] != version(path):
        conf, _, spots, courses = read_all(path)
        before = sync.play(sync.read_logs(path), shared["applied"])["parts"]
        changed = sync.difference(before, sync.flatten(spots, course_list(conf, spots, courses)))
    name, files = map_now(path)
    if name != shared["map"]:
        changed["map"] = shared["want_map"] = name
    shared.update(map=name, map_files=files, version=version(path))
    write_down(path, shared, changed, shared["applied"])


def update_files(path, shared):
    """Make spots.csv and courses.csv from all changes that have arrived."""
    logs = sync.read_logs(path)
    upto = sync.ready(logs)
    event = sync.play(logs, upto)
    conf, columns, spots, courses = read_all(path)
    if event["parts"] != sync.flatten(spots, course_list(conf, spots, courses)):
        check_free(path)
        names = {s["id"]: s["name"] for s in event["spots"]}
        text = io.StringIO()
        w = csv.writer(text, lineterminator="\n")
        w.writerow(["course", "spot", "role", "near"])
        conf["courses"] = {}
        for name, c in ((k.split("/", 1)[1], v) for k, v in event["parts"].items() if k.startswith("course/")):
            conf["courses"][name] = {k: c[k] for k in ("climb", "night", "fine")}
            for e in c["entries"]:
                w.writerow([name, names[e["id"]], e["role"] if e["role"] in L.ROLES else "", names.get(e["near"], "")])
        columns += [k for s in event["spots"] for k in s if k not in columns]
        write_files(path, conf, list(dict.fromkeys(columns)), event["spots"], text.getvalue())
    shared.update(applied=upto, version=version(path), want_map=event["map"])
    sync.store(path, shared)


def about_sharing(path):
    """What the window shows about the others, or None if the project is not shared."""
    shared = sync.load(path)
    if not shared:
        return None
    logs = sync.read_logs(path)
    event = sync.play(logs, shared["applied"])
    last = {}
    for lines in logs.values():
        for c in lines[-1:]:
            last[c["by"]] = max(last.get(c["by"], ""), c["at"])
    return dict(applied=shared["applied"], me=me()["name"] or "This laptop", folder=shared["folder"], mine=shared["mine"], people=last, who=event["who"], questions=event["questions"])


def sync_now(path, applied, map_id):
    """Send and bring changes. Gives the new state if the window doesn't show it yet."""
    with LOCK:
        shared = sync.load(path)
        if not shared:
            return dict(offline=False)
        notice_changes(path, shared)
    if NET.acquire(blocking=False):
        try:  # without LOCK, so saving never waits for a slow folder
            try:
                arrived, new_map = sync.exchange(path, shared)
                offline[path] = False
            except OSError:
                arrived, new_map, offline[path] = {}, None, True
            except ValueError as e:
                raise Problem(str(e)) from None
            with LOCK:
                shared = sync.load(path)
                sync.take(path, shared, arrived, new_map)
                notice_changes(path, shared)
                update_files(path, shared)
        finally:
            NET.release()
    with LOCK:
        new = sync.load(path)["applied"] != applied or str(map_file(path).stat().st_mtime_ns) != map_id
        return dict(offline=offline.get(path, False), **(dict(state=state(path)) if new else {}))


def choose(path, part, answer):
    shared = sync.load(path)
    notice_changes(path, shared)
    for c, value in sync.play(sync.read_logs(path), shared["applied"])["choices"].get(part, []):
        if f"{c['log']}:{c['n']}" == answer:
            write_down(path, shared, {part: value}, shared["applied"])
            update_files(path, shared)
    return state(path)


def start_sharing(path, project, folder, event):
    sync.store(path, dict(event=event, folder=str(folder), laptop=me()["laptop"], project=project, mine=[sync.new_log()],
                          applied={}, map=None, map_files=None, want_map=None, version=None))
    (path / "changes").mkdir(exist_ok=True)


def with_log(path):
    """From now on every change is written down, so that the changes from phones fit in."""
    if not sync.load(path):
        start_sharing(path, path.name, "", event_id(path))
    shared = sync.load(path)
    notice_changes(path, shared)
    return shared


def share(path, sent):
    old = sync.load(path)
    if old and old["folder"]:
        raise Problem("This project is shared already.")
    me(sent["name"])
    top = Path(sent["folder"].strip().strip('"'))
    if not sent["folder"].strip() or not top.is_dir():
        raise Problem("There is no such folder on this computer. Copy its address from the top of its window.")
    folder = top / path.name
    if folder.exists():
        raise Problem(f"There is already something called {path.name} in that folder. If it is this event, use Join on the first page.")
    conf, event = settings(path), event_id(path)  # phones may know this id already
    for f in (folder / "changes", folder / "maps"):
        f.mkdir(parents=True)
    write_safely(folder / sync.EVENT, json.dumps(dict(lampion_event=sync.FORMAT, id=event, name=path.name, scale=conf["scale"], epsg=conf["epsg"]), ensure_ascii=False))
    if old:  # it has a log already, because of the phones
        sync.store(path, {**old, "folder": str(folder)})
    else:
        start_sharing(path, path.name, folder, event)
    return {}


def join(sent):
    """Make a project from a shared event."""
    me(sent["name"])
    folder_ = Path(sent["folder"].strip().strip('"'))
    try:
        event = sync.read_event(folder_)
    except (OSError, KeyError):
        raise Problem("There is no Lampion event in this folder. If it was shared just now, wait until Google Drive has brought it.") from None
    except ValueError as e:
        raise Problem(str(e)) from None
    for name in projects():
        shared = sync.load(ROOT / name)
        if shared and shared["event"] == event["id"]:  # we have it: perhaps the folder was moved
            sync.store(ROOT / name, {**shared, "folder": str(folder_)})
            return dict(project=name)
    name, n = event["name"], 2
    while folder(name).exists():
        name, n = f"{event['name']}-{n}", n + 1
    new = Path(tempfile.mkdtemp(prefix=".new-", dir=ROOT))  # renamed when complete
    try:
        write_safely(new / "settings.json", json.dumps(dict(scale=event["scale"], epsg=event["epsg"], courses={})))
        start_sharing(new, name, folder_, event["id"])
        shared = sync.load(new)
        for _ in range(2):  # the changes say which map we need
            sync.take(new, shared, *sync.exchange(new, shared))
            update_files(new, shared)
        get_map(new)
        new.rename(ROOT / name)
    except Exception as e:
        shutil.rmtree(new)  # only the folder made a moment ago
        if isinstance(e, (Problem, OSError)):
            raise Problem("The event is still on its way. Wait until Google Drive is ready, and try again.") from None
        raise
    return dict(project=name)


def replace_map(path, sent):
    """A corrected map of the same place. The old one goes to old-maps."""
    files = {Path(f["name"]).suffix.lower(): base64.b64decode(f["data"]) for f in sent["files"]}
    image, world = next((s for s in files if s in IMAGES), None), next((s for s in files if s in WORLDS), None)
    if not image or not world:
        raise Problem("Choose two files: the map image and its world file.")
    with tempfile.TemporaryDirectory(prefix=".new-", dir=path) as t:  # check first
        for s in (image, world):
            (Path(t) / f"map{s}").write_bytes(files[s])
        quietly(L.pack_map, Path(t) / f"map{image}", settings(path)["epsg"], 6000)
        name = sync.map_name(Path(t) / f"map{image}", Path(t) / f"map{world}")
        old = map_file(path)
        if name == map_now(path)[0]:
            return dict(message="This is the same map. Nothing was changed.")
        (Path(t) / f"map{world}").replace(path / sync.world_name(name, f"map{world}"))
        (Path(t) / f"map{image}").replace(path / name)
        sync.put_away(path, [world_file(old).name, old.name])
    return dict(message="The new map is in use. The old one is kept in the folder old-maps.")


def export(path, what, course, stage=None):
    conf = settings(path)
    out = path / "export"
    out.mkdir(exist_ok=True)
    spots, courses, image = path / "spots.csv", path / "courses.csv", map_file(path)
    if what == "folder":
        if sys.platform == "win32":
            os.startfile(out)
        else:
            subprocess.Popen(["open" if sys.platform == "darwin" else "xdg-open", str(out)], stderr=subprocess.DEVNULL)
        return "Opened the export folder."
    if what == "mapper":
        said, _ = run(L.to_mapper, spots=spots, output=out / "flags.omap", scale=conf["scale"])
    elif what in ("corel", "key"):
        file = out / (re.sub(r"[^\w\-]+", "-", course) + ("-ANSWER-KEY.svg" if what == "key" else "-corel.svg"))
        said, _ = run(L.to_corel, spots=spots, courses=courses, course=course, map=image, output=file, scale=conf["scale"],
                      epsg=conf["epsg"], answer_key=what == "key", no_numbers=False, circle=5)
    elif what == "all":
        said, _ = run(L.to_corel, spots=spots, courses=courses, course=None, stage=stage, map=image,
                      output=out / f"ALL-CONTROLS-{re.sub(r'[^\w]+', '-', stage) + '-' if stage else ''}SECRET.svg", scale=conf["scale"],
                      epsg=conf["epsg"], answer_key=False, no_numbers=False, circle=5)
    elif what == "phone":
        shared, file = with_log(path), out / f"{path.name}-for-phones.json"
        run(L.to_phone, map=image, flags=spots, output=file, epsg=conf["epsg"], pixels=4000, name=path.name, event=event_id(path), seen=shared["applied"])
        said = f"Send this file to every phone: {file.name}\n\nIt has the map and the flags. On the phone, tap the file and choose Lampion."
    else:
        raise Problem("Unknown export.")
    return said.replace(str(out) + os.sep, "")


# ---------- what an import changed ----------
# The window shows it until someone clicks Done, also after a restart: where every moved flag was,
# and the answers of every question. Only this laptop has it, in last-import.json.

def imported(path):
    try:
        return json.loads((path / "last-import.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []


def remember(path, before, moved_by, decided=()):
    """Compare the flags with how they were. An earlier import that nobody has checked yet stays."""
    items = {i["part"]: i for i in imported(path)}
    for s in read_all(path)[2]:
        old, part = before.get(s["id"]), f"spot/{s['id']}/+place"
        if old and L.metres(old["_lat"], old["_lon"], s["_lat"], s["_lon"]) >= .2:
            by, at = moved_by.get(s["id"], ("", ""))
            first = items.get(part, {}).get("old") or [old["lat"], old["lon"]]
            items[part] = dict(part=part, by=by, at=at, old=first, new=[s["lat"], s["lon"]], answers=[])
    for d in decided:
        key, column = d["part"].split("/", 2)[1:]
        item = items.setdefault(d["part"], dict(part=d["part"], by="", at="", old=None, new=None))
        if column == "+place" and not item["old"] and key in before:
            item["old"] = [before[key]["lat"], before[key]["lon"]]
        item["answers"] = d["answers"]
    if items:
        write_safely(path / "last-import.json", json.dumps(list(items.values()), ensure_ascii=False))


def import_done(path):
    (path / "last-import.json").unlink(missing_ok=True)
    return {}


def from_mapper(path, omap):
    before = {s["id"]: s for s in read_all(path)[2]}
    said, _ = run(L.from_mapper, omap=omap, spots=path / "spots.csv")
    remember(path, before, dict.fromkeys(before, ("Mapper", "")))
    return dict(message=said)


def combine(path, sent):
    with tempfile.TemporaryDirectory() as t:
        files = []
        for i, f in enumerate(sent["files"]):
            (Path(t) / str(i)).mkdir()  # two files may have the same name
            files.append(Path(t) / str(i) / re.sub(r"[^\w .\-()]+", "_", Path(f["name"]).name))
            files[-1].write_bytes(base64.b64decode(f["data"]))
        logs, old = [], []
        for f in files:
            lost = []
            _, rows = quietly(L.read_spots, f, quiet=True, no_place=lost)
            try:
                log = sync.phone_log([*rows, *lost], event_id(path))
            except ValueError as e:
                raise Problem(str(e)) from None
            logs.append((*log, rows)) if log else old.append(f)
        if not old:
            return dict(message=add_phones(path, logs))
        files = old
        before = {s["id"]: s for s in read_all(path)[2]}
        said, args = run(L.combine, spots=path / "spots.csv", phones=files, answers=sent.get("answers", {}), conflicts=[], decided=[], moved={}, event=event_id(path))
    if args.conflicts:
        return dict(conflicts=args.conflicts)
    remember(path, before, args.moved, args.decided)
    return dict(message="\n\n".join([said] + ([add_phones(path, logs)] if logs else [])))


def add_phones(path, logs):
    """Lists that say what was changed on a phone, and what the phone knew at that moment. The
    phone is then like one more laptop: sync.py puts everything together, and asks if two
    people did different things."""
    check_free(path)
    shared = with_log(path)
    before = {s["id"]: s for s in read_all(path)[2]}
    with tempfile.TemporaryDirectory() as t:  # try it first, so a bad list never gets in
        shutil.copytree(path / "changes", Path(t) / "changes")
        try:
            for log, _, _, lines, _ in logs:
                sync.add_phone(Path(t), dict(shared), log, lines)
            tried = sync.read_logs(Path(t))
            columns = [k for s in sync.play(tried, sync.ready(tried))["spots"] for k in s]
            quietly(L.save_spots, Path(t) / "spots.csv", list(dict.fromkeys(columns)), sync.play(tried, sync.ready(tried))["spots"])
            quietly(L.read_spots, Path(t) / "spots.csv", quiet=True)
        except ValueError as e:
            raise Problem(str(e)) from None
    news = []
    for log, name, at, lines, rows in sorted(logs, key=lambda x: len(x[3])):
        news.append((name or "A phone", at, log, sync.add_phone(path, shared, log, lines), rows))
    sync.store(path, shared)
    update_files(path, shared)
    now = {s["id"]: s for s in read_all(path)[2]}
    said, fresh = [], []
    for name, at, log, lines, rows in news:
        parts = {p: v for c in lines for p, v in c["set"].items()}
        def those(what, test=lambda v: True):
            keys = dict.fromkeys(p.split("/")[1] for p, v in parts.items() if p.partition("/")[2].partition("/")[2] == what and test(v))
            return [now.get(k) or before[k] for k in keys if k in now or k in before]
        new = [s for s in those("", bool) if s["id"] not in before and s["id"] in now]
        fresh += [(name, s) for s in new]
        known = {s["id"] for s in new}
        def line(text, spots):
            if any(s["id"] not in known for s in spots):
                said.append(f"  {text}: " + ", ".join(L.shown(s) for s in spots if s["id"] not in known))
        said.append(f"{name}" + (f", sent {at[:16].replace('T', ' ')}" if at else "") + (":" if lines else ": nothing new."))
        hung = {p.split("/")[1]: v[0] for p, v in parts.items() if p.endswith("/+hung") and v[1] in ("hung", "collected")}
        hung = [f"{L.numbered((now.get(i) or before[i])['name'])} {code}" for i, code in hung.items() if i not in known and (i in now or i in before)]
        if hung:  # with the code that this person typed, somebody else may have another one
            said.append("  Hung: " + ", ".join(hung))
        line("Not hung after all", those("+hung", lambda v: v[1] not in ("hung", "collected")))
        line("Moved on the map", those("+place"))
        line("Note", those("note"))
        if new:
            said.append("  New: " + ", ".join(L.shown(s) for s in new))
        waiting = len(sync.read_logs(path).get(log, [])) - shared["applied"].get(log, 0)
        if waiting:
            said.append(f"  {waiting} changes WAIT. They were made after changes of another laptop that are not here yet. Connect to the shared folder.")
        missing = [L.shown(s) for s in rows if s["id"] not in now and s.get("status", "").lower() in ("hung", "collected")]
        if missing and not waiting:
            said.append(f"  Hung on this phone, but not in your list: {', '.join(missing)}. Add them by hand if they are still there.")
    event = sync.play(sync.read_logs(path), shared["applied"])
    questions, sent = event["questions"], {p: (name, c["at"]) for name, _, _, lines, _ in news for c in lines for p in c["set"]}
    remember(path, before, {p.split("/")[1]: who for p, who in sent.items() if p.endswith("/+place")}, [
        dict(part=q["part"], answers=[dict(by=c["by"], at=c["at"], value=v if isinstance(v, list) else [v or ""]) for c, v in event["choices"][q["part"]]])
        for q in questions if q["part"] in sent and q["part"].count("/") > 1])
    if questions:
        said.append(f"\n{len(questions)} to decide: tap the button at the top.")
    spots = list(now.values())
    said.append("\n" + run(lambda _: L.look_over(spots, fresh))[0])
    return "\n".join(said)


def create(sent):
    path = folder(sent["name"].strip())
    if path.exists():
        raise Problem("There is already a project with this name.")
    path.mkdir(parents=True)
    try:
        for f in sent["files"]:
            suffix = Path(f["name"]).suffix.lower()
            if suffix in (*IMAGES, ".pgw", ".pngw", ".jgw", ".jpgw", ".jpegw", ".wld"):
                (path / f"map{suffix}").write_bytes(base64.b64decode(f["data"]))
        write_safely(path / "settings.json", json.dumps(dict(scale=int(sent["scale"]), epsg=int(sent["epsg"]), courses={})))
        get_map(path)
    except Exception:
        shutil.rmtree(path)  # only the folder made a moment ago
        raise
    return dict(project=path.name)


def projects():
    ROOT.mkdir(parents=True, exist_ok=True)
    found = []
    for p in sorted(ROOT.iterdir()):
        with contextlib.suppress(Problem, OSError):
            if p.is_dir() and map_file(p):
                found.append(p.name)
    return found


def example():
    path = ROOT / "example"
    if not path.exists():
        ROOT.mkdir(parents=True, exist_ok=True)
        new = Path(tempfile.mkdtemp(prefix=".new-", dir=ROOT))  # renamed when complete
        for f in (HERE.parent / "examples").iterdir():
            (new / f.name).write_bytes(f.read_bytes())
        new.rename(path)
    return dict(project="example")


class Server(ThreadingHTTPServer):
    allow_reuse_address = os.name != "nt"  # on Windows this would allow opening Lampion twice
    daemon_threads = True


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def answer(self, body, kind="application/json", code=200):
        if kind == "application/json":
            body = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def stay(self):
        """Keep one connection open for as long as the page is open."""
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        with LOCK:
            open_windows["now"] += 1
            open_windows["ever"] = True
        try:
            while True:
                self.wfile.write(b":\n\n")
                self.wfile.flush()
                time.sleep(1)
        except OSError:
            pass  # the page was closed
        finally:
            with LOCK:
                open_windows["now"] -= 1
                open_windows["last"] = time.monotonic()

    def handle_one(self, posting):
        url = urlparse(self.path)
        q = {k: v[0] for k, v in parse_qs(url.query, keep_blank_values=True).items()}
        if self.headers.get("Host", "").rsplit(":", 1)[0] not in ("127.0.0.1", "localhost"):
            return self.answer(b"", "text/plain", 403)
        if not posting and url.path == "/":
            page = (HERE / "desktop.html").read_text(encoding="utf-8").replace("%TOKEN%", TOKEN).replace("%FOLDER%", html.escape(str(ROOT)))
            return self.answer(page.encode(), "text/html; charset=utf-8")
        # Other web pages can't know this key, so they can't read or change your flags.
        if not secrets.compare_digest(self.headers.get("X-Lampion", q.get("key", "")), TOKEN):
            return self.answer(dict(error="Reload the page."), code=403)
        if url.path == "/here":
            return self.stay()
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0)) if posting else b""
        try:
            if url.path == "/shared-events":  # may be slow, and changes nothing
                return self.answer(dict(events=sync.find_events(), folders=[str(f) for f in sync.folders()], name=me()["name"]))
            if posting and url.path == "/sync":
                sent = json.loads(body)
                return self.answer(sync_now(folder(q.get("p")), sent["applied"], sent["map_id"]))
            with LOCK:
                if url.path == "/projects":
                    return self.answer(projects())
                if posting and url.path == "/new":
                    return self.answer(create(json.loads(body)))
                if posting and url.path == "/example":
                    return self.answer(example())
                if posting and url.path == "/join":
                    return self.answer(join(json.loads(body)))
                path = folder(q.get("p"))
                if not path.is_dir():
                    raise Problem("There is no such project.")
                if url.path == "/map.jpg":
                    return self.answer(base64.b64decode(get_map(path)["jpeg"]), "image/jpeg")
                if url.path == "/state":
                    return self.answer(state(path))
                if posting and url.path == "/save":
                    return self.answer(save(path, json.loads(body)))
                if posting and url.path == "/share":
                    return self.answer(share(path, json.loads(body)))
                if posting and url.path == "/choose":
                    return self.answer(choose(path, **json.loads(body)))
                if posting and url.path == "/new-map":
                    return self.answer(replace_map(path, json.loads(body)))
                if posting and url.path == "/export":
                    return self.answer(dict(message=export(path, q["what"], q.get("course", ""), q.get("stage"))))
                if posting and url.path == "/combine":
                    return self.answer(combine(path, json.loads(body)))
                if posting and url.path == "/from-mapper":
                    with tempfile.TemporaryDirectory() as t:
                        (Path(t) / "map.omap").write_bytes(body)
                        return self.answer(from_mapper(path, Path(t) / "map.omap"))
                if posting and url.path == "/import-done":
                    return self.answer(import_done(path))
            self.answer(dict(error="Not found."), code=404)
        except PermissionError:
            self.answer(dict(error="A file is open in another program, such as Excel. Close it there and try again."), code=400)
        except Problem as e:
            self.answer(dict(error=str(e)), code=409 if isinstance(e, Outdated) else 400)
        except Exception:
            traceback.print_exc()
            self.answer(dict(error="Something went wrong. Your saved files were not replaced. Details are in the black window, or in the file log.txt in the Lampion folder."), code=500)

    def do_GET(self):
        self.handle_one(False)

    def do_POST(self):
        self.handle_one(True)


def show_window(address):
    """Open Lampion in its own window: Edge is part of Windows, Chrome is the backup."""
    if os.name == "nt":
        places = [os.environ.get(v, "") for v in ("ProgramFiles(x86)", "ProgramFiles", "LOCALAPPDATA")]
        found = [Path(p, *e) for e in (("Microsoft", "Edge", "Application", "msedge.exe"),
                                       ("Google", "Chrome", "Application", "chrome.exe")) for p in places if p]
        found = [str(f) for f in found if f.exists()]
    else:
        found = [f for f in map(shutil.which, ("microsoft-edge", "google-chrome", "chromium")) if f]
    for browser in found:
        with contextlib.suppress(OSError):
            subprocess.Popen([browser, f"--app={address}", "--window-size=1400,900"])
            return
    webbrowser.open(address)


def lampion_is_at(address):
    with contextlib.suppress(OSError):
        with urllib.request.urlopen(address, timeout=3) as page:
            return b"<title>Lampion</title>" in page.read()
    return False


def stop_when_closed(server):
    """Stop 10 seconds after the last page closes, so a reload is not a goodbye."""
    while True:
        time.sleep(1)
        with LOCK:
            quiet = time.monotonic() - open_windows["last"]
            if not open_windows["now"] and quiet > (10 if open_windows["ever"] else 120):
                break
    server.shutdown()


def own_window(port):
    global ROOT
    ROOT = documents() / "Lampion"
    ROOT.mkdir(parents=True, exist_ok=True)
    if sys.stdout is None or os.environ.get("LAMPION_LOG"):  # Lampion.exe has no black window
        sys.stdout = sys.stderr = open(ROOT / "log.txt", "w", encoding="utf-8", buffering=1)
    try:
        server = Server(("127.0.0.1", port), Handler)
    except OSError:
        if lampion_is_at(f"http://127.0.0.1:{port}"):
            return show_window(f"http://127.0.0.1:{port}")  # already open: one more window
        server = Server(("127.0.0.1", 0), Handler)  # another program uses the port
    threading.Thread(target=stop_when_closed, args=(server,), daemon=True).start()
    show_window(f"http://127.0.0.1:{server.server_port}")
    server.serve_forever()
    with LOCK:  # let a save finish
        server.server_close()


def documents():
    if os.name == "nt":  # the real place, also when OneDrive has moved it
        import ctypes
        name = ctypes.create_unicode_buffer(260)
        if ctypes.windll.shell32.SHGetFolderPathW(None, 5, None, 0, name) == 0 and name.value:
            return Path(name.value)
    return Path.home() / "Documents"


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--port", type=int, default=8737)
    p.add_argument("--no-browser", action="store_true")
    p.add_argument("--window", action="store_true", help="open in its own window and stop when it closes")
    a = p.parse_args()
    if a.window:
        return own_window(a.port)
    try:
        server = Server(("127.0.0.1", a.port), Handler)
    except OSError:
        sys.exit(f"Lampion is probably already open: http://127.0.0.1:{a.port}")
    address = f"http://127.0.0.1:{a.port}"
    print(f"Lampion is open at {address}\nKeep this window open. Press Ctrl+C to stop.")
    if not a.no_browser:
        webbrowser.open(address)
    with contextlib.suppress(KeyboardInterrupt):
        server.serve_forever()


if __name__ == "__main__":
    main()
