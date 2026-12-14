import unittest

from worldeval import catalog, world as worldmod
from worldeval.checkers import base_anywhere


class BaseAnywhere(unittest.TestCase):
    def setUp(self):
        self.cat = catalog.load()

    def test_strict_interest_reaches_spots(self):
        # 25x9 land gives many valid spots; interest lies at one end.
        w = worldmod.synthetic(["#" * 90 for _ in range(9)], ents={"pigking": [(2, 4)]})
        result = base_anywhere.check(w, self.cat)
        self.assertEqual(result["figures"]["spots"], 430)
        self.assertGreater(result["figures"]["nothing strict within 20 (%)"], 0.0)
        self.assertLess(result["figures"]["nothing strict within 20 (%)"], 100.0)
        self.assertLess(result["figures"]["nothing strict within 60 (%)"], 100.0)
        self.assertGreater(result["figures"]["nothing strict within 60 (%)"], 0.0)

    def test_separate_island_does_not_count(self):
        w = worldmod.synthetic(["#" * 30 + ".." + "#" * 9 for _ in range(9)], ents={"pigking": [(35, 4)]})
        result = base_anywhere.check(w, self.cat)
        self.assertGreater(result["figures"]["spots"], 0)
        self.assertEqual(result["figures"]["nothing strict within 20 (%)"], 100.0)

    def test_danger_only_within_reach(self):
        w = worldmod.synthetic(["#" * 100 for _ in range(9)], ents={"spiderden": [(20, 4)]})
        result = base_anywhere.check(w, self.cat)
        self.assertGreater(result["figures"]["danger 2+ within 20 (%)"], 0.0)
        self.assertLess(result["figures"]["danger 2+ within 20 (%)"], 100.0)

    def test_no_things(self):
        w = worldmod.synthetic(["#" * 40 for _ in range(9)])
        figures = base_anywhere.check(w, self.cat)["figures"]
        self.assertGreater(figures["spots"], 0)
        self.assertEqual(figures["nothing strict within 20 (%)"], 100.0)
        self.assertEqual(figures["nothing strict within 60 (%)"], 100.0)
        self.assertEqual(figures["nothing at all within 20 (%)"], 100.0)

    def test_no_spots(self):
        w = worldmod.synthetic(["#" * 10 for _ in range(5)])
        figures = base_anywhere.check(w, self.cat)["figures"]
        self.assertEqual(figures["spots"], 0)
        self.assertEqual(figures["nothing strict within 20 (%)"], "n/a")
        self.assertEqual(figures["danger 3 within 20 (%)"], "n/a")


if __name__ == "__main__":
    unittest.main()
