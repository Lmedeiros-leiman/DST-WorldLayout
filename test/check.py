#!/usr/bin/env python3
"""check.py <dir/> <tag>...: per generated world, count the ocean pieces in the save and measure how far
Moon Quay, its docks, Pearl, Crab King and the Whirlpool sit from the land that existed before they were placed,
and what water lies around the two islands.
Needs debug_map = true (the "pre" and "post" tile maps come from the log)."""
import re, sys
from collections import deque
import numpy as np
sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
import render

KEYS = ["monkeyqueen", "hermithouse_construction1", "oceanwhirlbigportal", "crabking_spawner",
        "dock_woodposts", "dock_tile_registrator", "watertree_pillar", "saltstack", "multiplayer_portal"]

# constants mirrored from modworldgenmain.lua
SLACK = 2              # free tiles around a planned square (SLACK)
PEARL_MARGIN = 10      # HermitcrabIsland's water margin (piece_list)
EXTRA_CLEAR = 18       # an extra's center: tiles from land and the border void (EXTRA_CLEAR)
EXTRA_SPACING = 36     # an extra's center: no other extra center within this (EXTRA_SPACING)
SHALLOW_RADIUS = 4     # map/ocean_gen_config.lua shallowRadius: the game's coastal fill around land
# Great Tree Trunks per Waterlogged layout (piece_list / MINOR_POOL comments)
TRUNKS = {"Waterlogged1": 3, "Waterlogged2": 3, "Waterlogged3": 2, "Waterlogged4": 2}
# layout side in tiles (layout_side: rows of the BG_TILES layer in map/static_layouts/*.lua)
SIDE = {"HermitcrabIsland": 20, "AbandonedBoat1": 6, "AbandonedBoat2": 6, "OceanMonument": 8,
        "GWGT_Waterplant1": 10, "GWGT_Waterplant2": 10}
# a PANIC (missing required prefab) about anything the mod places in the ocean, by layout or prefab name
OCEAN_PANIC = re.compile(r"monkey|hermitcrab|hermithouse|crabking|oceanwhirl|waterlog|watertree|brinepool|saltstack|"
                         r"abandonedboat|\[boat\]|oceanmonument|sunkenchest|waterplant", re.I)


def ents(tag):
    s = open(render.OUT + tag + "_save.lua", errors="replace").read()
    out = {}
    for p in KEYS:
        m = re.search(r'tablefunctions\["ents_%s_fn"\] = function\(\)\nreturn (.*)\n' % p, s)
        out[p] = []
        if m:
            # records are {x=..,z=..} or {z=..,x=..}, sometimes with a data={..} field in between
            cur = {}
            for k, v in re.findall(r"(?<![A-Za-z_])([xz])=(-?[\d.]+)", m.group(1)):
                cur[k] = float(v)
                if "x" in cur and "z" in cur:
                    out[p].append((cur["x"], cur["z"]))
                    cur = {}
    return out


def land_dist(pre):
    """chessboard distance (tiles) from each tile to the nearest pre-placement land tile"""
    land = pre == "L"
    h, w = land.shape
    d = np.full((h, w), -1)
    q = deque()
    for y, x in zip(*np.where(land)):
        d[y, x] = 0; q.append((y, x))
    while q:
        y, x = q.popleft()
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                ny, nx = y + dy, x + dx
                if 0 <= ny < h and 0 <= nx < w and d[ny, nx] < 0:
                    d[ny, nx] = d[y, x] + 1; q.append((ny, nx))
    return d


def within(mask, r):
    """tiles at most r (chessboard) from the mask"""
    out = mask.copy()
    for _ in range(r):
        p = np.pad(out, 1)
        out = np.zeros_like(mask)
        for dy in (0, 1, 2):
            for dx in (0, 1, 2):
                out |= p[dy:dy + mask.shape[0], dx:dx + mask.shape[1]]
    return out


