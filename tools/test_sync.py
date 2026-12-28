"""Tests for sync.py: python tools/test_sync.py. All places are made up."""
import base64, itertools, json, shutil, tempfile, unittest
from pathlib import Path

import desktop, sync


def spot(key, name, lat="52.1", lon="19.6", **more):
    return dict(id=key, name=name, kind="flag", lat=lat, lon=lon, **more)


def course(name, *ids, **more):
    return dict(name=name, entries=[dict(id=i, role="PK", near="") for i in ids], **more)


class Laptop:
    """Changes made on one laptop, without any files."""
    def __init__(self, log, person):
        self.log, self.person, self.logs, self.seen = log, person, {log: []}, {}

    def event(self):
        return sync.play(self.logs, self.seen)

    def write(self, changed):
        mine = self.logs[self.log]
        mine.append(dict(n=len(mine) + 1, at="2027-01-01T10:00:00+01:00", by=self.person, set=changed,
                         seen={k: v for k, v in self.seen.items() if k != self.log}))
        self.seen[self.log] = len(mine)

    def edit(self, change):
        e = self.event()
        old = e["parts"]
        spots, courses = json.loads(json.dumps([e["spots"], e["courses"]]))
        spots, courses = change(spots, courses) or (spots, courses)
        self.write(sync.difference(old, sync.flatten(spots, courses)))

    def set(self, key, **values):
        self.edit(lambda spots, _: next(s for s in spots if s["id"] == key).update(values))

    def hear(self, *others):
        for o in others:
            for log, lines in o.logs.items():
                if len(lines) > len(self.logs.get(log, [])):
                    self.logs[log] = list(lines)
        self.seen = sync.ready(self.logs)

    def answer(self, n):
        q = self.event()
        part = q["questions"][0]["part"]
        self.write({part: q["choices"][part][n][1]})

    def of(self, key):
        return next((s for s in self.event()["spots"] if s["id"] == key), None)


def three():
    a, b, c = Laptop("aa", "Ala"), Laptop("bb", "Bob"), Laptop("cc", "Cez")
    a.edit(lambda s, k: ([spot("s1", "S1"), spot("s2", "S2")], [course("TZ", "s1"), course("TU", "s2")]))
    b.hear(a), c.hear(a)
    return a, b, c


