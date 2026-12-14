import unittest

from worldeval import catalog, world as worldmod
from worldeval.checkers import biome_mix


class BiomeMix(unittest.TestCase):
    def run_check(self, world):
        cat = catalog.load()
        return biome_mix.check(world, cat), cat

    def test_usefulness_basics_and_missing_required(self):
        world = worldmod.synthetic(
            ["#" * 24, "#" * 24],
            ents={"pigking": [((1 - 24 / 2) * 4, (0 - 2 / 2) * 4)],
                  "grass": [((20 - 24 / 2) * 4, (0 - 2 / 2) * 4)],
                  "made_up_prefab": [((22 - 24 / 2) * 4, (0 - 2 / 2) * 4)]},
            nodes=[("Make a pick:0:Forest", set()), ("Make a pick:1:Clearing", set())],
            node_rows=["1" * 12 + "2" * 12, "1" * 12 + "2" * 12],
        )
        # Split ownership into two 24-tile nodes; synthetic positions are tile coordinates.
        world.node_of[:] = 1
        world.node_of[:, 12:] = 2
        world.ents["pigking"] = worldmod.np.array([world.point(1, 0)])
        world.ents["made_up_prefab"] = worldmod.np.array([world.point(22, 0)])
        world.nodes[0].area = 24
        world.nodes[1].area = 24
        result, _ = self.run_check(world)
        self.assertEqual(result["rows"][0]["median usefulness"], 0)
        self.assertEqual(result["rows"][0]["empty (%)"], 50.0)
        self.assertEqual(result["figures"]["land with nothing at all (%)"], 0.0)
        self.assertEqual(result["figures"]["missing required tasks"], ", ".join(sorted(
            biome_mix.REQUIRED - {"Make a pick"})))
        self.assertTrue(any("1 prefab is missing" in note for note in result["notes"]))

    def test_cap_and_other_task_are_measured(self):
        world = worldmod.synthetic(
            ["#" * 25],
            ents={"pigking": [(0, 0)], "oasislake": [(1, 0)], "antlion_spawner": [(2, 0)],
                  "beequeenhive": [(3, 0)], "dragonfly_spawner": [(4, 0)]},
            nodes=[("ModBiome:0:OddRoom", set())], node_rows=["1" * 25],
        )
        result, _ = self.run_check(world)
        self.assertEqual(result["rows"][0]["kind"], "other")
        self.assertEqual(result["rows"][0]["median usefulness"], 4)
        self.assertEqual(result["figures"]["other tasks"], "ModBiome")
        self.assertTrue(any("not judged against any expectation" in note for note in result["notes"]))

    def test_headline_uses_mainland_tiles_and_taskless_nodes(self):
        # node 1 is half mainland (nothing on it), half island (Pig King); node 2 has no task
        world = worldmod.synthetic(
            ["#" * 50 + ".." + "#" * 25],
            ents={"pigking": [(60, 0)], "beequeenhive": [(40, 0)]},
            nodes=[("A:0:Mixed", set()), ("START", set())],
            node_rows=["1" * 25 + "2" * 25 + ".." + "1" * 25],
        )
        result, _ = self.run_check(world)
        self.assertEqual(result["figures"]["land with nothing useful (%)"], 50.0)
        self.assertEqual(result["rows"][0]["empty (%)"], 0.0)

    def test_small_mainland_part_of_a_node_still_counts(self):
        world = worldmod.synthetic(
            ["#" * 40 + ".." + "#" * 12], ents={"pigking": [(2, 0)]},
            nodes=[("A:0:Room", set()), ("B:0:Room", set())],
            node_rows=["1" * 25 + "2" * 15 + ".." + "2" * 12],
        )
        result, _ = self.run_check(world)
        self.assertEqual(result["figures"]["land with nothing useful (%)"], 37.5)


    def test_tile_weighted_empty_share(self):
        world = worldmod.synthetic(
            ["#" * 40], ents={"pigking": [((1 - 40 / 2) * 4, -2)]},
            nodes=[("A:0:Rich", set()), ("B:0:Empty", set())],
            node_rows=["1" + "2" * 39],
        )
        # Give the rich node its minimum required size and the empty node the remaining land.
        world.node_of[0, :20] = 1
        world.node_of[0, 20:] = 2
        world.ents["pigking"] = worldmod.np.array([world.point(5, 0)])
        world.ents["grass"] = worldmod.np.empty((0, 2))
        world.ents["made_up_prefab"] = worldmod.np.empty((0, 2))
        result, _ = self.run_check(world)
        self.assertEqual(result["figures"]["land with nothing useful (%)"], 50.0)
        self.assertEqual(result["figures"]["median usefulness"], 0)

    def test_no_nodes_or_attractions(self):
        world = worldmod.synthetic(["###"], nodes=[], node_rows=["..."])
        result, _ = self.run_check(world)
        self.assertEqual(result["figures"]["tasks"], 0)
        self.assertEqual(result["figures"]["attractions present"], 0)
        self.assertIsNotNone(result["layers"]["usefulness"])


if __name__ == "__main__":
    unittest.main()
