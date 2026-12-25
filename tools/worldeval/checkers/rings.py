"""Task-link rings and landmark placement."""
from collections import deque
import math

import numpy as np

from worldeval import render
from worldeval.world import JUMP_COST


TITLE = "Rings"

# Keep the task's majority-of-tiles definition literal; ties are not mainland.
MAINLAND_SHARE = 0.5
# Connector proximity fallback from the checker specification.
TASK_SEARCH_RADIUS = 6
# An outer piece is in the deepest ring.
OUTER = 1
# Limit the report table to a readable number of pieces.
ROW_LIMIT = 60

MULTI_LABELS = {"MacTusk camp", "wormholes", "cave entrances"}
def _task_is_mainland(world, task):
    if not task or task.startswith("MoonIsland_"):
        return False
    indexes = [node.index for node in world.nodes if node.task == task]
    mask = np.isin(world.node_of, indexes)
    total = int(mask.sum())
    return total > 0 and int(np.count_nonzero(mask & world.mainland)) / total > MAINLAND_SHARE


def _task_graph(world):
    """Collapse connector-only paths to edges between named tasks."""
    graph = {}
    for node in world.nodes:
        if node.task:
            graph.setdefault(node.task, set())
    for node in world.nodes:
        if not node.task:
            continue
        seen = set()
        todo = list(node.neighbours)
        while todo:
            idx = todo.pop()
            if idx in seen or not 1 <= idx <= len(world.nodes):
                continue
            seen.add(idx)
            other = world.nodes[idx - 1]
            if other.task:
                if other.task != node.task:
                    graph[node.task].add(other.task)
                continue
            todo.extend(other.neighbours)
    return graph


def _start_tasks(world, mainland, graph):
    for node in world.nodes:
        if node.room == "START":
            found = set()
            seen = {node.index}
            todo = list(node.neighbours)
            while todo:
                idx = todo.pop()
                if idx in seen or not 1 <= idx <= len(world.nodes):
                    continue
                seen.add(idx)
                other = world.nodes[idx - 1]
                if other.task:
                    if other.task in mainland:
                        found.add(other.task)
                else:
                    todo.extend(other.neighbours)
            if found:
                return sorted(found), "START node"
            break   # START joins no mainland task: use the fallbacks below
    if world.spawn is not None:
        node = world.node_at(*world.spawn)
        if node and node.task in mainland:
            return [node.task], "task under spawn"
    if mainland:
        depth = min(min(n.story_depth for n in world.nodes if n.task == t) for t in mainland)
        return sorted(t for t in mainland if min(n.story_depth for n in world.nodes if n.task == t) == depth), "lowest story_depth fallback"
    return [], "no mainland start task found"


def _rings(graph, mainland, starts):
    result = {}
    todo = deque()
    for task in starts:
        if task not in result:
            result[task] = 0
            todo.append(task)
    while todo:
        task = todo.popleft()
        for other in graph.get(task, ()):
            if other in mainland and other not in result:
                result[other] = result[task] + 1
                todo.append(other)
    return result


def _near_task(world, tx, ty):
    if not 0 <= tx < world.width or not 0 <= ty < world.height:
        return ""
    idx = int(world.node_of[ty, tx])
    if 1 <= idx <= len(world.nodes) and world.nodes[idx - 1].task:
        return world.nodes[idx - 1].task
    best = None
    for y in range(max(0, ty - TASK_SEARCH_RADIUS), min(world.height, ty + TASK_SEARCH_RADIUS + 1)):
        for x in range(max(0, tx - TASK_SEARCH_RADIUS), min(world.width, tx + TASK_SEARCH_RADIUS + 1)):
            ni = int(world.node_of[y, x])
            if not 1 <= ni <= len(world.nodes):
                continue
            node = world.nodes[ni - 1]
            if node.task:
                d2 = (x - tx) ** 2 + (y - ty) ** 2
                candidate = (d2, node.task)
                if best is None or candidate < best:
                    best = candidate
    return best[1] if best else ""


