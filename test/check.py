#!/usr/bin/env python3
"""check.py <dir/> <tag>...: per generated world, count the ocean pieces in the save and measure how far
Moon Quay, its docks, Pearl, Crab King and the Whirlpool sit from the land that existed before they were placed.
Needs debug_map = true (the "pre" tile map comes from the log)."""
import re, sys
from collections import deque
import numpy as np
sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
import render

KEYS = ["monkeyqueen", "hermithouse_construction1", "oceanwhirlbigportal", "crabking_spawner",
        "dock_woodposts", "dock_tile_registrator", "watertree_pillar", "saltstack", "multiplayer_portal"]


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


def check(tag):
    lines = open(render.OUT + tag + "_log.txt", errors="replace").read().splitlines()
    start = max((i for i, l in enumerate(lines) if "GWGT pre" in l), default=0)
    last = [l for l in lines[start:] if "[WorldLayout]" in l]
    attempts = sum(1 for l in lines if "GWGT pre" in l)
    pre = render.load_maps(tag)["pre"]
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
    post = render.load_maps(tag).get("post")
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
    for k in ("monkeyqueen", "hermithouse_construction1", "oceanwhirlbigportal", "crabking_spawner"):
        if res["counts"][k] != 1:
            fails.append(f"{k} x{res['counts'][k]}")
    if res["docks_min_landdist"] is None or res["docks_min_landdist"] < 12:
        fails.append(f"docks {res['docks_min_landdist']} tiles from land")
    # minor forests (ocean extras) add their own trunks and areas
    minor = [m.group(1) for m in (re.search(r"\] (Waterlogged[234]) at .*\(open ocean", l) for l in last) if m]
    trunks = 9 + sum({"Waterlogged2": 3, "Waterlogged3": 2, "Waterlogged4": 2}[n] for n in minor)
    if res["counts"]["watertree_pillar"] != trunks:
        fails.append(f"{res['counts']['watertree_pillar']} Great Tree Trunks, expected {trunks} (vanilla 9 + minor forests)")
    # with the giant forest on, the forests must end up as one
    # every small forest the option asks for, unless the ocean ran out of room; at most 14 others
    for l in last:
        m = re.search(r"minor_waterlogged=(\d+)", l)
        if m and "ocean_extras=true" in l:
            want = int(m.group(1))
            # a small forest may be missing only when the log says there was no room for it
            noroom = sum(1 for x in last if re.search(r"\] Waterlogged[234]: no empty ocean left for it", x))
            if len(minor) > want or len(minor) + noroom < want:
                fails.append(f"{len(minor)} of {want} small forests")
            n = sum(1 for x in last if "(open ocean" in x) - len(minor)
            if n > 14:
                fails.append(f"{n} extras besides the small forests, cap is 14")
    if any("giant_waterlogged=true" in l and "ocean_pieces=true" in l for l in last) and len(res["waterlog_areas"]) != 1 + len(minor):
        fails.append(f"Waterlogged in {len(res['waterlog_areas'])} areas, expected the giant forest + {len(minor)} minor")
    # the Whirlpool near Lunar Island: at most 8 tiles of water when the rule placed it there
    for l in last:
        m = re.search(r"OceanWhirlBigPortal: (\d+) tiles of water to Lunar Island", l)
        if m and int(m.group(1)) > 8:
            fails.append(f"Whirlpool {m.group(1)} tiles of water from Lunar Island")
    print(tag, "FAIL " + "; ".join(fails) if fails else "ok", res)
    for l in last:
        if "left to vanilla" in l or "error" in l:
            print("   ", l.split("]: ", 1)[-1].strip())
    return not fails


if __name__ == "__main__":
    render.OUT = sys.argv[1].rstrip("/") + "/"
    results = [check(t) for t in sys.argv[2:]]
    sys.exit(0 if all(results) else 1)
