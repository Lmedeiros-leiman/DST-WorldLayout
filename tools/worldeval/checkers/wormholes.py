"""Measure how ordinary wormholes shorten useful mainland trips."""
import math

import numpy as np

from worldeval import render


TITLE = "Wormholes"

# Assumed tile equivalent for the 15 sanity points a wormhole costs.
JUMP_COST = 10
# A pair saving less than this between its own ends is treated as wasted.
WASTED_SAVING = 40
# Number of deterministic mainland origins used to estimate useful trips.
ORIGINS = 24
# A mainland tile within this many walking tiles of an end is served.
SERVED = 60

USEFUL = (60, 220, 90)
WASTED = (230, 50, 40)
UNSERVED = (240, 150, 40)


def _tile(world, point):
    tile = world.tile(*point)
    if world.land[tile[1], tile[0]]:
        return tile
    return world.nearest_land(*tile)


def _origins(world):
    """ORIGINS mainland tiles spread out by farthest-point sampling, starting at spawn"""
    ys, xs = np.nonzero(world.mainland)
    if not len(xs):
        return []
    start = _tile(world, world.spawn) if world.spawn is not None else None
    if start is None or not world.mainland[start[1], start[0]]:
        cx, cy = (world.width - 1) / 2, (world.height - 1) / 2
        i = int(np.argmin((xs - cx) ** 2 + (ys - cy) ** 2))
        start = (int(xs[i]), int(ys[i]))
    chosen = [start]
    nearest = (xs - start[0]) ** 2 + (ys - start[1]) ** 2   # squared distance to the closest chosen tile
    while len(chosen) < min(ORIGINS, len(xs)):
        i = int(np.argmax(nearest))
        if nearest[i] == 0:
            break
        chosen.append((int(xs[i]), int(ys[i])))
        nearest = np.minimum(nearest, (xs - xs[i]) ** 2 + (ys - ys[i]) ** 2)
    return chosen


def _label_tiles(world, cat):
    labels = cat.labelled(world, kinds={"renewable", "creature", "landmark"}, min_interest=2)
    out = {}
    for label, points in labels.items():
        tiles = []
        for point in points:
            tile = _tile(world, world.point(*point))
            if tile is not None and world.mainland[tile[1], tile[0]]:
                tiles.append(tile)
        if tiles:
            out[label] = tiles
    return out


def _trip_mean(world, origins, labels, pairs):
    """(mean walk from an origin to the nearest entity of a label, trips with no path)"""
    if not origins or not labels:
        return None, 0
    index = [(np.array([y for _, y in tiles]), np.array([x for x, _ in tiles])) for tiles in labels.values()]
    total, count, missing = 0.0, 0, 0
    for origin in origins:
        dist = _walk_from(world, origin, pairs)
        for ys, xs in index:
            nearest = float(dist[ys, xs].min())
            if math.isfinite(nearest):
                total += nearest
                count += 1
            else:
                missing += 1
    return (total / count if count else None), missing


def _walk_from(world, origin, pairs, limit=math.inf):
    """World.walk from one tile over a given set of pairs (tile coordinates) instead of the world's own"""
    saved = world.wormholes
    try:
        world.wormholes = [(world.point(*a), world.point(*b)) for a, b in pairs]
        return world.walk([origin], wormholes=bool(pairs), wormhole_cost=JUMP_COST, limit=limit)
    finally:
        world.wormholes = saved


def _figure_number(value):
    return round(value, 1) if isinstance(value, (int, float)) else "n/a"


