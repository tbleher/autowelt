#!/usr/bin/env python3
"""Lays out the landscape of the Dino-Savanne: heights, ground types, tracks and river.

    python3 tools/savanna/shape.py OUT_FOLDER
    $G --headless --path . -s tools/savanna/build_terrain.gd -- OUT_FOLDER

Writes height.bin and control.bin (1024 x 1024 floats and Terrain3D control values, rows
along X from the north-west corner), preview.png, and the tracks into tools/routes.json.
Only for the first layout: once the user has accepted the landscape, the saved terrain is
the original, and this must not be run over later edits.
"""
import json
import os
import sys

import numpy as np
from PIL import Image
from scipy.interpolate import CubicSpline
from scipy.ndimage import gaussian_filter, gaussian_filter1d, map_coordinates, zoom
from scipy.spatial import cKDTree

HALF = 512
SIZE = 2 * HALF
ROCK, GRASS, DIRT, SAND, GRAVEL, MUD, FOREST, SNOW, PAN, LAVA_ROCK = range(10)

RIVER = [(150, -560), (110, -470), (40, -410), (-10, -365), (-10, -320), (-10, -275), (-30, -210), (15, -130), (40, -50),
         (10, 15), (10, 60), (10, 105), (-25, 180), (-40, 260), (10, 340), (55, 410), (20, 480), (-60, 560)]
FERRY = (10, 60)
BRIDGE = (-10, -320)
VOLCANO = (285, -250)
VOLCANO_RADIUS = 185.0
RIM = (33.0, 45.0)       # inner and outer edge of the drivable rim
CRATER_DEPTH = 16.0
MESAS = [((-295, -245), 62, 40), ((-395, 285), 48, 34), ((-120, 330), 34, 26)]
WATERHOLE = ((-190, 190), 26.0, 3.0)   # place, radius, height of the ground around it
PAN_PLACE = ((-320, 20), 48.0)
TRACK = 3.2              # half width
GRADE = 0.145            # of the road up the volcano

TRACKS = {
    # From the ferry through the savanna, around the mesa, and back along the river.
    "west": [(-28, 60), (-60, 58), (-130, 60), (-205, 105), (-255, 185), (-330, 185), (-405, 100), (-412, -30), (-385, -135),
             (-300, -140), (-205, -165), (-175, -260), (-110, -318), (-60, -320), (-42, -320)],
    "bank": [(-110, -318), (-88, -240), (-85, -140), (-55, -40), (-60, 58)],
    "east": [(22, -320), (40, -320), (72, -290), (72, -200), (85, -110), (108, -40), (92, 25), (72, 58), (48, 60)],
    "dinos": [(72, 58), (125, 85), (185, 80), (245, 105), (330, 125), (385, 210), (345, 305), (240, 335), (140, 300), (100, 200), (100, 120), (125, 85)],
}


