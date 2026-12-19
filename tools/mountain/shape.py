#!/usr/bin/env python3
"""Works out the mountain in the south-east of the hills: its road, ice run and shape.

    shape.py DUMP PATCH ROUTES [PREVIEW.png]

DUMP comes from terrain_patch.gd and must show the terrain *without* the mountain
(git checkout the files in world/terrain_data from before it). PATCH is what
terrain_patch.gd applies. ROUTES gets the middle lines for tools/routes.json.
"""
import json
import sys

import numpy as np
from scipy import ndimage
from scipy.interpolate import CubicSpline

ROCK, GRASS, GRAVEL, SNOW, ASPHALT, ICE = 0, 1, 4, 7, 9, 10
HALF = 512
SUMMIT = (281.0, 322.0)
TOP = 92.0
# Area that may change: x0, x1, z0, z1.
AREA = (0, 500, 84, 500)

ROAD_HALF = 4.6     # as the old road
ROAD_FLAT = 6.5     # level ground, with the shoulders
BERM = 0.5          # low bank along the edges of the road
RUN_HALF = 9.0      # the ice run, as in the trial
RUN_DEPTH = 5.0
RUN_LIP = 2.5
RUN_OUTSIDE = 0.4    # how much higher the bank is outside a tight bend
JUMP = 1.4


def line(points, step=1.0):
    """A smooth line through the points, with a point every metre."""
    p = np.array(points, float)
    t = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T) ** 0.5)]
    fine = CubicSpline(t, p)(np.linspace(0, t[-1], 6000))
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(fine, axis=0).T))]
    at = np.arange(0, s[-1], step)
    return np.c_[np.interp(at, s, fine[:, 0]), np.interp(at, s, fine[:, 1])]


def radius(p):
    d = np.gradient(p, axis=0)
    dd = np.gradient(d, axis=0)
    c = np.abs(d[:, 0] * dd[:, 1] - d[:, 1] * dd[:, 0]) / np.hypot(*d.T) ** 3
    return 1 / np.maximum(ndimage.gaussian_filter1d(c, 2), 1e-6)


def hairpin(x, z, r, way):
    """Half circle from z to z + 2r around x; way 1 bulges to +x."""
    return [(x + way * r * np.sin(a), z + r - r * np.cos(a)) for a in np.linspace(0, np.pi, 7)]


def bend_back(x, z, r, way):
    return [(x + way * r * np.sin(a), z - r + r * np.cos(a)) for a in np.linspace(0, np.pi, 7)]


ROAD = line([(276, 88), (276, 100), (272, 125), (268, 150), (270, 172), (286, 190)]
            + [(315, 198), (345, 196)] + hairpin(368, 198, 15, 1)
            + [(340, 232), (315, 226), (295, 226)] + hairpin(276, 228, 15, -1)
            + [(298, 256), (322, 260), (342, 257)] + hairpin(358, 258, 15, 1)
            + [(335, 291), (310, 286), (290, 287), (276, 296), (274, 309), SUMMIT])
RUN = line([SUMMIT, (266, 329), (245, 334), (220, 334), (195, 330), (170, 330)] + bend_back(142, 330, 36, -1)[1:]
           + [(158, 257), (172, 259)] + bend_back(184, 258, 35, 1)[1:]
           + [(160, 187), (135, 192), (110, 199), (84, 207)])


def rounded(p, size):
    """Evens out the bends; the ends stay where they are."""
    ends = p[0].copy(), p[-1].copy()
    q = np.c_[[ndimage.gaussian_filter1d(np.r_[2 * v[0] - v[60:0:-1], v, 2 * v[-1] - v[-2:-62:-1]], size)[60:-60] for v in p.T]].T
    return line(np.r_[[ends[0]], q[5:-5:10], [ends[1]]])


RUN = rounded(RUN, 12)


