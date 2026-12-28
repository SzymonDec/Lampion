"""Tests for the printed maps and for combining: python tools/test_print.py. All places are made up."""
import argparse, contextlib, io, re, tempfile, unittest
from pathlib import Path

import lampion as L

EXAMPLES = Path(__file__).resolve().parent.parent / "examples"


class Print(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.dir = Path(t.name)
        self.columns, self.spots = L.read_spots(EXAMPLES / "spots.csv", quiet=True)

    def save(self, name="spots.csv"):
        with contextlib.redirect_stdout(io.StringIO()):
            L.save_spots(self.dir / name, self.columns, self.spots)
        return self.dir / name

    def draw(self, course=None, key=False, courses=EXAMPLES / "courses.csv", **more):
        with contextlib.redirect_stdout(io.StringIO()) as said:
            L.to_corel(argparse.Namespace(spots=self.save(), courses=courses, course=course, map=EXAMPLES / "example-map.png",
                                          output=self.dir / "o.svg", scale=10000, epsg=2180, answer_key=key, no_numbers=False, circle=5, **more))
        return re.findall(r'<g id="item-.*', (self.dir / "o.svg").read_text(encoding="utf-8")), said.getvalue()

    def test_a_key_shows_a_flag_where_it_is_on_the_map_not_where_gps_was(self):
        before, _ = self.draw("TZ", key=True)
        for s in self.spots:
            s.update(hung_lat="51.5", hung_lon="21.6", status="hung")
        after, said = self.draw("TZ", key=True)
        self.assertEqual(after, before)
        self.assertNotIn("left out", said)

    def test_all_controls_shows_every_flag_with_its_roles(self):
        items, said = self.draw()
        self.assertEqual(len(items), 7)
        self.assertIn("secret", said)
        courses = L.read_courses(EXAMPLES / "courses.csv", self.spots)
        self.assertEqual({s["name"]: L.roles_of(s, courses) for s in self.spots if s["name"] in ("S1", "S2")},
                         {"S1": "TZ 1, TU PM", "S2": "TZ PS, TU 1"})

    def test_all_controls_of_one_stage_leaves_the_others_out(self):
        rows = (EXAMPLES / "courses.csv").read_text(encoding="utf-8-sig").split("\n")
        courses = self.dir / "courses.csv"
        courses.write_text("\n".join([rows[0], *("D1-" + r for r in rows[1:] if r.startswith("TZ,")), "D2-TU,S5,PK,"]) + "\n", encoding="utf-8")
        used = [r for r in rows if r.startswith("TZ,")]
        self.assertEqual(len(self.draw(courses=courses, stage="D1")[0]), len(used))
        self.assertEqual(len(self.draw(courses=courses, stage="D2")[0]), 1)
        self.assertEqual(len(self.draw(courses=courses)[0]), 7)

    def test_planned_flags_are_numbers(self):
        self.assertEqual([L.shown(dict(name=n, code=c)) for n, c in (("4", ""), ("S4", ""), ("s4-2", ""), ("4", "AB"), ("START", ""), ("New-1", ""), ("SOWA", ""))],
                         ["(4)", "(4)", "(4-2)", "AB", "START", "New-1", "SOWA"])
        self.assertEqual([L.next_name([dict(name=n) for n in names]) for names in ([], ["S4", "START"], ["9", "S10"])], ["1", "5", "11"])

    def combine(self, mine, phone):
        head = "id,name,code,kind,status,lat,lon,note,hung_at"
        (self.dir / "mine.csv").write_text(f"{head}\n{mine}\n", encoding="utf-8")
        (self.dir / "kuba.csv").write_text(f"{head},taken_back\n{phone}\n", encoding="utf-8")
        a = argparse.Namespace(spots=self.dir / "mine.csv", phones=[self.dir / "kuba.csv"], answers={}, conflicts=[])
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            L.combine(a)
        columns, spots = L.read_spots(self.dir / "mine.csv", quiet=True)
        self.assertNotIn("taken_back", columns)
        return spots[0], said.getvalue(), a.conflicts

    def test_no_note_is_lost(self):
        for mine, phone, both in (("big oak", "", "big oak"), ("", "wet", "wet"), ("knoll", "knoll; wet", "knoll; wet"), ("big knoll", "knoll", "big knoll"),
                                  ("knoll; mud", "knoll; wet", "knoll; mud; wet"), ("big oak", "knoll", "big oak; knoll")):
            s, said, _ = self.combine(f"s1,1,,flag,planned,52.1,19.6,{mine},", f"s1,1,AB,flag,hung,52.1,19.6,{phone},2027-01-15T07:00:00+01:00,")
            self.assertEqual((s["note"], s["code"], "another note" in said), (both, "AB", both in ("knoll; mud; wet", "big oak; knoll")))

    def test_not_hung_takes_back_only_that_hanging(self):
        seven, eight, nine = (f"2027-01-15T0{h}:00:00+01:00" for h in (7, 8, 9))
        hung = f"s1,1,AB,flag,hung,52.1,19.6,wet,{seven}"
        s, said, _ = self.combine(hung, f"s1,1,,flag,planned,52.1,19.6,wet,,{seven}")
        self.assertEqual((s["status"], s["code"], s["hung_at"], s["note"]), ("planned", "", "", "wet"))
        self.assertIn("(1): not hung after all, says kuba", said)
        self.assertIn("1 updated", said)
        for back in ("", eight):  # someone else hung it
            self.assertEqual(self.combine(hung, f"s1,1,,flag,planned,52.1,19.6,wet,,{back}")[0]["code"], "AB")
        s, _, asked = self.combine(hung, f"s1,1,CD,flag,hung,52.1,19.6,wet,{nine},{eight}|{seven}")  # hung again: no question
        self.assertEqual((s["code"], s["hung_at"], asked), ("CD", nine, []))

    def test_lists_are_known_by_what_is_inside(self):
        head = "id,name,code,kind,status,lat,lon,hung_at,moved_lat,moved_lon,taken_back,sent_by,sent_at,sent_from\n"
        day = "2027-01-15T"
        def row(id, code, time, at, phone, moved=",", back="", by="Kuba"):
            return f"{id},{id[1]},{code},flag,{'hung' if code else 'planned'},52.1,19.6{id[1]},{time and day + time},{moved},{back and day + back},{by},{day}{at},{phone}\n"
        def go(*phones):
            (self.dir / "mine.csv").write_text("id,name,code,kind,status,lat,lon,hung_at\n" + "".join(f"s{n},{n},,flag,planned,52.1,19.6{n},\n" for n in "123"), encoding="utf-8")
            files = []
            for i, rows in enumerate(phones):
                files.append(self.dir / f"DOC-{i}.csv")
                files[-1].write_text(head + "".join(rows), encoding="utf-8")
            a, said = argparse.Namespace(spots=self.dir / "mine.csv", phones=files, answers={}, conflicts=[]), io.StringIO()
            with contextlib.redirect_stdout(said):
                L.combine(a)
            columns, spots = L.read_spots(self.dir / "mine.csv", quiet=True)
            self.assertFalse(set(columns) & set(L.SENT))
            return {s["name"]: (s["code"], s["lat"]) for s in spots}, said.getvalue(), a.conflicts
        old = [row("s1", "AB", "07:00", "08:00", "pa", moved="52.2,19.61"), row("s2", "CD", "07:10", "08:00", "pa"), row("s3", "EF", "07:20", "08:00", "pa")]
        new = [row("s1", "AC", "07:00", "09:00", "pa", moved="52.3,19.61"), row("s2", "", "", "09:00", "pa", back="07:10"), row("s3", "", "", "09:00", "pa")]
        for files in ((old, new), (new, old)):  # the newer one counts, but nothing that hung is lost
            flags, said, asked = go(*files)
            self.assertEqual(([v[0] for v in flags.values()], float(flags["1"][1]), asked), (["AC", "", "EF"], 52.3, []))
            self.assertIn("Kuba, sent 2027-01-15 09:00. This is a newer list", said)
        _, said, asked = go(old, [row("s1", "XY", "07:30", "08:30", "pb")])  # another phone, another Kuba
        self.assertEqual([[x["list"] for x in c["choices"]] for c in asked], [["Kuba", "Kuba (2)"]])

    def test_a_photo_is_not_a_list(self):
        self.save()
        (self.dir / "photo.jpg").write_bytes(b"\xff\xd8\xff\xe0")
        with self.assertRaisesRegex(SystemExit, "photo.jpg is not a list of flags"):
            L.combine(argparse.Namespace(spots=self.dir / "spots.csv", phones=[self.dir / "photo.jpg"], answers={}, conflicts=[]))

    def test_a_question_about_a_place_says_where_both_places_are(self):
        self.save()
        s = next(s for s in self.spots if s["name"] == "S4")
        self.columns += ["moved_lat", "moved_lon"]
        s.update(moved_lat="52.1000", moved_lon="19.6030", lat="52.0990", _lat=52.0990)
        a = argparse.Namespace(spots=self.dir / "spots.csv", phones=[self.save("kuba.csv")], answers={}, conflicts=[])
        with contextlib.redirect_stdout(io.StringIO()):
            L.combine(a)
        self.assertEqual([(c["name"], [(x["lat"], x["lon"]) for x in c["choices"]]) for c in a.conflicts],
                         [("(4), its place", [(52.0996, 19.603), (52.1, 19.603)])])


if __name__ == "__main__":
    unittest.main()
