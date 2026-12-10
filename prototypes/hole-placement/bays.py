#!/usr/bin/env python3
"""bays.py <dir/> <tag>...: score void tiles by how surrounded by land they are, place pieces in the best spots."""
import sys
from collections import deque
import numpy as np
from PIL import Image, ImageDraw
import render

R = 40          # ray length, tiles
DIRS = 16
EDGE = 16       # vanilla keeps ocean pieces 16 tiles off the border
GAP = 6         # minimum water between two placed pieces
MIN_LAND = 500  # land blobs smaller than this don't count (tiny islands)
# sea: must be in water connected to the open ocean; keep: name -> min tiles away from those pieces
SEA = {"MoonQuay", "CrabKing", "Whirlpool"}
KEEP = {"Whirlpool": (("MoonQuay", "Pearl"), 30)}
# name, layout side(s), margin to land, colour; placed in this order
# Moon Quay: 12 tiles of water on every side keeps it off-screen from any shore
#   (PLAYER_CAMERA_SEE_DISTANCE is 40 units = 10 tiles). Its docks stay inside its own square
#   (monkeyisland_docksafearea), so they can't reach land either. Side set per map size in place().
# Pearl: Wagstaff's Celestial Scion arena lays WAGSTAFF_FLOOR up to 8 tiles past the 20-tile
#   island (wagpunk_arena_manager TILESPOTS, from the bee box's tile), on the side the island's
#   rotation picks. 10 tiles of water on every side: the floor plus 2 tiles of sea to land.
PIECES = [("MoonQuay", None, 12, (255, 40, 40)), ("Pearl", (20,), 10, (255, 120, 200)),
          ("CrabKing", (10,), 8, (255, 230, 0)), ("Whirlpool", (10,), 5, (255, 150, 0))]
# vanilla counts (3 Waterlogged, 8 salt ponds); small ponds alternate with forests so both reach the crossings
_W = ("Waterlogged", (30, 25, 20, 15), 5, (0, 255, 120))
_S = lambda side: ("Salt", (side,), 5, (255, 255, 255))
PIECES += [_S(14), _W, _S(14), _W, _S(14), _W, _S(14), _S(20), _S(20), _S(22), _S(22)]
CROSS = {"Waterlogged", "Salt"}  # these go on crossings between land masses when there is one
CROSS_MIN = 0.12                 # mean crossing share a square needs to count as "in the way"
CROSS_GAP = 10


def big_land(pre, labels=False):
    land = pre == "L"
    h, w = land.shape
    lab = np.zeros((h, w), int); out = np.zeros((h, w), bool); n = 0
    for sy in range(h):
        for sx in range(w):
            if land[sy, sx] and not lab[sy, sx]:
                n += 1; lab[sy, sx] = n; q = deque([(sy, sx)]); cells = [(sy, sx)]
                while q:
                    y, x = q.popleft()
                    for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                        if 0 <= ny < h and 0 <= nx < w and land[ny, nx] and not lab[ny, nx]:
                            lab[ny, nx] = n; q.append((ny, nx)); cells.append((ny, nx))
                if len(cells) >= MIN_LAND:
                    ys, xs = zip(*cells); out[ys, xs] = True
                else:
                    ys, xs = zip(*cells); lab[ys, xs] = 0
    return (out, lab) if labels else out