def run_height(n):
    """15 degrees at the top and middle, then running out; a jump near the end."""
    s = np.arange(n)
    slope = np.interp(s, [0, 12, 30, n * 0.45, n * 0.68, n - 95, n - 70, n], [0, 0.04, 0.30, 0.27, 0.22, 0.16, 0.0, 0.0])
    h = -np.cumsum(slope)
    h = h / -h[-1] * (TOP - 0.6) + TOP
    # The jump: up over 12 m, then straight down.
    j = s - (n - 88)
    h += JUMP * np.where(j <= 12, np.clip(j / 12, 0, 1) ** 1.5, 0)
    return h


def bend(p):
    """Curvature along a line; positive where it turns towards +x from +z."""
    d = np.gradient(p, axis=0)
    dd = np.gradient(d, axis=0)
    return ndimage.gaussian_filter1d((d[:, 1] * dd[:, 0] - d[:, 0] * dd[:, 1]) / np.hypot(*d.T) ** 3, 6)


def nearest(line_points, shape_x, shape_z):
    """Distance, index and side of the nearest point of the line."""
    from scipy.spatial import cKDTree
    grid = np.c_[shape_x.ravel(), shape_z.ravel()]
    distance, index = cKDTree(line_points).query(grid)
    return distance.reshape(shape_x.shape), index.reshape(shape_x.shape)


def noise(shape, size, seed):
    rng = np.random.default_rng(seed)
    n = ndimage.gaussian_filter(rng.standard_normal(shape), size, mode="wrap")
    return n / n.std()


