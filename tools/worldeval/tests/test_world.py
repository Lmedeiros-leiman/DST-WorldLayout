import glob, math, os, unittest

from worldeval import catalog, world as worldmod

SAVES = sorted(glob.glob(os.path.expanduser("~/.cache/dsttest/out/*_save.lua")))


class Synthetic(unittest.TestCase):
    def setUp(self):
        self.w = worldmod.synthetic(
            ["#####.###",
             "#####.###",
             "#####.###"],
            ents={"pigking": [(0, 1)], "grass": [(8, 0), (8, 2)]},
            nodes=[("A:0:Forest", {2}), ("B:0:Plain", {1}), ("C:0:Rocky", set())],
            node_rows=["11122.333", "11122.333", "11122.333"],
            wormholes=[((4, 1), (6, 1))])

    def test_tile_and_point_round_trip(self):
        for t in [(0, 0), (4, 1), (8, 2)]:
            self.assertEqual(self.w.tile(*self.w.point(*t)), t)
        self.assertEqual(self.w.ent_tiles("pigking"), [(0, 1)])

    def test_land_parts(self):
        lab, sizes = self.w.land_parts
        self.assertEqual(sizes, [0, 15, 9])
        self.assertTrue(self.w.mainland[1, 0])
        self.assertFalse(self.w.mainland[1, 8])
        self.assertEqual(lab[0, 5], 0)

    def test_walk_stops_at_water(self):
        d = self.w.walk([(0, 1)])
        self.assertEqual(d[1, 4], 4)
        self.assertAlmostEqual(d[0, 1], math.sqrt(2))
        self.assertTrue(math.isinf(d[1, 6]))

    def test_walk_through_wormhole_and_limit(self):
        d = self.w.walk([(0, 1)], wormholes=True, wormhole_cost=2)
        self.assertEqual(d[1, 6], 6)
        self.assertEqual(d[1, 8], 8)
        self.assertTrue(math.isinf(self.w.walk([(0, 1)], limit=2)[1, 4]))

    def test_topology(self):
        self.assertEqual(self.w.node_at(*self.w.point(3, 0)).room, "Plain")
        self.assertEqual(self.w.task_links, {"A": {"B"}, "B": {"A"}, "C": set()})
        self.assertEqual(self.w.nearest_land(5, 1), (4, 1))

    def test_catalog(self):
        cat = catalog.load()
        self.assertEqual(cat["pigking"].kind, "landmark")
        self.assertEqual(cat.labelled(self.w, min_interest=2), {"Pig King": [(0, 1)]})
        self.assertEqual(sorted(cat.labelled(self.w)), ["Pig King", "grass"])
        self.w.ents["made_up_prefab"] = self.w.ents["grass"]
        self.assertEqual(cat.unknown(self.w), ["made_up_prefab"])


@unittest.skipUnless(SAVES, "no saves in ~/.cache/dsttest/out")
class RealSave(unittest.TestCase):
    def test_load(self):
        w = worldmod.load(SAVES[0])
        self.assertEqual(w.tiles.shape, (w.height, w.width))
        self.assertEqual(len(w.wormholes) * 2, len(w.ents["wormhole"]))
        self.assertTrue(w.land[w.tile(*w.spawn)[::-1]])
        self.assertEqual(w.node_at(*w.ents["pigking"][0]).room, "PigKingdom")
        self.assertTrue(math.isfinite(w.walk([w.tile(*w.spawn)])[w.tile(*w.ents["pigking"][0])[::-1]]))


if __name__ == "__main__":
    unittest.main()
