"""Tests for the rules in lampion.py: python tools/test_rules.py. All places are made up.

The expected numbers are worked out by hand, not copied from the program. For a latitude p
the size of one degree is known (WGS84):

    north  111132.95 - 559.82 cos 2p + 1.18 cos 4p   at 52.1: 111269 m
    east   111412.84 cos p - 93.5 cos 3p             at 52.1:  68525 m
"""
import contextlib, io, os, tempfile, unittest
from pathlib import Path
from unittest import mock

import desktop, sync
import lampion as L

EXAMPLES = Path(__file__).resolve().parent.parent / "examples"


def place(name, north, east, kind="flag"):
    """A spot, in degrees from 52.1, 19.6."""
    return dict(id="s" + name, name=name, kind=kind, _lat=52.1 + north, _lon=19.6 + east)


class Measure(unittest.TestCase):
    def setUp(self):
        # Around three sides of a rectangle:
        #   START to 1      0.003 north  x 111269 = 333.8 m
        #   1 to BEND       0.004 east   x  68520 = 274.1 m (a degree is 5 m shorter there)
        #   BEND to FINISH  0.003 south           = 333.8 m, together 941.7 m
        self.start, self.one = place("START", 0, 0, "start"), place("1", .003, 0)
        self.bend, self.finish = place("BEND", .003, .004, "bend"), place("FINISH", 0, .004, "finish")
        self.spots = [self.start, self.one, self.bend, self.finish]
        self.course = [(self.start, "start", ""), (self.one, "PK", ""), (self.bend, "bend", ""), (self.finish, "finish", "")]

    def limit(self, name, **more):
        m = L.measure(name, self.course, self.spots, **more)
        return m["basic"], m["late"]

    def decoy(self, north, role, near="1", **more):
        s = place("2", .003 + north, 0)
        return L.measure("TZ", [*self.course, (s, role, near)], [*self.spots, s], **more)

    def test_the_known_answer_for_the_example(self):
        # Metres north and east:  START-1 33.4, 239.8 = 242.1   1-3 189.2, 191.9 = 269.4
        #                         3-4     11.1, 328.9 = 329.1   4-FINISH 77.9, 34.3 = 85.1
        # Together 925.8 m. By day 0.9258 x 20 + 3 PK + 40 / 10 = 25.5, so 26. A quarter is 6.5, so 7.
        _, spots = L.read_spots(EXAMPLES / "spots.csv", quiet=True)
        m = L.measure("TZ", L.read_courses(EXAMPLES / "courses.csv", spots)["TZ"], spots, climb=40)
        self.assertAlmostEqual(m["length"], 925.8, delta=.2)
        self.assertEqual((f"{m['length'] / 1000:.2f}", len(m["controls"]), m["basic"], m["late"]), ("0.93", 3, 26, 7))

    def test_length_goes_through_bends_and_not_through_decoys(self):
        self.assertAlmostEqual(L.measure("TZ", self.course, self.spots)["length"], 941.7, delta=.1)
        m = self.decoy(.0005, "PS")
        self.assertAlmostEqual(m["length"], 941.7, delta=.1)
        self.assertEqual([s["name"] for s in m["controls"]], ["1"])

    def test_time_limit_by_day_and_night_and_with_climb(self):
        # Minutes: 0.9417 km x minutes per km + 1 for the PK + climb / 10, always rounded up.
        self.assertEqual(self.limit("TZ"), (20, 5))  # 18.83 + 1 = 19.83, a quarter of 20 is 5
        self.assertEqual(self.limit("TZ", night=True), (25, 7))  # 23.54 + 1 = 24.54, 6.25
        self.assertEqual(self.limit("TZ", climb=40), (24, 6))  # 19.83 + 4 = 23.83
        self.assertEqual(self.limit("TU"), (23, 6))  # 21.19 + 1 = 22.19, 5.75
        self.assertEqual(self.limit("TU", night=True), (27, 7))  # 25.90 + 1 = 26.90, 6.75
        self.assertEqual(self.limit("TM"), (25, 7))  # 23.54 + 1 = 24.54, 6.25
        self.assertEqual(self.limit("TP", night=True, climb=15), (34, 9))  # 30.61 + 1 + 1.5 = 33.11, 8.5

    def test_a_whole_number_of_minutes_is_not_rounded_up(self):
        course = [(self.start, "start", ""), (dict(self.start, id="sF", kind="finish"), "finish", "")]  # 0 m, no PK
        m = [L.measure("TZ", course, self.spots, climb=c) for c in (80, 81)]
        self.assertEqual([(x["basic"], x["late"]) for x in m], [(8, 2), (9, 3)])

    def test_the_category_is_found_in_the_name(self):
        per_km = {n: L.measure(n, self.course, self.spots)["per_km"] for n in ("TZ", "E1-TZ", "tz 2", "E2-TU", "TRASA TD", "FAMILY", "TZX")}
        self.assertEqual(per_km, {"TZ": 20, "E1-TZ": 20, "tz 2": 20, "E2-TU": 22.5, "TRASA TD": 27.5, "FAMILY": None, "TZX": None})
        self.assertEqual(self.limit("FAMILY"), (None, None))
        self.assertEqual([L.stage_of(n) for n in ("E1-TZ", "TZ", "E1-TZ-2")], ["E1", "", "E1"])

    def test_decoys_too_close(self):
        # 0.0002 north = 22.3 m. A PS needs 2 mm: 20 m at 1:10000 and 30 m at 1:15000.
        # 0.0004 north = 44.5 m. A PM needs 5 mm: 50 m at 1:10000.
        for north, role, scale, gap, least in ((.0002, "PS", 10000, 22.3, 20), (.0002, "PS", 15000, 22.3, 30), (.0004, "PM", 10000, 44.5, 50)):
            [d] = self.decoy(north, role, scale=scale)["decoys"]
            self.assertAlmostEqual(d["gap"], gap, delta=.1)
            self.assertEqual((d["spot"]["name"], d["near"]["name"], d["least"]), ("2", "1", least))

    def test_a_decoy_without_its_pk_and_a_course_without_a_start(self):
        m = self.decoy(.0005, "PS", near="7")
        self.assertEqual((m["decoys"], m["problems"]), ([], ["PS (2) needs a PK on this course."]))
        self.assertEqual(L.measure("TZ", self.course, self.spots)["problems"], [])
        for course in ([], self.course[1:], self.course[:-1]):
            self.assertEqual(len(L.measure("TZ", course, self.spots)["problems"]), 1)

    def test_other_flags_near_a_pk(self):
        # 0.0008 north = 89.0 m and 0.0010 north = 111.3 m from the PK. The bend is no flag.
        near, far, bend = place("8", .0038, 0), place("9", .0040, 0), place("B2", .0031, 0, "bend")
        found = L.measure("TZ", self.course, [*self.spots, near, far, bend])["nearby"]
        self.assertEqual([(x["spot"]["name"], x["near"]["name"]) for x in found], [("8", "1")])
        self.assertAlmostEqual(found[0]["gap"], 89.0, delta=.1)
        self.assertEqual(L.measure("TZ", self.course, [*self.spots, near], near=80)["nearby"], [])
        self.assertEqual(self.decoy(.0008, "PS")["nearby"], [])  # a decoy of this course

    def suggested(self, course, *spots, **more):
        return [(d["spot"]["name"], d["role"], d["near"]["name"]) for d in L.suggest(course, [*self.spots, *spots], **more)]

    def test_flags_near_a_pk_are_suggested_as_decoys(self):
        # North of the PK: 0.0001 = 11.1 m, 0.0002 = 22.3 m, 0.0004 = 44.5 m, 0.0005 = 55.6 m, 0.0008 = 89.0 m, 0.0010 = 111.3 m.
        flags = [place(str(n), .003 + n / 10000, 0) for n in (2, 4, 5, 8, 10)] + [place("11", .0031, 0), place("B2", .0031, 0, "bend")]
        self.assertEqual(self.suggested(self.course, *flags), [("2", "PS", "1"), ("4", "PS", "1"), ("5", "PM", "1"), ("8", "PM", "1"), ("11", "", "1")])
        # At 1:15000 a PS needs 30 m, a PM 75 m, and the circle is 150 m.
        self.assertEqual(self.suggested(self.course, *flags, scale=15000), [("2", "", "1"), ("4", "PS", "1"), ("5", "PS", "1"), ("8", "PM", "1"), ("10", "PM", "1"), ("11", "", "1")])

    def test_a_flag_between_two_pk_goes_with_the_nearest(self):
        # The second PK is 0.0010 north of the first. The flag is 66.8 m from the first and 44.5 m from the second.
        second, flag = place("7", .0040, 0), place("2", .0036, 0)
        course = [*self.course[:2], (second, "PK", ""), *self.course[2:]]
        self.assertEqual(self.suggested(course, second, flag), [("2", "PS", "7")])
        self.assertEqual(self.suggested([*course, (flag, "PM", "1")], second, flag), [])  # already on the course: never changed


