import unittest

import numpy as np

from worldeval import catalog, world as worldmod
from worldeval.checkers import biome_mix, rings, trips


class Round3(unittest.TestCase):
    def test_route_skips_a_wormhole_that_needs_a_longer_walk(self):
        w = worldmod.synthetic(["#" * 20] * 5, wormholes=[((2, 1), (14, 2))])
        distances = w.walk([(14, 2)], wormholes=True)
        legs = trips._route(w, (3, 2), distances)
        self.assertEqual(distances[2, 3], 11)
        self.assertEqual(len(legs), 1)
        self.assertEqual(len(legs[0]), 12)

    def test_portal_on_the_shore_is_zero_tiles_from_itself(self):
        w = worldmod.synthetic([".######"], ents={"multiplayer_portal": [(0, 0)]},
                               nodes=[("A:0:R", set())], node_rows=[".111111"])
        rows = rings.check(w, catalog.load())["rows"]
        self.assertEqual([r["walk"] for r in rows if r["piece"] == "spawn portal"], [0])

    def test_portal_in_a_channel_starts_on_the_mainland(self):
        w = worldmod.synthetic(["##.######"], ents={"multiplayer_portal": [(2, 0)], "pigking": [(6, 0)]},
                               nodes=[("A:0:R", set())], node_rows=["11.111111"])
        rows = rings.check(w, catalog.load())["rows"]
        self.assertEqual([r["walk"] for r in rows if r["piece"] == "Pig King"], [3])

    def test_only_ocean_underscore_names_are_water(self):
        w = worldmod.synthetic(["##"])
        w.tile_ids.update({"OCEANIC_GRASS": 250, "OCEAN_MOD": 251})
        self.assertEqual(w.mod_tiles, {"OCEANIC_GRASS": 250})

    def test_heatmap_shows_the_mainland_part_by_what_stands_on_it(self):
        w = worldmod.synthetic(
            ["#" * 50 + ".." + "#" * 25], ents={"pigking": [(60, 0)]},
            nodes=[("A:0:Mixed", set())], node_rows=["1" * 50 + ".." + "1" * 25])
        layer = np.asarray(biome_mix.check(w, catalog.load())["layers"]["usefulness"])
        self.assertFalse(np.array_equal(layer[0, 0], layer[0, -1]))


if __name__ == "__main__":
    unittest.main()