def mod_error(l):
    """a pcall'd Lua error the mod logged (a "placing failed (no position; ..." is a fallback, not an error)"""
    if "[WorldLayout]" not in l:
        return False
    return "error" in l or " failed: " in l or ("placing failed (" in l and "placing failed (no position" not in l)


def check(tag):
    lines = open(render.OUT + tag + "_log.txt", errors="replace").read().splitlines()
    start = max((i for i, l in enumerate(lines) if "GWGT pre" in l), default=0)
    last = [l for l in lines[start:] if "[WorldLayout]" in l]
    attempts = sum(1 for l in lines if "GWGT pre" in l)
    # errors in any attempt: a retry the mod caused is still a failure
    errors = [l for l in lines if mod_error(l) or "LUA ERROR" in l or ("PANIC" in l and OCEAN_PANIC.search(l))]
    opts = {}  # from both lines of the attempt: the ocean pass logs one, the land pass another
    for l in last:
        if "options:" in l:
            opts.update(re.findall(r"(\w+)=([^\s;]+)", l))
    pieces = opts.get("ocean_pieces") == "true"
    maps = render.load_maps(tag)
    pre, post = maps["pre"], maps.get("post")
    h, w = pre.shape
    d = land_dist(pre)
    e = ents(tag)

    def tile(p):
        return int(p[0] / 4 + w / 2), int(p[1] / 4 + h / 2)

    def mind(pts):
        return min(d[y, x] for x, y in map(tile, pts)) if pts else None

    def mean_d(name):
        return [int(d[tile(p)[1], tile(p)[0]]) for p in e[name]]

    res = {
        "attempts": attempts,
        "placed": sum("] " in l and " at " in l for l in last),
        "left_to_vanilla": sum("left to vanilla" in l for l in last),
        "counts": {k: len(e[k]) for k in KEYS},
        "moonquay_queen_landdist": mean_d("monkeyqueen"),
        "docks_min_landdist": mind(e["dock_woodposts"] + e["dock_tile_registrator"]),
        "pearl_landdist": mean_d("hermithouse_construction1"),
        "crabking_landdist": mean_d("crabking_spawner"),
        "whirl_landdist": mean_d("oceanwhirlbigportal"),
    }
    # waterlog turf in the final map: 8-connected areas of 50 tiles or more
    areas = []
    if post is not None:
        wl = post == "w"
        seen = np.zeros(wl.shape, bool)
        for sy, sx in zip(*np.where(wl)):
            if seen[sy, sx]:
                continue
            q, n = deque([(sy, sx)]), 0
            seen[sy, sx] = True
            while q:
                y, x = q.popleft(); n += 1
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        ny, nx = y + dy, x + dx
                        if 0 <= ny < h and 0 <= nx < w and wl[ny, nx] and not seen[ny, nx]:
                            seen[ny, nx] = True; q.append((ny, nx))
            if n >= 50:
                areas.append(n)
    res["waterlog_areas"] = sorted(areas, reverse=True)

    fails = []
    if errors:
        fails.append(f"{len(errors)} error lines")
    for k in ("monkeyqueen", "hermithouse_construction1", "oceanwhirlbigportal", "crabking_spawner"):
        if res["counts"][k] != 1:
            fails.append(f"{k} x{res['counts'][k]}")
    # Moon Quay hidden from shore, when the mod placed it (not with ocean_pieces off or left to vanilla)
    if pieces and any(re.search(r"\] MonkeyIsland(Small)? at \d+,\d+ \(", l) for l in last):
        if res["docks_min_landdist"] is None or res["docks_min_landdist"] < 12:
            fails.append(f"docks {res['docks_min_landdist']} tiles from land")
    # minor forests (ocean extras) add their own trunks and areas
    minor = [m.group(1) for m in (re.search(r"\] (Waterlogged[234]) at .*\(open ocean", l) for l in last) if m]
    # trunks: every Waterlogged1 the mod planned ends up placed by it or left to vanilla (which places it)
    big = sum(1 for l in last if re.search(r"\] Waterlogged1( at \d+,\d+ \(|: .*left to vanilla)", l))
    if pieces and big:
        trunks = TRUNKS["Waterlogged1"] * big + sum(TRUNKS[n] for n in minor)
        if res["counts"]["watertree_pillar"] != trunks:
            fails.append(f"{res['counts']['watertree_pillar']} Great Tree Trunks, expected {trunks}"
                         f" ({big} forests + {len(minor)} minor)")
    # every small forest the option asks for, unless the ocean ran out of room
    if opts.get("ocean_extras") == "true" and "minor_waterlogged" in opts:
        want = int(opts["minor_waterlogged"])
        # a small forest may be missing only when the log says there was no room for it
        noroom = sum(1 for x in last if re.search(r"\] Waterlogged[234]: no empty ocean left for it", x))
        if len(minor) + noroom < want:
            fails.append(f"{len(minor)} of {want} small forests")
    # with the giant forest on, the forests must end up as one
    if pieces and opts.get("giant_waterlogged") == "true" and len(res["waterlog_areas"]) != 1 + len(minor):
        fails.append(f"Waterlogged in {len(res['waterlog_areas'])} areas, expected the giant forest + {len(minor)} minor")
    # Pearl's arena: the layout lands anywhere in its planned core +- SLACK, and keeps PEARL_MARGIN
    # tiles of water past that from land that was there before (its own island isn't in "pre")
    for l in last:
        m = re.search(r"\] HermitcrabIsland at (\d+),(\d+) \(", l)
        if m:
            s, r = SIDE["HermitcrabIsland"], PEARL_MARGIN + SLACK
            # logged at the free square's center, (core + core + side - 1) / 2 rounded down
            x0, y0 = int(m.group(1)) - (s - 1) // 2, int(m.group(2)) - (s - 1) // 2
            n = int((pre[max(0, y0 - r):y0 + s + r, max(0, x0 - r):x0 + s + r] == "L").sum())
            if n:
                fails.append(f"Pearl has {n} land tiles within {PEARL_MARGIN} tiles of its layout")
    # island shallows: the water around the ground of Moon Quay and Pearl's island where the mod placed
    # them (ground in "post" that wasn't in "pre"; docks are drawn "d"). Share of coastal water 1 to 5
    # and 6 to 10 tiles out, and deep water within the game's coastal fill, which the option rules out.
    shade = opts.get("island_shallows") == "true"
    if post is not None:
        res["island_water"] = {}
        shaded = any("island shallows:" in l and "skipped" not in l for l in last)
        for l in last:
            m = re.search(r"\] (MonkeyIsland(?:Small)?|HermitcrabIsland) at (\d+),(\d+) \(", l)
            if not m:
                continue
            name, cx, cy = m.group(1), int(m.group(2)), int(m.group(3))
            ground = (post == "L") & (pre != "L")
            box = np.zeros(ground.shape, bool)
            box[max(0, cy - 22):cy + 23, max(0, cx - 22):cx + 23] = True
            ground &= box
            if not ground.any():
                fails.append(f"{name}: no island ground at {cx},{cy}")
                continue
            water = np.isin(post, ["c", "s", "r", "h"])
            r5, r10 = within(ground, 5), within(ground, 10)
            a, b = water & r5, water & r10 & ~r5
            deep = int((within(ground, SHALLOW_RADIUS) & np.isin(post, ["r", "h"])).sum())
            res["island_water"][name] = {"coastal_1_5": round(float((post[a] == "c").mean()), 2),
                                         "coastal_6_10": round(float((post[b] == "c").mean()), 2), "deep_within_4": deep}
            if shade and deep:
                fails.append(f"{name}: {deep} deep tiles within {SHALLOW_RADIUS} tiles of its ground")
            if shade and not shaded:
                fails.append(f"{name}: the island shallows did not run")
    # Crab King's pool, where the mod placed him with the option on: the middle of it (3 tiles round
    # his spawner) is still the swell his layout paints, and when deeper water lies 8 to 12 tiles off
    # the pool is joined to deeper water (its swell reaches past the 7 tiles the layout's patch can),
    # unless the log says no way was open
    if shade and post is not None and any(re.search(r"\] CrabKing at \d+,\d+ \(", l) for l in last):
        for px, pz in e["crabking_spawner"]:
            fx, fy = px / 4 + w / 2, pz / 4 + h / 2
            dist = np.hypot(np.arange(w)[None, :] - fx, np.arange(h)[:, None] - fy)
            n = int(((dist <= 3) & (post != "s")).sum())
            if n:
                fails.append(f"Crab King: {n} tiles within 3 tiles of him are not swell")
            deepw = np.isin(post, ["s", "r", "h"])
            seen = np.zeros(post.shape, bool)
            q = deque([(int(round(fy)), int(round(fx)))])
            seen[q[0]] = True
            while q:
                y, x = q.popleft()
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        ny, nx = y + dy, x + dx
                        if 0 <= ny < h and 0 <= nx < w and deepw[ny, nx] and not seen[ny, nx] and dist[ny, nx] <= 20:
                            seen[ny, nx] = True; q.append((ny, nx))
            near = bool((deepw & (dist > 8) & (dist <= 12)).any())
            joined = bool((seen & (dist > 7)).any())
            res["crabking_pool"] = {"deeper_water_near": near, "joined": joined}
            if near and not joined and not any("no open way" in l for l in last):
                fails.append("Crab King's pool is not joined to the deeper water near it")
    extras = [(m.group(1), int(m.group(2)), int(m.group(3))) for m in
              (re.search(r"\] (\w+) at (\d+),(\d+) \(open ocean", l) for l in last) if m]
    if post is not None:
        # the mod measures from every non-ocean tile at the time: land, docks and the border void
        solid = (pre == "L") | np.isin(post, ["L", "d", "#"])
        k = EXTRA_CLEAR - 1
        for name, cx, cy in extras:
            if solid[max(0, cy - k):cy + k + 1, max(0, cx - k):cx + k + 1].any():
                fails.append(f"{name} at {cx},{cy} within {k} tiles of land or the border")
        # water blend: the layout lands in core +- SLACK and writes one tile past it; the mod puts
        # that square's water back as it was. In rough water there must be no shallow patch left.
        for name, cx, cy in extras:
            if name not in SIDE:
                continue  # forests and salt ponds shade their own shallows
            s = SIDE[name]
            x0, y0 = cx - s // 2 - SLACK, cy - s // 2 - SLACK
            x1, y1 = x0 + s + 2 * SLACK, y0 + s + 2 * SLACK  # inclusive: the extra column/row
            ring = post[y0 - 1:y1 + 2, x0 - 1:x1 + 2].copy()
            ring[1:-1, 1:-1] = "r"
            if (ring == "r").all():
                n = int(np.isin(post[y0:y1 + 1, x0:x1 + 1], ["s", "c"]).sum())
                if n:
                    fails.append(f"{name} at {cx},{cy}: {n} shallow tiles in rough water")
    # spacing: placing an extra zeroes the clearance within EXTRA_SPACING of its center (chessboard)
    for i, (a, ax, ay) in enumerate(extras):
        for b, bx, by in extras[i + 1:]:
            if max(abs(ax - bx), abs(ay - by)) <= EXTRA_SPACING:
                fails.append(f"{a} at {ax},{ay} and {b} at {bx},{by} within {EXTRA_SPACING} tiles")
    print(tag, "FAIL " + "; ".join(fails) if fails else "ok", res)
    for l in errors + [l for l in last if "left to vanilla" in l]:
        print("   ", l.split("]: ", 1)[-1].strip())
    return not fails


if __name__ == "__main__":
    render.OUT = sys.argv[1].rstrip("/") + "/"
    results = [check(t) for t in sys.argv[2:]]
    sys.exit(0 if all(results) else 1)
