"""Several laptops, one event, no server: only a folder that every laptop has.

In the shared folder (from Google Drive, a USB stick or anything else):

    lampion-event.json      the id, name, scale and coordinate system. Written once.
    changes/<log>.jsonl     the changes made on one laptop. Only that laptop writes to it,
                            and only at the end.
    maps/map-<hash>.png     map images with their world files. Never changed after that.

One line is one change: its number, time, person, the new values, and how many lines of
every other log were already seen when it was made. So we know if two people changed the
same thing without knowing about each other. No clock is needed for that.

Every project also keeps its own copy of all logs. The event is made from that copy, so
the shared folder may be away for a week.
"""
import hashlib, json, os, re, secrets, shutil
from datetime import datetime
from pathlib import Path

import lampion as L

EVENT = "lampion-event.json"
FORMAT = 1
ROLES = ("PK", "PS", "PM")
# These columns only make sense together. Every other column is a part of its own.
GROUPS = {"+place": ("lat", "lon"),
          "+hung": ("code", "status", "hung_lat", "hung_lon", "accuracy", "hung_at", "hung_by")}


# ---------- the event as small parts ----------

def flatten(spots, courses):
    """The event as {part: value}. People can change different parts at the same time."""
    parts, kinds = {}, {}
    for s in spots:
        text = {k: str("" if v is None else v).strip() for k, v in s.items() if k and k[0] != "_" and k != "id"}
        kinds[s["id"]] = text["kind"] = text.get("kind", "").lower() or "flag"
        for c in ("lat", "lon"):
            text[c] = text.get(c, "").replace(",", ".")
        for group, columns in GROUPS.items():
            text[group] = [text.pop(c, "") for c in columns]
        parts[f"spot/{s['id']}"] = True
        parts.update({f"spot/{s['id']}/{k}": v for k, v in text.items() if any(v)})
    for c in courses:
        entries = []
        for e in c["entries"]:
            if e["id"] in kinds:  # a deleted flag is on no course
                kind = kinds[e["id"]]
                role = kind if kind != "flag" else e["role"] if e["role"] in ROLES else ""
                near = e.get("near") if role in ("PS", "PM") and e.get("near") in kinds else ""
                entries.append(dict(id=e["id"], role=role, near=near))
        parts[f"course/{c['name'].strip().upper()}"] = dict(
            climb=c.get("climb"), night=bool(c.get("night")), fine=list(c.get("fine") or []), entries=entries)
    return parts


def difference(old, new):
    """What to write down to get from old to new. None means: it is gone."""
    out = {k: new.get(k) for k in [*new, *(k for k in old if k not in new)] if old.get(k) != new.get(k)}
    gone = {k for k, v in out.items() if v is None and k.count("/") == 1}
    return {k: v for k, v in out.items() if k in gone or k.rsplit("/", 1)[0] not in gone}


# ---------- playing the changes ----------

def read_lines(data):
    """The changes in a log. A line that is half written waits until the rest arrives."""
    out = []
    for raw in data.split(b"\n")[:-1]:
        try:
            change = json.loads(raw)
        except ValueError:
            break
        if change["n"] != len(out) + 1:
            break
        out.append(change)
    return out


def ready(logs):
    """How far each log can be used. A change waits for the changes that it was based on."""
    n = {log: len(lines) for log, lines in logs.items()}
    while True:
        new = {log: next((i for i, c in enumerate(lines[:n[log]]) if any(n.get(o, 0) < k for o, k in c["seen"].items())), n[log])
               for log, lines in logs.items()}
        if new == n:
            return n
        n = new


def saw(later, earlier):
    """Did the person who made one change know the other one?"""
    if later["log"] == earlier["log"]:
        return later["n"] > earlier["n"]
    return later["seen"].get(earlier["log"], 0) >= earlier["n"]


