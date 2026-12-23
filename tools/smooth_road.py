#!/usr/bin/env python3
"""Evens out the asphalt road through the hills (without the mountain's own road).

    $G --headless --path . -s tools/mountain/terrain_patch.gd -- dump DUMP
    python3 tools/smooth_road.py DUMP PATCH
    $G --headless --path . -s tools/mountain/terrain_patch.gd -- apply PATCH

The road was laid with the height of the nearest point of its middle line, one per metre. On a
slope that made a stair with steps of up to 0.2 m. Here the height follows the smoothed middle
line without steps, level across; beside the road the steps are smoothed and fade out.
The dirt track is left as it is: it is meant to be rough. Can be run again.
"""
import json
import os
import sys

import numpy as np
from scipy.ndimage import gaussian_filter, gaussian_filter1d, map_coordinates
from scipy.spatial import cKDTree

HALF = 512
## Metres over which bumps along the road are evened out; crests and dips are much longer.
SMOOTH = 5.0
## The road with its gravel edge, and where the ground beside it is as before, from the middle.
ROAD = 4.5
BESIDE = 9.0
## The ends blend into the dirt track over this length.
ENDS = 35.0
STEP = 0.1


def smoothstep(low, high, value):
    t = np.clip((value - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def main():
    dump = np.fromfile(sys.argv[1], "<f4").reshape(2 * HALF, 2 * HALF, 5)
    height = dump[..., 0].astype(float)
    routes = json.load(open(os.path.join(os.path.dirname(__file__), "routes.json")))
    route = routes["road"]
    points = np.array([[p[0], p[-1]] for p in route], float)
    along = np.r_[0, np.cumsum(np.hypot(*np.diff(points, axis=0).T))]
    s = np.arange(0, along[-1], STEP)
    line = np.c_[[gaussian_filter1d(np.interp(s, along, points[:, i]), 3 / STEP) for i in (0, 1)]].T
    ground = np.nan_to_num(height)
    profile = map_coordinates(ground, [line[:, 1] + HALF, line[:, 0] + HALF], order=1)
    profile = gaussian_filter1d(profile, SMOOTH / STEP)

    z, x = np.mgrid[-HALF:HALF, -HALF:HALF]
    away, nearest = cKDTree(line).query(np.c_[x.ravel(), z.ravel()])
    away, nearest = away.reshape(x.shape), nearest.reshape(x.shape)
    ends = smoothstep(0, ENDS, s[nearest]) * smoothstep(0, ENDS, s[-1] - s[nearest])
    # Never the dirt track (texture 2), which begins at the ends.
    ends = ends * (np.where(dump[..., 3] > 0.5, dump[..., 2], dump[..., 1]) != 2)
    # Nor the mountain's road, where it branches off.
    branch = np.array([[p[0], p[-1]] for p in routes["mountain"]], float)
    to_branch = cKDTree(branch).query(np.c_[x.ravel(), z.ravel()])[0].reshape(x.shape)
    ends = ends * np.maximum(1 - smoothstep(2, 4, away), smoothstep(5, 10, to_branch))
    even = gaussian_filter(ground, 1.5)
    beside = ground + (even - ground) * (1 - smoothstep(ROAD, BESIDE, away))
    wanted = beside + (profile[nearest] - beside) * (1 - smoothstep(ROAD - 0.5, ROAD + 1.5, away))
    new = height + (wanted - height) * ends
    changed = (away < BESIDE) & (np.abs(new - height) > 0.002)
    patch = np.concatenate([x[changed][:, None], z[changed][:, None], new[changed][:, None], dump[changed][:, 1:]], axis=1)
    patch.astype("<f4").tofile(sys.argv[2])
    moved = np.abs(new - height)
    print("%d points, road moved by %.2f m at most, beside it %.2f m" % (
        changed.sum(), moved[away < ROAD].max(), moved[(away >= ROAD) & changed].max()))
    for name, h in (("before", height), ("after", new)):
        rows = [map_coordinates(np.nan_to_num(h), [line[:, 1] + HALF, line[:, 0] + HALF], order=1)[::10]]
        bend = np.abs(np.diff(rows[0], 2))
        print("%s: change of slope per metre %.1f %% on average, %.1f %% at most" % (name, 100 * bend.mean(), 100 * bend.max()))


if __name__ == "__main__":
    main()
