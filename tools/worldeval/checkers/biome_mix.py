"""Summarize biome task contents and tile-weighted node usefulness."""
import numpy as np

from worldeval import render


TITLE = "Biome mix"

# Default surface task names from the checker specification.
REQUIRED = {
    "Make a pick", "Dig that rock", "Great Plains", "Squeltch", "Beeeees!",
    "Speak to the king", "Forest hunters", "Badlands", "For a nice walk", "Lightning Bluff",
}
OPTIONAL = {
    "Befriend the pigs", "Kill the spiders", "Killer bees!", "Make a Beehat",
    "The hunters", "Magic meadow", "Frogs and bugs", "Mole Colony Deciduous",
    "Mole Colony Rocks", "MooseBreedingTask",
}
EXPECTED = (
    "Pig King", "Dragonfly", "Oasis", "Antlion", "Bee Queen", "Moon Stone",
    "MacTusk camp", "mandrakes", "Rock Den", "Glommer's Statue", "Touch Stone",
    "spawn portal", "cave entrances", "wormholes",
)
# Ignore nodes under 20 tiles to avoid tiny set-piece fragments dominating scores.
MIN_TILES = 20
# A node counts at most four distinct interest-2 labels as useful.
CAP = 4

KINDS = {"renewable", "creature", "landmark", "travel"}
TASK_ORDER = {"required": 0, "optional": 1, "lunar": 2, "other": 3}


def _weighted_quantile(nodes, q):
    ordered = sorted(nodes, key=lambda row: row["usefulness"])
    target = q * sum(row["tiles"] for row in ordered)
    seen = 0
    for row in ordered:
        seen += row["tiles"]
        if seen >= target:
            return row["usefulness"]
    return ordered[-1]["usefulness"] if ordered else 0


def _share(numerator, denominator):
    return round(100.0 * numerator / denominator, 1) if denominator else 0.0