def play(logs, upto):
    """The event after these changes. The same changes always give the same event."""
    changes = [dict(c, log=log) for log, lines in logs.items() for c in lines[:upto.get(log, 0)]]
    # A change that knew another one always has the larger sum, so it comes later.
    changes.sort(key=lambda c: (c["n"] + sum(c["seen"].values()), c["log"], c["n"]))
    newest, order, who = {}, {}, {}  # newest: for each part, the changes that nobody has replaced
    for c in changes:
        for part, value in c["set"].items():
            rivals = newest.setdefault(part, [])
            if not any(saw(r, c) for r in rivals):
                rivals[:] = [r for r in rivals if not saw(c, r)] + [c]
            thing = "/".join(part.split("/")[:2])
            order.setdefault(thing, len(order))
            who[thing] = dict(by=c["by"], at=c["at"])

    values, questions = {}, {}
    for part, rivals in newest.items():
        different = {json.dumps(c["set"][part], sort_keys=True): c for c in rivals}
        values[part] = rivals[-1]["set"][part]
        if len(different) > 1:
            questions[part] = [(c, c["set"][part]) for c in different.values()]
            if part.startswith("spot/") and part.count("/") == 1:
                values[part] = True  # until someone decides, nothing disappears
    for part, rivals in newest.items():  # deleted by one person, used by another
        if not part.startswith("spot/") or part.count("/") > 1 or values[part]:
            continue
        key = part.split("/")[1]
        for other, theirs in newest.items():
            uses = other.startswith(part + "/") or other.startswith("course/")
            for c in theirs if uses else ():
                if other.startswith("course/") and not any(e["id"] == key for e in (c["set"][other] or {}).get("entries", [])):
                    continue
                if part not in questions and not any(saw(r, c) for r in rivals):
                    questions[part] = [(rivals[-1], None), (c, True)]
                    values[part] = True

    def in_order(kind):
        return sorted((p for p in values if p.startswith(kind) and p.count("/") == 1 and values[p]), key=order.get)
    spots, names = [], set()
    for part in in_order("spot/"):
        s = dict(id=part.split("/")[1])
        for p, v in values.items():
            if v is not None and p.startswith(part + "/"):
                column = p.split("/", 2)[2]
                s.update(zip(GROUPS[column], v) if column in GROUPS else {column: v})
        old, n = s.get("name") or "S", 2  # two people may both have added an S12: keep both
        s["name"] = old
        while s["name"].upper() in names:
            s["name"] = f"{old}-{n}"
            n += 1
        names.add(s["name"].upper())
        spots.append(s)
    courses = [dict(values[p], name=p.split("/", 1)[1]) for p in in_order("course/")]
    alive = {f"spot/{s['id']}" for s in spots}
    questions = {p: q for p, q in questions.items() if not p.startswith("spot/") or "/".join(p.split("/")[:2]) in alive}
    return dict(spots=spots, courses=courses, parts=flatten(spots, courses), map=values.get("map"), who=who,
                questions=[explain(p, q, spots) for p, q in sorted(questions.items())], choices=questions)


def explain(part, rivals, spots):
    """A question in plain words, with one answer for each different value."""
    names = {s["id"]: L.shown(s) for s in spots}
    kind, *rest = part.split("/", 2)
    column = rest[1] if len(rest) > 1 else ""
    answers = []
    for c, v in rivals:
        a = dict(id=f"{c['log']}:{c['n']}", by=c["by"], at=c["at"])
        if part == "map":
            a["text"] = "this map"
        elif kind == "course" and v is None:
            a["text"] = "delete the course"
        elif kind == "course":
            a["text"] = ", ".join(names.get(e["id"], "?") + (f" ({e['role']})" if e["role"] in ("PS", "PM") else "") for e in v["entries"]) or "no flags"
            a["text"] += "".join([f"; climb {v['climb']} m" if v["climb"] is not None else "", "; night" if v["night"] else ""])
        elif not column:
            a["text"] = "keep it" if v else "delete it"
        elif column == "+place":
            a.update(text="this place", lat=v[0], lon=v[1])
        elif column == "+hung":
            v = dict(zip(GROUPS[column], v or [""] * 7))
            a["text"] = ", ".join(x for x in (f"code {v['code'] or '(none)'}", v["status"] or "planned", v["hung_by"] and f"by {v['hung_by']}", v["hung_at"]) if x)
        else:
            a["text"] = v or "(empty)"
        answers.append(a)
    what = "The map" if part == "map" else f"Course {rest[0]}" if kind == "course" else names.get(rest[0], "?") + {
        "": "", "+place": ", its place", "+hung": ", code and status"}.get(column, f", {column}")
    return dict(part=part, spot=rest[0] if kind == "spot" else None, what=what, answers=answers)


# ---------- phones ----------

