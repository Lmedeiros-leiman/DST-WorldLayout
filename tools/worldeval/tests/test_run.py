import base64, os, subprocess, tempfile, unittest

import numpy as np

from worldeval import run, world as worldmod
from worldeval.checkers import rings
from worldeval import catalog

HERE = os.path.dirname(os.path.abspath(worldmod.__file__))


def grid(rows):
    return base64.b64encode(b"VRSN\x00\x01\x00\x00\x00" + np.array(rows, dtype="<u2").tobytes()).decode()


def save_json(tiles, ents, tile_ids=None, edges=()):
    h, w = len(tiles), len(tiles[0])
    return {"width": w, "height": h, "tiles": grid(tiles), "nodeidtilemap": grid([[1] * w] * h),
            "world_tile_map": tile_ids or {"GRASS": 6, "OCEAN_COASTAL": 201}, "roads": [],
            "ids": ["A:0:Forest"], "story_depths": [0], "nodes": [{"x": 0, "y": 0, "area": w * h, "tags": []}],
            "edges": list(edges), "ents": ents, "seed": 1, "mods": []}


class Index(unittest.TestCase):
    def rows(self, summaries):
        return [l.split("]")[0].split("[")[1] for l in run.index(summaries).splitlines() if l.startswith("| [")]

    def test_ties_share_a_rank(self):
        # a and b tie on two figures; b wins the only one that differs, so b comes first
        fig = lambda sparse: {"base_anywhere": {"sparse spots (%)": sparse},
                              "rings": {"deepest ring": 4}, "wormholes": {"wasted pairs": 0}}
        self.assertEqual(self.rows({"a": fig(9.0), "b": fig(5.0)}), ["b", "a"])

    def test_a_figure_only_one_world_has_still_counts(self):
        a = {"trips": {"best area mean trip (tiles)": "n/a"}, "rings": {"deepest ring": 3}}
        b = {"trips": {"best area mean trip (tiles)": 42}, "rings": {"deepest ring": 3}}
        self.assertEqual(self.rows({"a": a, "b": b}), ["b", "a"])

    def test_missing_figure_ranks_worst_and_no_data_is_unranked(self):
        good = {"base_anywhere": {"sparse spots (%)": 5.0}, "rings": {"deepest ring": 3}}
        partial = {"base_anywhere": {"sparse spots (%)": 4.0}, "rings": {"deepest ring": "none"}}
        worse = {"base_anywhere": {"sparse spots (%)": 9.0}, "rings": {"deepest ring": 6}}
        text = run.index({"failed": {"rings": {}}, "good": good, "partial": partial, "worse": worse})
        order = [l.split("]")[0].split("[")[1] for l in text.splitlines() if l.startswith("| [")]
        self.assertEqual(order[0], "good")
        self.assertEqual(order[-1], "failed")
        self.assertIn("(unranked)", text)


class FromJson(unittest.TestCase):
    def test_only_wormholes_pair_and_outside_entities_are_dropped(self):
        d = save_json([[6] * 8] * 4, {
            "wormhole": [[-12, 0, 10, 11], [12, 0, 11, 10]],
            "wormhole_limited_1": [[-8, 0, 20, 21], [8, 0, 21, 20]],
            "pigking": [[0, 0, 0, 0], [4000, 4000, 0, 0]]})
        w = worldmod.from_json(d)
        self.assertEqual(len(w.wormholes), 1)
        self.assertEqual(len(w.ents["pigking"]), 1)
        self.assertTrue(any("outside the map" in s for s in w.warnings))

    def test_water_from_another_mod_is_not_land(self):
        d = save_json([[6, 6, 10500, 20000]], {}, {"GRASS": 6, "OCEAN_SHALLOW": 10500, "MOD_TURF": 20000})
        w = worldmod.from_json(d)
        self.assertEqual(w.land.tolist(), [[True, True, False, True]])
        self.assertEqual(int(w.node_of[0, 2]), 0)
        self.assertTrue(any("outside the game's ranges" in s for s in w.warnings))

    def test_impassable_and_fake_ground_are_not_land(self):
        w = worldmod.from_json(save_json([[1, 200, 128, 6, 263]], {}))
        self.assertEqual(w.land.tolist(), [[False, False, False, True, True]])

    def test_tile_in_the_legacy_gap_goes_by_name(self):
        w = worldmod.from_json(save_json([[6, 250]], {}, {"GRASS": 6, "MOD_GRASS": 250}))
        self.assertEqual(w.land.tolist(), [[True, True]])

    def test_entity_just_past_the_edge_is_dropped(self):
        w = worldmod.from_json(save_json([[6] * 18] * 2, {"pigking": [[37, 0, 0, 0], [33, 0, 0, 0]]}))
        self.assertEqual(len(w.ents["pigking"]), 1)

    def test_bad_edges_are_reported(self):
        w = worldmod.from_json(save_json([[6, 6]], {}, edges=[[1, 9], [1]]))
        self.assertTrue(any("topology edges" in s for s in w.warnings))


class SaveLoader(unittest.TestCase):
    def run_lua(self, text):
        with tempfile.NamedTemporaryFile("w", suffix="_save.lua", delete=False) as f:
            f.write(text)
        try:
            return subprocess.run(["lua5.1", os.path.join(HERE, "save2json.lua"), f.name], capture_output=True, text=True)
        finally:
            os.unlink(f.name)

    def test_a_save_cannot_reach_the_system(self):
        marker = os.path.join(tempfile.gettempdir(), "worldeval_marker_%d" % os.getpid())
        res = self.run_lua('os.execute("touch %s")\nreturn {}' % marker)
        self.assertNotEqual(res.returncode, 0)
        self.assertFalse(os.path.exists(marker))

    def test_not_a_save_is_refused(self):
        self.assertNotEqual(self.run_lua("return {map = 1}").returncode, 0)


class RingsFallback(unittest.TestCase):
    def test_start_node_without_links_falls_back(self):
        w = worldmod.synthetic(["####" for _ in range(3)], ents={"multiplayer_portal": [(0, 1)]},
                               nodes=[("START", set()), ("A:0:Forest", {3}), ("B:0:Plain", {2})],
                               node_rows=["2233", "2233", "2233"])
        res = rings.check(w, catalog.load())
        self.assertEqual(res["figures"]["start task"], "A")
        self.assertEqual(res["figures"]["deepest ring"], 1)


if __name__ == "__main__":
    unittest.main()