def check(world, cat):
    task_nodes = {}
    for node in world.nodes:
        if node.task:
            task_nodes.setdefault(node.task, []).append(node)

    # what each node holds: one pass over the entities, each belonging to the node under it
    held = {}   # node index -> [labels, hazard, has basics]
    held_main = {}   # the same, from the mainland tiles of the node only
    mainland = world.mainland
    for prefab, positions in world.ents.items():
        thing = cat.get(prefab)
        if thing is None:
            continue
        for x, z in positions:
            tx, ty = world.tile(x, z)
            index = int(world.node_of[ty, tx])
            if not index:   # on water or outside every node
                continue
            for store in (held, held_main) if mainland[ty, tx] else (held,):
                entry = store.setdefault(index, [set(), 0, False])
                if thing.kind in KINDS and thing.interest == 2:
                    entry[0].add(thing.label)
                entry[1] = max(entry[1], thing.danger)
                entry[2] = entry[2] or thing.kind == "basic"

    node_data = {}
    counts = np.bincount(world.node_of.ravel(), minlength=len(world.nodes) + 1)
    on_main = np.bincount(world.node_of[mainland].ravel(), minlength=len(world.nodes) + 1)
    for node in world.nodes:
        tiles = int(counts[node.index])
        if tiles < MIN_TILES:
            continue
        labels, hazard, basics = held.get(node.index, (set(), 0, False))
        node_data[node.index] = {
            "node": node, "tiles": tiles, "labels": labels,
            "usefulness": min(len(labels), CAP), "hazard": hazard, "basics": basics,
        }

    named_tasks = sorted(task_nodes)
    def task_kind(task):
        if task in REQUIRED:
            return "required"
        if task in OPTIONAL:
            return "optional"
        if task.startswith("MoonIsland_"):
            return "lunar"
        return "other"

    # headline shares are for the mainland; the task table below still lists every task
    # and a node that is partly on an island counts here by its mainland tiles and what stands on them
    counted = []
    for node in world.nodes:
        tiles = int(on_main[node.index])
        if not tiles or counts[node.index] < MIN_TILES:   # the size floor is for the whole node
            continue
        labels, hazard, basics = held_main.get(node.index, (set(), 0, False))
        counted.append({"index": node.index, "tiles": tiles, "usefulness": min(len(labels), CAP), "hazard": hazard, "basics": basics})
    total_tiles = sum(row["tiles"] for row in counted)
    useful_empty = sum(row["tiles"] for row in counted if row["usefulness"] == 0)
    nothing_empty = sum(row["tiles"] for row in counted if row["usefulness"] == 0 and not row["basics"])
    hazard_tiles = sum(row["tiles"] for row in counted if row["hazard"] >= 2)

    attractions = set()
    for prefab, thing in cat.items():
        if thing.label in EXPECTED and thing.interest == 2 and prefab in world.ents and len(world.ents[prefab]):
            attractions.add(thing.label)
    # Spawn portal is tracked separately from catalogue labels.
    if world.spawn is not None or any(len(world.ents.get(prefab, ())) for prefab in
                                      ("multiplayer_portal", "spawnpoint_master")):
        attractions.add("spawn portal")
    missing = [label for label in EXPECTED if label not in attractions]
    optional = [task for task in named_tasks if task_kind(task) == "optional"]
    others = [task for task in named_tasks if task_kind(task) == "other"]
    required_missing = sorted(REQUIRED - set(named_tasks))

    figures = {
        "tasks": len(named_tasks),
        "optional tasks": ", ".join(optional) or "none",
        "other tasks": ", ".join(others) or "none",
        "missing required tasks": ", ".join(required_missing) or "none",
        "land with nothing useful (%)": _share(useful_empty, total_tiles),
        "land with nothing at all (%)": _share(nothing_empty, total_tiles),
        "median usefulness": _weighted_quantile(counted, 0.5),
        "low end usefulness": _weighted_quantile(counted, 0.1),
        "land with hazard 2+ (%)": _share(hazard_tiles, total_tiles),
        "attractions present": len(attractions.intersection(EXPECTED)),
        "attractions missing": ", ".join(missing) or "none",
    }

    rows = []
    for task in named_tasks:
        nodes = [node_data[n.index] for n in task_nodes[task] if n.index in node_data]
        task_tiles = sum(row["tiles"] for row in nodes)
        labels_count = {}
        for row in nodes:
            for label in row["labels"]:
                labels_count[label] = labels_count.get(label, 0) + 1
        holds = sorted(labels_count, key=lambda label: (-labels_count[label], label))[:6]
        rooms_count = {}
        for row in nodes:
            rooms_count[row["node"].room] = rooms_count.get(row["node"].room, 0) + 1
        rooms = sorted(rooms_count.items(), key=lambda item: (-item[1], item[0]))[:6]
        rows.append({
            "task": task,
            "kind": task_kind(task),
            "nodes": len(nodes),
            "tiles": task_tiles,
            "median usefulness": _weighted_quantile(nodes, 0.5),
            "empty (%)": _share(sum(row["tiles"] for row in nodes if row["usefulness"] == 0), task_tiles),
            "hazard": max((row["hazard"] for row in nodes), default=0),
            "holds": ", ".join(label + (" x%d" % labels_count[label] if labels_count[label] > 1 else "")
                                for label in holds),
            "rooms": ", ".join(room + (" x%d" % count if count > 1 else "") for room, count in rooms),
        })
    rows.sort(key=lambda row: (TASK_ORDER[row["kind"]], row["task"]))

    values = np.full(world.node_of.shape, np.nan, dtype=float)
    for index, row in node_data.items():
        values[world.node_of == index] = row["usefulness"]
    for row in counted:   # the mainland part of a node shows what stands on the mainland
        values[(world.node_of == row["index"]) & mainland] = row["usefulness"]
    layer = render.heat(render.base(world, dim=0.4), world, values, 0, CAP)
    render.legend(layer, [((40, 90, 220), "nothing useful"), ((230, 50, 40), "4 or more kinds")])

    notes = [
        "Usefulness counts distinct catalogue labels, not amounts; it is capped at %d." % CAP,
        "Hazard is reported separately and is not subtracted from usefulness.",
        "The shares, median and low end are for the mainland only, by each node's mainland tiles and what stands on them, with or without a task; Lunar Island and other islands appear in the table but not in those figures.",
        "An entity on a water tile belongs to no node and is not counted here.",
        "Nodes under %d tiles are excluded from usefulness, shares, medians, and task tile totals." % MIN_TILES,
        "Unknown prefabs are not counted as useful or hazardous; %d prefab%s missing from the catalogue." % (
            len(cat.unknown(world)), " is" if len(cat.unknown(world)) == 1 else "s are"),
        "Other tasks are measured by their contents but are not judged against any expectation: %s." % (
            ", ".join(others) or "none"),
        "Attractions are detected by catalogue label; spawn portal uses the world spawn field.",
        "The checker cannot determine whether catalogue entries are accessible, depleted, or valuable to a particular play style.",
        "No expectation is supplied for tasks outside the required and optional lists, except MoonIsland_ tasks being lunar.",
    ]
    return {
        "figures": figures,
        "columns": ["task", "kind", "nodes", "tiles", "median usefulness", "empty (%)", "hazard", "holds", "rooms"],
        "rows": rows,
        "layers": {"usefulness": layer},
        "notes": notes,
    }
