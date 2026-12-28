#!/usr/bin/env python3
"""Phones that write down their changes: python tools/test_phones.py"""
import base64, csv, io, json, random, sys, tempfile, unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import desktop, sync

PLACE, HUNG = sync.GROUPS["+place"], sync.GROUPS["+hung"]


class Phone:
    """What the phone app does, as short as possible."""
    def __init__(self, name, log):
        self.name, self.log, self.lines, self.seen, self.spots = name, log, [], {}, {}

    def load(self, file):
        plan = {s["id"]: s for s in csv.DictReader(io.StringIO(file["spots"]))}
        self.event, self.seen = file["event"], file["seen"]
        for c in self.lines[self.seen.get(self.log, 0):]:  # the plan doesn't have these yet
            for part, value in c["set"].items():
                _, key, *column = part.split("/", 2)
                if value is None:
                    plan.pop(key, None)
                    continue
                s = plan.setdefault(key, dict(self.spots.get(key, {"id": key})))
                if column:
                    s.update(zip(sync.GROUPS[column[0]], value) if column[0] in sync.GROUPS else {column[0]: value})
        self.spots = plan
        names = set()
        for s in plan.values():  # two phones may both have made a New-7
            while s["name"] in names:
                s["name"] += "-2"
            names.add(s["name"])

    def change(self, key, **columns):
        new = key not in self.spots
        s = self.spots.setdefault(key, dict(id=key, kind="flag", status="planned", name=f"New-{key}"))
        s.update(columns)
        parts = {f"spot/{key}": True, f"spot/{key}/kind": "flag", f"spot/{key}/name": s["name"]} if new else {}
        if new or {"lat", "lon"} & columns.keys():
            parts[f"spot/{key}/+place"] = [s[c] for c in PLACE]
        if new or set(HUNG) & columns.keys():
            parts[f"spot/{key}/+hung"] = [s.get(c, "") for c in HUNG]
        if "note" in columns:
            parts[f"spot/{key}/note"] = s["note"]
        self.lines.append(dict(n=len(self.lines) + 1, at="2027-01-15T07:00:00+01:00", by=self.name, seen=dict(self.seen), set=parts))

    def hang(self, key, code):
        self.change(key, code=code, status="hung", hung_at=f"2027-01-15T07:{len(self.lines):02}:00+01:00")

    def not_hung(self, key):
        self.change(key, code="", status="planned", hung_at="")

    def send(self):
        text, rows = io.StringIO(), list(self.spots.values())
        w = csv.DictWriter(text, list(dict.fromkeys([k for s in rows for k in s] + ["sent_by", "sent_at", "sent_from", "event_id", "changes"])), restval="")
        w.writeheader()
        for i, s in enumerate(rows):
            w.writerow(s | dict(sent_by=self.name, sent_at="2027-01-15T09:00:00+01:00", sent_from=self.log, event_id=self.event,
                                changes=json.dumps(self.lines[i::len(rows)])))
        return dict(name="x.csv", data=base64.b64encode(text.getvalue().encode()).decode())


