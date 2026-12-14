import unittest

from worldeval import catalog, world as worldmod
from worldeval.checkers import wormholes


class WormholesTests(unittest.TestCase):
    def setUp(self):
        self.cat = catalog.load()

    def test_pair_shortens_long_mainland_trip(self):
        rows = ["#" * 81 for _ in range(3)]
        w = worldmod.synthetic(rows, ents={"pigking": [(80, 1)]}, wormholes=[((0, 1), (80, 1))])
        result = wormholes.check(w, self.cat)
        self.assertGreater(result["rows"][0]["own saving (tiles)"], 40)
        self.assertEqual(result["rows"][0]["verdict"], "useful")
        self.assertLess(result["figures"]["mean trip with wormholes (tiles)"],
                        result["figures"]["mean trip without wormholes (tiles)"])

    def test_nearby_pair_is_wasted(self):
        w = worldmod.synthetic(["#" * 20], ents={"pigking": [(10, 0)]}, wormholes=[((2, 0), (7, 0))])
        result = wormholes.check(w, self.cat)
        self.assertEqual(result["figures"]["wasted pairs"], 1)
        self.assertEqual(result["rows"][0]["verdict"], "wasted")

    def test_pair_joins_two_islands(self):
        w = worldmod.synthetic(["#####.#####"], ents={"pigking": [(1, 0), (9, 0)]},
                               wormholes=[((1, 0), (9, 0))])
        result = wormholes.check(w, self.cat)
        self.assertEqual(result["rows"][0]["verdict"], "joins separate land")
        self.assertEqual(result["rows"][0]["own saving (tiles)"], "no path on foot")

    def test_no_wormholes_has_na_network_figures(self):
        w = worldmod.synthetic(["#####"], ents={"pigking": [(2, 0)]})
        result = wormholes.check(w, self.cat)
        self.assertEqual(result["figures"]["pairs"], 0)
        self.assertEqual(result["figures"]["wasted pairs"], 0)
        self.assertNotEqual(result["figures"]["mean trip without wormholes (tiles)"], "n/a")
        for name in ("mean trip with wormholes (tiles)", "network shrinks trips by (%)",
                     "best pair saves (%)", "mainland not served (%)"):
            self.assertEqual(result["figures"][name], "n/a")

    def test_world_wormholes_restored(self):
        w = worldmod.synthetic(["#" * 20], ents={"pigking": [(10, 0)]}, wormholes=[((1, 0), (18, 0))])
        before = list(w.wormholes)
        wormholes.check(w, self.cat)
        self.assertEqual(w.wormholes, before)


if __name__ == "__main__":
    unittest.main()