class Rules(unittest.TestCase):
    def same(self, *laptops):
        for _ in range(2):
            for x in laptops:
                x.hear(*laptops)
        events = [x.event() for x in laptops]
        for e in events[1:]:
            self.assertEqual(e, events[0])
        return events[0]

    def test_different_flags_and_courses_merge(self):
        a, b, _ = three()
        a.set("s1", lat="52.2")
        b.set("s2", note="ditch")
        a.edit(lambda s, k: k[0].update(climb=40))
        b.edit(lambda s, k: k[1]["entries"].append(dict(id="s1", role="PS", near="s2")))
        e = self.same(a, b)
        self.assertEqual((e["spots"][0]["lat"], e["spots"][1]["note"], e["courses"][0]["climb"]), ("52.2", "ditch", 40))
        self.assertEqual(len(e["courses"][1]["entries"]), 2)
        self.assertEqual(e["questions"], [])

    def test_different_columns_of_one_flag_keep_both(self):
        a, b, _ = three()
        a.set("s1", lat="52.2")
        b.set("s1", code="AB", status="hung")
        e = self.same(a, b)
        self.assertEqual((e["spots"][0]["lat"], e["spots"][0]["code"]), ("52.2", "AB"))
        self.assertEqual(e["questions"], [])

    def test_the_same_place_is_a_question_with_one_answer_for_all(self):
        a, b, c = three()
        a.set("s1", lat="52.2")
        b.set("s1", lat="52.3")
        e = self.same(a, b, c)
        q = e["questions"][0]
        self.assertEqual((q["what"], sorted(x["by"] for x in q["answers"])), ("(1), its place", ["Ala", "Bob"]))
        keep = q["answers"][0]["lat"]
        b.answer(0)
        e = self.same(a, b, c)
        self.assertEqual((e["questions"], e["spots"][0]["lat"]), ([], keep))

    def test_two_different_answers_are_asked_again(self):
        a, b, _ = three()
        a.set("s1", lat="52.2")
        b.set("s1", lat="52.3")
        self.same(a, b)
        a.answer(0), b.answer(1)
        self.assertEqual(len(self.same(a, b)["questions"]), 1)

    def test_no_question_when_both_do_the_same_or_when_it_was_seen(self):
        a, b, _ = three()
        a.set("s1", note="ditch"), b.set("s1", note="ditch")
        self.assertEqual(self.same(a, b)["questions"], [])
        a.set("s1", note="path")
        b.hear(a)
        b.set("s1", note="road")
        e = self.same(a, b)
        self.assertEqual((e["questions"], e["spots"][0]["note"]), ([], "road"))

    def test_the_same_course_is_a_question(self):
        a, b, _ = three()
        a.edit(lambda s, k: k[0]["entries"].append(dict(id="s2", role="PK", near="")))
        b.edit(lambda s, k: k[0].update(night=True))
        q = self.same(a, b)["questions"]
        self.assertEqual([x["what"] for x in q], ["Course TZ"])
        self.assertEqual({x["text"] for x in q[0]["answers"]}, {"(1), (2)", "(1); night"})

    def test_a_new_flag_with_the_same_name_keeps_both(self):
        a, b, _ = three()
        a.edit(lambda s, k: s.append(spot("sa", "S3")))
        b.edit(lambda s, k: s.append(spot("sb", "s3")))
        e = self.same(a, b)
        self.assertEqual(len(e["spots"]), 4)
        self.assertEqual(len({s["name"].upper() for s in e["spots"]}), 4)

    def test_deleting_what_someone_changed_is_a_question(self):
        def remove(s, k):
            return [x for x in s if x["id"] != "s2"], k
        a, b, _ = three()
        a.edit(remove)
        b.set("s2", note="ditch")
        e = self.same(a, b)
        self.assertEqual({x["text"] for x in e["questions"][0]["answers"]}, {"delete it", "keep it"})
        self.assertEqual(len(e["spots"]), 2, "nothing disappears before someone decides")
        a.answer(0)
        e = self.same(a, b)
        self.assertEqual((e["questions"], len(e["spots"])), ([], 1))

    def test_deleting_what_someone_put_on_a_course_is_a_question(self):
        a, b, _ = three()
        a.edit(lambda s, k: s.append(spot("s3", "S3")))
        b.hear(a)
        a.edit(lambda s, k: (s[:2], k))
        b.edit(lambda s, k: k[0]["entries"].append(dict(id="s3", role="PK", near="")))
        e = self.same(a, b)
        self.assertEqual([q["what"] for q in e["questions"]], ["(3)"])
        b.answer(1)
        self.assertEqual([x["id"] for x in self.same(a, b)["courses"][0]["entries"]], ["s1", "s3"])

    def test_a_plain_delete_asks_nothing_and_can_be_taken_back(self):
        a, b, _ = three()
        a.edit(lambda s, k: (s[1:], k))
        e = self.same(a, b)
        self.assertEqual((e["questions"], len(e["spots"]), e["courses"][0]["entries"]), ([], 1, []))
        b.edit(lambda s, k: s.append(spot("s1", "S1", note="back")))
        e = self.same(a, b)
        self.assertEqual((e["questions"], len(e["spots"])), ([], 2))

    def test_any_order_of_arrival_gives_the_same_event(self):
        a, b, c = three()
        a.set("s1", lat="52.2"), b.set("s1", lat="52.3")
        b.edit(lambda s, k: s.append(spot("s9", "S9")))
        c.hear(b)
        c.edit(lambda s, k: k[0]["entries"].append(dict(id="s9", role="PK", near="")))
        a.hear(c)
        a.set("s9", note="new")
        self.same(a, b, c)
        full = a.logs
        want = sync.play(full, sync.ready(full))
        steps = [log for log, lines in full.items() for _ in lines]
        for order in set(itertools.permutations(steps)):
            got = {}
            for log in order:
                got[log] = full[log][:len(got.get(log, [])) + 1]
                sync.play(got, sync.ready(got))  # never fails halfway
            self.assertEqual(sync.play(got, sync.ready(got)), want)

    def test_a_change_waits_for_what_it_was_based_on(self):
        a, b, c = three()
        b.edit(lambda s, k: s.append(spot("s9", "S9")))
        a.hear(b)
        a.edit(lambda s, k: k[0]["entries"].append(dict(id="s9", role="PK", near="")))
        c.logs["aa"] = list(a.logs["aa"])  # the file of Bob is late
        self.assertEqual(sync.ready(c.logs)["aa"], 1)
        self.assertEqual(self.same(a, b, c)["courses"][0]["entries"][-1]["id"], "s9")

    def test_unknown_columns_stay(self):
        a, b, _ = three()
        a.set("s1", colour="red")
        self.assertEqual(self.same(a, b)["spots"][0]["colour"], "red")
        b.set("s1", colour="")
        self.assertNotIn("colour", self.same(a, b)["spots"][0])

    def test_a_half_written_line_waits(self):
        line = json.dumps(dict(n=1, at="", by="", seen={}, set={})).encode() + b"\n"
        two = line.replace(b'"n": 1', b'"n": 2')
        self.assertEqual(len(sync.read_lines(line + two)), 2)
        self.assertEqual(len(sync.read_lines(line + two[:-9])), 1)
        self.assertEqual(len(sync.read_lines(line + b"broken\n" + two)), 1)

    def test_a_line_that_was_cut_off_does_not_spoil_the_next(self):
        with tempfile.TemporaryDirectory() as t:
            path, conf = Path(t), dict(mine=["aa"])
            (path / "changes").mkdir()
            sync.write(path, conf, "Ala", {"map": "x"}, {})
            with open(path / "changes/aa.jsonl", "ab") as f:
                f.write(b'{"n": 2, "a')
            sync.write(path, conf, "Ala", {"map": "y"}, {"bb": 3, "aa": 1})
            lines = sync.read_logs(path)["aa"]
            self.assertEqual([(x["n"], x["seen"], x["set"]["map"]) for x in lines], [(1, {}, "x"), (2, {"bb": 3}, "y")])



