"""Map pictures. Every function takes world coordinates or [h, w] arrays and hides the pixel scale.

    img = render.base(world)
    render.paint(img, world, mask, (220, 40, 40))
    render.dot(img, world, x, z, (255, 255, 0), label="Pig King")
"""
import numpy as np
from PIL import Image, ImageDraw

SCALE = 2   # pixels per tile
TURF = {"GRASS": (125, 160, 80), "FOREST": (70, 110, 60), "SAVANNA": (190, 170, 90), "MARSH": (95, 85, 110),
        "ROCKY": (150, 140, 125), "DIRT": (165, 135, 95), "DECIDUOUS": (175, 120, 70), "DESERT_DIRT": (205, 180, 120),
        "ROAD": (120, 110, 100), "METEOR": (110, 150, 165), "PEBBLEBEACH": (150, 175, 180), "SHELLBEACH": (200, 190, 160),
        "MONKEY_GROUND": (170, 150, 80), "FUNGUS": (80, 110, 140), "OCEAN_COASTAL": (110, 180, 215),
        "OCEAN_COASTAL_SHORE": (130, 195, 225), "OCEAN_SWELL": (70, 135, 195), "OCEAN_ROUGH": (40, 85, 150),
        "OCEAN_HAZARDOUS": (60, 50, 110), "OCEAN_BRINEPOOL": (160, 200, 200), "OCEAN_BRINEPOOL_SHORE": (175, 210, 210),
        "OCEAN_WATERLOG": (60, 140, 120), "IMPASSABLE": (15, 15, 25)}
OTHER_LAND, OTHER_WATER = (140, 140, 140), (50, 100, 170)


def base(world, dim=0.0):
    """The tile map as an RGB image. dim (0 to 1) fades it toward grey so overlays stand out."""
    h, w = world.height, world.width
    rgb = np.zeros((h, w, 3), dtype=np.uint8)
    land = world.land
    for tid in np.unique(world.tiles):
        name = world.tile_name(tid)
        sel = world.tiles == tid
        rgb[sel] = TURF.get(name) or (OTHER_LAND if land[sel].any() else OTHER_WATER)
    if dim:
        rgb = (rgb * (1 - dim) + 128 * dim).astype(np.uint8)
    return Image.fromarray(rgb).resize((w * SCALE, h * SCALE), Image.NEAREST)


def paint(img, world, mask, colour, alpha=0.6):
    """Tint the tiles where mask ([h, w] bool) is set."""
    a = np.asarray(img).astype(float)
    m = np.kron(np.asarray(mask, dtype=bool), np.ones((SCALE, SCALE), dtype=bool))
    a[m] = a[m] * (1 - alpha) + np.array(colour, dtype=float) * alpha
    img.paste(Image.fromarray(a.astype(np.uint8)))
    return img


def heat(img, world, values, lo, hi, low=(40, 90, 220), high=(230, 50, 40), alpha=0.7):
    """Colour tiles by value, lo (low colour) to hi (high colour). Tiles holding nan or inf are left alone."""
    v = np.asarray(values, dtype=float)
    ok = np.isfinite(v)
    t = np.clip((np.where(ok, v, lo) - lo) / float(hi - lo or 1), 0, 1)[..., None]
    col = np.array(low, dtype=float) * (1 - t) + np.array(high, dtype=float) * t
    a = np.asarray(img).astype(float)
    big = np.kron(ok, np.ones((SCALE, SCALE), dtype=bool))
    colbig = np.repeat(np.repeat(col, SCALE, axis=0), SCALE, axis=1)
    a[big] = a[big] * (1 - alpha) + colbig[big] * alpha
    img.paste(Image.fromarray(a.astype(np.uint8)))
    return img


def _px(world, x, z):
    tx, ty = world.tile(x, z)
    return tx * SCALE + SCALE // 2, ty * SCALE + SCALE // 2


def dot(img, world, x, z, colour, radius=5, label=None):
    """A filled circle at world (x, z), with an optional label beside it."""
    d = ImageDraw.Draw(img)
    px, py = _px(world, x, z)
    d.ellipse([px - radius, py - radius, px + radius, py + radius], fill=colour, outline=(0, 0, 0))
    if label:
        d.text((px + radius + 3, py - 6), label, fill=(255, 255, 255), stroke_width=2, stroke_fill=(0, 0, 0))
    return img


def line(img, world, points, colour, width=2):
    """A polyline through world (x, z) points."""
    ImageDraw.Draw(img).line([_px(world, x, z) for x, z in points], fill=colour, width=width)
    return img


def legend(img, entries):
    """entries: [(colour, text)], drawn in the top-left corner."""
    d = ImageDraw.Draw(img)
    for i, (colour, text) in enumerate(entries):
        y = 8 + i * 16
        d.rectangle([8, y, 20, y + 12], fill=colour, outline=(0, 0, 0))
        d.text((26, y), text, fill=(255, 255, 255), stroke_width=2, stroke_fill=(0, 0, 0))
    return img