def _pieces(world, cat):
    entities = []
    for prefab, thing in cat.items():
        if prefab not in world.ents:
            continue
        if thing.kind != "landmark" and thing.label not in {
                "MacTusk camp", "hound mounds", "wormholes", "cave entrances", "beefalo", "reeds"}:
            continue
        for tx, ty in world.ent_tiles(prefab):
            entities.append({"label": thing.label, "group": thing.label, "tx": tx, "ty": ty,
                             "kind": thing.kind, "prefab": prefab})
    return entities


def _shore(world, spawn, tile, reach=6):
    """The land tile for a portal saved on water: the closest to its real position, the mainland first."""
    tx, ty = tile
    best = None
    for y in range(max(0, ty - reach), min(world.height, ty + reach + 1)):
        for x in range(max(0, tx - reach), min(world.width, tx + reach + 1)):
            if world.land[y, x]:
                px, pz = world.point(x, y)
                key = (not world.mainland[y, x], (px - spawn[0]) ** 2 + (pz - spawn[1]) ** 2)
                if best is None or key < best[0]:
                    best = (key, (x, y))
    return best[1] if best else tile


def check(world, cat):
    graph = _task_graph(world)
    mainland = {task for task in graph if _task_is_mainland(world, task)}
    starts, start_rule = _start_tasks(world, mainland, graph)
    task_rings = _rings(graph, mainland, starts)
    unvisited = sorted(mainland - set(task_rings))
    deepest = max(task_rings.values()) if task_rings else None
    counts = {}
    for ring in task_rings.values():
        counts[ring] = counts.get(ring, 0) + 1
    ring_text = " ".join("%d:%d" % (r, counts[r]) for r in sorted(counts))

    spawn = world.spawn
    distances = distances_wh = None
    if spawn is not None:
        source = world.tile(*spawn)
        if not world.land[source[1], source[0]]:   # a portal saved on the shore
            source = _shore(world, spawn, source)
        source = [source]
        distances = world.walk(source)
        distances_wh = world.walk(source, wormholes=True)

    pieces = _pieces(world, cat)
    for piece in pieces:
        node = world.node_at(*world.point(piece["tx"], piece["ty"]))
        task = node.task if node and node.task else _near_task(world, piece["tx"], piece["ty"])
        piece["task"] = task
        piece["ring"] = task_rings.get(task)
        if distances is None:
            piece["walk"] = math.inf
            piece["walk_wh"] = math.inf
        else:
            # a piece saved on a water tile (the shore) is measured from the land beside it
            at = (piece["tx"], piece["ty"])
            if not world.land[at[1], at[0]]:
                at = world.nearest_land(*at) or at
            piece["walk"] = float(distances[at[1], at[0]])
            piece["walk_wh"] = float(distances_wh[at[1], at[0]])

    grouped = {}
    for piece in pieces:
        grouped.setdefault(piece["group"], []).append(piece)
    pieces = []
    for label, items in grouped.items():
        per_entity = label in MULTI_LABELS or any(p["kind"] == "landmark" for p in items)
        pieces.extend(items if per_entity else [min(items, key=lambda p: p["walk"])])

    landmarks = [p for p in pieces if p["kind"] == "landmark"]
    outer = [p for p in landmarks if deepest is not None and p["ring"] is not None and
             p["ring"] >= deepest - (OUTER - 1)]
    rings_for_landmarks = [p["ring"] for p in landmarks if p["ring"] is not None]
    # landmarks with no path on foot (Lunar Island, other islands) are not "far", they need a boat
    farthest = max((p for p in landmarks if math.isfinite(p["walk"])), key=lambda p: p["walk"], default=None)
    farthest_text = "none" if farthest is None else "%s %s" % (farthest["label"],
                      "no path" if math.isinf(farthest["walk"]) else round(farthest["walk"]))

    figures = {
        "start task": ", ".join(starts) or "none",
        "mainland tasks": len(mainland),
        "deepest ring": deepest if deepest is not None else "none",
        "tasks per ring": ring_text or "none",
        "landmarks in the outermost ring": len(outer),
        "outermost landmarks": ", ".join(dict.fromkeys(p["label"] for p in outer)) or "none",
        "mean ring of landmarks": round(sum(rings_for_landmarks) / len(rings_for_landmarks), 1) if rings_for_landmarks else "none",
        "farthest landmark walk (tiles)": farthest_text,
    }

    def walk_cell(value):
        return "no path" if math.isinf(value) else round(value)

    # the cap keeps landmarks first; the kept rows are then shown outermost first
    outermost_first = lambda p: (-(p["ring"] if p["ring"] is not None else -1), -p["walk"])
    kept = sorted(pieces, key=lambda p: (p["kind"] != "landmark",) + outermost_first(p))[:ROW_LIMIT]
    sorted_pieces = sorted(kept, key=outermost_first)
    rows = [{"piece": p["label"], "task": p["task"],
             "ring": p["ring"] if p["ring"] is not None else ("no ring" if p["task"] in mainland else "off mainland"),
             "walk": walk_cell(p["walk"]), "walk with wormholes": walk_cell(p["walk_wh"]),
             "outer": "yes" if p in outer else ""} for p in sorted_pieces]

    img = render.base(world, dim=0.4)
    values = np.full((world.height, world.width), np.nan, dtype=float)
    for node in world.nodes:
        if node.task not in task_rings:
            continue
        values[world.node_of == node.index] = task_rings[node.task]
    render.heat(img, world, values, 0, deepest or 0)
    for p in landmarks:
        render.dot(img, world, *world.point(p["tx"], p["ty"]), (255, 220, 0), label=p["label"])
    if spawn is not None:
        render.dot(img, world, *spawn, (255, 0, 255), label="Spawn")
    render.legend(img, [((40, 90, 220), "low colour = ring 0"),
                        ((230, 50, 40), "high colour = deepest ring")])

    notes = ["Start task found by %s." % start_rule,
             "Rings count task links, not walking distance; story_depth was not used for rings.",
             "Tasks left off the mainland: %s." % (", ".join(sorted(set(graph) - mainland)) or "none"),
             "Unreached mainland tasks with no ring: %s." % (", ".join(unvisited) or "none"),
             "MoonIsland_ tasks are excluded from the mainland by definition.",
             "Missing catalogue prefabs are not counted as pieces; the shared catalogue's unknown-prefab list is reported by the runner.",
             "With wormholes, each jump counts as %d tiles (15 sanity; an assumed conversion)." % JUMP_COST,
             "Walking distances use the spawn portal and ordinary land movement; no-path and missing-spawn distances cannot judge boat travel.",
             "Pieces with no task on their node use the nearest named task within %d tiles; no nearby task means off mainland." % TASK_SEARCH_RADIUS,
             "Catalogue labels define piece groups; hound mounds, beefalo, and reeds use the entity nearest spawn by walking distance."]
    if spawn is None:
        notes.append("No spawn portal was found, so walking distances cannot be judged.")
    if not any(n.room == "START" for n in world.nodes):
        notes.append("No START node was found.")
    if not any(p["label"] == "wormholes" for p in pieces):
        notes.append("No wormholes were found.")
    if not any(p["label"] == "cave entrances" for p in pieces):
        notes.append("No cave entrances were found.")
    if not any(n.task.startswith("MoonIsland_") for n in world.nodes):
        notes.append("No Lunar Island task was found.")
    if not landmarks:
        notes.append("No catalogued landmarks were found; landmark measures cannot be judged.")
    if len(pieces) > ROW_LIMIT:
        notes.append("Piece rows were capped at %d; remaining pieces are omitted." % ROW_LIMIT)

    return {"figures": figures,
            "columns": ["piece", "task", "ring", "walk", "walk with wormholes", "outer"],
            "rows": rows, "layers": {"rings": img}, "notes": notes}