class Files(unittest.TestCase):
    """Two laptops with their own folders, and one shared folder."""
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.top = Path(t.name)
        self.cloud = self.top / "cloud"
        for d in ("cloud", "ala", "bob"):
            (self.top / d).mkdir()
        self.on("ala")
        desktop.example()
        desktop.share(self.path, dict(name="Ala", folder=str(self.cloud)))
        self.poll()
        self.on("bob")
        self.assertEqual(desktop.join(dict(name="Bob", folder=str(self.cloud / "example")))["project"], "example")

    def on(self, laptop):
        desktop.ROOT = self.top / laptop
        self.path = desktop.ROOT / "example"

    def poll(self):
        s = desktop.state(self.path)
        return desktop.sync_now(self.path, s["shared"]["applied"], s["map_id"])

    def edit(self, change):
        s = desktop.state(self.path)
        change({x["name"]: x for x in s["spots"]}, s)
        return desktop.save(self.path, dict(version=s["version"], applied=s["shared"]["applied"], spots=s["spots"], courses=s["courses"]))

    def everyone(self):
        out = []
        for laptop in ("ala", "bob") * 3:
            self.on(laptop)
            self.poll()
            s = desktop.state(self.path)
            s["spots"] = [{k: v for k, v in x.items() if v or k == "note"} for x in s["spots"]]  # an empty column is no column
            out.append({k: s[k] for k in ("spots", "courses", "info")} | dict(q=s["shared"]["questions"]))
        self.assertEqual(out[4], out[5])
        return out[5]

    def of(self, event, name):
        return next(s for s in event["spots"] if s["name"] == name)

    def test_joining_gives_the_same_event_and_map(self):
        e = self.everyone()
        self.assertEqual((len(e["spots"]), [c["name"] for c in e["courses"]]), (7, ["TZ", "TU", "TD"]))
        self.assertEqual(e["info"]["TZ"]["pk"], 3)
        self.assertEqual(self.of(e, "S1")["id"], "s5168d5fcb87")
        self.on("bob")
        self.assertTrue(desktop.map_file(self.path).name.startswith("map-"))
        self.assertEqual(desktop.join(dict(name="Bob", folder=str(self.cloud / "example")))["project"], "example", "not a second time")
        self.assertEqual(desktop.projects(), ["example"])

    def test_nothing_new_writes_nothing(self):
        self.everyone()
        before = {f: f.read_bytes() for f in self.top.rglob("*") if f.is_file()}
        self.everyone()
        self.assertEqual({f: f.read_bytes() for f in self.top.rglob("*") if f.is_file()}, before)

    def test_work_goes_on_without_the_folder(self):
        self.cloud.rename(self.top / "gone")
        self.on("bob")
        self.edit(lambda n, s: n["S1"].update(note="offline"))
        self.assertTrue(self.poll()["offline"])
        self.edit(lambda n, s: n["S2"].update(lat="52.1000"))
        self.on("ala")
        self.edit(lambda n, s: s["courses"][0].update(climb=55))
        (self.top / "gone").rename(self.cloud)
        e = self.everyone()
        self.assertEqual((self.of(e, "S1")["note"], self.of(e, "S2")["lat"], e["courses"][0]["climb"], e["q"]), ("offline", "52.1000", 55, []))

    def test_the_same_flag_gives_a_question_and_one_answer(self):
        self.on("ala")
        self.edit(lambda n, s: n["S3"].update(lat="52.0990"))
        self.on("bob")
        self.edit(lambda n, s: n["S3"].update(lat="52.0980"))
        e = self.everyone()
        self.assertEqual([q["what"] for q in e["q"]], ["(3), its place"])
        a = next(a for a in e["q"][0]["answers"] if a["by"] == "Ala")
        self.on("bob")
        desktop.choose(self.path, e["q"][0]["part"], a["id"])
        e = self.everyone()
        self.assertEqual((e["q"], self.of(e, "S3")["lat"]), ([], "52.0990"))

    def test_an_old_screen_never_overwrites_silently(self):
        self.on("bob")
        s = desktop.state(self.path)  # Bob looks at this, while Ala's change arrives
        self.on("ala")
        self.edit(lambda n, s: (n["S3"].update(lat="52.0990"), n["S4"].update(note="new")))
        self.poll()
        self.on("bob")
        self.poll()
        next(x for x in s["spots"] if x["name"] == "S3")["lat"] = "52.0980"
        r = desktop.save(self.path, dict(version=s["version"], applied=s["shared"]["applied"], spots=s["spots"], courses=s["courses"]))
        self.assertEqual([q["what"] for q in r["shared"]["questions"]], ["(3), its place"])
        self.assertEqual(self.of(r, "S4")["note"], "new")

    def test_phones_and_excel_reach_the_others(self):
        self.on("ala")
        text = (self.path / "spots.csv").read_text(encoding="utf-8-sig").splitlines()
        phone = [text[0]] + [x.replace(",S1,,", ",S1,AB,").replace(",flag,,,", ",flag,,hung,") for x in text[1:] if ",S1," in x]
        phone.append("sabcdefabcde,New-1,XY,flag,,hung,52.1005,19.6020,wet,52.1005,19.6020,4,2027-01-15T07:10:05+01:00,")
        sent = dict(files=[dict(name="kuba.csv", data=base64.b64encode("\n".join(phone).encode()).decode())])
        self.assertIn("1 updated, 1 new", desktop.combine(self.path, sent)["message"])
        self.on("bob")
        f = self.path / "spots.csv"
        f.write_text(f.read_text(encoding="utf-8-sig").replace("by the path", "by the big path"), encoding="utf-8")
        e = self.everyone()
        self.assertEqual((self.of(e, "S1")["code"], self.of(e, "New-1")["code"], self.of(e, "S3")["note"], e["q"]), ("AB", "XY", "by the big path", []))

    def test_not_hung_reaches_the_others(self):
        time = "2027-01-15T07:10:05+01:00"
        self.on("ala")
        self.edit(lambda n, s: n["S1"].update(code="AB", status="hung", hung_at=time))
        self.assertEqual(self.of(self.everyone(), "S1")["code"], "AB")
        self.on("ala")
        s = next(s for s in desktop.state(self.path)["spots"] if s["name"] == "S1")
        phone = f"id,name,kind,status,lat,lon,taken_back\n{s['id']},S1,flag,planned,{s['lat']},{s['lon']},{time}"
        desktop.combine(self.path, dict(files=[dict(name="kuba.csv", data=base64.b64encode(phone.encode()).decode())]))
        e = self.everyone()
        self.assertEqual((self.of(e, "S1").get("code", ""), self.of(e, "S1").get("status"), e["q"]), ("", "planned", []))

    def test_phones_get_one_file_with_map_and_flags(self):
        self.on("ala")
        self.assertIn(f"{self.path.name}-for-phones.json", desktop.export(self.path, "phone", ""))
        m = json.loads((self.path / "export" / f"{self.path.name}-for-phones.json").read_text(encoding="utf-8"))
        self.assertEqual((m["lampion_map"], m["name"]), (1, self.path.name))
        self.assertEqual(m["spots"], (self.path / "spots.csv").read_text(encoding="utf-8-sig"))

    def test_an_event_has_one_id_on_every_laptop_and_phone(self):
        ids = []
        for laptop in ("ala", "bob"):
            self.on(laptop)
            desktop.export(self.path, "phone", "")
            ids.append(json.loads((self.path / "export" / f"{self.path.name}-for-phones.json").read_text(encoding="utf-8"))["event"])
        self.assertEqual(ids[0], ids[1])

    def test_an_event_keeps_its_id_when_it_is_shared_later(self):
        desktop.ROOT = self.top / "ola"
        desktop.example()
        path = desktop.ROOT / "example"
        before = desktop.event_id(path)
        s = desktop.state(path)
        desktop.save(path, dict(version=s["version"], spots=s["spots"], courses=s["courses"]))
        (self.top / "cloud2").mkdir()
        desktop.share(path, dict(name="Ola", folder=str(self.top / "cloud2")))
        self.assertEqual(desktop.event_id(path), before)

    def test_a_list_with_only_new_flags_belongs_to_its_event(self):
        self.on("ala")
        def send(event):
            text = f"id,name,code,kind,status,lat,lon,event_id\nsabcdefabcde,New-1,XY,flag,hung,52.1005,19.6020,{event}\n"
            return desktop.combine(self.path, dict(files=[dict(name="a.csv", data=base64.b64encode(text.encode()).decode())]))
        with self.assertRaisesRegex(desktop.Problem, "another event"):
            send("somethingelse")
        self.assertIn("new flag", send(desktop.event_id(self.path))["message"])
        self.assertNotIn("event_id", (self.path / "spots.csv").read_text(encoding="utf-8-sig"))

    def test_a_corrected_map_reaches_the_others(self):
        self.on("ala")
        image = desktop.map_file(self.path)
        world = desktop.world_file(image).read_text().splitlines()
        world[4] = str(float(world[4]) + 3)
        files = [dict(name="new.png", data=base64.b64encode(image.read_bytes()).decode()),
                 dict(name="new.pgw", data=base64.b64encode("\n".join(world).encode()).decode())]
        desktop.replace_map(self.path, dict(files=files))
        self.everyone()
        names = []
        for laptop in ("ala", "bob"):
            self.on(laptop)
            names.append(desktop.map_file(self.path).name)
            self.assertEqual(len(list((self.path / "old-maps").iterdir())), 2, "the old map is kept")
        self.assertEqual(names[0], names[1])

    def test_a_project_from_a_backup_loses_nothing(self):
        self.on("bob")
        shutil.copytree(self.path, self.top / "backup")
        self.edit(lambda n, s: n["S1"].update(note="after the backup"))
        self.poll()
        shutil.rmtree(self.path)
        (self.top / "backup").rename(self.path)
        self.edit(lambda n, s: n["S2"].update(note="in the old copy"))
        e = self.everyone()
        self.assertEqual((self.of(e, "S1")["note"], self.of(e, "S2")["note"], e["q"]), ("after the backup", "in the old copy", []))

    def test_a_copied_project_uses_its_own_log(self):
        self.on("bob")
        shutil.copytree(self.path, desktop.ROOT / "copy")
        self.edit(lambda n, s: n["S1"].update(note="one"))
        self.poll()
        self.path = desktop.ROOT / "copy"
        self.edit(lambda n, s: n["S2"].update(note="two"))
        self.poll()
        e = self.everyone()
        self.assertEqual((self.of(e, "S1")["note"], self.of(e, "S2")["note"]), ("one", "two"))

    def test_events_never_mix(self):
        other = json.loads((self.cloud / "example" / sync.EVENT).read_text())
        (self.cloud / "example" / sync.EVENT).write_text(json.dumps(dict(other, id="another")))
        with self.assertRaises(desktop.Problem):
            self.poll()

    def test_stopping_between_files_and_log_loses_nothing(self):
        self.on("ala")
        self.edit(lambda n, s: n["S1"].update(note="from Ala"))
        self.poll()
        self.on("bob")
        old = (self.path / "sync.json").read_bytes()
        self.poll()
        (self.path / "sync.json").write_bytes(old)  # as if the computer stopped just before this file
        e = self.everyone()
        self.assertEqual((self.of(e, "S1")["note"], e["q"]), ("from Ala", []))


if __name__ == "__main__":
    unittest.main(warnings="ignore")