def smoothstep(low, high, value):
    t = np.clip((value - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def noise(scale, seed, octaves=3):
    total = np.zeros((SIZE, SIZE))
    weight = 1.0
    for o in range(octaves):
        cells = int(np.ceil(SIZE / scale)) + 4
        lattice = np.random.default_rng(seed + o).uniform(-1, 1, (cells, cells))
        big = zoom(lattice, scale, order=3, mode="nearest", grid_mode=False) if scale >= 2 else lattice
        total += weight * big[int(scale):int(scale) + SIZE, int(scale):int(scale) + SIZE]
        scale, weight = scale / 2, weight / 2
    return total


def curve(points, step=0.25):
    points = np.array(points, float)
    along = np.r_[0, np.cumsum(np.hypot(*np.diff(points, axis=0).T) ** 0.5)]
    spline = CubicSpline(along, points)
    fine = spline(np.linspace(0, along[-1], 6000))
    length = np.r_[0, np.cumsum(np.hypot(*np.diff(fine, axis=0).T))]
    s = np.arange(0, length[-1], step)
    return np.c_[np.interp(s, length, fine[:, 0]), np.interp(s, length, fine[:, 1])]


Z, X = np.mgrid[-HALF:HALF, -HALF:HALF].astype(float)
GRID = np.c_[X.ravel(), Z.ravel()]


def distance(line):
    away, nearest = cKDTree(line).query(GRID, workers=-1)
    return away.reshape(X.shape), nearest.reshape(X.shape)


def sample(height, line):
    return map_coordinates(height, [line[:, 1] + HALF, line[:, 0] + HALF], order=1, mode="nearest")


def cone(r):
    return 150.0 * np.clip(1 - r / VOLCANO_RADIUS, 0, 1) ** 1.6


def terraces(height, step, sharp):
    """Turns a slope into the steps of layered rock."""
    k = height / step
    f = k - np.floor(k)
    return step * (np.floor(k) + f + (smoothstep(0.35, 0.65, f) - f) * sharp)


def volcano_road():
    """Winds up the cone at an even grade, from its south side eastwards, and once around the rim."""
    r, theta, points = VOLCANO_RADIUS - 14, 0.0, []
    top = cone(RIM[1] - 3)
    # It is as high as the rim well outside it, or the rim's flat road would cut into the climb.
    outer = RIM[1] + 9

    def climb(at):
        return cone(at) + (top - cone(outer)) * smoothstep(outer + 60, outer, at)

    while r > RIM[1] - 5:
        points.append((VOLCANO[0] + r * np.sin(theta), VOLCANO[1] + r * np.cos(theta), top if r < outer else min(climb(r), top)))
        slope = climb(r - 0.5) - climb(r + 0.5)
        dr = min(GRADE / max(slope, 0.05), 0.9) * 0.25 if r > outer else 0.08
        theta += np.sqrt(0.25 ** 2 - dr ** 2) / r
        r -= dr
    for a in np.arange(0, 2 * np.pi, 0.25 / r):
        points.append((VOLCANO[0] + r * np.sin(theta + a), VOLCANO[1] + r * np.cos(theta + a), top))
    return np.array(points)


def main(folder):
    big, mid, small = noise(170, 1), noise(60, 11), noise(22, 21, 2)
    plain = 5.5 + 3.0 * big + 1.1 * mid + 0.12 * small
    east = smoothstep(20, 90, X)
    plain += east * (1.5 + 1.0 * mid)

    # A ridge of rock closes off the valley of the dinosaurs; the track passes through a gap.
    ridge_line = curve([(70, 150), (135, 25), (230, 30), (330, 25), (470, 40)])
    ridge, along = distance(ridge_line)
    crest = 20 + 7 * noise(45, 31)
    plain += terraces(crest * np.clip(1 - ridge / 30, 0, 1) ** 0.7, 6, 0.8) * smoothstep(20, 48, np.hypot(X - 150, Z - 85)) * smoothstep(20, 48, np.hypot(X - 95, Z - 55))

    for (mx, mz), radius, top in MESAS:
        r = np.hypot(X - mx, Z - mz) + 9 * mid + 3 * small
        plain = np.maximum(plain, plain + (top - plain) * smoothstep(radius + 16, radius, r) ** 0.8)

    (wx, wz), radius, level = WATERHOLE
    r = np.hypot(X - wx, Z - wz)
    plain += (level - plain) * smoothstep(radius + 42, radius + 22, r)
    plain -= 1.9 * smoothstep(radius + 7, radius - 16, r + 3 * mid)
    r = np.hypot(X - PAN_PLACE[0][0], Z - PAN_PLACE[0][1]) + 8 * mid
    pan = smoothstep(PAN_PLACE[1] + 4, PAN_PLACE[1] - 4, r)
    plain += (3.6 + 0.05 * small - plain) * smoothstep(PAN_PLACE[1] + 25, PAN_PLACE[1] - 5, r)

    # The river: deep in the middle, with flat beaches in some places and steep banks in others.
    river_line = curve(RIVER)
    river, _ = distance(river_line)
    fixed = np.maximum(smoothstep(75, 45, np.hypot(X - FERRY[0], Z - FERRY[1])), smoothstep(75, 45, np.hypot(X - BRIDGE[0], Z - BRIDGE[1])))
    beach = 14 + 26 * smoothstep(0.1, 0.8, noise(85, 41)) * (1 - fixed)
    near = 1.8 + 0.4 * mid * (1 - fixed)
    height = -4.5 + (near + 4.5) * smoothstep(16, 16 + beach, river)
    height += (plain - near) * smoothstep(16 + beach * 0.8, 60 + beach, river)

    # The volcano, with gullies, and its crater.
    vx, vz = X - VOLCANO[0], Z - VOLCANO[1]
    vr = np.hypot(vx, vz)
    angle = np.arctan2(vx, vz)
    gully = np.sin(angle * 13 + 2.0 * big + 1.2 * mid) + 0.6 * np.sin(angle * 23 + 3 * mid)
    mount = cone(np.maximum(vr, RIM[1] - 3))
    mount += 2.2 * gully * smoothstep(RIM[1] + 5, RIM[1] + 45, vr) * smoothstep(VOLCANO_RADIUS, VOLCANO_RADIUS - 60, vr)
    mount -= CRATER_DEPTH * smoothstep(RIM[0], RIM[0] - 13, vr + 1.5 * small * smoothstep(RIM[0] + 1, RIM[0] - 6, vr))
    height = np.where(vr < VOLCANO_RADIUS, height + mount * smoothstep(VOLCANO_RADIUS, VOLCANO_RADIUS - 25, vr), height)
    inner = smoothstep(RIM[1] + 30, RIM[1], vr)
    height += (mount - height) * inner

    # Red cliffs around the map keep the cars in.
    edge = HALF - (np.abs(X) ** 10 + np.abs(Z) ** 10) ** 0.1 + 26 * big + 10 * mid
    wall = terraces(62 * smoothstep(72, 26, edge) + 10 * smoothstep(30, 0, edge) * (1 + mid), 15.5, 0.75) + 2 * small * smoothstep(60, 40, edge)
    height = np.where(edge < 74, np.maximum(height, height * smoothstep(20, 74, edge) + wall), height)

    # Tracks follow a smoothed line without steps, level across, and blend into the ground.
    lines = {name: curve(points) for name, points in TRACKS.items()}
    climb = volcano_road()
    foot = climb[0]
    lines["approach"] = curve([(108, -40), (150, -28), (215, -50), (foot[0], foot[1]), (foot[0] + 26, foot[1] - 3)])
    last = np.argmin(np.hypot(*(lines["approach"] - foot[:2]).T))
    lines["approach"] = lines["approach"][:last]
    track = np.full(X.shape, 1e9)
    before = height.copy()
    profiles = {}
    order = ["west", "bank", "east", "dinos", "approach"]
    target_sum, weight_sum = np.zeros(X.shape), np.zeros(X.shape)
    for name in order:
        line = lines[name]
        profile = gaussian_filter1d(sample(before, line), 14 / 0.25, mode="nearest")
        if name == "approach":
            s = np.arange(len(profile)) * 0.25
            profile += (foot[2] + 0.0 - profile) * smoothstep(s[-1] - 60, s[-1], s)
        if name == "dinos":
            # The loop ends where it began, so it must have the same height there.
            meeting = np.argmin(np.hypot(*(line[:len(line) // 2] - line[-1]).T))
            s = np.arange(len(profile)) * 0.25
            profile += (profile[meeting] - profile[-1]) * smoothstep(s[-1] - 50, s[-1] - 6, s)
        profiles[name] = profile
        away, nearest = distance(line)
        weight = 1.0 / (away + 0.3) ** 3
        target_sum += profile[nearest] * weight
        weight_sum += weight
        track = np.minimum(track, away)
    target = target_sum / weight_sum
    height = height + (target - height) * smoothstep(13, TRACK + 1.0, track)

    away, nearest = distance(climb[:, :2])
    road_height = climb[nearest, 2]
    # Beside the road up a low bank on the valley side, which slow cars feel in time.
    outside = vr > np.hypot(climb[nearest, 0] - VOLCANO[0], climb[nearest, 1] - VOLCANO[1])
    width = 4.2
    berm = 0.55 * np.exp(-((away - width - 1.2) / 0.8) ** 2) * outside * (np.arange(len(climb))[nearest] < len(climb) * 0.98)
    height = height + (road_height - height) * smoothstep(width + 7, width + 0.5, away) + berm
    track = np.minimum(track, np.maximum(away - 0.6, 0))

    # Ground types, as weights; the two strongest are blended.
    slope = np.hypot(*np.gradient(gaussian_filter(height, 1.0)))
    weights = np.zeros((10, SIZE, SIZE))
    patches = noise(40, 51)
    jungle = smoothstep(-0.15, 0.25, patches + 0.9 * smoothstep(150, 40, river) * (X > 0) + 0.8 * smoothstep(230, 175, vr) - 0.35) * smoothstep(0, 40, river * (X > np.interp(Z, river_line[:, 1], river_line[:, 0])))
    jungle = np.maximum(jungle, smoothstep(0.1, 0.35, patches - 0.75 + 0.75 * smoothstep(60, 34, river)) * 0.9)
    # The cliffs are bare.
    jungle *= smoothstep(66, 84, edge)
    ash = smoothstep(150, 105, vr + 22 * patches)
    flow = smoothstep(0.55, 0.8, np.cos(angle + 2.2 + 0.25 * mid) ** 24 + 0.35 * small * 0.4) * smoothstep(178, 150, vr) * smoothstep(38, 46, vr)
    crater = smoothstep(RIM[0] + 1, RIM[0] - 4, vr)
    sand = smoothstep(2.0, 1.0, height) * smoothstep(75, 55, river)
    hole = np.hypot(X - wx, Z - wz)
    cracked = np.maximum(pan, smoothstep(level, level - 0.35, height) * (hole < radius + 20))
    mud = smoothstep(level - 0.55, level - 0.9, height) * (hole < radius + 20)
    dirt = smoothstep(TRACK + 1.4, TRACK - 0.4, track + 0.9 * small)
    layers = [(FOREST, jungle), (GRAVEL, ash), (LAVA_ROCK, np.maximum(flow, crater)), (SAND, sand), (PAN, cracked), (MUD, mud), (DIRT, dirt)]
    weights[GRASS] = 1.0
    steep = smoothstep(0.75, 1.0, slope)
    weights[GRASS] -= steep
    weights[ROCK] += steep
    painted = np.zeros((SIZE, SIZE))
    for ground, w in layers:
        w = np.clip(w, 0, 1)
        if ground == FOREST or ground == SAND:
            w = w * (1 - steep)
        weights *= 1 - w
        weights[ground] += w
        painted = np.maximum(painted, w)
    order = np.argsort(-weights, axis=0)
    first, second = order[0], order[1]
    a = np.take_along_axis(weights, first[None], 0)[0]
    b = np.take_along_axis(weights, second[None], 0)[0]
    # A lower number is always the base, so that neighbours blend without a seam.
    base = np.minimum(first, second)
    over = np.maximum(first, second)
    share = np.where(first == base, b, a) / (a + b)
    is_auto = painted < 0.02
    control = (base.astype(np.uint32) << 27) | (over.astype(np.uint32) << 22) | ((share * 255).astype(np.uint32) << 14) | is_auto.astype(np.uint32)

    os.makedirs(folder, exist_ok=True)
    height.astype("<f4").tofile(os.path.join(folder, "height.bin"))
    control.astype("<u4").tofile(os.path.join(folder, "control.bin"))
    save_routes(height, lines, climb)
    preview(folder, height, np.where(share > 0.5, over, base), river, slope)
    for name in ["west", "bank", "east", "dinos", "approach"]:
        p = sample(height, lines[name])
        print("%-9s %4d m, steepest %4.1f %%, heights %.1f to %.1f" % (name, len(p) / 4, 100 * np.abs(np.gradient(gaussian_filter1d(p, 8), 0.25)).max(), p.min(), p.max()))
    p = sample(height, climb[:, :2])
    print("volcano   %4d m, steepest %4.1f %%, rim at %.1f m" % (len(p) / 4, 100 * np.abs(np.gradient(gaussian_filter1d(p, 8), 0.25)).max(), p.max()))
    print("water: %.0f m wide on average" % (height[112:912] < 0).sum(axis=1).mean())


def save_routes(height, lines, climb):
    path = os.path.join(os.path.dirname(__file__), "..", "routes.json")
    routes = json.load(open(path))
    west, bank, east, dinos = (lines[n] for n in ["west", "bank", "east", "dinos"])
    start = np.argmin(np.hypot(*(west - (-130, 60)).T))
    crossing = np.linspace(west[-1], east[0], 200)
    # From the start through the whole west, over the bridge, and to the ferry's east side.
    for name, line in [("savanna", np.r_[west[start:], crossing, east]), ("dinos", dinos), ("volcano", np.r_[lines["approach"], climb[:, :2]])]:
        heights = np.maximum(sample(height, line), 0)
        routes[name] = [[round(float(v), 2) for v in p] for p in np.c_[line[:, 0], heights, line[:, 1]][::8]]
    text = json.dumps(routes, separators=(",", ":"))
    open(path, "w").write(text)


def preview(folder, height, ground, river, slope):
    colors = np.array([(150, 95, 70), (205, 172, 96), (176, 92, 52), (225, 205, 150), (70, 64, 62), (110, 80, 55), (88, 118, 52), (230, 230, 235),
                       (205, 180, 145), (45, 42, 44)], float)
    gz, gx = np.gradient(height)
    normal = np.dstack([-gx, np.ones_like(gx), -gz])
    normal /= np.linalg.norm(normal, axis=2, keepdims=True)
    light = np.clip(normal @ (np.array([-0.5, 0.7, -0.5]) / 0.995), 0, 1) / 0.7
    g = np.where((slope > 0.85) & (ground == GRASS), ROCK, ground)
    image = colors[g] * light[..., None] ** 0.8
    image = np.where((height < 0)[..., None], np.array([60, 120, 150]) * (1 + height[..., None] / 12), image)
    Image.fromarray(np.clip(image, 0, 255).astype("u1")).save(os.path.join(folder, "preview.png"))


if __name__ == "__main__":
    main(sys.argv[1])
