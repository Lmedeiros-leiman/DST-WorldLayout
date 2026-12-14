import math
import unittest

from worldeval import catalog
from worldeval.world import synthetic
from worldeval.checkers import trips


def roomy(width, height, ents=None):
    return synthetic(["#" * width for _ in range(height)], ents=ents)


class TripsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.cat = catalog.load()

    def test_weighted_opposing_destinations_choose_between(self):
        world = roomy(80, 80, {"pigking": [(5, 40)], "grass": [(74, 40)],
                               "beefalo": [(39, 10)], "reeds": [(39, 70)]})
        result = trips.check(world, self.cat)
        import re
        x = re.findall(r"tile \((\d+), (\d+)\)", result["notes"][0])[0][0]
        self.assertGreaterEqual(int(x), 20)
        self.assertLessEqual(int(x), 60)
        self.assertEqual([r["destination"] for r in result["rows"]],
                         ["Pig King", "beefalo", "reeds", "grass"])

    def test_island_destination_is_unreachable_and_reported(self):
        world = synthetic(["##########.#####"] * 30,
                          ents={"pigking": [(2, 15)], "grass": [(13, 15)]})
        result = trips.check(world, self.cat)
        self.assertIn("grass", result["figures"]["missing destinations"])
        self.assertTrue(any("unreachable on foot" in n for n in result["notes"]))

    def test_danger_three_excludes_nearby_candidates(self):
        world = roomy(70, 30, {"pigking": [(5, 15)], "houndmound": [(35, 15)]})
        result = trips.check(world, self.cat)
        location = result["notes"][0]
        self.assertNotIn("tile (35, 15)", location)
        safe = trips.check(roomy(70, 30, {"pigking": [(5, 15)]}), self.cat)
        self.assertLess(result["figures"]["candidate tiles (%)"], safe["figures"]["candidate tiles (%)"])

    def test_selected_areas_are_apart(self):
        world = roomy(180, 80, {"pigking": [(90, 40)]})
        result = trips.check(world, self.cat)
        locs = []
        for note in result["notes"]:
            if note.startswith("Area locations:"):
                import re
                locs = [(int(x), int(y)) for x, y in re.findall(r"tile \((\d+), (\d+)\)", note)]
        for i, (x, y) in enumerate(locs):
            for ox, oy in locs[:i]:
                self.assertGreaterEqual(math.hypot(x - ox, y - oy), trips.APART)

    def test_no_destinations_has_no_base_areas(self):
        result = trips.check(roomy(30, 30), self.cat)
        self.assertEqual(result["figures"]["base areas found"], 0)
        self.assertEqual(result["figures"]["best area mean trip (tiles)"], "n/a")


if __name__ == "__main__":
    unittest.main()