class Phones(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.top = Path(t.name)
        for d in ("cloud", "ala", "bob"):
            (self.top / d).mkdir()
        self.on("ala")
        desktop.example()
        self.kuba, self.ola = Phone("Kuba", "a" * 12), Phone("Ola", "b" * 12)
        self.give(self.kuba, self.ola)
        self.ids = {s["name"]: s["id"] for s in self.kuba.spots.values()}

    def on(self, laptop):
        desktop.ROOT = self.top / laptop
        self.path = desktop.ROOT / "example"

    def give(self, *phones):
        desktop.export(self.path, "phone", "")
        file = json.loads((self.path / "export" / "example-for-phones.json").read_text(encoding="utf-8"))
        for p in phones:
            p.load(file)

    def take(self, *phones):
        return desktop.combine(self.path, dict(files=[p.send() for p in phones]))["message"]

    def spots(self):
        s = desktop.state(self.path)
        self.questions = s["shared"]["questions"]
        return {x["id"]: x for x in s["spots"]}

    def edit(self, change):
        s = desktop.state(self.path)
        change({x["name"]: x for x in s["spots"]}, s)
        desktop.save(self.path, dict(version=s["version"], applied=s["shared"]["applied"], spots=s["spots"], courses=s["courses"]))

    def test_two_phones_come_together(self):
        s1, s2, s3 = self.ids["S1"], self.ids["S2"], self.ids["S3"]
        self.kuba.hang(s1, "AB")
        self.kuba.change("s0000000000a", lat="52.1005", lon="19.6020")
        self.kuba.hang("s0000000000a", "XY")
        self.ola.hang(s2, "CD")
        self.ola.change(s3, lat="52.0991", lon="19.5983")
        said = self.take(self.kuba, self.ola)
        now = self.spots()
        self.assertEqual([now[i]["code"] for i in (s1, s2, "s0000000000a")], ["AB", "CD", "XY"])
        self.assertEqual((now[s3]["lat"], self.questions), ("52.0991", []))
        for text in ("Kuba, sent 2027-01-15 09:00:", "Hung: (1) AB", "New: XY", "Moved on the map: (3)", "NOT hung yet: (3)"):
            self.assertIn(text, said)
        self.assertIn("nothing new", self.take(self.kuba))  # the same file again

    def test_a_window_that_was_open_before_the_first_file_for_phones_can_still_save(self):
        self.path = desktop.folder(desktop.create(dict(name="new", scale=10000, epsg=2180, files=[
            dict(name=f.name, data=base64.b64encode(f.read_bytes()).decode()) for f in sorted(self.path.glob("example-map.p*"))]))["project"])
        window = desktop.state(self.path)
        self.assertIsNone(window["shared"])
        flag = dict(id="s0000000000a", name="1", kind="flag", status="planned", code="", lat="52.1005", lon="19.6020", note="")
        window |= desktop.save(self.path, dict(version=window["version"], spots=[flag], courses=[]))
        desktop.export(self.path, "phone", "")  # from now on there is a log, but the window doesn't know it
        after = desktop.save(self.path, dict(version=window["version"], spots=[flag | dict(note="wet")], courses=[]))
        self.assertEqual((after["spots"][0]["note"], after["shared"]["questions"]), ("wet", []))
        with self.assertRaises(desktop.Outdated):  # this window has missed a change
            desktop.save(self.path, dict(version=window["version"], spots=[], courses=[]))

    def test_two_people_hang_the_same_flag(self):
        s1 = self.ids["S1"]
        self.kuba.hang(s1, "AB")
        self.ola.hang(s1, "CD")
        self.assertIn("1 to decide", self.take(self.kuba, self.ola))
        self.spots()
        [q] = self.questions
        self.assertEqual({a["by"] for a in q["answers"]}, {"Kuba", "Ola"})
        desktop.choose(self.path, q["part"], next(a["id"] for a in q["answers"] if a["by"] == "Ola"))
        self.assertEqual((self.spots()[s1]["code"], self.questions), ("CD", []))

    def card(self):
        return {i["part"]: i for i in desktop.state(self.path)["imported"]}

    def test_the_card_shows_where_a_moved_flag_was(self):
        s3, part = self.ids["S3"], f"spot/{self.ids['S3']}/+place"
        old = [self.kuba.spots[s3][c] for c in PLACE]
        self.kuba.change(s3, lat="52.0991000", lon="19.5983000")
        self.kuba.hang(self.ids["S1"], "AB")
        self.take(self.kuba)
        self.assertEqual(self.card(), {part: dict(part=part, by="Kuba", at="2027-01-15T07:00:00+01:00", old=old, new=["52.0991000", "19.5983000"], answers=[])})
        self.take(self.kuba)  # nothing new, so the card stays
        self.kuba.change(s3, lat="52.0992000")
        self.take(self.kuba)  # it moved again before anyone looked: still from the first place
        self.assertEqual((self.card()[part]["old"], self.card()[part]["new"][0]), (old, "52.0992000"))
        desktop.import_done(self.path)
        self.assertEqual(self.card(), {})
        self.take(self.kuba)
        self.assertEqual(self.card(), {})

    def test_the_card_keeps_all_answers_after_a_decision(self):
        s1, s3 = self.ids["S1"], self.ids["S3"]
        old = [self.kuba.spots[s3][c] for c in PLACE]
        self.kuba.change(s3, lat="52.0991", lon="19.5983")
        self.ola.change(s3, lat="52.0995", lon="19.5985")
        self.kuba.hang(s1, "AB")
        self.ola.hang(s1, "CD")
        self.take(self.kuba, self.ola)
        self.spots()
        for q in self.questions:
            desktop.choose(self.path, q["part"], next(a["id"] for a in q["answers"] if a["by"] == "Ola"))
        now, card = self.spots(), self.card()
        self.assertEqual((now[s3]["lat"], now[s1]["code"], self.questions), ("52.0995", "CD", []))
        self.assertEqual({a["by"]: a["value"] for a in card[f"spot/{s3}/+place"]["answers"]}, {"Kuba": ["52.0991", "19.5983"], "Ola": ["52.0995", "19.5985"]})
        self.assertEqual(card[f"spot/{s3}/+place"]["old"], old)
        self.assertEqual({a["by"]: a["value"][0] for a in card[f"spot/{s1}/+hung"]["answers"]}, {"Kuba": "AB", "Ola": "CD"})

    def test_the_card_works_for_lists_from_an_older_app(self):
        s1, s3 = self.ids["S1"], self.ids["S3"]
        old = [self.kuba.spots[s3][c] for c in PLACE]
        def file(who, code, lat):
            rows = f"{s1},1,{code},flag,hung,52.1012,19.6010,,,2027-01-15T07:00:00+01:00,{who},{who}\n{s3},3,,flag,planned,{old[0]},{old[1]},{lat},19.5983,,{who},{who}\n"
            text = "id,name,code,kind,status,lat,lon,moved_lat,moved_lon,hung_at,sent_by,sent_from\n" + rows
            return dict(name=who + ".csv", data=base64.b64encode(text.encode()).decode())
        files = [file("Jan", "AB", "52.0991"), file("Ewa", "CD", "52.0995")]
        asked = desktop.combine(self.path, dict(files=files))["conflicts"]
        self.assertEqual((len(asked), self.card()), (2, {}))
        desktop.combine(self.path, dict(files=files, answers={c["id"]: 1 for c in asked}))
        card = self.card()
        self.assertEqual([a["by"] for a in card[f"spot/{s1}/+hung"]["answers"]], ["Jan", "Ewa"])
        place = card[f"spot/{s3}/+place"]
        self.assertEqual((place["old"], place["new"][0], place["by"], len(place["answers"])), (old, "52.0995000", "Ewa", 2))

    def test_the_card_works_for_flags_from_mapper(self):
        s3, part = self.ids["S3"], f"spot/{self.ids['S3']}/+place"
        old = [self.kuba.spots[s3][c] for c in PLACE]
        desktop.export(self.path, "mapper", "")
        omap = self.path / "export" / "flags.omap"
        desktop.from_mapper(self.path, omap)
        self.assertEqual(self.card(), {})  # nothing was moved there
        self.edit(lambda n, s: n["S3"].update(lat="52.0991000"))
        desktop.from_mapper(self.path, omap)
        item = self.card()[part]
        self.assertEqual((item["by"], item["old"]), ("Mapper", ["52.0991000", old[1]]))
        for a, b in zip(item["new"], old):
            self.assertAlmostEqual(float(a), float(b), places=6)  # Mapper counts in 1/1000 mm on the map

    def test_not_hung_takes_back_only_my_own_hanging(self):
        s1 = self.ids["S1"]
        self.kuba.hang(s1, "AB")
        self.take(self.kuba)
        self.kuba.not_hung(s1)
        self.assertIn("Not hung after all: (1)", self.take(self.kuba))
        self.assertEqual((self.spots()[s1]["status"], self.questions), ("planned", []))
        self.ola.hang(s1, "CD")
        self.take(self.ola)
        self.assertEqual({a["by"] for a in (self.spots(), self.questions)[1][0]["answers"]}, {"Kuba", "Ola"})  # Ola didn't know

    def test_a_newer_plan_keeps_what_was_not_sent(self):
        s1, s2 = self.ids["S1"], self.ids["S2"]
        self.kuba.hang(s1, "AB")
        self.edit(lambda n, s: (n["S1"].update(note="wet"), n["S2"].update(lat="52.1003")))
        self.give(self.kuba)
        self.assertEqual((self.kuba.spots[s1]["code"], self.kuba.spots[s1]["note"], self.kuba.spots[s2]["lat"]), ("AB", "wet", "52.1003"))
        self.take(self.kuba)
        self.assertEqual((self.spots()[s1]["code"], self.questions), ("AB", []))

    def test_a_flag_deleted_from_the_plan_but_hung_is_a_question(self):
        s1 = self.ids["S1"]
        self.kuba.hang(s1, "AB")
        self.edit(lambda n, s: s.update(spots=[x for x in s["spots"] if x["id"] != s1]))
        self.take(self.kuba)
        self.assertEqual((self.spots()[s1]["code"], len(self.questions)), ("AB", 1))

    def test_bad_lists_change_nothing(self):
        before = {f: f.read_bytes() for f in self.path.rglob("*") if f.is_file()}
        for spoil in (lambda c: c[0].update(n=2), lambda c: c[0].update(set={"course/TZ": None}), lambda c: c[0].pop("seen"),
                      lambda c: c[0]["set"].update({f"spot/{self.ids['S1']}/+place": ["12", "19"]})):
            p = Phone("Kuba", "a" * 12)
            self.give(p)
            before = {f: f.read_bytes() for f in self.path.rglob("*") if f.is_file()}
            p.hang(self.ids["S1"], "AB")
            spoil(p.lines)
            with self.assertRaises(desktop.Problem):
                self.take(p)
            self.assertEqual({f: f.read_bytes() for f in self.path.rglob("*") if f.is_file()}, before)

    def test_an_older_app_still_works(self):
        s1 = self.ids["S1"]
        text = f"id,name,code,kind,status,lat,lon,hung_at,sent_by,sent_at,sent_from\n{s1},1,AB,flag,hung,52.1012,19.6010,2027-01-15T07:00:00+01:00,Jan,2027-01-15T08:00:00+01:00,s123\n"
        self.ola.hang(self.ids["S2"], "CD")
        files = [dict(name="old.csv", data=base64.b64encode(text.encode()).decode()), self.ola.send()]
        said = desktop.combine(self.path, dict(files=files))["message"]
        self.assertIn("Jan", said)
        now = self.spots()
        self.assertEqual([now[self.ids[n]]["code"] for n in ("S1", "S2")], ["AB", "CD"])

    def test_sharing_later_brings_the_phones_too(self):
        s1 = self.ids["S1"]
        self.kuba.hang(s1, "AB")
        self.take(self.kuba)
        desktop.share(self.path, dict(name="Ala", folder=str(self.top / "cloud")))
        self.poll()
        self.on("bob")
        desktop.join(dict(name="Bob", folder=str(self.top / "cloud" / "example")))
        self.assertEqual(self.spots()[s1]["code"], "AB")
        self.kuba.hang(self.ids["S2"], "CD")
        self.take(self.kuba)  # now Bob gets the next list
        self.poll()
        self.on("ala")
        self.poll()
        self.assertEqual(self.spots()[self.ids["S2"]]["code"], "CD")

    def poll(self):
        s = desktop.state(self.path)
        desktop.sync_now(self.path, s["shared"]["applied"], s["map_id"])

    def test_anything_in_any_order_loses_nothing(self):
        desktop.share(self.path, dict(name="Ala", folder=str(self.top / "cloud")))
        self.poll()
        self.on("bob")
        desktop.join(dict(name="Bob", folder=str(self.top / "cloud" / "example")))
        for seed in range(6):
            r, code, last = random.Random(seed), iter(f"{seed}C{i}" for i in range(999)), {}
            for step in range(45):
                self.on(r.choice(("ala", "bob")))
                p = r.choice((self.kuba, self.ola))
                key = r.choice(list(p.spots))
                what = r.randrange(8)
                if what < 2:
                    p.hang(key, next(code))
                elif what == 2 and p.spots[key].get("status") == "hung":
                    p.not_hung(key)
                elif what == 3:
                    p.change(key, lat=f"52.10{r.randrange(10, 99)}", lon="19.6")
                elif what == 4:
                    p.change(f"s{seed}{step:010}", lat="52.1001", lon="19.6001")
                elif what == 5:
                    self.take(p)
                elif what == 6:
                    self.give(p)
                else:
                    self.poll()
            for laptop in ("ala", "bob") * 3:
                self.on(laptop)
                self.take(self.kuba, self.ola)
                self.poll()
                last[laptop] = self.spots(), self.questions
            self.assertEqual(last["ala"], last["bob"], seed)
            spots, questions = last["ala"]
            asked = json.dumps(questions)
            for p in (self.kuba, self.ola):
                self.assertLessEqual(p.spots.keys(), spots.keys())
                for part, value in {k: v for c in p.lines for k, v in c["set"].items()}.items():
                    if not part.endswith("/+hung") or value[1] != "hung":
                        continue
                    s = spots[part.split("/")[1]]
                    # Every last hanging is in the list, in a question, or was changed by someone who knew it.
                    other = self.ola if p is self.kuba else self.kuba
                    n = max(c["n"] for c in p.lines if part in c["set"])
                    knew = any(part in c["set"] and c["seen"].get(p.log, 0) >= n for c in other.lines)
                    self.assertTrue(s["code"] == value[0] or f"code {value[0]}," in asked or knew, (seed, part, value, s))


if __name__ == "__main__":
    unittest.main()