def crossing(lab, rlen=80):
    """share of the 8 opposite-direction pairs whose first land hits are two different land masses"""
    h, w = lab.shape
    first = []
    for k in range(DIRS):
        a = 2 * np.pi * k / DIRS
        fh = np.zeros((h, w), int)
        for st in range(1, rlen + 1):
            dy, dx = int(round(np.sin(a) * st)), int(round(np.cos(a) * st))
            sh = np.zeros((h, w), int)
            ys0, ys1 = max(0, -dy), min(h, h - dy); xs0, xs1 = max(0, -dx), min(w, w - dx)
            sh[ys0:ys1, xs0:xs1] = lab[ys0 + dy:ys1 + dy, xs0 + dx:xs1 + dx]
            fh = np.where((fh == 0) & (sh > 0), sh, fh)
        first.append(fh)
    c = np.zeros((h, w), float)
    for k in range(DIRS // 2):
        a, b = first[k], first[k + DIRS // 2]
        c += (a > 0) & (b > 0) & (a != b)
    return c / (DIRS // 2)


def enclosure(land):
    h, w = land.shape
    score = np.zeros((h, w), float)
    for k in range(DIRS):
        a = 2 * np.pi * k / DIRS
        hit = np.zeros((h, w), bool)
        for s in range(1, R + 1):
            dy, dx = int(round(np.sin(a) * s)), int(round(np.cos(a) * s))
            sh = np.zeros((h, w), bool)
            ys0, ys1 = max(0, -dy), min(h, h - dy); xs0, xs1 = max(0, -dx), min(w, w - dx)
            sh[ys0:ys1, xs0:xs1] = land[ys0 + dy:ys1 + dy, xs0 + dx:xs1 + dx]
            hit |= sh
        score += hit
    return score / DIRS


def integral(a):
    return np.pad(a, ((1, 0), (1, 0))).cumsum(0).cumsum(1)


def boxsum(I, S):
    return I[S:, S:] - I[:-S, S:] - I[S:, :-S] + I[:-S, :-S]


def place(tag):
    m = render.load_maps(tag)
    pre, post = m["pre"], m["post"]
    h, w = pre.shape
    void = pre == "#"
    land, lab = big_land(pre, labels=True)
    score = enclosure(land)
    score[~void] = 0
    cross = crossing(lab)
    cross[~void] = 0
    free = void.copy()
    free[:EDGE, :] = free[-EDGE:, :] = False; free[:, :EDGE] = free[:, -EDGE:] = False
    seen, _ = render.holes(pre)
    outer = seen == -1
    placed = []
    def best(cand, sc, S):
        If, Is = integral(cand.astype(int)), integral(sc)
        ok = boxsum(If, S) == S * S
        if not ok.any():
            return None
        mean = np.where(ok, boxsum(Is, S) / (S * S), -1)
        y, x = np.unravel_index(np.argmax(mean), mean.shape)
        return x, y, mean[y, x]

    for name, sides, margin, col in PIECES:
        if name == "MoonQuay":
            sides = (36,) if w >= 425 else (27,)  # full island from map side 425, as vanilla
        cand = free & outer if name in SEA else free.copy()
        if name in KEEP:
            others, dist = KEEP[name]
            for n2, p2 in placed:
                if n2 in others and p2:
                    x2, y2, S2 = p2[0], p2[1], p2[2]
                    cand[max(0, y2 - dist):y2 + S2 + dist, max(0, x2 - dist):x2 + S2 + dist] = False
        pick, how = None, "bay"
        if name in CROSS:
            # the variant that sits most squarely on the crossing, not just the largest that qualifies
            for side in sides:
                S = side + 2 * margin
                r = best(cand, cross, S)
                if r and r[2] >= CROSS_MIN and (pick is None or r[2] > pick[3]):
                    pick, how = (r[0], r[1], S, r[2], col), "cross"
        if pick is None:
            S = sides[0] + 2 * margin
            r = best(cand, score, S)
            if r:
                pick = (r[0], r[1], S, r[2], col)
        placed.append((name + ("*" if how == "cross" else ""), pick))
        if pick:
            x, y, S = pick[0], pick[1], pick[2]
            g = CROSS_GAP if how == "cross" else GAP
            free[max(0, y - g):y + S + g, max(0, x - g):x + S + g] = False
    # draw: post map, enclosure heat on water, proposed squares
    img = np.zeros((h, w, 3), np.uint8)
    for k, c in render.COL.items():
        img[post == k] = c
    heat = (score * 255).astype(np.uint8)
    wat = post != "L"
    img[wat, 0] = np.maximum(img[wat, 0], (heat[wat] * 0.8).astype(np.uint8))
    sc = 2
    im = Image.fromarray(img).resize((w * sc, h * sc), Image.NEAREST)
    d = ImageDraw.Draw(im)
    for name, p in placed:
        if p:
            x, y, S, s, col = p
            d.rectangle([x * sc, y * sc, (x + S) * sc, (y + S) * sc], outline=col, width=3)
            d.text((x * sc + 4, y * sc + 4), f"{name} {s:.2f}", fill=col)
    im.save(render.OUT + tag + "_bays.png")
    print(tag, " ".join(f"{n}={'none' if p is None else f'{p[3]:.2f}'}" for n, p in placed))


if __name__ == "__main__":
    render.OUT = sys.argv[1].rstrip("/") + "/"
    for t in sys.argv[2:]:
        place(t)
