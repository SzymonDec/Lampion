"""Are the answers in test/fixtures still what lampion.py gives? python tools/test_fixtures.py"""
import json, math, unittest

import make_fixtures


class Fixtures(unittest.TestCase):
    def same(self, saved, now, where):
        if isinstance(now, dict):
            self.assertEqual(saved.keys(), now.keys(), where)
            for k in now:
                self.same(saved[k], now[k], f"{where}/{k}")
        elif isinstance(now, (list, tuple)):
            self.assertEqual(len(saved), len(now), where)
            for i, (a, b) in enumerate(zip(saved, now)):
                self.same(a, b, f"{where}/{i}")
        elif isinstance(now, float):  # another computer may calculate the last digits differently
            self.assertTrue(math.isclose(saved, now, rel_tol=1e-8, abs_tol=1e-6), f"{where}: {saved} is now {now}")
        else:
            self.assertEqual(saved, now, where)

    def test_the_saved_answers_are_not_old(self):
        for name, now in make_fixtures.make().items():
            saved = json.loads((make_fixtures.FIXTURES / name).read_text(encoding="utf-8"))
            self.same(saved, now, f"{name} is old, run tools/make_fixtures.py. Different")


if __name__ == "__main__":
    unittest.main()
