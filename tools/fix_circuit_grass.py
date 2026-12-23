#!/usr/bin/env python3
"""Lowers the grass of the circuit's model where it lies above the asphalt.

    python3 tools/fix_circuit_grass.py

The model's grass is an uneven 4 m grid that runs on below the track. In places, above all in
the bend in the south-west, it stood up to 2 cm above the asphalt and slowed the cars. This
changes heights in world/circuit/model/circuit.glb and can be run again. Then --import, and
draw the minimap and the racing line again.
"""
import json
import os
import struct

import numpy as np

PATH = os.path.join(os.path.dirname(__file__), "../world/circuit/model/circuit.glb")
## The grass stays this far below the asphalt nearby, in metres.
BELOW = 0.025
## Less than this below the asphalt counts as above it: the two would flicker.
CLOSE = 0.005


def main():
    data = bytearray(open(PATH, "rb").read())
    length = struct.unpack("<I", data[12:16])[0]
    gltf = json.loads(data[20:20 + length])
    start = 20 + length + 8

    def read(index):
        accessor = gltf["accessors"][index]
        view = gltf["bufferViews"][accessor["bufferView"]]
        kind = np.dtype({5126: "<f4", 5123: "<u2", 5125: "<u4"}[accessor["componentType"]])
        width = {"SCALAR": 1, "VEC3": 3}[accessor["type"]]
        offset = start + view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        stride = view.get("byteStride") or width * kind.itemsize
        return np.ndarray((accessor["count"], width), kind, data, offset, (stride, kind.itemsize))

    ground = next(node for node in gltf["nodes"] if node.get("name") == "Ground")
    parts = {gltf["materials"][p["material"]]["name"]: p for p in gltf["meshes"][ground["mesh"]]["primitives"]}
    asphalt = parts["Track_Asphalt"]
    corners = read(asphalt["attributes"]["POSITION"])[read(asphalt["indices"]).ravel()].reshape(-1, 3, 3)
    # The asphalt is a slab: only its top counts, not the sides and the bottom.
    across = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
    flat = np.abs(across[:, 1]) > 0.9 * np.linalg.norm(across, axis=1)
    corners = corners[flat & (corners[:, :, 1].min(axis=1) > 0)]
    # Points all over the asphalt, closer together than a metre or so.
    steps = 8
    weights = [(a / steps, b / steps, 1 - (a + b) / steps) for a in range(steps + 1) for b in range(steps + 1 - a)]
    samples = np.concatenate([sum(corners[:, i] * w[i] for i in range(3)) for w in weights])

    grass = read(parts["Grass_Track"]["attributes"]["POSITION"])
    triangles = read(parts["Grass_Track"]["indices"]).reshape(-1, 3)
    before = grass[:, 1].copy()
    # Several rounds, as each point belongs to several triangles.
    for _ in range(10):
        changed = False
        for triangle in triangles:
            a, b, c = (grass[i].copy() for i in triangle)
            low, high = np.minimum(np.minimum(a, b), c), np.maximum(np.maximum(a, b), c)
            inside = samples[(samples[:, 0] >= low[0]) & (samples[:, 0] <= high[0])
                             & (samples[:, 2] >= low[2]) & (samples[:, 2] <= high[2])]
            area = (b[2] - c[2]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[2] - c[2])
            if len(inside) == 0 or abs(area) < 1e-9:
                continue
            x, z = inside[:, 0] - c[0], inside[:, 2] - c[2]
            u = ((b[2] - c[2]) * x + (c[0] - b[0]) * z) / area
            v = ((c[2] - a[2]) * x + (a[0] - c[0]) * z) / area
            hit = (u >= 0) & (v >= 0) & (u + v <= 1)
            height = u * a[1] + v * b[1] + (1 - u - v) * c[1]
            hit &= height > inside[:, 1] - CLOSE
            if not hit.any():
                continue
            goal = inside[hit][:, 1].min() - BELOW
            for i in triangle:
                if grass[i][1] > goal:
                    grass[i][1] = goal
                    changed = True
        if not changed:
            break
    moved = before - grass[:, 1]
    lowered, most = int((moved > 0).sum()), float(moved.max())
    open(PATH, "wb").write(data)
    print("%d of %d points of the grass lowered, by %.3f m at most" % (lowered, len(grass), most))


if __name__ == "__main__":
    main()
