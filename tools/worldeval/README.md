# worldeval

Measures a generated world from its save file. Background and the rules it measures: [WORLD-QUALITY.md](../../WORLD-QUALITY.md).

```
python3 tools/worldeval/run.py ~/.cache/dsttest/out            # every <tag>_save.lua in the folder
python3 tools/worldeval/run.py -o out --only rings one_save.lua
python3 -m unittest discover -s tools -t tools -p "test_*.py"   # tests
```

Needs `lua5.1`, `numpy` and `Pillow`. Nothing else: no scipy, no network.

## Pieces

| File | What it is |
|---|---|
| `world.py` | `load(path)` reads a save into a `World`: tile map, land, topology nodes and tasks, entities, wormhole pairs, roads, walking distances. `synthetic(...)` builds a small one for tests. |
| `catalog.tsv`, `catalog.py` | What each prefab means: kind, interest (0 to 2), danger (0 to 3). |
| `render.py` | Map pictures: `base`, `paint`, `heat`, `dot`, `line`, `legend`. |
| `run.py` | Runs every checker on every save and writes the reports. |
| `checkers/` | One file per checker. |

## Writing a checker

A checker is one file, `checkers/<name>.py`, found automatically. It must not edit the shared files above; if it needs something from them that is missing, it works around it inside its own file and says so in its notes.

```python
TITLE = "Rings"

def check(world, cat):
    """world: worldeval.world.World, cat: worldeval.catalog.Catalog"""
    return {
        "figures": {"deepest ring": 5},              # headline numbers, in the order to show them
        "columns": ["task", "ring"],                 # optional table
        "rows": [{"task": "Make a pick", "ring": 0}],
        "layers": {"rings": image},                  # optional, name -> PIL image from render.py
        "notes": ["Lunar Island is not part of the mainland tree and has no ring."],
    }
```

- Figures and rows must be plain numbers and strings (they are written as JSON).
- Thresholds are constants at the top of the file, with a comment saying where the number came from.
- Notes state every assumption and everything the checker could not judge. A prefab missing from the catalogue is never counted as good or bad.
- Tests go in `tests/test_<name>.py` (`unittest`), built on `world.synthetic`, so they run without a save.

## Facts about saves that are easy to get wrong

- Arrays are `[ty, tx]`. `world.tile(x, z)` converts an entity position; `world.ent_tiles(prefab)` does it for all of one prefab.
- `world.node_of[ty, tx]` is a 1-based index into `world.nodes`; 0 means no node. It is set on land tiles only: the save also gives each node the water around it, and `load` drops that. `Node.area` is the saved figure and still includes the water.
- A node id is `Task:n:Room`. Some have no task: `START` (the node holding the spawn portal, joined to the first task), `REGION_LINK_n`, `StaticLayoutIsland` (Moon Quay, Pearl), and blockers. Their `task` is `""` and `room` is the whole id.
- `Node.story_depth` is the order tasks were added, not a ring.
- Lunar Island's tasks start with `MoonIsland_`. They are land but not part of the mainland tree.
- `world.walk()` only crosses land. Anything on another land mass is at infinity; that is correct, it needs a boat.
- Entities placed on the shore can sit on a water tile. `world.nearest_land(tx, ty)` finds the land next to them.
- Other mods add tasks, rooms and prefabs (Uncompromising Mode's Hooded Forest is `GiantTrees`). Code must not assume the vanilla list.
