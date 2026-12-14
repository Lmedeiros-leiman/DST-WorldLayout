"""Estimate repeated walking trips from plausible base tiles."""
import math

import numpy as np

from worldeval import render


TITLE = "Trips from base areas"

# Relative importance of destinations is a first guess from WORLD-QUALITY.md.
DESTINATIONS = [
    ("Pig King", 3), ("beefalo", 2), ("reeds", 2), ("cactus", 1),
    ("rabbit holes", 1), ("ponds", 1), ("boulders", 2), ("grass", 2),
    ("saplings", 2), ("trees", 2), ("berry bushes", 1),
    ("cave entrances", 2), ("Oasis", 1), ("Dragonfly", 1),
    ("Bee Queen", 1), ("Moon Stone", 1), ("Touch Stone", 1),
    ("spawn portal", 1),
]
# Assumed cost of using a wormhole, in tiles; specified by this checker.
JUMP_COST = 10
# Candidate sites must be at least this far from catalogued danger 2+ entities.
SAFE = 15
# Selected areas must be at least this far apart in straight-line tiles.
APART = 50
# Maximum number of areas to report.
AREAS = 5
# Trips longer than this many tiles count as long.
LONG = 150

_NEIGHBOURS = ((-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0),
               (-1, 1), (0, 1), (1, 1))


def _labelled(cat, world):
    """Apply the requested labels while accommodating shared catalogue gaps."""
    found = cat.labelled(world)
    # The shared catalogue calls this label "twiggy trees".
    if "trees" not in found:
        found["trees"] = list(found.get("twiggy trees", []))
    # moon_rock_2 is the Moon Stone's save prefab but is not in catalog.tsv.
    if not found.get("Moon Stone") and "moon_rock_2" in world.ents:
        found["Moon Stone"] = world.ent_tiles("moon_rock_2")
    return found


def _candidate_mask(world, safe_dist):
    land = world.land & world.mainland
    h, w = land.shape
    square = np.zeros_like(land)
    if h >= 5 and w >= 5:
        valid = np.ones((h - 4, w - 4), dtype=bool)
        for dy in range(5):
            for dx in range(5):
                valid &= land[dy:dy + h - 4, dx:dx + w - 4]
        square[2:h - 2, 2:w - 2] = valid
    return square & (safe_dist > SAFE)


def _areas(cost, candidates):
    remaining = candidates.copy()
    chosen = []
    while len(chosen) < AREAS and remaining.any():
        # Prefer a one-tile representative from a broad tie plateau instead of its edge.
        ranked = np.where(remaining, cost, math.inf)
        flat = int(np.argmin(ranked))
        y, x = divmod(flat, cost.shape[1])
        best = ranked[y, x]
        plateau = remaining & np.isclose(cost, best)
        yy, xx = np.ogrid[:cost.shape[0], :cost.shape[1]]
        local = np.zeros_like(remaining)
        local[max(0, y - 2):y + 3, max(0, x - 2):x + 3] = True
        if plateau.sum() > 1 and np.any(plateau & local):
            plateau &= local
        if plateau.sum() > 1:
            yy, xx = np.nonzero(plateau)
            x, y = int(round(float(xx.mean()))), int(round(float(yy.mean())))
            if not plateau[y, x]:
                at = int(np.argmin((xx - xx.mean()) ** 2 + (yy - yy.mean()) ** 2))
                x, y = int(xx[at]), int(yy[at])
        chosen.append((x, y))
        yy, xx = np.ogrid[:cost.shape[0], :cost.shape[1]]
        remaining[(xx - x) ** 2 + (yy - y) ** 2 <= APART ** 2] = False
    return chosen


def _route(world, start, distances):
    """Follow descending distance values, jumping only at wormhole endpoints."""
    h, w = distances.shape
    jumps = {}
    for a, b in world.wormholes:
        aa, bb = world.tile(*a), world.tile(*b)
        jumps.setdefault(aa, []).append(bb)
        jumps.setdefault(bb, []).append(aa)
    at = start
    path = [world.point(*at)]
    visited = set()
    for _ in range(w * h):
        x, y = at
        value = distances[y, x]
        if value == 0 or not math.isfinite(value):
            break
        lower = []
        for dx, dy in _NEIGHBOURS:
            nx, ny = x + dx, y + dy
            if 0 <= nx < w and 0 <= ny < h and world.land[ny, nx] and distances[ny, nx] < value:
                lower.append((distances[ny, nx], nx, ny))
        if lower:
            _, nx, ny = min(lower)
            at = (nx, ny)
            path.append(world.point(*at))
        elif at in jumps:
            partners = [p for p in jumps[at] if distances[p[1], p[0]] < value]
            if not partners:
                break
            at = min(partners, key=lambda p: distances[p[1], p[0]])
        else:
            break
        if at in visited:
            break
        visited.add(at)
    return path