def phone_log(rows, event):
    """The log that a phone sent inside its list: (log, name, sent at, lines). None if the
    list has no log, or is not of this event: then L.combine() has to compare the lists.

    Every row carries some of the lines, because Excel cuts off a very long cell."""
    first = rows[0] if rows else {}
    if not event or first.get("event_id") != event or not re.fullmatch("[0-9a-f]{12}", first.get("sent_from", "")):
        return None
    try:
        lines = sorted((c for r in rows for c in json.loads(r.get("changes") or "[]")), key=lambda c: c["n"])
        # The same text on every laptop, whoever combines this list.
        lines = [dict(n=c["n"], at=str(c["at"]), by=str(c["by"]), seen={str(o): int(n) for o, n in c["seen"].items()}, set=dict(c["set"])) for c in lines]
        good = [c["n"] for c in lines] == list(range(1, len(lines) + 1)) and all(p.startswith("spot/") for c in lines for p in c["set"])
    except (ValueError, KeyError, TypeError, AttributeError):
        good = False
    if not good:
        raise ValueError(f"The list from {first.get('sent_by') or 'a phone'} is damaged. Nothing was changed. Ask for it again.")
    return first["sent_from"], first.get("sent_by", ""), first.get("sent_at", ""), lines


def add_phone(path, conf, log, lines):
    """Put the log of a phone next to those of the laptops. Gives the lines that are new here."""
    f = path / "changes" / f"{log}.jsonl"
    old = read_lines(f.read_bytes()) if f.exists() else []
    if any(a != b for a, b in zip(old, lines)):
        raise ValueError("This list doesn't fit the older one from the same phone. Nothing was changed.")
    if len(lines) > len(old):
        swap_in(f, b"".join(json.dumps(c, ensure_ascii=False).encode() + b"\n" for c in lines))
    if log not in conf.setdefault("phones", []):
        conf["phones"].append(log)
    return lines[len(old):]


# ---------- files of a project ----------

def new_log():
    return secrets.token_hex(6)


def swap_in(path, data):
    new = path.with_name(path.name + ".new")
    new.write_bytes(data)
    new.replace(path)


def load(path):
    """How this project is shared, or None."""
    f = path / "sync.json"
    return json.loads(f.read_text(encoding="utf-8")) if f.exists() else None


def store(path, conf):
    swap_in(path / "sync.json", json.dumps(conf, indent=1, ensure_ascii=False).encode())


def read_logs(path):
    return {f.stem: read_lines(f.read_bytes()) for f in (path / "changes").glob("*.jsonl")}


def write(path, conf, person, changed, seen):
    """Add one line to our own log, and wait until it is really on the disk."""
    log = conf["mine"][-1]
    f = path / "changes" / f"{log}.jsonl"
    old = f.read_bytes() if f.exists() else b""
    line = dict(n=len(read_lines(old)) + 1, at=datetime.now().astimezone().isoformat(timespec="seconds"), by=person,
                seen={o: n for o, n in seen.items() if o != log and n}, set=changed)
    if not old.endswith(b"\n"):  # the computer stopped in the middle of a line
        swap_in(f, old[:old.rfind(b"\n") + 1])
    with open(f, "ab") as out:
        out.write(json.dumps(line, ensure_ascii=False).encode() + b"\n")
        out.flush()
        os.fsync(out.fileno())
    return line["n"]


def map_name(image, world):
    return f"map-{hashlib.sha256(image.read_bytes() + world.read_bytes()).hexdigest()[:12]}{image.suffix.lower()}"


# ---------- the shared folder ----------

def read_event(folder):
    """The event in a shared folder. OSError if the folder is not there now."""
    event = json.loads((Path(folder) / EVENT).read_text(encoding="utf-8"))
    if event["lampion_event"] > FORMAT:
        raise ValueError("This event was made with a newer Lampion. Get the new version first.")
    return event