def build(dump):
    a = np.fromfile(dump, "<f4").reshape(2 * HALF, 2 * HALF, 5)
    x0, x1, z0, z1 = AREA
    part = a[z0 + HALF:z1 + HALF, x0 + HALF:x1 + HALF]
    old = part[..., 0].astype(float)
    xx, zz = np.meshgrid(np.arange(x0, x1, dtype=float), np.arange(z0, z1, dtype=float))

    def old_at(p):
        return ndimage.map_coordinates(old, [p[:, 1] - z0, p[:, 0] - x0], order=1, mode="nearest")

    # Road: follows the ground over the snowfield, then climbs evenly to the top.
    n = len(ROAD)
    ground = ndimage.gaussian_filter1d(old_at(ROAD), 10, mode="nearest")
    foot = int(np.argmin(np.hypot(ROAD[:, 0] - 264, ROAD[:, 1] - 160)))
    climb = np.linspace(ground[foot], TOP, n - 22 - foot)
    road_h = np.r_[ground[:foot], climb, np.full(22, TOP)]
    road_h = ndimage.gaussian_filter1d(road_h, 8, mode="nearest")
    start = old_at(ROAD[:1])[0]
    keep = np.clip(np.arange(n) / 16.0, 0, 1)
    road_h = start * (1 - keep) + road_h * keep
    run_h = run_height(len(RUN))

    road_d, road_i = nearest(ROAD, xx, zz)
    run_d, run_i = nearest(RUN, xx, zz)
    hr, hs = road_h[road_i], run_h[run_i]

    # The run: a trough with banked sides, shallower at its ends.
    s = run_i.astype(float)
    deep = RUN_DEPTH * np.clip((s - 14) / 30, 0, 1) * np.clip((len(RUN) - 8 - s) / 70, 0.0, 1)
    # Higher on the outside of a bend, where the cars are carried.
    way = np.gradient(RUN, axis=0)
    off_x, off_z = xx - RUN[run_i, 0], zz - RUN[run_i, 1]
    side = np.sign(off_x * way[run_i, 1] - off_z * way[run_i, 0])
    outside = np.clip(-side * bend(RUN)[run_i] * 40, 0, 1)
    deep = deep * (1 + RUN_OUTSIDE * outside * np.clip(run_d / 4, 0, 1))
    q = run_d / RUN_HALF
    trough = hs + np.where(q < 1, deep * q ** 2, deep)

    # The mountain: what is needed to carry road and run, plus some bulk.
    points = np.r_[np.c_[ROAD, road_h][foot:], np.c_[RUN, run_h + RUN_DEPTH * 0.8 * (run_h > 4)]][::3]
    need = np.full(old.shape, -1e9)
    cap = np.full(old.shape, 1e9)
    for px, pz, ph in points:
        d = np.hypot(xx - px, zz - pz)
        need = np.maximum(need, ph - np.maximum(d - 9, 0) * 0.8)
        cap = np.minimum(cap, ph + np.maximum(d - 9, 0) * 0.85)
    h = np.clip(old, need, np.maximum(cap, need))

    fixed_road = road_d < ROAD_FLAT
    fixed_run = run_d < RUN_HALF + RUN_LIP
    top = np.hypot(xx - SUMMIT[0], zz - SUMMIT[1]) < 13
    free = np.minimum(np.minimum(road_d - ROAD_FLAT, run_d - RUN_HALF - RUN_LIP), np.hypot(xx - SUMMIT[0], zz - SUMMIT[1]) - 13)
    touched = ndimage.binary_dilation(np.abs(h - old) > 0.05, iterations=10)

    def fix(h):
        # Where road and run meet, at the top, both are level.
        h = np.where(fixed_run, trough, h)
        h = np.where(fixed_road & ~(fixed_run & (run_d < road_d)), hr, h)
        return np.where(top, TOP, h)

    edge = np.clip(ndimage.distance_transform_edt(touched) / 12, 0, 1)
    h = fix(h)
    for _ in range(160):
        h = old * (1 - edge) + ndimage.gaussian_filter(h, 1.5) * edge
        h = fix(h)
    # Ridges and gullies, away from road and run.
    rough = np.clip(free / 16, 0, 1) * edge * np.clip((h - old) / 12, 0, 1)
    ridged = 1 - np.abs(noise(h.shape, 9, 5)) * 1.3
    h = h + rough * (ridged * 3.4 + noise(h.shape, 3.5, 6) * 0.8)
    # Low banks beside the road, so that a careless wheel is not lost at once.
    on_hill = np.clip((road_i - foot - 10) / 15, 0, 1) * np.clip((n - 45 - road_i) / 10, 0, 1)
    bank = BERM * np.exp(-((road_d - ROAD_FLAT - 0.4) / 0.9) ** 2) * on_hill
    h = h + bank * (run_d > RUN_HALF + 3)
    h = np.where(road_i < 14, np.where(road_d < ROAD_FLAT, h, np.where(zz < 98, old, h)), h)
    h = np.where(zz < 92, old, h)

    # Paint.
    ny = 1 / np.sqrt(1 + sum(g ** 2 for g in np.gradient(h)))
    base, over, blend, auto = (part[..., k].copy() for k in (1, 2, 3, 4))
    changed = np.abs(h - old) > 0.01

    def paint(where, b, o, mix):
        base[where], over[where], auto[where] = b, o, 0
        blend[where] = np.clip(mix, 0, 1)[where] if np.ndim(mix) else mix

    line_ = 58 + noise(h.shape, 12, 8) * 5
    snowy = np.clip((h - line_) / 8, 0, 1) * np.clip((ny - 0.66) / 0.1, 0, 1)
    was_snow = (np.where(part[..., 3] > 0.5, part[..., 2], part[..., 1]) == SNOW) & (part[..., 4] < 0.5)
    snowy = np.where(was_snow & changed, np.clip((ny - 0.66) / 0.1, 0, 1), snowy)
    beside = np.clip((RUN_HALF + 9 + noise(h.shape, 4, 9) * 1.5 - run_d) / 4, 0, 1) * (hs > -1)
    snowy = np.maximum(snowy, beside)
    steep = ny < 0.76
    hill = changed & (h - old > -50)
    paint(hill & (snowy > 0.02) & steep, ROCK, SNOW, snowy)
    paint(hill & (snowy > 0.02) & ~steep, GRASS, SNOW, snowy)
    paint((beside > 0.02) & ~hill, GRASS, SNOW, beside)
    paint(fixed_run & (run_d > 6), ICE, SNOW, np.clip((run_d - 6.5) / 2, 0, 1))
    paint(run_d <= 7, ICE, SNOW, np.clip((run_d - 6.5) / 2, 0, 1))
    paint(top, SNOW, SNOW, 0.0)
    side = np.where(np.maximum(snowy, was_snow) > 0.5, SNOW, GRASS)
    way = (road_i > 2) & (run_d > 7.5) | (road_d < 4.6) & (road_i > 2) & (road_i < n - 8)
    d = road_d
    for k in (SNOW, GRASS):
        here = way & (side == k)
        paint(here & (d < 6.6), GRAVEL, k, np.clip((d - 5.4) / 1.0, 0, 1))
        paint(here & (d < 4.7), ASPHALT, GRAVEL, np.clip((d - 3.8) / 1.0, 0, 1))
    painted = np.any([np.abs(v - part[..., k]) > 1e-4 for k, v in enumerate((base, over, blend, auto), 1)], axis=0)
    out = changed | painted
    patch = np.stack([xx, zz, h, base, over, blend, auto], -1)[out].astype("<f4")
    return dict(patch=patch, old=old, h=h, ny=ny, base=base, over=over, blend=blend, auto=auto,
                road_h=road_h, run_h=run_h, road_d=road_d, run_d=run_d, out=out)