class Files(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.dir = Path(t.name)

    def file(self, name, text, encoding="utf-8"):
        (self.dir / name).write_bytes(text.encode(encoding))
        return self.dir / name

    def refuses(self, text, message, encoding="utf-8"):
        with self.assertRaises(SystemExit) as stop:
            L.read_spots(self.file("bad.csv", text, encoding), quiet=True)
        self.assertIn(message, str(stop.exception))

    def excel(self):
        """What Polish Excel saves: a BOM, semicolons, decimal commas and Windows line ends."""
        return self.file("spots.csv", '\ufeffid;name;code;kind;lat;lon;note;Kolor\r\ns1;START;;start;52,1015;19,5975;;\r\n'
                                      's2;1;ab;;52,1012;19,601;"źródło; obok ""starej"" ścieżki";żółty\r\n')

    def test_spots_from_polish_excel(self):
        columns, spots = L.read_spots(self.excel())
        self.assertEqual(columns, ["id", "name", "code", "kind", "lat", "lon", "note", "kolor"])
        self.assertEqual([(s["name"], s["kind"], s["_lat"], s["_lon"]) for s in spots],
                         [("START", "start", 52.1015, 19.5975), ("1", "flag", 52.1012, 19.601)])
        self.assertEqual((spots[1]["note"], spots[1]["kolor"]), ('źródło; obok "starej" ścieżki', "żółty"))

    def test_saving_keeps_semicolons_and_unknown_columns(self):
        path = self.excel()
        columns, spots = L.read_spots(path)
        spots[1]["note"] = "bród"
        with contextlib.redirect_stdout(io.StringIO()):
            L.save_spots(path, columns, spots)
        text = path.read_text(encoding="utf-8-sig")
        self.assertTrue(text.startswith("id;name;code;"))
        self.assertIn("52,1012;19,601;bród;", text)
        _, again = L.read_spots(path)
        self.assertEqual((again[1]["note"], again[1]["kolor"], again[1]["_lat"]), ("bród", "żółty", 52.1012))
        self.assertEqual(len(list(self.dir.glob("spots-before-*.csv"))), 1)

    def test_courses_from_polish_excel(self):
        _, spots = L.read_spots(self.excel())
        path = self.file("courses.csv", "\ufeffCourse;Spot;Role;Near;Uwagi\r\ne1-tz;start;;;\r\ne1-tz;1;pk;;łatwy\r\n;;;;\r\n")
        courses = L.read_courses(path, spots)
        self.assertEqual({n: [(s["name"], role, near) for s, role, near in c] for n, c in courses.items()},
                         {"E1-TZ": [("START", "start", ""), ("1", "PK", "")]})

    def test_bad_lists_are_refused(self):
        self.refuses("name,lat\n1,52.1\n", "no column called lon")
        self.refuses("name,lat,lon\n1,19.6,52.1\n", "outside Poland")
        self.refuses("name,lat,lon\n1,52.1,\n", "missing or is not a number")
        self.refuses("name,lat,lon\n,52.1,19.6\n", "has no name")
        self.refuses("name,lat,lon\na,52.1,19.6\nA,52.1,19.7\n", "used twice")
        self.refuses("name,lat,lon,kind\n1,52.1,19.6,tree\n", "unknown kind")
        self.refuses("name,lat,lon,note\n1,52.1,19.6,bród\n", "not a list of flags", "cp1250")

    def test_a_quote_that_is_never_closed_does_not_swallow_flags(self):
        # Flags 2 and 3 would become part of the note of flag 1, without a word.
        self.refuses('name,lat,lon,note\n1,52.1,19.6,"big tree\n2,52.1,19.7,\n3,52.1,19.8,\n', "never closed")

    def test_text_after_a_comma_is_never_dropped(self):
        # Without quotes around the note, "left" is one cell too many.
        self.refuses("name,lat,lon,note\n1,52.1,19.6,by the path, left\n", "line 2: 'left' is in a column that has no name")

    def test_the_line_in_a_message_is_the_line_in_the_file(self):
        self.refuses("name,lat,lon\n\n\n1,x,19.6\n", "line 4")
        self.refuses('name,note,lat,lon\n1,"two\nlines",52.1,19.6\n2,,x,19.6\n', "line 4")

    def test_a_file_that_is_locked_for_a_moment_is_saved(self):
        path, real, tries = self.file("a.csv", "old"), Path.replace, []

        def locked_twice(new, old):
            tries.append(1)
            if len(tries) < 3:
                raise PermissionError
            return real(new, old)
        with mock.patch.object(Path, "replace", locked_twice):
            L.swap_in(path, b"new")
        self.assertEqual((path.read_text(), len(tries)), ("new", 3))

    def test_a_new_file_is_on_the_disk_before_the_old_one_goes(self):
        spots = [dict(id="s1", name="1", lat="52.1", lon="19.6")]
        for save in (lambda p: L.save_spots(p, L.FIELDS, spots, copy_old=False), lambda p: desktop.write_safely(p, "new 1"),
                     lambda p: sync.swap_in(p, b"new 1")):
            path, seen = self.file("a.csv", "old"), []

            def fsync(_):
                seen.append((path.read_text(), "1" in path.with_name("a.csv.new").read_text(encoding="utf-8-sig")))
            with mock.patch.object(os, "fsync", fsync):
                save(path)
            self.assertEqual(seen, [("old", True)])  # the new file is complete and the old one still there
            self.assertIn("1", path.read_text(encoding="utf-8-sig"))


if __name__ == "__main__":
    unittest.main()
