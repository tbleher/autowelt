#!/usr/bin/env python3
"""Places the plants and rocks of the Dino-Savanne into world/savanna/savanna.tscn.

    python3 tools/savanna/shape.py OUT_FOLDER       (does not touch the terrain)
    python3 tools/savanna/place_plants.py OUT_FOLDER

Replaces everything below the node "Plants", so do not run it over the user's edits there.
Groups of rocks and thickets stand between the tracks, so that not everything is seen at once.
"""
import json
import os
import re
import sys

import numpy as np
from scipy.ndimage import map_coordinates
from scipy.spatial import cKDTree

HERE = os.path.dirname(__file__)
SCENE = os.path.join(HERE, "..", "..", "world", "savanna", "savanna.tscn")
HALF = 512
GRASS, FOREST = 1, 6
VOLCANO = (285, -250)

# Rocky hills, place and size.
KOPJES = [(-215, -25, 1.3), (-150, -85, 1.0), (-335, -75, 1.1), (-250, 60, 0.9), (-335, 110, 1.0), (-130, -190, 1.1), (-215, 270, 1.2), (-60, 170, 0.8),
          (-440, 200, 1.0), (-240, -385, 1.1), (-390, -290, 1.0), (-300, 380, 1.0), (-45, -130, 0.7), (-455, -120, 0.8),
          (240, 205, 1.5), (180, 255, 1.0), (310, 265, 1.1), (290, 165, 0.8), (150, 160, 0.8), (400, 330, 1.0), (200, 400, 1.1), (430, 130, 0.9), (110, 380, 0.9)]
# Groups of acacias with bushes.
THICKETS = [(-180, 20), (-290, -20), (-370, 60), (-280, 130), (-120, 130), (-150, -30), (-210, -100), (-340, 230), (-100, 230), (-250, 330), (-430, -200),
            (-150, -330), (-200, -420), (-330, -400), (-60, -200), (-130, 400), (-400, 420), (-30, 130), (-80, -60), (-440, 20), (-270, -170)]
BAOBABS = [(-160, 85), (-240, 15), (-365, -10), (-300, 215), (-110, -120), (-60, 260), (-230, -200), (-440, 130), (-170, -270), (-350, 330), (-90, -400), (-205, 145), (-385, -180)]