def check(world, cat):
    pairs = []
    for raw_a, raw_b in world.wormholes:
        a, b = _tile(world, raw_a), _tile(world, raw_b)
        if a is not None and b is not None:
            pairs.append((a, b))
    origins = _origins(world)
    labels = _label_tiles(world, cat)

    no_mean, no_missing = _trip_mean(world, origins, labels, [])
    all_mean, all_missing = _trip_mean(world, origins, labels, pairs)
    notes = [
        "JUMP_COST assumes the 15 sanity cost of a wormhole is worth 10 walking tiles.",
        "Marginal benefit depends on the other pairs present; each pair is removed while measuring its marginal.",
        "One-shot sanity wormholes and teleporters added by other mods are not measured.",
        "Origins use farthest-point sampling in straight-line distance from spawn, or the mainland tile nearest map centre when spawn is missing.",
        "Destinations are catalogue labels of interest 2 and kind renewable, creature, or landmark, with at least one mainland entity; unknown prefabs are excluded.",
        "Wormhole ends on water are moved to nearest land; endpoints with no nearby land are omitted.",
        "The walking model has no boats, roads, or teleporters beyond the saved paired wormholes.",
    ]
    if not labels:
        notes.append("No eligible catalogue destination labels occur on the mainland, so trip means and marginal benefits cannot be judged.")
    if not origins:
        notes.append("There are no mainland land tiles from which to sample trips.")
    if no_missing or all_missing:
        notes.append("%d origin-to-label trips without wormholes and %d with the full network had no walking path and were skipped." % (no_missing, all_missing))
    else:
        notes.append("No sampled origin-to-label trips had no walking path.")
    if not pairs:
        notes.append("No paired wormholes were present; network benefit and service coverage are not applicable.")

    own = []
    for a, b in pairs:
        dist = _walk_from(world, a, [])
        walk = float(dist[b[1], b[0]])
        straight = math.hypot(a[0] - b[0], a[1] - b[1])
        saving = None if not math.isfinite(walk) else walk - JUMP_COST
        own.append((straight, walk if math.isfinite(walk) else None, saving))

    rows = []
    for i, ((a, b), own_vals) in enumerate(zip(pairs, own)):
        reduced = pairs[:i] + pairs[i + 1:]
        without, _ = _trip_mean(world, origins, labels, reduced)
        marginal = (without - all_mean) if without is not None and all_mean is not None else None
        marginal_pct = (100 * marginal / no_mean) if marginal is not None and no_mean else None
        if own_vals[2] is None:
            verdict = "joins separate land"
        elif own_vals[2] < WASTED_SAVING:
            verdict = "wasted"
        else:
            verdict = "useful"
        na = "n/a"
        rows.append({
            "from": (world.node_at(*world.point(*a)).id if world.node_at(*world.point(*a)) else "?"),
            "to": (world.node_at(*world.point(*b)).id if world.node_at(*world.point(*b)) else "?"),
            "straight (tiles)": round(own_vals[0]),
            "walk without (tiles)": round(own_vals[1]) if own_vals[1] is not None else "no path on foot",
            "own saving (tiles)": round(own_vals[2]) if own_vals[2] is not None else "no path on foot",
            "marginal (tiles)": round(marginal) if marginal is not None else na,
            "marginal (%)": round(marginal_pct, 1) if marginal_pct is not None else na,
            "verdict": verdict,
        })
    rows.sort(key=lambda row: (-(row["marginal (tiles)"] if isinstance(row["marginal (tiles)"], (int, float)) else -math.inf), row["from"], row["to"]))

    mainland_tiles = world.mainland
    end_tiles = [p for pair in pairs for p in pair]
    if end_tiles:
        reach = np.full((world.height, world.width), math.inf)
        for end in end_tiles:
            field = _walk_from(world, end, [], limit=SERVED)
            reach = np.minimum(reach, field)
        unserved = mainland_tiles & (reach > SERVED)
        total_land = int(mainland_tiles.sum())
        unserved_pct = 100 * int(unserved.sum()) / total_land if total_land else None
    else:
        unserved = mainland_tiles.copy()
        unserved_pct = None

    if not pairs:
        shrinks, best, served = "n/a", "n/a", "n/a"
    else:
        shrinks = 100 * (no_mean - all_mean) / no_mean if no_mean and all_mean is not None else None
        best_values = [r["marginal (%)"] for r in rows if isinstance(r["marginal (%)"], (int, float))]
        best = max(best_values) if best_values else None
        served = unserved_pct
    figures = {
        "pairs": len(pairs),
        "wasted pairs": sum(v[2] is not None and v[2] < WASTED_SAVING for v in own),
        "mean trip without wormholes (tiles)": _figure_number(no_mean),
        "mean trip with wormholes (tiles)": _figure_number(all_mean) if pairs else "n/a",
        "network shrinks trips by (%)": shrinks if isinstance(shrinks, str) else _figure_number(shrinks),
        "best pair saves (%)": best if isinstance(best, str) else _figure_number(best),
        "mainland not served (%)": served if isinstance(served, str) else _figure_number(served),
    }

    img = render.base(world, dim=0.4)
    render.paint(img, world, unserved, UNSERVED)
    for (a, b), vals in zip(pairs, own):
        colour = WASTED if vals[2] is not None and vals[2] < WASTED_SAVING else USEFUL
        pa, pb = world.point(*a), world.point(*b)
        render.line(img, world, [pa, pb], colour, width=3)
        render.dot(img, world, *pa, colour)
        render.dot(img, world, *pb, colour)
    render.legend(img, [(UNSERVED, "mainland not served"), (USEFUL, "useful / joins separate land"), (WASTED, "wasted")])
    return {
        "figures": figures,
        "columns": ["from", "to", "straight (tiles)", "walk without (tiles)", "own saving (tiles)", "marginal (tiles)", "marginal (%)", "verdict"],
        "rows": rows,
        "layers": {"wormholes": img},
        "notes": notes,
    }
