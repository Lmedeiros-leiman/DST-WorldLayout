"""Measure nearby interest and danger at possible base sites."""
import numpy as np

from worldeval import render


TITLE = "Base anywhere"

# Owner's reach: a short walk, measured in walking tiles.
SHORT = 20
# Owner's reach: a local outing, measured in walking tiles.
OUTING = 60
# Owner's reach for nearby danger.
DANGER_REACH = 20
# A buildable base spot needs this 5x5 land footprint.
FOOTPRINT_RADIUS = 2
# A mainland smaller than this has no spots.
MIN_LAND = 200
# Sample count specified for the neighbourhood variety figure.
VARIETY_PAIRS = 500
# A spot with fewer strict kinds than this within SHORT is sparse. In the 12 test worlds every spot
# has at least one kind nearby, so "nothing" never happens; the worst tenth of spots has 2 or 3.
SPARSE = 3

KINDS = {"basic", "renewable", "creature", "landmark", "travel"}
SPARSE_RED = (200, 20, 20)
THIN = (240, 150, 40)


def _spots(world):
    land = world.land
    parts, sizes = world.land_parts
    parts = np.where(world.mainland, parts, 0)   # mainland only, like the other checkers
    footprint = np.zeros_like(land, dtype=bool)
    for y in range(FOOTPRINT_RADIUS, world.height - FOOTPRINT_RADIUS):
        for x in range(FOOTPRINT_RADIUS, world.width - FOOTPRINT_RADIUS):
            if parts[y, x] and sizes[int(parts[y, x])] >= MIN_LAND:
                footprint[y, x] = land[y-FOOTPRINT_RADIUS:y+FOOTPRINT_RADIUS+1,
                                       x-FOOTPRINT_RADIUS:x+FOOTPRINT_RADIUS+1].all()
    return footprint


def _label_tiles(world, cat, kinds):
    grouped = {}
    for label, tiles in cat.labelled(world, kinds=kinds).items():
        valid = []
        for tx, ty in tiles:
            if world.land[ty, tx]:
                valid.append((tx, ty))
            else:
                nearest = world.nearest_land(tx, ty)
                if nearest is not None:
                    valid.append(nearest)
        if valid:
            grouped[label] = valid
    return grouped


def _share(mask):
    return round(float(np.mean(mask)) * 100, 1) if len(mask) else "n/a"


def check(world, cat):
    spots = _spots(world)
    labels = _label_tiles(world, cat, KINDS)
    by_label = {}
    for thing in cat.values():
        if thing.kind in KINDS and thing.prefab in world.ents:
            by_label.setdefault(thing.label, []).append(thing)

    shape = (world.height, world.width)
    loose20, strict20, strict60 = (np.zeros(shape, dtype=int) for _ in range(3))
    danger = np.zeros(shape, dtype=int)
    within60 = []   # per strict label, [h, w] bool: within OUTING
    for label, tiles in labels.items():
        interest = max(t.interest for t in by_label[label])
        level = max(t.danger for t in by_label[label])
        dist = world.walk(tiles, limit=OUTING)
        if interest >= 1:
            loose20 += dist <= SHORT
        if interest >= 2:
            strict20 += dist <= SHORT
            strict60 += dist <= OUTING
            within60.append(dist <= OUTING)
        if level:
            danger = np.maximum(danger, np.where(dist <= DANGER_REACH, level, 0))

    n = int(spots.sum())
    s20, s60, l20, dng = strict20[spots], strict60[spots], loose20[spots], danger[spots]
    if n:
        rng = np.random.default_rng(0)
        pairs = rng.integers(0, n, size=(VARIETY_PAIRS, 2))
        sets = np.array([m[spots] for m in within60], dtype=bool).reshape(len(within60), n)
        a, b = sets[:, pairs[:, 0]], sets[:, pairs[:, 1]]
        union = (a | b).sum(axis=0)
        jaccard = np.where(union > 0, 1 - (a & b).sum(axis=0) / np.maximum(union, 1), 0.0)
        variety = round(float(jaccard.mean()), 2)
        median20, low20 = round(float(np.median(s20))), round(float(np.percentile(s20, 10)))
        median60, low60 = round(float(np.median(s60))), round(float(np.percentile(s60, 10)))
    else:
        variety = median20 = low20 = median60 = low60 = "n/a"

    figures = {
        "spots": n,
        "sparse spots (%)": _share(s20 < SPARSE),
        "median strict kinds within 20": median20,
        "low end strict kinds within 20": low20,
        "nothing strict within 20 (%)": _share(s20 == 0),
        "nothing strict within 60 (%)": _share(s60 == 0),
        "nothing at all within 20 (%)": _share(l20 == 0),
        "median strict kinds within 60": median60,
        "low end strict kinds within 60": low60,
        "danger 2+ within 20 (%)": _share(dng >= 2),
        "danger 3 within 20 (%)": _share(dng >= 3),
        "boring and safe (%)": _share((s20 < SPARSE) & (dng == 0)),
        "variety (0-1)": variety,
    }

    rows = []
    for node in np.unique(world.node_of[spots]):
        if not node:
            continue
        sel = spots & (world.node_of == node)
        count = int(sel.sum())
        sparse = float((strict20[sel] < SPARSE).mean())
        if count >= 30 and sparse >= 0.5:
            rows.append({"node": world.nodes[node - 1].id, "spots": count, "sparse (%)": round(sparse * 100, 1),
                         "strict within 20": round(float(np.median(strict20[sel]))),
                         "strict within 60": round(float(np.median(strict60[sel])))})
    rows.sort(key=lambda row: -row["spots"])
    rows = rows[:15]

    image = render.base(world, dim=0.4)
    interest_layer = render.heat(image.copy(), world, np.where(spots, strict20, np.nan), 0, 10)
    dead_layer = image.copy()
    render.paint(dead_layer, world, spots & (strict20 == SPARSE), THIN)
    render.paint(dead_layer, world, spots & (strict20 < SPARSE), SPARSE_RED)
    render.legend(dead_layer, [(SPARSE_RED, "Sparse: fewer than %d kinds within %d tiles" % (SPARSE, SHORT)),
                               (THIN, "Thin: exactly %d kinds" % SPARSE)])
    danger_layer = render.heat(image.copy(), world, np.where(spots, danger, np.nan), 0, 3)

    notes = [] if n else ["No spot fits a base on this map, so the shares are n/a."]
    notes += [
        f"Interest reaches are {SHORT} and {OUTING} walking tiles; danger reach is {DANGER_REACH} walking tiles.",
        f"A spot is sparse with fewer than {SPARSE} strict kinds within {SHORT} tiles. 'Boring and safe' is sparse with danger 0.",
        "Walking uses land paths and ignores wormholes and boats.",
        f"{len(cat.unknown(world))} world prefab(s) are not in the catalogue; they are not counted as good or bad.",
        "Character-dependent value is not modelled.",
        f"Spots are on the mainland only (the largest land mass) and need a 5x5 all-land footprint; Lunar Island and other islands are not measured.",
        "Kinds are counted, not amounts: one mushroom counts the same as a field of them.",
        "Danger is the highest catalogued danger within reach; interest and danger are measured separately.",
    ]
    return {"figures": figures,
            "columns": ["node", "spots", "sparse (%)", "strict within 20", "strict within 60"],
            "rows": rows,
            "layers": {"interest": interest_layer, "dead": dead_layer, "danger": danger_layer},
            "notes": notes}