def main(folder):
    rng = np.random.default_rng(5)
    height = np.fromfile(os.path.join(folder, "height.bin"), "<f4").reshape(2 * HALF, 2 * HALF)
    control = np.fromfile(os.path.join(folder, "control.bin"), "<u4").reshape(2 * HALF, 2 * HALF)
    blend = ((control >> 14) & 255) > 127
    ground = np.where(blend, (control >> 22) & 31, (control >> 27) & 31)
    slope = np.hypot(*np.gradient(height))
    routes = json.load(open(os.path.join(HERE, "..", "routes.json")))
    track = cKDTree(np.array([[p[0], p[2]] for name in ("savanna", "dinos", "volcano") for p in routes[name]] + BANK))
    placed = []          # x, z, radius
    nodes = []
    counts = {}

    def at(field, x, z):
        return field[int(round(z)) + HALF, int(round(x)) + HALF]

    def add(kind, x, z, scale, room, from_track, sink=0.0, steepest=0.45):
        if max(abs(x), abs(z)) > 480 or track.query((x, z))[0] < from_track or abs(x + 190) < 40 and abs(z - 190) < 40:
            return False
        low = min(at(height, x + dx, z + dz) for dx in (-1, 1) for dz in (-1, 1))
        if low < 1.3 or at(slope, x, z) > steepest or np.hypot(x - 10, z - 60) < 42 or np.hypot(x + 10, z + 320) < 48:
            return False
        if any((x - px) ** 2 + (z - pz) ** 2 < (room + pr) ** 2 for px, pz, pr in placed):
            return False
        placed.append((x, z, room))
        y = float(map_coordinates(height, [[z + HALF], [x + HALF]], order=1)[0]) - sink
        a = rng.uniform(0, 2 * np.pi)
        c, s = np.cos(a) * scale, np.sin(a) * scale
        counts[kind] = counts.get(kind, 0) + 1
        nodes.append('[node name="%s%d" parent="Plants" instance=ExtResource("p_%s")]\ntransform = Transform3D(%.4f, 0, %.4f, 0, %.4f, 0, %.4f, 0, %.4f, %.2f, %.2f, %.2f)\n'
                     % ("".join(w.capitalize() for w in kind.split("_")), counts[kind], kind, c, s, scale, -s, c, x, y, z))
        return True

    def around(x, z, spread):
        return rng.normal(x, spread), rng.normal(z, spread)

    def boulder():
        return "boulder_%d" % rng.integers(1, 4)

    for x, z, size in KOPJES:
        # High enough to hide an elephant: two or three big rocks close together, small ones around.
        big = rng.uniform(6.0, 7.5) * size
        a = rng.uniform(0, 2 * np.pi)
        for part, shift in [(1.0, 0.0), (0.75, 0.95), (0.6, -0.95)]:
            add(boulder(), x + np.cos(a) * shift * big, z + np.sin(a) * shift * big, big * part, big * part * 0.42, 6 + big * part * 1.2, 0.35 * big * part, 0.6)
        for i in range(9):
            a = 2 * np.pi * i / 8 + rng.uniform(-0.3, 0.3)
            small = rng.uniform(1.0, 2.9) * size
            r = (big * 1.45 + small) * rng.uniform(0.85, 1.05)
            add(boulder(), x + r * np.cos(a), z + r * np.sin(a), small, small * 0.6, 4.5 + small * 1.2, 0.3 * small)
        for i in range(7):
            px, pz = around(x, z, 14 * size)
            add("dry_bush" if x < 0 or i % 2 else "green_bush", px, pz, rng.uniform(0.8, 1.5), 1.2, 4.5)
        for i in range(3):
            add("acacia_%d" % rng.integers(1, 3), *around(x, z, 15 * size), rng.uniform(0.8, 1.15), 3.0, 6.5)
    for x, z in BAOBABS:
        for attempt in range(8):
            if add("baobab", *around(x, z, 3 + 2 * attempt), rng.uniform(0.9, 1.3), 5.0, 8.5):
                break
    for x, z in THICKETS:
        for i in range(8):
            add("acacia_%d" % rng.integers(1, 3), *around(x, z, 15), rng.uniform(0.75, 1.25), 3.2, 6.5)
        for i in range(12):
            add("dry_bush", *around(x, z, 12), rng.uniform(0.9, 2.1), 1.3, 4.8)
    for i in range(130):
        x, z = rng.uniform(-470, 470, 2)
        if at(ground, x, z) == GRASS:
            add("termite_mound" if x < -30 and i % 4 == 0 else "dry_bush" if x < 0 else "green_bush", x, z, rng.uniform(0.7, 1.3), 2.0, 5.0)
    # The jungle: dense below the volcano and along the river, open in the valley.
    for i in range(6000):
        x, z = rng.uniform(-470, 480), rng.uniform(-480, 480)
        if at(ground, x, z) != FOREST or counts.get("jungle_tree_1", 0) + counts.get("jungle_tree_2", 0) + counts.get("palm", 0) > 330:
            continue
        if x < 0:
            if i % 6 == 0:
                add("palm", x, z, rng.uniform(0.8, 1.2), 3.0, 5.5)
        else:
            kind = "palm" if rng.random() < 0.35 else "jungle_tree_%d" % rng.integers(1, 3)
            add(kind, x, z, rng.uniform(0.8, 1.35), 4.4 if z < 60 else 7.5, 6.5)
    for i in range(2500):
        x, z = rng.uniform(-470, 480), rng.uniform(-480, 480)
        if at(ground, x, z) == FOREST and counts.get("fern", 0) < 170 and (x > 0 or i % 3 == 0):
            add("fern" if i % 4 else "green_bush", x, z, rng.uniform(0.9, 1.7), 0.8, 4.2)
    for i in range(70):
        a, r = rng.uniform(0, 2 * np.pi), rng.uniform(75, 190)
        add("lava_boulder", VOLCANO[0] + r * np.sin(a), VOLCANO[1] + r * np.cos(a), rng.uniform(0.6, 2.4), 2.0, 7.5, 0.4, 0.9)

    text = open(SCENE).read()
    text = re.sub(r'\[ext_resource [^\n]*id="p_[a-z_0-9]+"\]\n', "", text)
    text = re.sub(r'\[node name="[A-Za-z0-9]+" parent="Plants" [^\n]*\n[^\n]*\n\n?', "", text)
    text = re.sub(r'\[node name="Plants"[^\n]*\n\n?', "", text)
    first = text.index("[ext_resource")
    kinds = "".join('[ext_resource type="PackedScene" path="res://world/savanna/plants/%s.scn" id="p_%s"]\n' % (k, k) for k in sorted(counts))
    text = text[:first] + kinds + text[first:].rstrip() + '\n\n[node name="Plants" type="Node3D" parent="."]\n\n' + "\n".join(nodes)
    open(SCENE, "w").write(text)
    print(sum(counts.values()), counts)


# The track along the west bank is not among the routes that are driven automatically.
BANK = [[float(v) for v in p] for p in np.concatenate([np.linspace(a, b, 60) for a, b in zip([(-110, -318), (-88, -240), (-85, -140), (-55, -40)],
                                                                                       [(-88, -240), (-85, -140), (-55, -40), (-60, 58)])])]

if __name__ == "__main__":
    main(sys.argv[1])
