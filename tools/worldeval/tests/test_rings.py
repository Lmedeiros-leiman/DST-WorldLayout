import unittest

from worldeval import catalog, world as worldmod
from worldeval.checkers import rings


class RingsTests(unittest.TestCase):
    def setUp(self):
        self.cat = catalog.load()

    def run_check(self, world):
        return rings.check(world, self.cat)

    def test_chain_has_breadth_first_rings(self):
        world = worldmod.synthetic(
            ["########"], ents={"multiplayer_portal": [(0, 0)]},
            nodes=[("A:0:Room", {2}), ("B:0:Room", {1, 3}),
                   ("C:0:Room", {2, 4}), ("D:0:Room", {3})],
            node_rows=["1234...."])
        result = self.run_check(world)
        self.assertEqual(result["figures"]["deepest ring"], 3)
        self.assertEqual(result["figures"]["tasks per ring"], "0:1 1:1 2:1 3:1")

    def test_branch_shares_ring_one(self):
        world = worldmod.synthetic(
            ["#####"], ents={"multiplayer_portal": [(0, 0)]},
            nodes=[("A:0:Room", {2, 3}), ("B:0:Room", {1}), ("C:0:Room", {1})],
            node_rows=["123.."])
        self.assertEqual(self.run_check(world)["figures"]["tasks per ring"], "0:1 1:2")

    def test_tasks_linked_through_connector(self):
        world = worldmod.synthetic(
            ["####"], ents={"multiplayer_portal": [(0, 0)]},
            nodes=[("A:0:Room", {2}), ("REGION_LINK_1", {1, 3}), ("B:0:Room", {2})],
            node_rows=["1233"])
        result = self.run_check(world)
        self.assertEqual(result["figures"]["tasks per ring"], "0:1 1:1")

    def test_separate_island_gets_no_ring(self):
        world = worldmod.synthetic(
            ["###.###"], ents={"multiplayer_portal": [(0, 0)]},
            nodes=[("A:0:Room", set()), ("B:0:Room", set())],
            node_rows=["111.222"])
        result = self.run_check(world)
        self.assertIn("B", result["notes"][2])
        self.assertEqual(result["figures"]["mainland tasks"], 1)

    def test_no_spawn_or_start_falls_back_without_crashing(self):
        world = worldmod.synthetic(["##"], nodes=[("A:0:Room", set())], node_rows=["11"])
        result = self.run_check(world)
        self.assertEqual(result["figures"]["start task"], "A")
        self.assertTrue(any("lowest story_depth fallback" in note for note in result["notes"]))


if __name__ == "__main__":
    unittest.main()
