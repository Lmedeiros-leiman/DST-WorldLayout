#!/usr/bin/env python3
"""render.py [dir/] <tag>...: reads <tag>_log.txt (server log lines) and <tag>_save.lua; draw the last generation attempt of each world, with holes and key setpieces."""
import re, sys
from collections import deque
import numpy as np
from PIL import Image, ImageDraw

OUT = sys.argv[1] if len(sys.argv) > 1 and sys.argv[1].endswith("/") else "./"
COL = {"L": (150, 170, 90), "#": (0, 0, 0), "c": (120, 190, 230), "s": (60, 130, 200),
       "r": (25, 60, 140), "h": (90, 40, 110), "b": (240, 240, 240), "w": (40, 160, 130), "?": (255, 0, 255)}
MARK = {"monkeyqueen": ((255, 40, 40), 6, "MoonQuay"), "hermithouse_construction1": ((255, 120, 200), 6, "Pearl"),
        "oceanwhirlbigportal": ((255, 150, 0), 6, "Whirl"), "crabking_spawner": ((255, 230, 0), 5, "CK"),
        "multiplayer_portal": ((255, 0, 255), 5, "Spawn"), "watertree_pillar": ((0, 255, 120), 3, None),
        "saltstack": ((255, 255, 255), 2, None), "sunkenchest": ((255, 200, 40), 6, "Chest"),
        "boat": ((200, 120, 60), 6, "Wreck"), "waterplant": ((180, 255, 80), 3, None)}


def load_maps(tag):
    lines = open(OUT + tag + "_log.txt", errors="replace").read().splitlines()
    start = max(i for i, l in enumerate(lines) if "GWGT pre" in l)
    maps = {}
    for l in lines[start:]:
        m = re.search(r"GWGTMAP (\w+) (\d+) (\S+)", l)
        if m:
            row = "".join(c * int(n) for n, c in re.findall(r"(\d+)(\D)", m.group(3)))
            maps.setdefault(m.group(1), {})[int(m.group(2))] = row
    return {k: np.array([list(v[y]) for y in sorted(v)]) for k, v in maps.items()}


def holes(pre):
    h, w = pre.shape
    water = pre != "L"
    seen = np.zeros((h, w), int)
    q = deque((y, x) for y in range(h) for x in (0, w - 1) if water[y, x])
    q.extend((y, x) for x in range(w) for y in (0, h - 1) if water[y, x])
    for y, x in q:
        seen[y, x] = -1
    while q:
        y, x = q.popleft()
        for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
            if 0 <= ny < h and 0 <= nx < w and water[ny, nx] and seen[ny, nx] == 0:
                seen[ny, nx] = -1; q.append((ny, nx))
    comps, cid = [], 0
    for sy in range(h):
        for sx in range(w):
            if water[sy, sx] and seen[sy, sx] == 0:
                cid += 1; seen[sy, sx] = cid; q = deque([(sy, sx)]); cells = []
                while q:
                    y, x = q.popleft(); cells.append((y, x))
                    for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                        if 0 <= ny < h and 0 <= nx < w and water[ny, nx] and seen[ny, nx] == 0:
                            seen[ny, nx] = cid; q.append((ny, nx))
                comps.append((cid, cells))
    return seen, comps


def ents(tag, w, h):
    try:
        s = open(OUT + tag + "_save.lua", errors="replace").read()
    except FileNotFoundError:
        return {}
    res = {}
    for p in MARK:
        m = re.search(r'tablefunctions\["ents_%s_fn"\] = function\(\)\nreturn (.*)\n' % p, s)
        if m:
            # records are {x=..,z=..} or {z=..,x=..}, sometimes with a data={..} field in between
            res[p], cur = [], {}
            for k, v in re.findall(r"(?<![A-Za-z_])([xz])=(-?[\d.]+)", m.group(1)):
                cur[k] = float(v)
                if "x" in cur and "z" in cur:
                    res[p].append((cur["x"] / 4 + w / 2, cur["z"] / 4 + h / 2))
                    cur = {}
    return res


def render(tag, scale=2):
    maps = load_maps(tag)
    post, pre = maps["post"], maps["pre"]
    h, w = post.shape
    img = np.zeros((h, w, 3), np.uint8)
    for k, c in COL.items():
        img[post == k] = c
    seen, comps = holes(pre)
    big = [(cid, cells) for cid, cells in comps if len(cells) >= 20]
    for cid, cells in big:
        for y, x in cells:
            img[y, x] = (img[y, x] * 0.5 + np.array([200, 60, 60]) * 0.5).astype(np.uint8)
    im = Image.fromarray(img).resize((w * scale, h * scale), Image.NEAREST)
    d = ImageDraw.Draw(im)
    for p, pts in ents(tag, w, h).items():
        col, r, label = MARK[p]
        for x, y in pts:
            d.ellipse([x * scale - r, y * scale - r, x * scale + r, y * scale + r], fill=col, outline=(0, 0, 0))
            if label:
                d.text((x * scale + r + 2, y * scale - 6), label, fill=(255, 255, 255))
    im.save(OUT + tag + ".png")
    sizes = sorted((len(c) for _, c in big), reverse=True)
    print(tag, "holes>=20:", sizes, "map", w, "x", h)


if __name__ == "__main__":
    for t in [a for a in sys.argv[1:] if not a.endswith("/")]:
        render(t)