def preview(r, path):
    from PIL import Image, ImageDraw
    colors = np.zeros((11, 3))
    for k, c in {0: (135, 130, 125), 1: (105, 145, 70), 2: (140, 95, 60), 4: (160, 150, 140), 6: (70, 100, 50),
                 7: (245, 248, 255), 9: (60, 60, 70), 10: (120, 190, 225)}.items():
        colors[k] = c
    mix = r["blend"][..., None]
    c = colors[r["base"].astype(int)] * (1 - mix) + colors[r["over"].astype(int)] * mix
    wild = np.where(r["ny"][..., None] > 0.75, colors[1], colors[0])
    c = np.where(r["auto"][..., None] > 0.5, wild, c)
    gz, gx = np.gradient(r["h"])
    shade = np.clip(0.75 - gx * 0.45 - gz * 0.45, 0.2, 1.25)[..., None]
    im = Image.fromarray(np.clip(c * shade, 0, 255).astype("uint8")).resize((r["h"].shape[1] * 3, r["h"].shape[0] * 3))
    draw = ImageDraw.Draw(im)
    x0, _, z0, _ = AREA
    for name, p, height in (("road", ROAD, r["road_h"]), ("run", RUN, r["run_h"])):
        for i in range(0, len(p), 40):
            draw.text(((p[i, 0] - x0) * 3, (p[i, 1] - z0) * 3), "%d" % height[i], fill=(255, 0, 0))
    im.save(path)


if __name__ == "__main__":
    result = build(sys.argv[1])
    result["patch"].tofile(sys.argv[2])
    routes = {}
    for name, p, height in (("mountain", ROAD, result["road_h"]), ("run", RUN, result["run_h"])):
        routes[name] = [[round(float(v), 2) for v in (p[i, 0], height[i], p[i, 1])] for i in range(0, len(p), 2)]
        slope = np.degrees(np.arctan(-np.gradient(height)))
        print("%s: %d m, height %.1f to %.1f, steepest %.1f deg (%.0f %%), smallest radius %.0f m" % (
            name, len(p), height[0], height[-1], np.abs(slope).max(), np.tan(np.radians(np.abs(slope).max())) * 100,
            radius(p)[8:-8].min()))
    json.dump(routes, open(sys.argv[3], "w"))
    print("%d points change, from x %d to %d, z %d to %d" % (
        len(result["patch"]), *result["patch"][:, 0].min(None, keepdims=True), result["patch"][:, 0].max(),
        result["patch"][:, 1].min(), result["patch"][:, 1].max()))
    if len(sys.argv) > 4:
        preview(result, sys.argv[4])
