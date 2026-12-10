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
        out[p] = [(float(x), float(z)) for z, x in re.findall(r"z=(-?[\d.]+),x=(-?[\d.]+)", m.group(1))] if m else []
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
    print(tag, res)
    for l in last:
        if "left to vanilla" in l or "error" in l:
            print("   ", l.split("]: ", 1)[-1].strip())


if __name__ == "__main__":
    render.OUT = sys.argv[1].rstrip("/") + "/"
    for t in sys.argv[2:]:
        check(t)