def check(world, cat):
    labelled = _labelled(cat, world)
    requested = [(label, weight, list(labelled.get(label, [])))
                 for label, weight in DESTINATIONS if labelled.get(label)]
    missing = [label for label, _ in DESTINATIONS if not labelled.get(label)]

    dangers = cat.labelled(world, min_danger=2)
    danger_tiles = []
    for tiles in dangers.values():
        for tx, ty in tiles:
            if not world.land[ty, tx]:
                nearest = world.nearest_land(tx, ty)
                if nearest is None:
                    continue
                tx, ty = nearest
            danger_tiles.append((tx, ty))
    safe_dist = (world.walk(danger_tiles, limit=SAFE) if danger_tiles
                 else np.full((world.height, world.width), math.inf))
    candidates = _candidate_mask(world, safe_dist)
    mainland_land = world.land & world.mainland
    candidate_count = int(candidates.sum())
    mainland_count = int(mainland_land.sum())

    distance_maps, unreachable = [], []
    for label, weight, entities in requested:
        sources = []
        for tx, ty in entities:
            if world.land[ty, tx]:
                sources.append((tx, ty))
            else:
                nearest = world.nearest_land(tx, ty)
                if nearest is not None:
                    sources.append(nearest)
        dist = world.walk(sources, wormholes=True, wormhole_cost=JUMP_COST)
        distance_maps.append((label, weight, dist))
        if not np.isfinite(dist[candidates]).any():
            missing.append(label)
            unreachable.append(label)

    active_maps = [(label, weight, dist) for label, weight, dist in distance_maps if label not in unreachable]
    if active_maps:
        weights = np.array([weight for _, weight, _ in active_maps], dtype=float)
        stack = np.stack([dist for _, _, dist in active_maps])
        finite = np.all(np.isfinite(stack), axis=0)
        cost = np.full((world.height, world.width), math.inf)
        cost[finite] = np.average(stack[:, finite], axis=0, weights=weights)
        candidate_ok = candidates & finite
    else:
        cost = np.full((world.height, world.width), math.inf)
        candidate_ok = np.zeros_like(candidates)
    areas = _areas(cost, candidate_ok)
    means = [float(cost[y, x]) for x, y in areas]
    longest = "n/a"
    long_count = 0
    if areas and active_maps:
        ds = [(label, float(dist[areas[0][1], areas[0][0]])) for label, _, dist in active_maps]
        reachable = [(label, d) for label, d in ds if math.isfinite(d)]
        longest = "%s %d" % max(reachable, key=lambda item: item[1]) if reachable else "n/a"
        long_count = sum(d > LONG for _, d in reachable)
    figures = {
        "base areas found": len(areas),
        "best area mean trip (tiles)": round(means[0]) if means else "n/a",
        "fifth area mean trip (tiles)": round(means[-1]) if len(means) >= 2 else "n/a",
        "spread (last / best)": round(means[-1] / means[0], 1) if len(means) >= 2 and means[0] else "n/a",
        "longest trip from best area": longest,
        "long trips from best area": long_count,
        "missing destinations": ", ".join(dict.fromkeys(missing)) or "none",
        "candidate tiles (%)": round(candidate_count * 100 / mainland_count, 1) if mainland_count else 0.0,
    }
    rows = []
    columns = ["destination", "weight"] + ["area %d" % (i + 1) for i in range(len(areas))]
    for label, weight, dist in distance_maps:
        if label in missing:
            continue
        row = {"destination": label, "weight": weight}
        for i, (x, y) in enumerate(areas):
            d = dist[y, x]
            row["area %d" % (i + 1)] = round(float(d)) if math.isfinite(d) else "unreachable"
        rows.append(row)

    notes = [
        "Area locations: " + ("; ".join("area %d: %s at tile (%d, %d)" %
                (i + 1, world.nodes[int(world.node_of[y, x]) - 1].id if world.node_of[y, x] else "no node", x, y)
                for i, (x, y) in enumerate(areas)) or "none found"),
        "Wormhole jumps are assumed to cost %d tiles." % JUMP_COST,
        "Boats and seasons are not modelled, so Pearl, Lunar Island and other ocean destinations are absent.",
        "The destination list and weights are a first guess set in this file.",
        "Walking distance is the 8-neighbour tile distance; safety uses catalogued danger 2+ things only.",
        "The mainland is the largest connected land mass; world.walk cannot model boats or seasonal access.",
    ]
    unreachable = [label for label, _, dist in distance_maps if not np.isfinite(dist[candidates]).any()]
    if unreachable:
        notes.append("Unreachable on foot from mainland candidate tiles: " + ", ".join(unreachable) + ".")
    if missing:
        notes.append("Missing destinations have no labelled catalogue entity in this world or are unreachable on foot.")

    layers = {}
    if areas:
        cost_img = render.base(world, dim=0.4)
        finite_cost = cost[candidate_ok]
        if finite_cost.size:
            render.heat(cost_img, world, np.where(candidate_ok, cost, np.nan),
                        float(finite_cost.min()), float(np.percentile(finite_cost, 90)))
        for i, (x, y) in enumerate(areas):
            render.dot(cost_img, world, *world.point(x, y), (255, 255, 255), label=str(i + 1))
        layers["cost"] = cost_img

        route_img = render.base(world, dim=0.4)
        colours = [(255, 220, 30), (255, 180, 30), (255, 240, 100)]
        for label, _, dist in distance_maps:
            if label in missing:
                continue
            sx, sy = areas[0]
            if not math.isfinite(dist[sy, sx]):
                continue
            points = _route(world, (sx, sy), dist)
            render.line(route_img, world, points, colours[0], width=2)
            def endpoint_distance(p):
                land_at = p if world.land[p[1], p[0]] else world.nearest_land(*p)
                return float(dist[land_at[1], land_at[0]]) if land_at else math.inf
            tx, ty = min(labelled[label], key=endpoint_distance)
            render.dot(route_img, world, *world.point(tx, ty), colours[0], label=label)
        layers["routes"] = route_img

    return {"figures": figures, "columns": columns, "rows": rows,
            "layers": layers, "notes": notes}