def exchange(path, conf):
    """Send our lines, and bring what is new: {log: data}, and a new map if there is one.

    This may be slow, and it changes nothing in the project except the file of a new map.
    """
    if not conf["folder"]:  # nobody else plans this event
        return {}, None
    shared = Path(conf["folder"])
    if read_event(shared)["id"] != conf["event"]:
        raise ValueError("The shared folder belongs to another event. Nothing was sent.")
    here, there, arrived = path / "changes", shared / "changes", {}
    for log in conf["mine"] + conf.get("phones", []):  # every laptop writes the same for a phone
        ours, theirs = here / f"{log}.jsonl", there / f"{log}.jsonl"
        if not ours.exists() or theirs.exists() and theirs.stat().st_size == ours.stat().st_size:
            continue
        data, old = ours.read_bytes(), theirs.read_bytes() if theirs.exists() else b""
        if data.startswith(old) and log not in conf["mine"]:
            swap_in(theirs, data)  # another laptop may write the same phone at this moment
        elif data.startswith(old):
            with open(theirs, "ab") as f:
                f.write(data[len(old):])
        else:
            arrived[log] = old[:old.rfind(b"\n") + 1]  # this project is an old copy, see take()
    for f in there.glob("*.jsonl"):
        ours = here / f.name
        if f.stem in conf["mine"] or not re.fullmatch("[0-9a-f]{12}", f.stem) or ours.exists() and ours.stat().st_size == f.stat().st_size:
            continue
        data, old = f.read_bytes(), ours.read_bytes() if ours.exists() else b""
        data = data[:data.rfind(b"\n") + 1]
        if len(data) > len(old) and data.startswith(old):
            arrived[f.stem] = data

    maps, new_map = shared / "maps", None
    if conf["map"] and conf["map_files"] and not (maps / conf["map"]).exists():
        for name, to in zip(reversed(conf["map_files"]), (world_name(conf["map"], conf["map_files"][1]), conf["map"])):
            shutil.copyfile(path / name, maps / (to + ".part"))
            (maps / (to + ".part")).replace(maps / to)
    want = conf.get("want_map")
    if want and want != conf["map"] and (maps / want).exists():
        worlds = [f for f in maps.glob(Path(want).stem + ".*") if f.name != want and f.suffix != ".part"]
        if worlds and map_name(maps / want, worlds[0]) == want:  # both files have arrived completely
            new_map = [want, worlds[0].name]
            for name in new_map:
                shutil.copyfile(maps / name, path / (name + ".arrived"))
    return arrived, new_map


def world_name(map_file, world):
    return Path(map_file).stem + Path(world).suffix.lower()


def take(path, conf, arrived, new_map):
    """Put what exchange() brought into the project."""
    for log, data in arrived.items():
        f = path / "changes" / f"{log}.jsonl"
        old = f.read_bytes() if f.exists() else b""
        if not data.startswith(old):
            if log not in conf["mine"]:
                continue
            # This project was put back from a backup, or copied, and then changed. Go back
            # to the last line that both have, and write our own changes to a new log.
            both = sum(1 for _ in iter_same(read_lines(old), read_lines(data)))
            conf["applied"][log] = min(conf["applied"].get(log, 0), both)
            conf["mine"].append(new_log())
            conf["version"] = None
        swap_in(f, data)
    if new_map and conf["want_map"] == new_map[0]:
        for name in reversed(new_map):
            (path / (name + ".arrived")).replace(path / name)
        put_away(path, conf["map_files"] or [])
        conf["map"], conf["map_files"] = new_map[0], new_map


def put_away(path, names):
    """Keep the files of a map that is not used any more."""
    for name in names:
        (path / "old-maps").mkdir(exist_ok=True)
        (path / name).replace(path / "old-maps" / f"{datetime.now():%Y%m%d-%H%M%S}-{name}")


def iter_same(a, b):
    for x, y in zip(a, b):
        if x != y:
            return
        yield x


def folders():
    """Folders on this computer that Google Drive, OneDrive or Dropbox keeps the same everywhere."""
    found = [Path.home() / n for n in ("My Drive", "Mój dysk", "Google Drive", "OneDrive", "Dropbox")]
    if os.name == "nt":
        found += [Path(f"{d}:/{n}") for d in "DEFGHIJKLMNOPQRSTUVWXYZ" for n in ("My Drive", "Mój dysk")]
    return [f for f in found if f.is_dir()]


def find_events():
    """Shared events in those folders, also one level deeper and behind Google Drive shortcuts."""
    out = {}
    for top in folders():
        for pattern in ("*", "*/*"):
            for root in (top, *top.parent.glob(".shortcut-targets-by-id/*")):
                for f in root.glob(f"{pattern}/{EVENT}"):
                    try:
                        out[str(f.parent)] = read_event(f.parent)["name"]
                    except (OSError, ValueError, KeyError):
                        pass
    return [dict(folder=f, name=n) for f, n in sorted(out.items(), key=lambda x: x[1])]
